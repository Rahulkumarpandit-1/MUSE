import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_failure.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/radio_browser_provider.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../data/providers/youtube_stream_resolver.dart';
import '../../../shared/state/app_providers.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../recommendations/data/recommendation_engine.dart';
import '../../search/presentation/search_providers.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/mock_home_data.dart';

/// Controls whether Home automatically queries live song feeds on startup.
/// Disabled by default inside `flutter test` unless explicitly overridden.
final homeAutoLoadProvider = Provider<bool>((ref) {
  return !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');
});

/// Shared full-length feed holder (zero iTunes preview tracks).
final globalTopSongsProvider =
    FutureProvider<({List<Track> topSongs, List<Track> electroSongs})>(
      (ref) async => (topSongs: const <Track>[], electroSongs: const <Track>[]),
    );

/// Shared Electro feed holder (populated via Music API without iTunes previews).
final electroFeedProvider = FutureProvider<List<Track>>(
  (ref) async => const <Track>[],
);

@immutable
class HomeDiscoveryState {
  const HomeDiscoveryState({
    this.isLoading = false,
    this.liveTracks = const [],
    this.liveArtists = const [],
    this.liveAlbums = const [],
    this.activeInterestArtist,
    this.interestArtistTracks = const [],
    this.youtubeWarning,
    this.errorMessage,
  });

  final bool isLoading;
  final List<Track> liveTracks;
  final List<Artist> liveArtists;
  final List<Album> liveAlbums;
  final String? activeInterestArtist;
  final List<Track> interestArtistTracks;
  final String? youtubeWarning;
  final String? errorMessage;

  bool get hasLiveContent =>
      liveTracks.isNotEmpty || liveArtists.isNotEmpty || liveAlbums.isNotEmpty;

  HomeDiscoveryState copyWith({
    bool? isLoading,
    List<Track>? liveTracks,
    List<Artist>? liveArtists,
    List<Album>? liveAlbums,
    String? activeInterestArtist,
    List<Track>? interestArtistTracks,
    String? youtubeWarning,
    bool clearYoutubeWarning = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return HomeDiscoveryState(
      isLoading: isLoading ?? this.isLoading,
      liveTracks: liveTracks ?? this.liveTracks,
      liveArtists: liveArtists ?? this.liveArtists,
      liveAlbums: liveAlbums ?? this.liveAlbums,
      activeInterestArtist: activeInterestArtist ?? this.activeInterestArtist,
      interestArtistTracks: interestArtistTracks ?? this.interestArtistTracks,
      youtubeWarning: clearYoutubeWarning
          ? null
          : (youtubeWarning ?? this.youtubeWarning),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Fetches full-length song discovery for Home exclusively via the user's
/// configured Music API key (YouTube Data API v3), keeping search focused on
/// official songs and deriving popular artists & releases from those results.
class HomeDiscoveryController extends Notifier<HomeDiscoveryState> {
  static const String _cachePrefix = 'muse_home_cache_v6_';
  static const Duration _diskCacheTtl = Duration(minutes: 30);

  bool _disposed = false;
  int _seq = 0;
  int _refreshNonce = 0;
  String _lastLoadedFilter = 'All';

  String _cacheKey(String filter, MuseMusicLanguagePref lang) =>
      '$_cachePrefix${lang.id}_${filter.toLowerCase()}';

  @override
  HomeDiscoveryState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    ref.listen<AsyncValue<MuseConfig>>(museConfigProvider, (prev, next) {
      final prevKey = prev?.value?.youtubeApiKey ?? '';
      final nextKey = next.value?.youtubeApiKey ?? '';
      if (prevKey != nextKey) {
        YouTubeProvider.clearCooldown(nextKey);
        if (ref.read(homeAutoLoadProvider)) {
          loadForFilter('All', forceRefresh: true);
        }
      }
    });

    if (ref.read(homeAutoLoadProvider)) {
      Future.microtask(() => loadForFilter('All'));
      return const HomeDiscoveryState(isLoading: true);
    }
    return const HomeDiscoveryState();
  }

  Future<void> loadForFilter(String filter, {bool forceRefresh = false}) async {
    final requestId = ++_seq;
    final langPref = ref.read(settingsPreferencesProvider).preferredLanguage;
    final resetEpochMs = ref.read(settingsPreferencesProvider).feedResetEpochMs;
    if (forceRefresh) {
      _refreshNonce++;
      if (ref.read(homeAutoLoadProvider)) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(_cacheKey(filter, langPref));
        } catch (_) {}
      }
    }
    if (!forceRefresh && ref.read(homeAutoLoadProvider)) {
      final cached = await _readCachedHome(filter, langPref);
      if (_disposed || requestId != _seq) return;
      if (cached != null) {
        state = cached;
        return;
      }
    }

    final filterChanged =
        filter.toLowerCase() != _lastLoadedFilter.toLowerCase();
    _lastLoadedFilter = filter;
    state = state.copyWith(
      isLoading: true,
      liveTracks: filterChanged ? const [] : null,
      interestArtistTracks: filterChanged ? const [] : null,
      activeInterestArtist: filterChanged ? '' : null,
      clearError: true,
      clearYoutubeWarning: true,
    );

    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    final isLiveAuto = ref.read(homeAutoLoadProvider);
    if (!config.hasYoutubeKey && !isLiveAuto) {
      if (_disposed || requestId != _seq) return;
      state = const HomeDiscoveryState(isLoading: false);
      return;
    }

    var songs = const <Track>[];
    var artists = const <Artist>[];
    var spotlightSongs = const <Track>[];
    String? spotlightLabel;
    String? warning;

    try {
      final yt = YouTubeProvider(
        httpClient: ref.read(museHttpClientProvider),
        apiKey: config.youtubeApiKey,
      );
      final variant =
          (isLiveAuto ? DateTime.now().hour : DateTime.now().day) +
          _refreshNonce;

      // Build rotating interest subjects from user library, likes & searches.
      final interestSubjects = <String>[];
      var organicallyHindi = false;
      if (isLiveAuto) {
        try {
          final lib =
              ref.read(libraryControllerProvider).value ??
              const LibrarySnapshot();
          final searches = ref.read(searchProvider.select((s) => s.history));
          final profile = const LocalRecommendationEngine().buildProfile(
            library: lib,
            searchHistory: searches,
            feedResetEpochMs: resetEpochMs,
          );
          final hindiW = profile.languageWeights['hindi'] ?? 0.0;
          final engW = profile.languageWeights['english'] ?? 0.0;
          organicallyHindi = hindiW >= 5.5 && hindiW > engW * 1.15;
          for (final a in profile.topArtists) {
            if (a.trim().isNotEmpty && !interestSubjects.contains(a.trim())) {
              interestSubjects.add(a.trim());
            }
          }
          for (final g in profile.topGenres) {
            if (g.trim().isNotEmpty && !interestSubjects.contains(g.trim())) {
              interestSubjects.add(g.trim());
            }
          }
        } catch (_) {}
      }
      if (filter != 'All') {
        interestSubjects.insert(0, filter);
      }

      final lowerFilter = filter.toLowerCase();
      final isExplicitFilter =
          lowerFilter != 'all' && lowerFilter != 'global top';
      final isIndianFilter =
          lowerFilter == 'bollywood' || lowerFilter == 'punjabi';
      final useHindiFeed =
          isIndianFilter ||
          (lowerFilter == 'all' &&
              (langPref == MuseMusicLanguagePref.hindi ||
                  (langPref == MuseMusicLanguagePref.english &&
                      organicallyHindi)));

      // Pull live daily trending charts (zero hardcoded artist lists!).
      final liveChartEntries =
          <({String title, String artist, String genre})>[];
      if (isLiveAuto) {
        final resolver = YouTubeStreamResolver();
        try {
          if (langPref == MuseMusicLanguagePref.mixed && !isExplicitFilter) {
            final usCharts = await resolver.fetchLiveChartEntries(
              countryCode: 'us',
              limit: 10,
            );
            final inCharts = await resolver.fetchLiveChartEntries(
              countryCode: 'in',
              limit: 10,
            );
            liveChartEntries
              ..addAll(usCharts)
              ..addAll(inCharts);
          } else {
            final cc = useHindiFeed ? 'in' : 'us';
            liveChartEntries.addAll(
              await resolver.fetchLiveChartEntries(countryCode: cc, limit: 20),
            );
          }
        } catch (_) {
        } finally {
          resolver.dispose();
        }
      }

      final categoryCharts = isExplicitFilter
          ? liveChartEntries.where((c) {
              final g = c.genre.toLowerCase();
              if (lowerFilter == 'bollywood') {
                return g.contains('bollywood') || g.contains('hindi');
              }
              if (lowerFilter == 'punjabi') {
                return g.contains('punjabi') || g.contains('bhangra');
              }
              return g.contains(lowerFilter);
            }).toList()
          : liveChartEntries;

      if (isExplicitFilter) {
        interestSubjects
          ..clear()
          ..add(filter);
        for (final chart in categoryCharts) {
          if (!interestSubjects.any(
            (s) => s.toLowerCase() == chart.artist.toLowerCase(),
          )) {
            interestSubjects.add(chart.artist);
          }
        }
        spotlightLabel = categoryCharts.isNotEmpty
            ? categoryCharts[_refreshNonce % categoryCharts.length].artist
            : '$filter Essentials';
      } else {
        for (final chart in categoryCharts) {
          if (!interestSubjects.any(
            (s) => s.toLowerCase() == chart.artist.toLowerCase(),
          )) {
            interestSubjects.add(chart.artist);
          }
        }
        if (interestSubjects.isEmpty) {
          interestSubjects.add(useHindiFeed ? 'Hindi hits' : 'Global top hits');
        }
        spotlightLabel =
            interestSubjects[_refreshNonce % interestSubjects.length];
      }

      final interestQuery = (filter == 'All' && interestSubjects.isNotEmpty)
          ? '${interestSubjects[variant % interestSubjects.length]} official audio'
          : null;

      final chartQuery = categoryCharts.isNotEmpty
          ? '${categoryCharts[variant % categoryCharts.length].artist} ${categoryCharts[variant % categoryCharts.length].title}'
          : null;

      final q = switch (filter) {
        'All' =>
          (interestQuery != null && variant % 2 == 0)
              ? interestQuery
              : (chartQuery ??
                    switch (langPref) {
                      MuseMusicLanguagePref.hindi => switch (variant % 3) {
                        0 => 'top hindi bollywood songs',
                        1 => 'new hindi romantic hits',
                        _ => 'indian pop chart songs',
                      },
                      MuseMusicLanguagePref.mixed => switch (variant % 4) {
                        0 => 'top english pop hits',
                        1 => 'top hindi bollywood songs',
                        2 => 'electronic dance new releases',
                        _ => 'lofi chill beats music',
                      },
                      MuseMusicLanguagePref.english =>
                        useHindiFeed
                            ? switch (variant % 3) {
                                0 => 'top hindi bollywood songs',
                                1 => 'indian pop chart hits',
                                _ => 'global pop top hits',
                              }
                            : switch (variant % 4) {
                                0 => 'top english pop hits',
                                1 => 'new music friday pop R&B',
                                2 => 'electronic dance music hits',
                                _ => 'lofi chill focus beats',
                              },
                    }),
        'Global Top' =>
          chartQuery ??
              switch (variant % 3) {
                0 => 'Billboard Hot 100 top singles',
                1 => 'global top songs chart',
                _ => 'top global pop R&B hits',
              },
        'Bollywood' => switch (variant % 3) {
          0 => 'top bollywood hindi songs official audio',
          1 => 'new hindi bollywood film hits',
          _ => 'latest bollywood chart songs',
        },
        'Punjabi' => switch (variant % 3) {
          0 => 'latest punjabi songs',
          1 => 'new punjabi pop hits',
          _ => 'trending punjabi hits songs',
        },
        'English' =>
          chartQuery ??
              switch (variant % 3) {
                0 => 'top english pop R&B singles',
                1 => 'new english pop hits',
                _ => 'top US UK chart songs',
              },
        'Electro' || 'Electronic' => switch (variant % 3) {
          0 => 'electronic EDM dance music hits',
          1 => 'progressive house melodic bass',
          _ => 'future bass synthwave electronic',
        },
        _ => '$filter music hits',
      };
      final outcome = await yt.search(
        SearchQuery(
          text: q,
          entityType: SearchEntityType.all,
          limitPerProvider: 18,
        ),
      );
      final rawTracks = <Track>[...outcome.tracks];
      // For Punjabi & Bollywood, blend a second complementary multi-artist chart
      // query when live-auto is active so the feed features many famous singers.
      if (isLiveAuto && isIndianFilter) {
        try {
          final companionQuery = lowerFilter == 'punjabi'
              ? (variant % 2 == 0
                    ? 'new punjabi pop hits'
                    : 'latest punjabi songs')
              : (variant % 2 == 0
                    ? 'new hindi bollywood film hits'
                    : 'popular bollywood romantic hits');
          if (companionQuery != q) {
            final extra = await yt.search(
              SearchQuery(
                text: companionQuery,
                entityType: SearchEntityType.tracks,
                limitPerProvider: 15,
              ),
              skipDurationsLookup: true,
            );
            rawTracks.addAll(extra.tracks);
          }
        } catch (_) {}
      }

      songs = _interleaveByArtist(
        _annotateGenres(rawTracks, activeFilter: filter),
        maxPerArtist: isIndianFilter ? 2 : 3,
      );
      if (forceRefresh && songs.length > 3) {
        final shift = _refreshNonce % songs.length;
        songs = _interleaveByArtist([
          ...songs.skip(shift),
          ...songs.take(shift),
        ], maxPerArtist: isIndianFilter ? 2 : 3);
      }
      artists = outcome.artists;

      if (isLiveAuto && spotlightLabel.isNotEmpty) {
        try {
          final spotlightQuery = lowerFilter == 'punjabi'
              ? 'punjabi romantic pop hits songs'
              : isIndianFilter
              ? 'bollywood trending hindi hits songs'
              : (isExplicitFilter
                    ? '$spotlightLabel $filter song'
                    : '$spotlightLabel top songs official audio');
          final spotOut = await yt.search(
            SearchQuery(
              text: spotlightQuery,
              entityType: SearchEntityType.tracks,
              limitPerProvider: 12,
            ),
            skipDurationsLookup: true,
          );
          spotlightSongs = _interleaveByArtist(
            _annotateGenres(
              spotOut.tracks,
              activeFilter: isExplicitFilter ? filter : spotlightLabel,
            ),
            maxPerArtist: 2,
          );
        } catch (_) {}
      }
    } on AppFailure catch (e) {
      warning = e.message;
    } catch (_) {
      warning = 'Unable to load songs for this API key.';
    }

    if (_disposed || requestId != _seq) return;

    final tracksByKey = <String, Track>{};
    for (final track in songs) {
      final existing = tracksByKey[track.canonicalKey];
      tracksByKey[track.canonicalKey] = existing == null
          ? track
          : existing.mergeWith(track);
    }

    final artistsByKey = <String, Artist>{};
    for (final artist in artists) {
      final key = artist.name.trim().toLowerCase();
      if (key.isEmpty) continue;
      artistsByKey.putIfAbsent(key, () => artist);
    }

    // Build curated single/release cards cleanly from live songs without extra
    // API quota usage.
    final releases = <Album>[
      for (final track in tracksByKey.values.take(8))
        Album(
          id: 'rel_${track.id}',
          title: track.title,
          artistName: track.artistName,
          providerType: MusicProviderType.youtube,
          providerAlbumId: track.id,
          artworkUrl: track.artworkUrl,
          releaseYear: track.releaseYear,
          trackCount: 1,
          availability: PlaybackAvailability.embeddedPlayer,
        ),
    ];

    final nextState = HomeDiscoveryState(
      isLoading: false,
      liveTracks: tracksByKey.values.toList(),
      liveArtists: artistsByKey.values.toList(),
      liveAlbums: releases,
      activeInterestArtist: spotlightLabel,
      interestArtistTracks: spotlightSongs,
      youtubeWarning: warning,
    );
    if (warning != null &&
        nextState.liveTracks.isEmpty &&
        ref.read(homeAutoLoadProvider)) {
      final stale = await _readCachedHome(filter, langPref, ignoreExpiry: true);
      if (stale != null && !_disposed && requestId == _seq) {
        state = stale.copyWith(youtubeWarning: warning);
        return;
      }
    }
    state = nextState;

    if (warning == null &&
        nextState.liveTracks.isNotEmpty &&
        ref.read(homeAutoLoadProvider)) {
      await _writeCachedHome(filter, langPref, nextState);
    }
  }

  Future<List<Track>> loadPlaylistTracks({
    required String query,
    required String genre,
  }) async {
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    final isLiveAuto = ref.read(homeAutoLoadProvider);
    if (config.hasYoutubeKey || isLiveAuto) {
      final yt = YouTubeProvider(
        httpClient: ref.read(museHttpClientProvider),
        apiKey: config.youtubeApiKey,
      );
      final lowerGenre = genre.toLowerCase();
      final fallbackTerm = lowerGenre.contains('bollywood')
          ? 'top hindi bollywood songs'
          : lowerGenre.contains('punjabi')
          ? 'top punjabi music hits'
          : lowerGenre.contains('lofi') || lowerGenre.contains('lo-fi')
          ? 'lofi chill focus beats'
          : lowerGenre.contains('electro')
          ? 'electronic dance synth hits'
          : lowerGenre.contains('hip')
          ? 'top hip hop rap hits'
          : 'top $genre chart hits';
      for (final attemptQuery in [query, fallbackTerm, '$genre music']) {
        try {
          final out = await yt.search(
            SearchQuery(
              text: attemptQuery,
              entityType: SearchEntityType.tracks,
              limitPerProvider: 15,
            ),
            skipDurationsLookup: true,
          );
          final tracks = _interleaveByArtist(
            _annotateGenres(out.tracks, activeFilter: genre),
          );
          if (tracks.isNotEmpty) return tracks;
        } catch (_) {}
      }
    }

    // Fallback to matching playable tracks already loaded in memory or library
    // so playlists never display "No tracks available" when offline/throttled.
    final lowerGenre = genre.toLowerCase();
    final lib =
        ref.read(libraryControllerProvider).value ?? const LibrarySnapshot();
    final combined = <Track>[
      ...state.liveTracks,
      ...state.interestArtistTracks,
      ...lib.recentUniqueTracks,
      ...lib.likedTracks.map((e) => e.track),
    ];
    final deduped = <String, Track>{};
    for (final t in combined) {
      if (t.isPlayable) deduped.putIfAbsent(t.canonicalKey, () => t);
    }
    final playable = deduped.values.toList();
    final matching = playable
        .where(
          (t) =>
              lowerGenre.contains('global') ||
              t.genres.any((g) => g.toLowerCase().contains(lowerGenre)),
        )
        .toList();
    if (matching.isNotEmpty) return matching;
    if (playable.isNotEmpty) {
      return playable.take(12).toList();
    }
    return const <Track>[];
  }

  /// Round-robins tracks across distinct artists so no single singer clusters
  /// multiple consecutive slots on the Home feed.
  List<Track> _interleaveByArtist(List<Track> tracks, {int maxPerArtist = 3}) {
    if (tracks.length <= 2) return tracks;
    final byArtist = <String, List<Track>>{};
    for (final t in tracks) {
      final key = t.artistName.trim().toLowerCase().isEmpty
          ? t.id
          : t.artistName.trim().toLowerCase();
      final bucket = byArtist.putIfAbsent(key, () => []);
      if (bucket.length < maxPerArtist) {
        bucket.add(t);
      }
    }
    final keys = byArtist.keys.toList();
    final interleaved = <Track>[];
    var added = true;
    while (added) {
      added = false;
      for (final k in keys) {
        final bucket = byArtist[k]!;
        if (bucket.isNotEmpty) {
          interleaved.add(bucket.removeAt(0));
          added = true;
        }
      }
    }
    return interleaved;
  }

  List<Track> _annotateGenres(
    List<Track> tracks, {
    required String activeFilter,
  }) {
    const electroHints = ['electro', 'edm', 'remix', 'synth', 'dance', 'house'];
    final lowerFilter = activeFilter.toLowerCase();
    final isCategoryFilter =
        lowerFilter != 'all' && lowerFilter != 'global top';
    final inferredLanguage =
        (lowerFilter == 'bollywood' || lowerFilter == 'punjabi')
        ? 'Hindi'
        : null;
    return [
      for (final t in tracks)
        t.copyWith(
          language: t.language ?? inferredLanguage,
          genres: isCategoryFilter
              ? {activeFilter, ...t.genres}.toList()
              : (t.genres.isNotEmpty
                    ? t.genres
                    : [
                        if (electroHints.any(t.title.toLowerCase().contains))
                          'Electronic'
                        else
                          'Pop',
                      ]),
        ),
    ];
  }

  Future<HomeDiscoveryState?> _readCachedHome(
    String filter,
    MuseMusicLanguagePref langPref, {
    bool ignoreExpiry = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(filter, langPref));
      if (raw == null || raw.isEmpty) return null;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final savedAtMs = (map['savedAt'] as int?) ?? 0;
      if (!ignoreExpiry &&
          DateTime.now().millisecondsSinceEpoch - savedAtMs >
              _diskCacheTtl.inMilliseconds) {
        return null;
      }
      final tracksJson = (map['tracks'] as List?) ?? const [];
      final tracks = tracksJson
          .whereType<Map<String, dynamic>>()
          .map(_trackFromJson)
          .toList();
      final artistsJson = (map['artists'] as List?) ?? const [];
      final artists = artistsJson
          .whereType<Map<String, dynamic>>()
          .map(_artistFromJson)
          .toList();
      final releases = <Album>[
        for (final track in tracks.take(8))
          Album(
            id: 'rel_${track.id}',
            title: track.title,
            artistName: track.artistName,
            providerType: MusicProviderType.youtube,
            providerAlbumId: track.id,
            artworkUrl: track.artworkUrl,
            releaseYear: track.releaseYear,
            trackCount: 1,
            availability: PlaybackAvailability.embeddedPlayer,
          ),
      ];
      return HomeDiscoveryState(
        isLoading: false,
        liveTracks: tracks,
        liveArtists: artists,
        liveAlbums: releases,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCachedHome(
    String filter,
    MuseMusicLanguagePref langPref,
    HomeDiscoveryState s,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'tracks': s.liveTracks.map(_trackToJson).toList(),
        'artists': s.liveArtists.map(_artistToJson).toList(),
      });
      await prefs.setString(_cacheKey(filter, langPref), payload);
    } catch (_) {}
  }

  Map<String, dynamic> _trackToJson(Track t) => {
    'id': t.id,
    'title': t.title,
    'artistName': t.artistName,
    'artworkUrl': t.artworkUrl,
    'durationMs': t.duration?.inMilliseconds,
    'genres': t.genres,
    'releaseYear': t.releaseYear,
    'videoId': t.primarySource?.providerTrackId ?? '',
    'externalUrl': t.primarySource?.externalUrl,
  };

  Track _trackFromJson(Map<String, dynamic> m) {
    final vid = (m['videoId'] as String?) ?? '';
    return Track(
      id: (m['id'] as String?) ?? 'yt_vid_$vid',
      title: (m['title'] as String?) ?? '',
      artistName: (m['artistName'] as String?) ?? 'Music Artist',
      artworkUrl: m['artworkUrl'] as String?,
      duration: m['durationMs'] is int
          ? Duration(milliseconds: m['durationMs'] as int)
          : null,
      genres: (m['genres'] as List?)?.whereType<String>().toList() ?? const [],
      releaseYear: m['releaseYear'] as int?,
      sources: [
        TrackSource(
          providerType: MusicProviderType.youtube,
          providerTrackId: vid,
          availability: PlaybackAvailability.embeddedPlayer,
          externalUrl: m['externalUrl'] as String?,
          supportsBackgroundPlayback: false,
        ),
      ],
    );
  }

  Map<String, dynamic> _artistToJson(Artist a) => {
    'id': a.id,
    'name': a.name,
    'providerArtistId': a.providerArtistId,
    'artworkUrl': a.artworkUrl,
  };

  Artist _artistFromJson(Map<String, dynamic> m) => Artist(
    id: (m['id'] as String?) ?? '',
    name: (m['name'] as String?) ?? '',
    providerType: MusicProviderType.youtube,
    providerArtistId: (m['providerArtistId'] as String?) ?? '',
    artworkUrl: m['artworkUrl'] as String?,
    disambiguation: 'Singer / Artist',
  );

  /// Resolves a Home fallback track/mix item into a live playable song or live
  /// Radio Browser station.
  Future<({Track? track, RadioStation? station})> resolveMockTrack(
    MockTrack mock,
  ) async {
    if (mock.source == MockSource.radioBrowser) {
      try {
        final radio = RadioBrowserProvider(
          httpClient: ref.read(museHttpClientProvider),
        );
        final stations = await radio.discoverStations(tag: 'pop', limit: 6);
        for (final s in stations) {
          if (s.isPlayable) return (track: null, station: s);
        }
      } catch (_) {}
      return (track: null, station: null);
    }

    final lowerTitle = mock.title.toLowerCase();
    for (final t in state.liveTracks) {
      if (t.isPlayable && t.title.toLowerCase() == lowerTitle) {
        return (track: t, station: null);
      }
    }

    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (config.hasYoutubeKey) {
      try {
        final yt = YouTubeProvider(
          httpClient: ref.read(museHttpClientProvider),
          apiKey: config.youtubeApiKey,
        );
        final out = await yt.search(
          SearchQuery(
            text: '${mock.title} ${mock.artist}'.trim(),
            entityType: SearchEntityType.tracks,
            limitPerProvider: 3,
          ),
        );
        for (final candidate in out.tracks) {
          if (candidate.isPlayable) return (track: candidate, station: null);
        }
      } catch (_) {}
    }

    for (final existing in state.liveTracks) {
      if (existing.isPlayable) return (track: existing, station: null);
    }
    return (track: null, station: null);
  }
}

final homeDiscoveryProvider =
    NotifierProvider<HomeDiscoveryController, HomeDiscoveryState>(
      HomeDiscoveryController.new,
    );

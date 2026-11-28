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
import '../../../data/providers/audius_provider.dart';
import '../../../data/providers/itunes_provider.dart';
import '../../../data/providers/radio_browser_provider.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../data/mock_home_data.dart';

/// Controls whether Home automatically queries live song feeds on startup.
/// Disabled by default inside `flutter test` unless explicitly overridden.
final homeAutoLoadProvider = Provider<bool>((ref) {
  return !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');
});

/// Keyless Global Top Songs + Electro Hits feed (0 Music API quota, instant RSS
/// charts) powering Global Top Songs on Search & Home Play Something / Electro.
final globalTopSongsProvider =
    FutureProvider<({List<Track> topSongs, List<Track> electroSongs})>((
      ref,
    ) async {
      if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
        return (topSongs: const <Track>[], electroSongs: const <Track>[]);
      }
      final itunes = ITunesProvider(
        httpClient: ref.read(museHttpClientProvider),
      );
      final results = await Future.wait([
        itunes.fetchRssTopSongs(limit: 24).catchError((_) => const <Track>[]),
        itunes
            .fetchRssTopSongs(genreId: 17, limit: 16)
            .catchError((_) => const <Track>[]),
      ]);
      final dayShift = DateTime.now().hour % 4;
      List<Track> rotate(List<Track> list) {
        if (list.length <= 4 || dayShift == 0) return list;
        final offset = dayShift % list.length;
        return [...list.skip(offset), ...list.take(offset)];
      }

      return (topSongs: rotate(results[0]), electroSongs: rotate(results[1]));
    });

/// Keyless dedicated Electro & Synth direct-audio feed combining Audius
/// Electronic trending (full-length instant MP3 streams) + iTunes Dance charts.
final electroFeedProvider = FutureProvider<List<Track>>((ref) async {
  if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
    return const <Track>[];
  }
  final http = ref.read(museHttpClientProvider);
  final audius = AudiusProvider(httpClient: http);
  final itunes = ITunesProvider(httpClient: http);
  final results = await Future.wait([
    audius
        .fetchTrendingTracks(genre: 'Electronic', limit: 14)
        .catchError((_) => const <Track>[]),
    itunes
        .fetchRssTopSongs(genreId: 17, limit: 12)
        .catchError((_) => const <Track>[]),
  ]);
  final byKey = <String, Track>{};
  for (final t in [...results[0], ...results[1]]) {
    byKey.putIfAbsent(t.canonicalKey, () => t);
  }
  return byKey.values.toList();
});

@immutable
class HomeDiscoveryState {
  const HomeDiscoveryState({
    this.isLoading = false,
    this.liveTracks = const [],
    this.liveArtists = const [],
    this.liveAlbums = const [],
    this.youtubeWarning,
    this.errorMessage,
  });

  final bool isLoading;
  final List<Track> liveTracks;
  final List<Artist> liveArtists;
  final List<Album> liveAlbums;
  final String? youtubeWarning;
  final String? errorMessage;

  bool get hasLiveContent =>
      liveTracks.isNotEmpty || liveArtists.isNotEmpty || liveAlbums.isNotEmpty;

  HomeDiscoveryState copyWith({
    bool? isLoading,
    List<Track>? liveTracks,
    List<Artist>? liveArtists,
    List<Album>? liveAlbums,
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
  static const String _cachePrefix = 'muse_home_cache_v2_';
  static const Duration _diskCacheTtl = Duration(hours: 6);

  bool _disposed = false;
  int _seq = 0;
  int _refreshNonce = 0;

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
    if (forceRefresh) {
      _refreshNonce++;
    }
    if (!forceRefresh && ref.read(homeAutoLoadProvider)) {
      final cached = await _readCachedHome(filter);
      if (_disposed || requestId != _seq) return;
      if (cached != null) {
        state = cached;
        return;
      }
    }

    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearYoutubeWarning: true,
    );

    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (!config.hasYoutubeKey) {
      if (_disposed || requestId != _seq) return;
      state = const HomeDiscoveryState(isLoading: false);
      return;
    }

    var songs = const <Track>[];
    var artists = const <Artist>[];
    String? warning;

    try {
      final yt = YouTubeProvider(
        httpClient: ref.read(museHttpClientProvider),
        apiKey: config.youtubeApiKey,
      );
      final variant = (DateTime.now().day + _refreshNonce) % 3;
      final q = switch (filter) {
        'All' => switch (variant) {
          0 => 'The Weeknd Dua Lipa SZA official audio',
          1 => 'Bruno Mars Billie Eilish Sabrina Carpenter official audio',
          _ => 'Taylor Swift Khalid Post Malone official audio',
        },
        'Global Top' => switch (variant) {
          0 => 'Billboard Hot 100 top singles official audio',
          1 => 'Spotify global chart official audio tracks',
          _ => 'Global pop R&B hit singles official audio',
        },
        'Bollywood' => switch (variant) {
          0 => 'Arijit Singh Pritam official audio songs',
          1 => 'Shreya Ghoshal Vishal Shekhar official audio songs',
          _ => 'Amit Trivedi Atif Aslam official audio songs',
        },
        'Punjabi' => switch (variant) {
          0 => 'Diljit Dosanjh Karan Aujla official audio',
          1 => 'AP Dhillon Shubh official audio',
          _ => 'Sidhu Moose Wala Guru Randhawa official audio',
        },
        'English' => switch (variant) {
          0 => 'The Weeknd SZA Billie Eilish official audio',
          1 => 'Dua Lipa Sabrina Carpenter Bruno Mars official audio',
          _ => 'Harry Styles Ed Sheeran Olivia Rodrigo official audio',
        },
        'Electro' || 'Electronic' => switch (variant) {
          0 => 'Electronic EDM dance synth official audio',
          1 => 'Progressive house melodic bass official audio',
          _ => 'Future bass synthwave club official audio',
        },
        _ => '$filter artist singles official audio',
      };
      final outcome = await yt.search(
        SearchQuery(
          text: q,
          entityType: SearchEntityType.all,
          limitPerProvider: 15,
        ),
      );
      songs = _annotateGenres(outcome.tracks, activeFilter: filter);
      if (forceRefresh && songs.length > 3) {
        final shift = _refreshNonce % songs.length;
        songs = [...songs.skip(shift), ...songs.take(shift)];
      }
      artists = outcome.artists;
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
      youtubeWarning: warning,
    );
    if (warning != null &&
        nextState.liveTracks.isEmpty &&
        ref.read(homeAutoLoadProvider)) {
      final stale = await _readCachedHome(filter, ignoreExpiry: true);
      if (stale != null && !_disposed && requestId == _seq) {
        state = stale.copyWith(youtubeWarning: warning);
        return;
      }
    }
    state = nextState;

    if (warning == null &&
        nextState.liveTracks.isNotEmpty &&
        ref.read(homeAutoLoadProvider)) {
      await _writeCachedHome(filter, nextState);
    }
  }

  Future<List<Track>> loadPlaylistTracks({
    required String query,
    required String genre,
  }) async {
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (config.hasYoutubeKey) {
      try {
        final yt = YouTubeProvider(
          httpClient: ref.read(museHttpClientProvider),
          apiKey: config.youtubeApiKey,
        );
        final out = await yt.search(
          SearchQuery(
            text: query,
            entityType: SearchEntityType.tracks,
            limitPerProvider: 12,
          ),
        );
        final tracks = _annotateGenres(out.tracks, activeFilter: genre);
        if (tracks.isNotEmpty) return tracks;
      } catch (_) {}
    }

    // Keyless regional / chart fallback so curated playlists always populate.
    final itunes = ITunesProvider(httpClient: ref.read(museHttpClientProvider));
    if (genre == 'Global Top') {
      return itunes
          .fetchRssTopSongs(limit: 15)
          .catchError((_) => const <Track>[]);
    }
    final outcome = await itunes
        .search(
          SearchQuery(
            text: query.replaceAll('official audio', '').trim(),
            entityType: SearchEntityType.tracks,
            limitPerProvider: 12,
          ),
        )
        .catchError(
          (_) => const ProviderSearchOutcome(
            providerType: MusicProviderType.itunes,
          ),
        );
    return outcome.tracks;
  }

  List<Track> _annotateGenres(
    List<Track> tracks, {
    required String activeFilter,
  }) {
    const electroHints = ['electro', 'edm', 'remix', 'synth', 'dance', 'house'];
    return [
      for (final t in tracks)
        if (t.genres.isNotEmpty)
          t
        else
          t.copyWith(
            genres: [
              if (activeFilter != 'All')
                activeFilter
              else if (electroHints.any(t.title.toLowerCase().contains))
                'Electronic'
              else
                'Pop',
            ],
          ),
    ];
  }

  Future<HomeDiscoveryState?> _readCachedHome(
    String filter, {
    bool ignoreExpiry = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_cachePrefix${filter.toLowerCase()}');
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

  Future<void> _writeCachedHome(String filter, HomeDiscoveryState s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'tracks': s.liveTracks.map(_trackToJson).toList(),
        'artists': s.liveArtists.map(_artistToJson).toList(),
      });
      await prefs.setString('$_cachePrefix${filter.toLowerCase()}', payload);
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

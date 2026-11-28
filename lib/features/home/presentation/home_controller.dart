import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_failure.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/deezer_provider.dart';
import '../../../data/providers/itunes_provider.dart';
import '../../../data/providers/radio_browser_provider.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../data/mock_home_data.dart';

/// Controls whether Home automatically queries live singer charts on startup.
/// Disabled by default inside `flutter test` unless explicitly overridden.
final homeAutoLoadProvider = Provider<bool>((ref) {
  return !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');
});

final appleItunesProvider = Provider<ITunesProvider>((ref) {
  return ITunesProvider(httpClient: ref.watch(museHttpClientProvider));
});

final deezerProvider = Provider<DeezerProvider>((ref) {
  return DeezerProvider(httpClient: ref.watch(museHttpClientProvider));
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

/// Fetches Global English Pop & R&B singer discovery for Home strictly from
/// mainstream singer sources: Apple iTunes (free, global charts + 30s previews
/// + 600×600 artwork), Deezer (regional backup), and optional YouTube
/// (full-length official songs when API key is configured).
///
/// Intentionally excludes indie/non-mainstream catalogs (Jamendo, Audius) from
/// main Home & Search discovery.
class HomeDiscoveryController extends Notifier<HomeDiscoveryState> {
  bool _disposed = false;
  int _seq = 0;

  @override
  HomeDiscoveryState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    ref.listen<AsyncValue<MuseConfig>>(museConfigProvider, (prev, next) {
      final prevYt = prev?.value?.youtubeApiKey ?? '';
      final nextYt = next.value?.youtubeApiKey ?? '';
      if (prevYt != nextYt && ref.read(homeAutoLoadProvider)) {
        loadForFilter('All');
      }
    });

    if (ref.read(homeAutoLoadProvider)) {
      Future.microtask(() => loadForFilter('All'));
      return const HomeDiscoveryState(isLoading: true);
    }
    return const HomeDiscoveryState();
  }

  Future<void> loadForFilter(String filter) async {
    final requestId = ++_seq;
    state = state.copyWith(
      isLoading: true,
      clearError: true,
      clearYoutubeWarning: true,
    );

    final itunes = ref.read(appleItunesProvider);
    final deezer = ref.read(deezerProvider);
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();

    var ytTracks = const <Track>[];
    var itunesTracks = const <Track>[];
    var itunesArtists = const <Artist>[];
    var itunesAlbums = const <Album>[];
    var deezerTracks = const <Track>[];
    var deezerArtists = const <Artist>[];
    var deezerAlbums = const <Album>[];
    String? ytWarning;

    try {
      await Future.wait([
        () async {
          if (!config.hasYoutubeKey) return;
          try {
            final yt = YouTubeProvider(
              httpClient: ref.read(museHttpClientProvider),
              apiKey: config.youtubeApiKey,
            );
            final q = filter == 'All'
                ? 'Top English Pop R&B official audio'
                : 'Best $filter English songs official audio';
            final outcome = await yt.search(
              SearchQuery(
                text: q,
                entityType: SearchEntityType.tracks,
                limitPerProvider: 8,
              ),
            );
            ytTracks = outcome.tracks;
          } on AppFailure catch (e) {
            ytWarning = e.message;
          } catch (_) {
            ytWarning = 'YouTube search failed for this API key.';
          }
        }(),
        () async {
          try {
            final charts = await itunes.fetchCharts(
              genreFilter: filter,
              limit: 14,
            );
            itunesTracks = charts.tracks;
            itunesArtists = charts.artists;
            itunesAlbums = charts.albums;
          } catch (_) {}
        }(),
        () async {
          try {
            if (filter == 'All') {
              final charts = await deezer.fetchCharts(limit: 14);
              deezerTracks = charts.tracks;
              deezerArtists = charts.artists;
              deezerAlbums = charts.albums;
            } else {
              final outcome = await deezer.search(
                SearchQuery(
                  text: '$filter hits',
                  entityType: SearchEntityType.all,
                  limitPerProvider: 10,
                ),
              );
              deezerTracks = outcome.tracks;
              deezerArtists = outcome.artists;
              deezerAlbums = outcome.albums;
            }
          } catch (_) {}
        }(),
      ]);

      if (_disposed || requestId != _seq) return;

      final tracksByKey = <String, Track>{};
      void mergeOrdered(List<Track> list) {
        for (final track in list) {
          final existing = tracksByKey[track.canonicalKey];
          tracksByKey[track.canonicalKey] = existing == null
              ? track
              : existing.mergeWith(track);
        }
      }

      mergeOrdered(ytTracks);
      mergeOrdered(itunesTracks);
      mergeOrdered(deezerTracks);

      final artistsByKey = <String, Artist>{};
      for (final a in [...itunesArtists, ...deezerArtists]) {
        final key = a.name.trim().toLowerCase();
        if (key.isEmpty) continue;
        artistsByKey.putIfAbsent(key, () => a);
      }

      final albumsByKey = <String, Album>{};
      for (final al in [...itunesAlbums, ...deezerAlbums]) {
        final key = '${al.title.toLowerCase()}::${al.artistName.toLowerCase()}';
        albumsByKey.putIfAbsent(key, () => al);
      }

      state = HomeDiscoveryState(
        isLoading: false,
        liveTracks: tracksByKey.values.toList(),
        liveArtists: artistsByKey.values.toList(),
        liveAlbums: albumsByKey.values.toList(),
        youtubeWarning: ytWarning,
      );
    } catch (_) {
      if (_disposed || requestId != _seq) return;
      state = state.copyWith(
        isLoading: false,
        youtubeWarning: ytWarning,
        errorMessage: 'Unable to refresh live singer charts.',
      );
    }
  }

  /// Resolves a Home fallback track/mix item into a live playable mainstream
  /// singer track or radio station with real artwork and stream URL.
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
    final itunes = ref.read(appleItunesProvider);
    final deezer = ref.read(deezerProvider);
    var ytCandidates = const <Track>[];
    var itunesCandidates = const <Track>[];
    var deezerCandidates = const <Track>[];

    final searchText = '${mock.title} ${mock.artist}'.trim();
    await Future.wait([
      if (config.hasYoutubeKey)
        () async {
          try {
            final yt = YouTubeProvider(
              httpClient: ref.read(museHttpClientProvider),
              apiKey: config.youtubeApiKey,
            );
            final out = await yt.search(
              SearchQuery(
                text: searchText,
                entityType: SearchEntityType.tracks,
                limitPerProvider: 3,
              ),
            );
            ytCandidates = out.tracks;
          } catch (_) {}
        }(),
      () async {
        try {
          itunesCandidates = await itunes.searchTracks(searchText, limit: 4);
        } catch (_) {}
      }(),
      () async {
        try {
          deezerCandidates = await deezer.searchTracks(searchText, limit: 4);
        } catch (_) {}
      }(),
    ]);

    for (final candidate in [
      ...ytCandidates,
      ...itunesCandidates,
      ...deezerCandidates,
    ]) {
      if (candidate.isPlayable) {
        return (track: candidate, station: null);
      }
    }

    // Fallback: match genre inside live tracks or search iTunes by genre.
    for (final existing in state.liveTracks) {
      if (existing.isPlayable &&
          existing.genres.any(
            (g) => g.toLowerCase().contains(mock.genre.toLowerCase()),
          )) {
        return (track: existing, station: null);
      }
    }
    try {
      final fallback = await itunes.searchTracks(
        '${mock.genre} hits',
        limit: 5,
      );
      for (final candidate in fallback) {
        if (candidate.isPlayable) return (track: candidate, station: null);
      }
    } catch (_) {}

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

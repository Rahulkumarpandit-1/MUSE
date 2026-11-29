import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../home/presentation/home_controller.dart';
import '../../home/presentation/home_providers.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../search/presentation/search_providers.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/recommendation_engine.dart';
import '../domain/recommendation_models.dart';

/// Stateless local scoring engine provider (zero network/API cost).
final localRecommendationEngineProvider = Provider<LocalRecommendationEngine>((
  ref,
) {
  return const LocalRecommendationEngine();
});

/// Fetches official Lo-Fi & Chill Focus beats when auto-loading Home mixes.
final lofiFeedProvider = FutureProvider<List<Track>>((ref) async {
  if (!ref.read(homeAutoLoadProvider)) return const <Track>[];
  final config = ref.read(museConfigProvider).value ?? const MuseConfig();
  final http = ref.read(museHttpClientProvider);
  try {
    final yt = YouTubeProvider(httpClient: http, apiKey: config.youtubeApiKey);
    final out = await yt.search(
      const SearchQuery(
        text: 'Lofi Girl Chillhop Music chilled beats official audio',
        entityType: SearchEntityType.tracks,
        limitPerProvider: 12,
      ),
      skipDurationsLookup: true,
    );
    return out.tracks
        .map(
          (t) => t.copyWith(
            genres: t.genres.isEmpty ? const ['Lo-Fi', 'Chill'] : t.genres,
            language: t.language ?? 'english',
          ),
        )
        .toList();
  } catch (_) {
    return const <Track>[];
  }
});

/// Fetches additional full-length tracks for a listener's top artist when a
/// Music API key or zero-quota fallback is active (never queries iTunes previews).
final topArtistDiscoveryProvider = FutureProvider.family<List<Track>, String>((
  ref,
  artistName,
) async {
  final clean = artistName.trim();
  if (clean.isEmpty || !ref.read(homeAutoLoadProvider)) {
    return const <Track>[];
  }
  final config = ref.read(museConfigProvider).value ?? const MuseConfig();
  final http = ref.read(museHttpClientProvider);
  try {
    final yt = YouTubeProvider(httpClient: http, apiKey: config.youtubeApiKey);
    final out = await yt.search(
      SearchQuery(
        text: '$clean official audio songs',
        entityType: SearchEntityType.tracks,
        limitPerProvider: 12,
      ),
      skipDurationsLookup: true,
    );
    return out.tracks;
  } catch (_) {
    return const <Track>[];
  }
});

/// Reactive personalized recommendations computed locally from SQLite library
/// signals, search history, active Home tracks, Electro/Lo-Fi feeds, & language settings.
final recommendationsProvider = Provider<RecommendationResult>((ref) {
  final engine = ref.watch(localRecommendationEngineProvider);
  final library =
      ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
  final homeDiscovery = ref.watch(homeDiscoveryProvider);
  final globalCharts = ref.watch(globalTopSongsProvider).value;
  final electroFeed = ref.watch(electroFeedProvider).value ?? const <Track>[];
  final lofiFeed = ref.watch(lofiFeedProvider).value ?? const <Track>[];
  final filter = ref.watch(homeFilterProvider);
  final searchHistory = ref.watch(searchProvider.select((s) => s.history));
  final langPrefs = ref.watch(
    settingsPreferencesProvider.select(
      (s) => (s.preferredLanguage, s.feedResetEpochMs),
    ),
  );

  // Derive top singer cheaply to request fresh songs for their auto playlist.
  final preliminaryProfile = engine.buildProfile(
    library: library,
    searchHistory: searchHistory,
    feedResetEpochMs: langPrefs.$2,
  );
  final topSinger = preliminaryProfile.topArtists.isNotEmpty
      ? preliminaryProfile.topArtists.first
      : '';
  final extraSingerTracks = topSinger.isNotEmpty
      ? (ref.watch(topArtistDiscoveryProvider(topSinger)).value ??
            const <Track>[])
      : const <Track>[];

  final candidatesByKey = <String, Track>{};
  void addTracks(Iterable<Track> tracks) {
    for (final track in tracks) {
      final existing = candidatesByKey[track.canonicalKey];
      candidatesByKey[track.canonicalKey] = existing == null
          ? track
          : existing.mergeWith(track);
    }
  }

  addTracks(homeDiscovery.liveTracks);
  addTracks(homeDiscovery.interestArtistTracks);
  addTracks(electroFeed);
  addTracks(lofiFeed);
  if (globalCharts != null) {
    addTracks(globalCharts.topSongs);
    addTracks(globalCharts.electroSongs);
  }
  addTracks(extraSingerTracks);
  addTracks(library.likedTracks.map((e) => e.track));
  addTracks(library.history.map((e) => e.track));

  return engine.scoreCatalog(
    library: library,
    candidates: candidatesByKey.values.toList(),
    searchHistory: searchHistory,
    genreFilter: filter,
    preferredLanguage: langPrefs.$1.id,
    feedResetEpochMs: langPrefs.$2,
  );
});

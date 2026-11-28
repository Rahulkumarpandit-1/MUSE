import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/music_source.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/audius_provider.dart';
import '../../../data/providers/itunes_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../home/presentation/home_controller.dart';
import '../../home/presentation/home_providers.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../search/presentation/search_providers.dart';
import '../data/recommendation_engine.dart';
import '../domain/recommendation_models.dart';

/// Stateless local scoring engine provider (zero network/API cost).
final localRecommendationEngineProvider = Provider<LocalRecommendationEngine>((
  ref,
) {
  return const LocalRecommendationEngine();
});

/// Fetches additional tracks for the listener's heavy-rotation singer at 0
/// YouTube API quota cost so their auto-created playlist keeps expanding.
final topArtistDiscoveryProvider = FutureProvider.family<List<Track>, String>((
  ref,
  artistName,
) async {
  final clean = artistName.trim();
  if (clean.isEmpty || !ref.read(homeAutoLoadProvider)) {
    return const <Track>[];
  }
  final http = ref.read(museHttpClientProvider);
  try {
    final audius = AudiusProvider(httpClient: http);
    final itunes = ITunesProvider(httpClient: http);
    final results = await Future.wait([
      audius
          .search(
            SearchQuery(
              text: clean,
              entityType: SearchEntityType.tracks,
              limitPerProvider: 6,
            ),
          )
          .catchError(
            (_) => const ProviderSearchOutcome(
              providerType: MusicProviderType.audius,
            ),
          ),
      itunes
          .search(
            SearchQuery(
              text: clean,
              entityType: SearchEntityType.tracks,
              limitPerProvider: 8,
            ),
          )
          .catchError(
            (_) => const ProviderSearchOutcome(
              providerType: MusicProviderType.itunes,
            ),
          ),
    ]);
    return [...results[0].tracks, ...results[1].tracks];
  } catch (_) {
    return const <Track>[];
  }
});

/// Reactive personalized recommendations computed locally from SQLite library
/// signals, search history, active Home tracks, Electro feed, & singer extras.
final recommendationsProvider = Provider<RecommendationResult>((ref) {
  final engine = ref.watch(localRecommendationEngineProvider);
  final library =
      ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
  final homeDiscovery = ref.watch(homeDiscoveryProvider);
  final globalCharts = ref.watch(globalTopSongsProvider).value;
  final electroFeed = ref.watch(electroFeedProvider).value ?? const <Track>[];
  final filter = ref.watch(homeFilterProvider);
  final searchHistory = ref.watch(searchProvider.select((s) => s.history));

  // Derive top singer cheaply to request fresh songs for their auto playlist.
  final preliminaryProfile = engine.buildProfile(
    library: library,
    searchHistory: searchHistory,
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
  addTracks(electroFeed);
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
  );
});

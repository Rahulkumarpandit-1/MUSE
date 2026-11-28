import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/track.dart';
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

/// Reactive personalized recommendations computed locally from SQLite library
/// signals, search history, and active Home catalog tracks.
final recommendationsProvider = Provider<RecommendationResult>((ref) {
  final engine = ref.watch(localRecommendationEngineProvider);
  final library =
      ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
  final homeDiscovery = ref.watch(homeDiscoveryProvider);
  final filter = ref.watch(homeFilterProvider);
  final searchHistory = ref.watch(searchProvider.select((s) => s.history));

  // Merge live singer charts with liked & history tracks as candidate pool so
  // favorites stay eligible for rediscovery alongside fresh releases.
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
  addTracks(library.likedTracks.map((e) => e.track));
  addTracks(library.history.map((e) => e.track));

  return engine.scoreCatalog(
    library: library,
    candidates: candidatesByKey.values.toList(),
    searchHistory: searchHistory,
    genreFilter: filter,
  );
});

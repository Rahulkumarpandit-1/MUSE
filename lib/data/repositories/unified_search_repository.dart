import 'dart:async';

import '../../core/errors/app_failure.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/radio_station.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import '../providers/music_provider.dart';

/// Aggregates unified search results across multiple music providers.
abstract interface class UnifiedSearchRepository {
  Future<UnifiedSearchResults> search(SearchQuery query);
}

/// Fault-tolerant [UnifiedSearchRepository] implementation.
///
/// Queries active [SearchableMusicProvider]s concurrently, applies per-provider
/// timeouts, isolates individual provider failures so one failure never crashes
/// the search experience, and deduplicates matching tracks across sources.
class DefaultUnifiedSearchRepository implements UnifiedSearchRepository {
  DefaultUnifiedSearchRepository({
    required this._providers,
    this.providerTimeout = const Duration(seconds: 14),
  });

  final List<SearchableMusicProvider> _providers;
  final Duration providerTimeout;

  @override
  Future<UnifiedSearchResults> search(SearchQuery query) async {
    final activeProviders = _providers
        .where((p) => query.allowsProvider(p.providerType))
        .toList();

    if (query.isEmpty || activeProviders.isEmpty) {
      return UnifiedSearchResults(
        query: query,
        queriedProviders: activeProviders.map((p) => p.providerType).toList(),
        containsPreviewData: activeProviders.any((p) => !p.isLiveIntegration),
      );
    }

    final outcomes = <ProviderSearchOutcome>[];
    final failures = <ProviderSearchFailure>[];

    await Future.wait(
      activeProviders.map((provider) async {
        try {
          final outcome = await provider.search(query).timeout(providerTimeout);
          outcomes.add(outcome);
        } on TimeoutException catch (e) {
          failures.add(
            ProviderSearchFailure(
              providerType: provider.providerType,
              failure: TimeoutFailure(
                message: '${provider.displayName} search timed out.',
                cause: e,
              ),
            ),
          );
        } on AppFailure catch (e) {
          failures.add(
            ProviderSearchFailure(
              providerType: provider.providerType,
              failure: e,
            ),
          );
        } catch (e) {
          failures.add(
            ProviderSearchFailure(
              providerType: provider.providerType,
              failure: ProviderFailure(
                providerName: provider.displayName,
                message: '${provider.displayName} failed to respond.',
                cause: e,
              ),
            ),
          );
        }
      }),
    );

    final trackMap = <String, Track>{};
    final artists = <String, Artist>{};
    final albums = <String, Album>{};
    final stations = <String, RadioStation>{};

    for (final outcome in outcomes) {
      for (final track in outcome.tracks) {
        final key = track.canonicalKey;
        final existing = trackMap[key];
        trackMap[key] = existing == null ? track : existing.mergeWith(track);
      }

      for (final artist in outcome.artists) {
        final key = '${artist.providerType.id}:${artist.providerArtistId}';
        artists.putIfAbsent(key, () => artist);
      }

      for (final album in outcome.albums) {
        final key = '${album.providerType.id}:${album.providerAlbumId}';
        albums.putIfAbsent(key, () => album);
      }

      for (final station in outcome.stations) {
        stations.putIfAbsent(station.stationUuid, () => station);
      }
    }

    final normalizedQuery = query.normalizedText;
    final sortedTracks = trackMap.values.toList()
      ..sort(
        (a, b) => _scoreTextMatch(
          b.title,
          normalizedQuery,
        ).compareTo(_scoreTextMatch(a.title, normalizedQuery)),
      );

    final sortedArtists = artists.values.toList()
      ..sort(
        (a, b) => _scoreTextMatch(
          b.name,
          normalizedQuery,
        ).compareTo(_scoreTextMatch(a.name, normalizedQuery)),
      );

    final sortedAlbums = albums.values.toList()
      ..sort(
        (a, b) => _scoreTextMatch(
          b.title,
          normalizedQuery,
        ).compareTo(_scoreTextMatch(a.title, normalizedQuery)),
      );

    final sortedStations = stations.values.toList()
      ..sort((a, b) => b.votes.compareTo(a.votes));

    return UnifiedSearchResults(
      query: query,
      tracks: sortedTracks,
      artists: sortedArtists,
      albums: sortedAlbums,
      stations: sortedStations,
      providerFailures: failures,
      queriedProviders: activeProviders.map((p) => p.providerType).toList(),
      containsPreviewData: activeProviders.any((p) => !p.isLiveIntegration),
    );
  }

  /// Simple relevance heuristic: exact > startsWith > contains.
  int _scoreTextMatch(String candidate, String query) {
    final normalized = candidate.toLowerCase();
    if (normalized == query) return 3;
    if (normalized.startsWith(query)) return 2;
    if (normalized.contains(query)) return 1;
    return 0;
  }
}

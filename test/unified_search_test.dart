import 'package:flutter_test/flutter_test.dart';
import 'package:muse/core/errors/app_failure.dart';
import 'package:muse/core/storage/search_history_store.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/data/providers/providers.dart';
import 'package:muse/data/repositories/unified_search_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/preview_search_providers.dart';

class _FailingProvider implements SearchableMusicProvider {
  const _FailingProvider(this.providerType, this.error);

  @override
  final MusicProviderType providerType;

  @override
  String get displayName => providerType.displayName;

  @override
  bool get isLiveIntegration => false;

  final Object error;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    throw error;
  }
}

class _SlowProvider implements SearchableMusicProvider {
  const _SlowProvider(this.providerType, this.delay);

  @override
  final MusicProviderType providerType;

  @override
  String get displayName => providerType.displayName;

  @override
  bool get isLiveIntegration => false;

  final Duration delay;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    await Future<void>.delayed(delay);
    return ProviderSearchOutcome(providerType: providerType);
  }
}

void main() {
  group('Track & TrackSource availability semantics', () {
    test('YouTube and MusicBrainz never report background playback', () {
      const youtubeSource = TrackSource(
        providerType: MusicProviderType.youtube,
        providerTrackId: 'yt_1',
        availability: PlaybackAvailability.embeddedPlayer,
        supportsBackgroundPlayback: false,
      );
      const metadataSource = TrackSource(
        providerType: MusicProviderType.musicBrainz,
        providerTrackId: 'mb_1',
        availability: PlaybackAvailability.metadataOnly,
        supportsBackgroundPlayback: false,
      );

      expect(youtubeSource.isPlayable, isTrue);
      expect(youtubeSource.supportsBackgroundPlayback, isFalse);
      expect(metadataSource.isPlayable, isFalse);
      expect(metadataSource.supportsBackgroundPlayback, isFalse);
    });

    test(
      'Track.mergeWith deduplicates sources and prioritizes directAudio',
      () {
        const mbTrack = Track(
          id: 'mb_1',
          title: 'Midnight Horizon',
          artistName: 'Kaito Mori',
          sources: [
            TrackSource(
              providerType: MusicProviderType.musicBrainz,
              providerTrackId: 'mbid_1',
              availability: PlaybackAvailability.metadataOnly,
            ),
          ],
        );

        const jamendoTrack = Track(
          id: 'jam_1',
          title: 'Midnight Horizon',
          artistName: 'Kaito Mori',
          duration: Duration(minutes: 4, seconds: 12),
          sources: [
            TrackSource(
              providerType: MusicProviderType.jamendo,
              providerTrackId: 'jam_101',
              availability: PlaybackAvailability.directAudio,
              supportsBackgroundPlayback: true,
            ),
          ],
        );

        final merged = mbTrack.mergeWith(jamendoTrack);

        expect(merged.sources.length, 2);
        expect(merged.isPlayable, isTrue);
        expect(merged.duration, const Duration(minutes: 4, seconds: 12));
        expect(merged.primarySource?.providerType, MusicProviderType.jamendo);
        expect(merged.primarySource?.supportsBackgroundPlayback, isTrue);
      },
    );
  });

  group('DefaultUnifiedSearchRepository', () {
    test(
      'deduplicates Midnight Horizon across Jamendo and MusicBrainz',
      () async {
        final repo = DefaultUnifiedSearchRepository(
          providers: createPreviewSearchProviders(),
        );

        final results = await repo.search(const SearchQuery(text: 'Midnight'));

        expect(results.tracks.length, 1);
        final track = results.tracks.first;
        expect(track.title, 'Midnight Horizon');
        expect(track.sources.length, 2);
        expect(track.primarySource?.providerType, MusicProviderType.jamendo);
        expect(results.containsPreviewData, isTrue);
        expect(results.hasFailures, isFalse);
      },
    );

    test('isolates provider failures and timeouts without crashing', () async {
      final providers = [
        createPreviewSearchProviders().first, // Healthy Jamendo preview
        const _FailingProvider(
          MusicProviderType.youtube,
          NetworkFailure(message: 'YouTube offline'),
        ),
        const _SlowProvider(
          MusicProviderType.musicBrainz,
          Duration(milliseconds: 200),
        ),
      ];

      final repo = DefaultUnifiedSearchRepository(
        providers: providers,
        providerTimeout: const Duration(milliseconds: 40),
      );

      final results = await repo.search(const SearchQuery(text: 'Jazz'));

      expect(results.tracks.map((t) => t.title), contains('Velvet Brass'));
      expect(results.hasFailures, isTrue);
      expect(results.providerFailures.length, 2);
      expect(results.providerFailures.map((f) => f.providerType).toSet(), {
        MusicProviderType.youtube,
        MusicProviderType.musicBrainz,
      });
      expect(
        results.providerFailures
            .firstWhere((f) => f.providerType == MusicProviderType.musicBrainz)
            .failure,
        isA<TimeoutFailure>(),
      );
    });

    test('filters by entity type and enabled providers', () async {
      final repo = DefaultUnifiedSearchRepository(
        providers: createPreviewSearchProviders(),
      );

      final stationResults = await repo.search(
        const SearchQuery(text: 'Jazz', entityType: SearchEntityType.stations),
      );

      expect(stationResults.tracks, isEmpty);
      expect(stationResults.artists, isEmpty);
      expect(stationResults.albums, isEmpty);
      expect(stationResults.stations.length, 1);
      expect(stationResults.stations.first.name, 'FIP Jazz');

      final localOnly = await repo.search(
        const SearchQuery(
          text: 'Solar',
          enabledProviders: {MusicProviderType.jamendo},
        ),
      );
      expect(localOnly.isEmpty, isTrue);
    });
  });

  group('SharedPreferencesSearchHistoryStore', () {
    test(
      'persists, deduplicates, limits, removes, and clears history',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = SharedPreferencesSearchHistoryStore(maxEntries: 3);

        expect(await store.loadHistory(), isEmpty);

        await store.addQuery('  Jazz  ');
        await store.addQuery('Ambient');
        await store.addQuery('Nordic');
        // Case-insensitive duplicate moves to front.
        await store.addQuery('jazz');

        expect(await store.loadHistory(), ['jazz', 'Nordic', 'Ambient']);

        // Exceeding maxEntries drops oldest item.
        await store.addQuery('French');
        expect(await store.loadHistory(), ['French', 'jazz', 'Nordic']);

        await store.removeQuery('jazz');
        expect(await store.loadHistory(), ['French', 'Nordic']);

        await store.clearHistory();
        expect(await store.loadHistory(), isEmpty);
      },
    );

    test('SearchQuery defaults limitPerProvider to 25 results', () {
      const q = SearchQuery(text: 'Arijit Singh');
      expect(q.limitPerProvider, 25);
    });
  });
}

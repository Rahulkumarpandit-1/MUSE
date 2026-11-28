import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:muse/core/errors/app_failure.dart';
import 'package:muse/core/theme/theme.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/data/providers/music_provider.dart';
import 'package:muse/data/repositories/unified_search_repository.dart';
import 'package:muse/features/player/data/audio_engine.dart';
import 'package:muse/features/player/presentation/player_controller.dart';
import 'package:muse/features/radio/data/radio_discovery_service.dart';
import 'package:muse/features/radio/domain/radio_models.dart';
import 'package:muse/features/radio/presentation/radio_controller.dart';
import 'package:muse/features/radio/presentation/radio_screen.dart';
import 'package:muse/features/search/presentation/search_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRadioDirectory implements RadioDirectoryProvider {
  _FakeRadioDirectory({this.shouldThrow = false});

  final bool shouldThrow;
  String? lastCountry;
  String? lastLanguage;
  String? lastTag;

  @override
  MusicProviderType get providerType => MusicProviderType.radioBrowser;

  @override
  String get displayName => 'Radio Browser';

  @override
  bool get isLiveIntegration => true;

  @override
  Future<List<RadioStation>> discoverStations({
    String? country,
    String? language,
    String? tag,
    int limit = 20,
  }) async {
    lastCountry = country;
    lastLanguage = language;
    lastTag = tag;

    if (shouldThrow) {
      throw const NetworkFailure(message: 'Radio Browser mirror timeout');
    }

    return [
      RadioStation(
        id: 'rb_ok_1',
        stationUuid: 'ok_1',
        name: '${tag ?? country ?? language ?? 'Global'} FM Live',
        streamUrl: 'https://stream.example.com/live.mp3',
        country: country ?? 'France',
        language: language ?? 'French',
        tags: [tag ?? 'jazz', 'chill'],
        codec: 'MP3',
        bitrateKbps: 192,
        votes: 120,
        isPlayable: true,
      ),
      const RadioStation(
        id: 'rb_bad_1',
        stationUuid: 'bad_1',
        name: 'Broken Station',
        streamUrl: 'ftp://invalid.example/stream',
        country: 'Unknown',
        isPlayable: false,
      ),
    ];
  }
}

class _FakeArtistSearchRepo implements UnifiedSearchRepository {
  @override
  Future<UnifiedSearchResults> search(SearchQuery query) async {
    return UnifiedSearchResults(
      query: query,
      tracks: [
        const Track(
          id: 'jam_1',
          title: 'Midnight Drift',
          artistName: 'Clara Vance',
          genres: ['Jazz'],
          country: 'France',
          sources: [
            TrackSource(
              providerType: MusicProviderType.jamendo,
              providerTrackId: '1',
              availability: PlaybackAvailability.directAudio,
              streamUrl: 'https://stream.example.com/jam1.mp3',
              supportsBackgroundPlayback: true,
            ),
          ],
        ),
        const Track(
          id: 'mb_1',
          title: 'Archival Master',
          artistName: 'Clara Vance',
          sources: [
            TrackSource(
              providerType: MusicProviderType.musicBrainz,
              providerTrackId: 'mbid_1',
              availability: PlaybackAvailability.metadataOnly,
              supportsBackgroundPlayback: false,
            ),
          ],
        ),
      ],
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('RadioDiscoveryService', () {
    test(
      'loads stations cleanly while keeping broken stations out of playableItems',
      () async {
        final service = RadioDiscoveryService(
          radioProvider: _FakeRadioDirectory(),
          searchRepository: _FakeArtistSearchRepo(),
        );

        final mix = await service.loadPopularStations();
        expect(mix.stations.length, 2);
        expect(mix.offlineStationCount, 1);
        expect(mix.playableItems.length, 1);
        expect(mix.playableItems.first.id, 'rb_ok_1');
        expect(mix.playableItems.first.isLiveStream, isTrue);
      },
    );

    test(
      'builds Artist Radio combining playable artist tracks and compatible genre stations, isolating metadataOnly tracks',
      () async {
        final radio = _FakeRadioDirectory();
        final service = RadioDiscoveryService(
          radioProvider: radio,
          searchRepository: _FakeArtistSearchRepo(),
        );

        final mix = await service.buildArtistRadio(
          artistName: 'Clara Vance',
          seedGenres: const ['Jazz'],
        );

        expect(radio.lastTag, 'jazz');
        expect(mix.metadataTracks.map((t) => t.id), ['mb_1']);
        // 1 playable Jamendo track + 1 playable Jazz Radio Browser station.
        expect(mix.playableItems.map((e) => e.id).toList(), [
          'jam_1',
          'rb_ok_1',
        ]);
      },
    );

    test(
      'handles facet discovery and Radio Browser outages without crashing',
      () async {
        final failingService = RadioDiscoveryService(
          radioProvider: _FakeRadioDirectory(shouldThrow: true),
          searchRepository: _FakeArtistSearchRepo(),
        );

        final mix = await failingService.generateFacetRadio(
          mode: RadioMode.country,
          facet: 'India',
        );

        expect(mix.warnings, contains('Radio Browser mirror timeout'));
        // Playable tracks from search still survive even if Radio Browser failed.
        expect(mix.playableItems.map((e) => e.id), ['jam_1']);
      },
    );
  });

  group('RadioScreen & RadioController widgets', () {
    testWidgets(
      'renders Radio modes, switches to Country & Artist Radio, and guards broken stations',
      (tester) async {
        tester.view.physicalSize = const Size(900, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final fakeRadio = _FakeRadioDirectory();
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(NoopAudioEngine()),
            radioAutoLoadProvider.overrideWithValue(true),
            radioDirectoryProvider.overrideWithValue(fakeRadio),
            unifiedSearchRepositoryProvider.overrideWithValue(
              _FakeArtistSearchRepo(),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: const RadioScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Singer Stations & Mixes'), findsOneWidget);
        expect(find.text('Midnight Drift'), findsOneWidget);

        // Switch to Live Radio mode to test broken station guard.
        await tester.tap(find.text('Live Radio'));
        await tester.pumpAndSettle();
        expect(find.text('Global FM Live'), findsOneWidget);
        expect(find.text('Broken Station'), findsOneWidget);

        // Tapping offline station shows non-blocking SnackBar and does not play.
        await tester.tap(find.text('Broken Station'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('currently offline or invalid'),
          findsOneWidget,
        );
        expect(container.read(playerProvider).currentItem, isNull);

        // Allow SnackBar to dismiss cleanly before interacting near bottom.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // Switch to Country mode and select Japan.
        await tester.tap(find.text('Country'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Japan'));
        await tester.pumpAndSettle();
        expect(fakeRadio.lastCountry, 'Japan');

        await tester.scrollUntilVisible(
          find.text('Japan FM Live'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Japan FM Live'), findsOneWidget);

        // Tapping live station plays it cleanly in PlayerNotifier.
        await tester.tap(find.text('Japan FM Live'));
        await tester.pumpAndSettle();
        expect(container.read(playerProvider).currentItem?.id, 'rb_ok_1');
        expect(container.read(playerProvider).isPlaying, isTrue);

        // Scroll back up to Mode chips and verify Singer Radio quick preset.
        await tester.scrollUntilVisible(
          find.text('Singer Radio'),
          -150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Singer Radio'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Arijit Singh'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Midnight Drift'),
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Midnight Drift'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Archival Master'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Archival Master'), findsOneWidget);
      },
    );
  });
}

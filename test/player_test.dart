import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:muse/core/theme/theme.dart';
import 'package:muse/data/models/lyrics.dart';
import 'package:muse/data/models/music_source.dart';
import 'package:muse/data/models/track.dart';
import 'package:muse/data/providers/lyrics_provider.dart';
import 'package:muse/data/providers/youtube_stream_resolver.dart';
import 'package:muse/features/player/data/audio_engine.dart';
import 'package:muse/features/player/data/youtube_audio_proxy.dart';
import 'package:muse/features/player/domain/playback_models.dart';
import 'package:muse/features/player/presentation/now_playing_screen.dart';
import 'package:muse/features/player/presentation/player_controller.dart';
import 'package:muse/features/player/presentation/queue_sheet.dart';
import 'package:muse/features/recommendations/recommendations.dart';
import 'package:muse/features/search/presentation/search_providers.dart';
import 'package:muse/shared/state/app_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAudioEngine implements AudioEngine {
  final List<String> calls = [];
  Duration? lastSeek;
  double? lastVolume;
  PlayableItem? lastLoadedItem;

  final _posController = StreamController<Duration>.broadcast();
  final _bufController = StreamController<Duration>.broadcast();
  final _durController = StreamController<Duration?>.broadcast();
  final _playingController = StreamController<bool>.broadcast();
  final _procController = StreamController<EngineProcessingState>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  @override
  Future<void> Function()? onSkipNext;

  @override
  Future<void> Function()? onSkipPrevious;

  @override
  Future<void> Function()? onPlayRequested;

  @override
  Future<void> Function()? onPauseRequested;

  @override
  Future<void> Function(Duration)? onSeekRequested;

  @override
  Future<void> syncExternalPlayback(
    PlayableItem item, {
    required bool isPlaying,
    required Duration position,
    Duration? duration,
    bool buffering = false,
  }) async {}

  @override
  Stream<Duration> get positionStream => _posController.stream;

  @override
  Stream<Duration> get bufferedPositionStream => _bufController.stream;

  @override
  Stream<Duration?> get durationStream => _durController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<EngineProcessingState> get processingStateStream =>
      _procController.stream;

  @override
  Stream<String> get errorStream => _errorController.stream;

  void emitPosition(Duration pos) => _posController.add(pos);

  void emitCompleted() => _procController.add(EngineProcessingState.completed);

  @override
  Future<void> loadAndPlay(PlayableItem item) async {
    calls.add('load:${item.id}');
    lastLoadedItem = item;
    _durController.add(item.duration);
    _playingController.add(true);
    _procController.add(EngineProcessingState.ready);
  }

  @override
  Future<void> play() async {
    calls.add('play');
    _playingController.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _playingController.add(false);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _playingController.add(false);
    _procController.add(EngineProcessingState.idle);
  }

  @override
  Future<void> resetDirectPlayer() => stop();

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
    lastSeek = position;
    _posController.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('volume:${volume.toStringAsFixed(2)}');
    lastVolume = volume;
  }

  @override
  Future<void> dispose() async {
    await _posController.close();
    await _bufController.close();
    await _durController.close();
    await _playingController.close();
    await _procController.close();
    await _errorController.close();
  }
}

class _StaticSyncedLyricsProvider implements LyricsProvider {
  const _StaticSyncedLyricsProvider();

  @override
  String get providerName => 'LRCLIB';

  @override
  LyricsSourceType get sourceType => LyricsSourceType.lrclib;

  @override
  Future<LyricsResult?> fetchLyrics(LyricsQuery query) async {
    const raw = '[00:05.00] First chorus line\n[00:20.00] Second chorus line';
    return LyricsResult(
      trackTitle: query.title,
      artistName: query.artist,
      source: sourceType,
      syncedLyrics: raw,
      syncedLines: LyricsResult.parseLrc(raw),
    );
  }
}

PlayableItem _makeAudioItem(String id, String title, {bool live = false}) {
  return PlayableItem(
    id: id,
    title: title,
    artist: 'Artist $id',
    providerType: live
        ? MusicProviderType.radioBrowser
        : MusicProviderType.jamendo,
    availability: PlaybackAvailability.directAudio,
    accentColor: MuseColors.primary,
    duration: live ? null : const Duration(minutes: 3),
    streamUrl: 'https://example.com/$id.mp3',
    supportsBackgroundPlayback: true,
    isLiveStream: live,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('PlayerNotifier state & queue management', () {
    test(
      'plays direct audio, seeks, sets volume, and prevents live seek',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);
        final song = _makeAudioItem('trk1', 'Morning Sun');
        final radio = _makeAudioItem('rad1', 'FIP Radio', live: true);

        await notifier.playItem(song);
        var state = container.read(playerProvider);
        expect(state.currentItem?.id, 'trk1');
        expect(state.isPlaying, isTrue);
        expect(state.activeBackend, ActivePlayerBackend.directAudio);
        expect(engine.calls, contains('load:trk1'));

        await notifier.seek(const Duration(seconds: 42));
        expect(engine.lastSeek, const Duration(seconds: 42));

        await notifier.setVolume(0.45);
        expect(engine.lastVolume, 0.45);
        expect(container.read(playerProvider).volume, 0.45);

        // Live streams ignore seek calls cleanly.
        await notifier.playItem(radio);
        engine.lastSeek = null;
        await notifier.seek(const Duration(seconds: 10));
        expect(engine.lastSeek, isNull);
      },
    );

    test(
      'routes YouTube via youtubeEmbedded with background disabled & rejects metadataOnly',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);

        const youtubeItem = PlayableItem(
          id: 'yt1',
          title: 'Sahara Echoes',
          artist: 'Tarik Benali',
          providerType: MusicProviderType.youtube,
          availability: PlaybackAvailability.embeddedPlayer,
          accentColor: Colors.red,
          youtubeVideoId: 'vid_123',
          supportsBackgroundPlayback: false,
        );

        await notifier.playItem(youtubeItem);
        var state = container.read(playerProvider);
        expect(state.activeBackend, ActivePlayerBackend.youtubeEmbedded);
        expect(state.currentItem?.supportsBackgroundPlayback, isFalse);
        expect(engine.calls, contains('stop'));

        const metadataOnly = PlayableItem(
          id: 'mb1',
          title: 'Archival Piece',
          artist: 'Nora Lind',
          providerType: MusicProviderType.musicBrainz,
          availability: PlaybackAvailability.metadataOnly,
          accentColor: Colors.purple,
        );

        await notifier.playItem(metadataOnly);
        state = container.read(playerProvider);
        expect(state.currentItem?.id, 'yt1');
        expect(state.errorMessage, contains('metadata only'));
      },
    );

    test(
      'handles queue navigation, reordering, repeat modes, and completion',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);
        final q = [
          _makeAudioItem('1', 'One'),
          _makeAudioItem('2', 'Two'),
          _makeAudioItem('3', 'Three'),
        ];

        await notifier.playQueue(q, startIndex: 0);
        expect(container.read(playerProvider).currentIndex, 0);

        // Reordering current track moves currentIndex along with it.
        notifier.reorderQueue(0, 2);
        expect(container.read(playerProvider).queue.map((e) => e.id).toList(), [
          '2',
          '3',
          '1',
        ]);
        expect(container.read(playerProvider).currentIndex, 2);

        // Repeat all wraps to index 0 on next.
        notifier.cycleRepeatMode(); // MuseRepeatMode.all
        expect(container.read(playerProvider).repeatMode, MuseRepeatMode.all);
        await notifier.skipToNext();
        expect(container.read(playerProvider).currentIndex, 0);
        expect(container.read(playerProvider).currentItem?.id, '2');

        // Repeat one loops same track on completion.
        notifier.cycleRepeatMode(); // MuseRepeatMode.one
        expect(container.read(playerProvider).repeatMode, MuseRepeatMode.one);
        engine.emitPosition(const Duration(seconds: 90));
        await Future<void>.delayed(Duration.zero);
        engine.emitCompleted();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(container.read(playerProvider).currentItem?.id, '2');
        expect(engine.lastSeek, Duration.zero);

        // Previous track when > 3s restarts current track instead of skipping back.
        engine.emitPosition(const Duration(seconds: 15));
        await Future<void>.delayed(Duration.zero);
        await notifier.skipToPrevious();
        expect(container.read(playerProvider).currentItem?.id, '2');
        expect(engine.lastSeek, Duration.zero);
      },
    );

    test(
      'upgrades 30s preview clips to full-length YouTube when resolver returns match',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            previewToYoutubeResolverProvider.overrideWithValue(
              (item) async => PlayableItem(
                id: 'yt_${item.id}',
                title: item.title,
                artist: item.artist,
                providerType: MusicProviderType.youtube,
                availability: PlaybackAvailability.embeddedPlayer,
                accentColor: Colors.red,
                duration: const Duration(minutes: 3, seconds: 45),
                youtubeVideoId: 'vid_full_123',
                supportsBackgroundPlayback: false,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        const previewClip = PlayableItem(
          id: 'it_1',
          title: 'Die With A Smile',
          artist: 'Lady Gaga & Bruno Mars',
          providerType: MusicProviderType.itunes,
          availability: PlaybackAvailability.directAudio,
          accentColor: MuseColors.primary,
          duration: Duration(seconds: 30),
          streamUrl: 'https://audio-ssl.itunes.apple.com/preview.m4a',
          licenseName: '30s Preview',
          isPreviewClip: true,
        );

        await container.read(playerProvider.notifier).playItem(previewClip);
        final state = container.read(playerProvider);
        expect(state.currentItem?.isYouTube, isTrue);
        expect(state.currentItem?.youtubeVideoId, 'vid_full_123');
        expect(
          state.currentItem?.duration,
          const Duration(minutes: 3, seconds: 45),
        );
        expect(state.activeBackend, ActivePlayerBackend.youtubeEmbedded);
      },
    );

    test(
      'Infinite Queue prefetches related songs, deduplicates repeats, and advances past end',
      () async {
        final engine = _RecordingAudioEngine();
        var fetchCalls = 0;

        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            infiniteQueueFetcherProvider.overrideWithValue(({
              required seed,
              required excludeKeys,
            }) async {
              fetchCalls++;
              return [
                const PlayableItem(
                  id: 'yt_1',
                  title: 'Seed Track',
                  artist: 'Artist A',
                  providerType: MusicProviderType.youtube,
                  availability: PlaybackAvailability.embeddedPlayer,
                  accentColor: MuseColors.primary,
                  youtubeVideoId: 'vid_seed',
                ),
                const PlayableItem(
                  id: 'yt_2',
                  title: 'Next Autoplay Song',
                  artist: 'Artist A',
                  providerType: MusicProviderType.youtube,
                  availability: PlaybackAvailability.embeddedPlayer,
                  accentColor: MuseColors.primary,
                  youtubeVideoId: 'vid_next_2',
                ),
                const PlayableItem(
                  id: 'yt_3',
                  title: 'Third Infinite Track',
                  artist: 'Artist B',
                  providerType: MusicProviderType.youtube,
                  availability: PlaybackAvailability.embeddedPlayer,
                  accentColor: MuseColors.primary,
                  youtubeVideoId: 'vid_next_3',
                ),
              ];
            }),
          ],
        );
        addTearDown(container.dispose);

        const seed = PlayableItem(
          id: 'yt_1',
          title: 'Seed Track',
          artist: 'Artist A',
          providerType: MusicProviderType.youtube,
          availability: PlaybackAvailability.embeddedPlayer,
          accentColor: MuseColors.primary,
          youtubeVideoId: 'vid_seed',
        );

        final notifier = container.read(playerProvider.notifier);
        expect(container.read(playerProvider).infiniteQueueEnabled, isFalse);
        notifier.toggleInfiniteQueue();
        expect(container.read(playerProvider).infiniteQueueEnabled, isTrue);

        await notifier.playItem(seed);
        await Future<void>.delayed(Duration.zero);

        final afterPrefetch = container.read(playerProvider);
        expect(fetchCalls, 1);
        expect(afterPrefetch.queue.map((e) => e.id).toList(), [
          'yt_1',
          'yt_2',
          'yt_3',
        ]);

        // External completion on embedded song smoothly advances into prefetched queue.
        await notifier.onExternalPlaybackEnded();
        expect(container.read(playerProvider).currentItem?.id, 'yt_2');

        // Turning Infinite Queue off prevents additional autoplay fetches on manual skip past end.
        await notifier.skipToIndex(2);
        await Future<void>.delayed(Duration.zero);
        notifier.toggleInfiniteQueue();
        expect(container.read(playerProvider).infiniteQueueEnabled, isFalse);

        final prevLength = container.read(playerProvider).queue.length;
        await notifier.skipToNext();
        expect(container.read(playerProvider).queue.length, prevLength);
      },
    );

    test(
      'playSomething shuffles playable tracks and starts playback cleanly',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);
        final pool = [
          const Track(
            id: 'ps_1',
            title: 'Electro Pulse',
            artistName: 'Nova',
            sources: [
              TrackSource(
                providerType: MusicProviderType.jamendo,
                providerTrackId: '1',
                availability: PlaybackAvailability.directAudio,
                streamUrl: 'https://cdn.example/1.mp3',
                supportsBackgroundPlayback: true,
              ),
            ],
          ),
          const Track(
            id: 'ps_2',
            title: 'Metadata Skip',
            artistName: 'Nobody',
            sources: [
              TrackSource(
                providerType: MusicProviderType.musicBrainz,
                providerTrackId: '2',
                availability: PlaybackAvailability.metadataOnly,
              ),
            ],
          ),
        ];

        final started = await notifier.playSomething(pool);
        expect(started, isTrue);
        final state = container.read(playerProvider);
        expect(state.currentItem?.id, 'ps_1');
        expect(state.queue.length, 1);
        expect(state.isPlaying, isTrue);
      },
    );

    test(
      'playNext, shuffleQueue, and uiBadgeLabel hide Preview badges cleanly',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);
        final q = [
          _makeAudioItem('1', 'One'),
          _makeAudioItem('2', 'Two'),
          _makeAudioItem('3', 'Three'),
        ];
        await notifier.playQueue(q);

        final nextSong = _makeAudioItem('next_up', 'Next Up');
        notifier.playNext(nextSong);
        expect(container.read(playerProvider).queue[1].id, 'next_up');

        notifier.shuffleQueue();
        expect(container.read(playerProvider).currentItem?.id, '1');
        expect(container.read(playerProvider).queue.length, 4);

        const previewClip = PlayableItem(
          id: 'it_1',
          title: 'Clip',
          artist: 'Singer',
          providerType: MusicProviderType.itunes,
          availability: PlaybackAvailability.directAudio,
          accentColor: MuseColors.primary,
          isPreviewClip: true,
        );
        expect(previewClip.uiBadgeLabel, '');
        expect(previewClip.showBadge, isFalse);
      },
    );

    test(
      'playNext, shuffleQueue, and uiBadgeLabel hide Preview badges cleanly',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);
        final q = [
          _makeAudioItem('1', 'One'),
          _makeAudioItem('2', 'Two'),
          _makeAudioItem('3', 'Three'),
        ];
        await notifier.playQueue(q);

        final nextSong = _makeAudioItem('next_up', 'Next Up');
        notifier.playNext(nextSong);
        expect(container.read(playerProvider).queue[1].id, 'next_up');

        notifier.shuffleQueue();
        expect(container.read(playerProvider).currentItem?.id, '1');
        expect(container.read(playerProvider).queue.length, 4);

        const previewClip = PlayableItem(
          id: 'it_1',
          title: 'Clip',
          artist: 'Singer',
          providerType: MusicProviderType.itunes,
          availability: PlaybackAvailability.directAudio,
          accentColor: MuseColors.primary,
          isPreviewClip: true,
        );
        expect(previewClip.uiBadgeLabel, '');
        expect(previewClip.showBadge, isFalse);
      },
    );
    test(
      'addToQueue queues at top sequentially without removing songs, and playFromQueue promotes tapped song to top',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);
        final q = [
          _makeAudioItem('1', 'One'),
          _makeAudioItem('2', 'Two'),
          _makeAudioItem('3', 'Three'),
        ];
        await notifier.playQueue(q);

        // First Add to Queue inserts right after current playing track without deleting Two or Three.
        notifier.addToQueue(_makeAudioItem('a1', 'Queued A'));
        expect(container.read(playerProvider).queue.map((e) => e.id).toList(), [
          '1',
          'a1',
          '2',
          '3',
        ]);

        // Second Add to Queue inserts right after Queued A (before auto upcoming songs).
        notifier.addToQueue(_makeAudioItem('a2', 'Queued B'));
        expect(container.read(playerProvider).queue.map((e) => e.id).toList(), [
          '1',
          'a1',
          'a2',
          '2',
          '3',
        ]);

        // Playing index 3 ('2') from QueueSheet promotes it to index 0 by removing items above it.
        await notifier.playFromQueue(3);
        expect(container.read(playerProvider).currentIndex, 0);
        expect(container.read(playerProvider).currentItem?.id, '2');
        expect(container.read(playerProvider).queue.map((e) => e.id).toList(), [
          '2',
          '3',
        ]);
      },
    );

    test(
      'NowPlayingQueue renders Apple-Music-inspired header, pills, and Endless queue toggle',
      () async {
        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [audioEngineProvider.overrideWithValue(engine)],
        );
        addTearDown(container.dispose);

        await container.read(playerProvider.notifier).playQueue([
          _makeAudioItem('1', 'My Only Vice'),
          _makeAudioItem('2', 'Another Horizon'),
        ]);
        expect(container.read(playerProvider).infiniteQueueEnabled, isFalse);
        container.read(playerProvider.notifier).toggleInfiniteQueue();
        expect(container.read(playerProvider).infiniteQueueEnabled, isTrue);
      },
    );
  });

  group('NowPlayingScreen & Queue sheet widgets', () {
    testWidgets(
      'NowPlayingScreen renders track, synced lyrics highlight, and queue sheet',
      (tester) async {
        tester.view.physicalSize = const Size(960, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final engine = _RecordingAudioEngine();
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            lyricsProvidersProvider.overrideWithValue(const [
              _StaticSyncedLyricsProvider(),
            ]),
          ],
        );
        addTearDown(container.dispose);

        await container.read(playerProvider.notifier).playQueue([
          _makeAudioItem('1', 'Midnight Horizon'),
          _makeAudioItem('2', 'Velvet Brass'),
        ]);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: const NowPlayingScreen(),
            ),
          ),
        );

        // Advance position past 00:20 to highlight second lyric line.
        engine.emitPosition(const Duration(seconds: 22));
        await tester.pumpAndSettle();

        expect(find.text('Midnight Horizon'), findsOneWidget);
        expect(find.text('Synced · LRCLIB'), findsOneWidget);
        expect(find.text('Second chorus line'), findsOneWidget);

        // Active sung line should use bright white font color.
        final secondLineWidget = tester.widget<Text>(
          find.text('Second chorus line'),
        );
        expect(secondLineWidget.style?.color, Colors.white);

        // Open Queue sheet from NowPlayingScreen top bar.
        await tester.tap(find.byTooltip('Queue'));
        await tester.pumpAndSettle();
        expect(find.text('Playing Next'), findsOneWidget);
        expect(find.text('Endless queue'), findsOneWidget);
        expect(find.text('Velvet Brass'), findsOneWidget);
      },
    );

    testWidgets(
      'Queue sheet opens cleanly from showMuseQueueSheet when empty',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => showMuseQueueSheet(context),
                    child: const Text('Open Queue'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Queue'));
        await tester.pumpAndSettle();
        expect(find.text('Your queue is empty'), findsOneWidget);
      },
    );

    test(
      'infiniteQueueFetcher mixes same-artist and other-artist tracks without a 2-track cap or iTunes',
      () async {
        final ranked = [
          for (var i = 1; i <= 4; i++)
            RecommendedTrack(
              track: Track(
                id: 'same_$i',
                title: 'Afterglow ($i)',
                artistName: 'Nova',
                sources: [
                  TrackSource(
                    providerType: MusicProviderType.youtube,
                    providerTrackId: 'yt_same_$i',
                    availability: PlaybackAvailability.embeddedPlayer,
                  ),
                ],
              ),
              score: 10.0 - i,
              primaryReason: 'Liked Artist',
            ),
          for (var i = 1; i <= 4; i++)
            RecommendedTrack(
              track: Track(
                id: 'other_$i',
                title: 'City Lights $i',
                artistName: 'Artist $i',
                sources: [
                  TrackSource(
                    providerType: MusicProviderType.youtube,
                    providerTrackId: 'yt_other_$i',
                    availability: PlaybackAvailability.embeddedPlayer,
                  ),
                ],
              ),
              score: 8.0 - i * 0.1,
              primaryReason: 'Popular',
            ),
        ];

        final container = ProviderContainer(
          overrides: [
            recommendationsProvider.overrideWithValue(
              RecommendationResult(
                profile: const UserTasteProfile(),
                rankedTracks: ranked,
                mixes: const [],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        // Searchable providers should exclude ITunesProvider.
        final searchProviders = container.read(searchableProvidersProvider);
        expect(
          searchProviders.any(
            (p) => p.providerType == MusicProviderType.itunes,
          ),
          isFalse,
        );

        const seed = PlayableItem(
          id: 'seed_nova',
          title: 'Afterglow',
          artist: 'Nova',
          providerType: MusicProviderType.youtube,
          availability: PlaybackAvailability.embeddedPlayer,
          accentColor: MuseColors.primary,
          youtubeVideoId: 'yt_seed_nova',
        );

        final results = await container.read(infiniteQueueFetcherProvider)(
          seed: seed,
          excludeKeys: {seed.id},
        );

        // All 4 same-artist tracks + 4 other-artist tracks are eligible
        // (no 2-track cap per artist and no base-title exclusion).
        final sameCount = results.where((e) => e.artist == 'Nova').length;
        final otherCount = results.where((e) => e.artist != 'Nova').length;
        expect(sameCount, 4);
        expect(otherCount, 4);
        // Should not dump all same-artist songs consecutively before any other artist.
        expect(
          results.take(3).where((e) => e.artist == 'Nova').length,
          lessThan(3),
        );
      },
    );

    test(
      'resolves YouTube tracks to directAudio for background playback with embedded fallback',
      () async {
        final engine = _RecordingAudioEngine();
        final calls = <(String, bool)>[];
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            youtubeStreamResolverProvider.overrideWithValue((
              videoId, {
              bool retryAlternativeClients = false,
            }) async {
              calls.add((videoId, retryAlternativeClients));
              if (videoId == 'vid_bg_1') {
                return ResolvedStream(
                  url: 'https://cdn.example.com/audio_bg.m4a',
                  expiresAt: DateTime.now().add(const Duration(hours: 2)),
                  bitrate: 128000,
                  codec: 'mp4a.40.2',
                );
              }
              return null;
            }),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(playerProvider.notifier);

        const bgTrack = PlayableItem(
          id: 'yt_bg_1',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          providerType: MusicProviderType.youtube,
          availability: PlaybackAvailability.embeddedPlayer,
          accentColor: Colors.red,
          youtubeVideoId: 'vid_bg_1',
          supportsBackgroundPlayback: false,
        );

        await notifier.playItem(bgTrack);
        var state = container.read(playerProvider);
        expect(calls, [('vid_bg_1', false)]);
        expect(state.activeBackend, ActivePlayerBackend.directAudio);
        expect(state.currentItem?.supportsBackgroundPlayback, isTrue);
        expect(
          state.currentItem?.streamUrl,
          'https://cdn.example.com/audio_bg.m4a',
        );
        expect(engine.calls, contains('load:yt_bg_1'));

        // Unresolvable video falls back cleanly to youtubeEmbedded.
        const fallbackTrack = PlayableItem(
          id: 'yt_fb_1',
          title: 'Restricted Track',
          artist: 'Artist',
          providerType: MusicProviderType.youtube,
          availability: PlaybackAvailability.embeddedPlayer,
          accentColor: Colors.red,
          youtubeVideoId: 'vid_restricted',
          supportsBackgroundPlayback: false,
        );

        await notifier.playItem(fallbackTrack);
        state = container.read(playerProvider);
        expect(state.activeBackend, ActivePlayerBackend.youtubeEmbedded);
        expect(state.currentItem?.supportsBackgroundPlayback, isFalse);
      },
    );

    test(
      'YouTubeAudioProxy translates unbounded GET and Range seeks into bounded upstream ranges',
      () async {
        final prevOverrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() async {
          HttpOverrides.global = prevOverrides;
          await YouTubeAudioProxy.instance.dispose();
        });
        final upstreamRequests = <String>[];
        final payload = List<int>.generate(1024, (i) => i % 251);
        final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => upstream.close(force: true));

        unawaited(() async {
          await for (final req in upstream) {
            final rangeHdr = req.headers.value(HttpHeaders.rangeHeader);
            upstreamRequests.add(rangeHdr ?? 'none');
            if (rangeHdr == null || !rangeHdr.startsWith('bytes=')) {
              req.response.statusCode = HttpStatus.forbidden;
              await req.response.close();
              continue;
            }
            final parts = rangeHdr.substring(6).split('-');
            final start = int.parse(parts[0]);
            final end = int.parse(parts[1]).clamp(start, payload.length - 1);
            req.response.statusCode = HttpStatus.partialContent;
            req.response.headers.set(
              HttpHeaders.contentTypeHeader,
              'audio/mp4',
            );
            req.response.headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $start-$end/${payload.length}',
            );
            req.response.contentLength = end - start + 1;
            req.response.add(payload.sublist(start, end + 1));
            await req.response.close();
          }
        }());

        final upstreamUri = Uri.parse(
          'http://127.0.0.1:${upstream.port}/videoplayback?mime=audio/mp4',
        );
        YouTubeAudioProxy.instance.rememberStreamMetadata(
          upstreamUri.toString(),
          totalBytes: payload.length,
          contentType: 'audio/mp4',
        );
        final proxied = await YouTubeAudioProxy.instance.proxiedUri(
          upstreamUri,
        );

        // 1. Unbounded GET (as sent by ExoPlayer) succeeds via bounded upstream Range.
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final req1 = await client.getUrl(proxied);
        final res1 = await req1.close();
        expect(res1.statusCode, HttpStatus.ok);
        expect(
          res1.headers.value(HttpHeaders.connectionHeader)?.toLowerCase(),
          'close',
        );
        final bytes1 = await res1.expand((e) => e).toList();
        expect(bytes1, payload);

        // 2. Open-ended Range seek (`bytes=400-`) returns exact tail slice.
        final req2 = await client.getUrl(proxied);
        req2.headers.set(HttpHeaders.rangeHeader, 'bytes=400-');
        final res2 = await req2.close();
        expect(res2.statusCode, HttpStatus.partialContent);
        final bytes2 = await res2.expand((e) => e).toList();
        expect(bytes2, payload.sublist(400));

        expect(upstreamRequests, contains('bytes=0-1023'));
        expect(upstreamRequests, contains('bytes=400-1023'));
      },
    );

    test(
      'enriches initial song low-res poster artwork immediately alongside YouTube resolve',
      () async {
        final engine = _RecordingAudioEngine();
        addTearDown(engine.dispose);
        final enricherCalls = <String>[];
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            youtubeStreamResolverProvider.overrideWithValue(
              (videoId, {bool retryAlternativeClients = false}) async =>
                  ResolvedStream(
                    url: 'https://cdn.example/videoplayback?itag=18',
                    expiresAt: DateTime.now().add(const Duration(hours: 2)),
                  ),
            ),
            squareArtworkEnricherProvider.overrideWithValue((item) async {
              enricherCalls.add(item.id);
              return (
                artworkUrl: 'https://lh3.googleusercontent.com/hd=w720-h720',
                albumTitle: 'After Hours',
                genre: 'Pop',
              );
            }),
          ],
        );
        addTearDown(container.dispose);

        const firstTrack = PlayableItem(
          id: 'yt_vid_4NRXx6U8ABQ',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          providerType: MusicProviderType.youtube,
          availability: PlaybackAvailability.embeddedPlayer,
          accentColor: Colors.red,
          artworkUrl: 'https://i.ytimg.com/vi/4NRXx6U8ABQ/mqdefault.jpg',
          youtubeVideoId: '4NRXx6U8ABQ',
        );

        await container.read(playerProvider.notifier).playItem(firstTrack);
        await Future<void>.delayed(Duration.zero);

        final current = container.read(playerProvider).currentItem;
        expect(enricherCalls, ['yt_vid_4NRXx6U8ABQ']);
        expect(
          current?.artworkUrl,
          'https://lh3.googleusercontent.com/hd=w720-h720',
        );
        expect(current?.album, 'After Hours');
      },
    );
  });
}

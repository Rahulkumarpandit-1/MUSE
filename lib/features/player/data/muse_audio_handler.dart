import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../../data/models/music_source.dart';
import '../domain/playback_models.dart' hide PlayerState;
import 'audio_engine.dart';
import 'youtube_audio_proxy.dart';

/// `audio_service` handler wrapping `just_audio`'s [AudioPlayer].
///
/// On Android (and iOS/macOS), exposes media notification controls, lock
/// screen transport buttons, and headset actions cleanly. On Windows, runs
/// `just_audio` directly (via `just_audio_media_kit`).
class MuseAudioHandler extends BaseAudioHandler with SeekHandler {
  MuseAudioHandler()
    : _player = AudioPlayer(
        handleInterruptions: true,
        androidApplyAudioAttributes: true,
      ) {
    _configureAudioSession();
    _pipePlayerEvents();
  }

  final AudioPlayer _player;

  Future<void> Function()? onSkipToNextRequested;
  Future<void> Function()? onSkipToPreviousRequested;
  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function(Duration)? onSeekRequested;

  bool _externalActive = false;
  bool _isTransitioning = false;
  String? _lastExternalMediaKey;

  final _errorController = StreamController<String>.broadcast();

  AudioPlayer get player => _player;
  Stream<String> get errorStream => _errorController.stream;

  static const Map<String, String> _youtubeStreamHeaders = {
    'User-Agent':
        'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
  };

  StreamSubscription<void>? _becomingNoisySub;
  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<Duration?>? _durationSub;

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await _becomingNoisySub?.cancel();
      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) {
        if (_player.playing) {
          unawaited(pause());
        }
      });
    } catch (_) {
      // Safe fallback if platform does not implement audio_session.
    }
  }

  void _emitPlaybackState({bool? forcePlaying, bool forceBuffering = false}) {
    if (_externalActive) return;
    final playing = forcePlaying ?? (_isTransitioning ? true : _player.playing);
    final rawState = _player.processingState;
    // Never emit AudioProcessingState.idle while transitioning between tracks:
    // Android AudioService treats ready->idle transitions as stop(), dropping the
    // foreground service and WakeLock during background/screen-off track changes.
    final processingState = forceBuffering
        ? AudioProcessingState.loading
        : (_isTransitioning && rawState == ProcessingState.idle)
        ? AudioProcessingState.loading
        : switch (rawState) {
            ProcessingState.idle => AudioProcessingState.idle,
            ProcessingState.loading => AudioProcessingState.loading,
            ProcessingState.buffering => AudioProcessingState.buffering,
            ProcessingState.ready => AudioProcessingState.ready,
            ProcessingState.completed => AudioProcessingState.completed,
          };
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processingState,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
      ),
    );
  }

  void _pipePlayerEvents() {
    _playbackEventSub = _player.playbackEventStream.listen(
      (_) => _emitPlaybackState(),
      onError: (Object error, StackTrace stackTrace) {
        _errorController.add(_humanizeError(error));
      },
    );

    // just_audio's playbackEventStream applies .distinct() on PlaybackEvent,
    // which can omit playing true<->false transitions if ExoPlayer metadata
    // didn't change. Listening to playerStateStream keeps OS notification controls synced.
    _playerStateSub = _player.playerStateStream.listen((_) {
      _emitPlaybackState();
    });

    _durationSub = _player.durationStream.listen((duration) {
      if (_externalActive) return;
      final current = mediaItem.value;
      if (current != null && duration != null) {
        mediaItem.add(current.copyWith(duration: duration));
      }
    });
  }

  Future<void> loadAndPlayItem(PlayableItem item) async {
    _externalActive = false;
    _lastExternalMediaKey = null;
    _isTransitioning = true;
    final uri = _resolveUri(item);
    if (uri == null) {
      _isTransitioning = false;
      throw StateError('No playable URI for "${item.title}".');
    }

    final tag = MediaItem(
      id: item.id,
      title: item.title,
      artist: item.artist,
      album: item.album ?? item.providerType.displayName,
      duration: item.duration,
      artUri: item.artworkUrl != null ? Uri.tryParse(item.artworkUrl!) : null,
    );
    mediaItem.add(tag);
    // Keep foreground service + WakeLock continuous across track transitions.
    _emitPlaybackState(forcePlaying: true, forceBuffering: true);

    try {
      final isYoutubeHttp =
          item.providerType == MusicProviderType.youtube &&
          uri.scheme.startsWith('http');
      final effectiveUri = isYoutubeHttp
          ? await YouTubeAudioProxy.instance.proxiedUri(uri)
          : uri;

      try {
        await _player.setAudioSource(AudioSource.uri(effectiveUri, tag: tag));
      } catch (_) {
        if (!isYoutubeHttp) rethrow;
        await _player.setAudioSource(
          AudioSource.uri(uri, tag: tag, headers: _youtubeStreamHeaders),
        );
      }
      // just_audio's play() completes only when the track finishes/pauses.
      // Fire without awaiting completion so PlayerNotifier persists session,
      // starts history, and notifies AudioService immediately.
      _isTransitioning = false;
      _emitPlaybackState(forcePlaying: true);
      unawaited(
        _player.play().catchError((Object e) {
          _errorController.add(_humanizeError(e));
        }),
      );
    } catch (_) {
      _isTransitioning = false;
      rethrow;
    }
  }

  Uri? _resolveUri(PlayableItem item) {
    final localPath = item.localFilePath;
    if (localPath != null && localPath.isNotEmpty) {
      return Uri.file(localPath);
    }
    final streamUrl = item.streamUrl;
    if (streamUrl != null && streamUrl.isNotEmpty) {
      return Uri.tryParse(streamUrl);
    }
    return null;
  }

  String _humanizeError(Object error) {
    final raw = error.toString();
    if (raw.contains('403') || raw.contains('404')) {
      return 'Stream unavailable or expired on provider.';
    }
    if (raw.contains('SocketException') || raw.contains('Source error')) {
      return 'Unable to connect to audio stream.';
    }
    return 'Playback failed for this source.';
  }

  /// Mirrors active embedded/external playback onto the OS media notification
  /// so full-length songs also show track artwork, title, and transport controls.
  Future<void> syncExternalPlayback(
    PlayableItem item, {
    required bool isPlaying,
    required Duration position,
    Duration? duration,
    bool buffering = false,
  }) async {
    _externalActive = true;
    final resolvedDuration = (duration != null && duration > Duration.zero)
        ? duration
        : item.duration;
    final mediaKey =
        '${item.id}|${item.title}|${item.artist}|${item.artworkUrl}|${resolvedDuration?.inMilliseconds}';
    if (_lastExternalMediaKey != mediaKey) {
      _lastExternalMediaKey = mediaKey;
      mediaItem.add(
        MediaItem(
          id: item.id,
          title: item.title,
          artist: item.artist,
          album: (item.album != null && item.album!.isNotEmpty)
              ? item.album
              : 'MUSE',
          duration: resolvedDuration,
          artUri: item.artworkUrl != null
              ? Uri.tryParse(item.artworkUrl!)
              : null,
        ),
      );
    }

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (isPlaying) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: buffering
            ? AudioProcessingState.buffering
            : AudioProcessingState.ready,
        playing: isPlaying,
        updatePosition: position,
        speed: isPlaying ? 1.0 : 0.0,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (_externalActive) {
      await onPlayRequested?.call();
      return;
    }
    _emitPlaybackState(forcePlaying: true);
    unawaited(
      _player.play().catchError((Object e) {
        _errorController.add(_humanizeError(e));
      }),
    );
  }

  @override
  Future<void> pause() async {
    if (_externalActive) {
      await onPauseRequested?.call();
      return;
    }
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    _externalActive = false;
    _lastExternalMediaKey = null;
    await _player.stop();
    await super.stop();
  }

  Future<void> resetDirectPlayer() async {
    await _player.stop();
  }

  @override
  Future<void> onTaskRemoved() async {
    // Keep active background playback alive if music is playing; only clean up
    // the service when playback is already paused/stopped.
    if (!_player.playing && !_externalActive) {
      await stop();
    }
    await super.onTaskRemoved();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_externalActive) {
      await onSeekRequested?.call(position);
      return;
    }
    await _player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    await onSkipToNextRequested?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    await onSkipToPreviousRequested?.call();
  }

  Future<void> setVolume(double volume) => _player.setVolume(volume);

  Future<void> disposeHandler() async {
    await _becomingNoisySub?.cancel();
    await _playbackEventSub?.cancel();
    await _playerStateSub?.cancel();
    await _durationSub?.cancel();
    await _player.dispose();
    await _errorController.close();
  }
}

/// [AudioEngine] implementation delegating to [MuseAudioHandler].
class JustAudioEngine implements AudioEngine {
  JustAudioEngine({required this._handler});

  final MuseAudioHandler _handler;

  @override
  set onSkipNext(Future<void> Function()? callback) {
    _handler.onSkipToNextRequested = callback;
  }

  @override
  set onSkipPrevious(Future<void> Function()? callback) {
    _handler.onSkipToPreviousRequested = callback;
  }

  @override
  set onPlayRequested(Future<void> Function()? callback) {
    _handler.onPlayRequested = callback;
  }

  @override
  set onPauseRequested(Future<void> Function()? callback) {
    _handler.onPauseRequested = callback;
  }

  @override
  set onSeekRequested(Future<void> Function(Duration)? callback) {
    _handler.onSeekRequested = callback;
  }

  @override
  Future<void> syncExternalPlayback(
    PlayableItem item, {
    required bool isPlaying,
    required Duration position,
    Duration? duration,
    bool buffering = false,
  }) => _handler.syncExternalPlayback(
    item,
    isPlaying: isPlaying,
    position: position,
    duration: duration,
    buffering: buffering,
  );

  @override
  Stream<Duration> get positionStream => _handler.player.positionStream;

  @override
  Stream<Duration> get bufferedPositionStream =>
      _handler.player.bufferedPositionStream;

  @override
  Stream<Duration?> get durationStream => _handler.player.durationStream;

  @override
  Stream<bool> get playingStream => _handler.player.playingStream;

  @override
  Stream<EngineProcessingState> get processingStateStream =>
      _handler.player.processingStateStream.map((s) {
        return switch (s) {
          ProcessingState.idle => EngineProcessingState.idle,
          ProcessingState.loading => EngineProcessingState.loading,
          ProcessingState.buffering => EngineProcessingState.buffering,
          ProcessingState.ready => EngineProcessingState.ready,
          ProcessingState.completed => EngineProcessingState.completed,
        };
      });

  @override
  Stream<String> get errorStream => _handler.errorStream;

  @override
  Future<void> loadAndPlay(PlayableItem item) => _handler.loadAndPlayItem(item);

  @override
  Future<void> play() => _handler.play();

  @override
  Future<void> pause() => _handler.pause();

  @override
  Future<void> stop() => _handler.stop();

  @override
  Future<void> resetDirectPlayer() => _handler.resetDirectPlayer();

  @override
  Future<void> seek(Duration position) => _handler.seek(position);

  @override
  Future<void> setVolume(double volume) => _handler.setVolume(volume);

  @override
  Future<void> dispose() => _handler.disposeHandler();
}

/// Initializes the platform audio engine safely during [bootstrap()].
///
/// Uses `AudioService.init` on Android/iOS/macOS for background playback &
/// OS media controls, and instantiates [MuseAudioHandler] directly on Windows.
Future<AudioEngine> initializePlatformAudioEngine() async {
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) {
    try {
      final handler = await AudioService.init(
        builder: MuseAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.muse.muse.channel.audio',
          androidNotificationChannelName: 'MUSE Playback',
          androidNotificationIcon: 'drawable/ic_stat_muse',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
          androidResumeOnClick: true,
        ),
      );
      return JustAudioEngine(handler: handler);
    } catch (_) {
      // Fallback to direct handler if service initialization is unavailable.
      return JustAudioEngine(handler: MuseAudioHandler());
    }
  }

  return JustAudioEngine(handler: MuseAudioHandler());
}

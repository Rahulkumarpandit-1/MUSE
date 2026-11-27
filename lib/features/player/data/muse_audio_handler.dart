import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../domain/playback_models.dart';
import 'audio_engine.dart';

/// `audio_service` handler wrapping `just_audio`'s [AudioPlayer].
///
/// On Android (and iOS/macOS), exposes media notification controls, lock
/// screen transport buttons, and headset actions cleanly. On Windows, runs
/// `just_audio` directly (via `just_audio_media_kit`).
class MuseAudioHandler extends BaseAudioHandler with SeekHandler {
  MuseAudioHandler() : _player = AudioPlayer() {
    _configureAudioSession();
    _pipePlayerEvents();
  }

  final AudioPlayer _player;

  Future<void> Function()? onSkipToNextRequested;
  Future<void> Function()? onSkipToPreviousRequested;

  final _errorController = StreamController<String>.broadcast();

  AudioPlayer get player => _player;
  Stream<String> get errorStream => _errorController.stream;

  Future<void> _configureAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {
      // Safe fallback if platform does not implement audio_session.
    }
  }

  void _pipePlayerEvents() {
    _player.playbackEventStream.listen(
      (event) {
        final playing = _player.playing;
        playbackState.add(
          playbackState.value.copyWith(
            controls: [
              MediaControl.skipToPrevious,
              if (playing) MediaControl.pause else MediaControl.play,
              MediaControl.stop,
              MediaControl.skipToNext,
            ],
            systemActions: const {
              MediaAction.seek,
              MediaAction.seekForward,
              MediaAction.seekBackward,
            },
            androidCompactActionIndices: const [0, 1, 3],
            processingState: switch (_player.processingState) {
              ProcessingState.idle => AudioProcessingState.idle,
              ProcessingState.loading => AudioProcessingState.loading,
              ProcessingState.buffering => AudioProcessingState.buffering,
              ProcessingState.ready => AudioProcessingState.ready,
              ProcessingState.completed => AudioProcessingState.completed,
            },
            playing: playing,
            updatePosition: _player.position,
            bufferedPosition: _player.bufferedPosition,
            speed: _player.speed,
          ),
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        _errorController.add(_humanizeError(error));
      },
    );

    _player.durationStream.listen((duration) {
      final current = mediaItem.value;
      if (current != null && duration != null) {
        mediaItem.add(current.copyWith(duration: duration));
      }
    });
  }

  Future<void> loadAndPlayItem(PlayableItem item) async {
    final uri = _resolveUri(item);
    if (uri == null) {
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

    try {
      await _player.setAudioSource(AudioSource.uri(uri, tag: tag));
      await _player.play();
    } catch (e) {
      _errorController.add(_humanizeError(e));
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

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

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
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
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

import 'dart:async';

import '../domain/playback_models.dart';

/// Processing lifecycle emitted by an [AudioEngine].
enum EngineProcessingState { idle, loading, buffering, ready, completed }

/// Platform-independent audio engine contract.
///
/// Decouples [PlayerNotifier] from `just_audio` / `audio_service` so unit
/// tests can exercise queue, repeat, shuffle, seek, and error behavior without
/// native plugin channels.
abstract interface class AudioEngine {
  Stream<Duration> get positionStream;

  Stream<Duration> get bufferedPositionStream;

  Stream<Duration?> get durationStream;

  Stream<bool> get playingStream;

  Stream<EngineProcessingState> get processingStateStream;

  Stream<String> get errorStream;

  /// Optional callbacks triggered by OS-level media notification controls
  /// (e.g. Android lock screen Next/Previous buttons).
  set onSkipNext(Future<void> Function()? callback);

  set onSkipPrevious(Future<void> Function()? callback);

  set onPlayRequested(Future<void> Function()? callback);

  set onPauseRequested(Future<void> Function()? callback);

  set onSeekRequested(Future<void> Function(Duration)? callback);

  Future<void> syncExternalPlayback(
    PlayableItem item, {
    required bool isPlaying,
    required Duration position,
    Duration? duration,
    bool buffering = false,
  });

  Future<void> loadAndPlay(PlayableItem item);

  Future<void> play();

  Future<void> pause();

  Future<void> stop();

  /// Stops direct audio hardware playback without dismissing the active OS
  /// media notification foreground service (used when handing off playback).
  Future<void> resetDirectPlayer();

  Future<void> seek(Duration position);

  Future<void> setVolume(double volume);

  Future<void> dispose();
}

/// Safe no-op engine used in headless widget tests or when no native audio
/// backend is initialized.
class NoopAudioEngine implements AudioEngine {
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

  @override
  Future<void> loadAndPlay(PlayableItem item) async {
    _procController.add(EngineProcessingState.ready);
    _durController.add(item.duration);
    _posController.add(Duration.zero);
    _playingController.add(true);
  }

  @override
  Future<void> play() async {
    _playingController.add(true);
  }

  @override
  Future<void> pause() async {
    _playingController.add(false);
  }

  @override
  Future<void> stop() async {
    _playingController.add(false);
    _posController.add(Duration.zero);
    _procController.add(EngineProcessingState.idle);
  }

  @override
  Future<void> resetDirectPlayer() => stop();

  @override
  Future<void> seek(Duration position) async {
    _posController.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {}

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

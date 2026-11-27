import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/track.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../data/audio_engine.dart';
import '../domain/playback_models.dart';

/// Platform audio engine injected during `bootstrap()`.
///
/// Defaults to [NoopAudioEngine] so widget and unit tests run safely without
/// native media channels.
final audioEngineProvider = Provider<AudioEngine>((ref) {
  final engine = NoopAudioEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

/// Central playback and queue state controller for MUSE.
class PlayerNotifier extends Notifier<PlayerState> {
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Random _random = Random();
  final Set<String> _inMemoryLikes = {};
  int? _activeHistoryId;
  bool _handlingCompletion = false;
  bool _disposed = false;

  AudioEngine get _engine => ref.read(audioEngineProvider);

  @override
  PlayerState build() {
    _disposed = false;
    _cancelSubscriptions();

    ref.listen<AsyncValue<LibrarySnapshot>>(libraryControllerProvider, (
      _,
      next,
    ) {
      if (_disposed) return;
      final snapshot = next.value;
      if (snapshot != null) {
        state = state.copyWith(
          likedIds: {...snapshot.likedTrackIds, ..._inMemoryLikes},
        );
      }
    });

    final engine = ref.watch(audioEngineProvider);
    engine.onSkipNext = skipToNext;
    engine.onSkipPrevious = skipToPrevious;

    _subscriptions.addAll([
      engine.positionStream.listen((position) {
        if (_disposed) return;
        state = state.copyWith(position: position);
      }),
      engine.bufferedPositionStream.listen((buffered) {
        if (_disposed) return;
        state = state.copyWith(bufferedPosition: buffered);
      }),
      engine.durationStream.listen((duration) {
        if (_disposed || duration == null) return;
        state = state.copyWith(duration: duration);
      }),
      engine.playingStream.listen((playing) {
        if (_disposed) return;
        if (state.activeBackend != ActivePlayerBackend.directAudio) return;
        final nextStatus = playing
            ? PlaybackStatus.playing
            : (state.status == PlaybackStatus.completed ||
                  state.status == PlaybackStatus.idle)
            ? state.status
            : PlaybackStatus.paused;
        state = state.copyWith(status: nextStatus);
      }),
      engine.processingStateStream.listen((proc) {
        if (_disposed) return;
        if (state.activeBackend != ActivePlayerBackend.directAudio) return;
        switch (proc) {
          case EngineProcessingState.idle:
            if (state.status != PlaybackStatus.error) {
              state = state.copyWith(status: PlaybackStatus.idle);
            }
          case EngineProcessingState.loading:
            state = state.copyWith(status: PlaybackStatus.loading);
          case EngineProcessingState.buffering:
            state = state.copyWith(status: PlaybackStatus.buffering);
          case EngineProcessingState.ready:
            state = state.copyWith(
              status: state.isPlaying
                  ? PlaybackStatus.playing
                  : PlaybackStatus.paused,
            );
          case EngineProcessingState.completed:
            _handleTrackCompleted();
        }
      }),
      engine.errorStream.listen((message) {
        if (_disposed) return;
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage: message,
        );
      }),
    ]);

    ref.onDispose(() {
      _disposed = true;
      _cancelSubscriptions();
    });

    final initialLiked =
        ref.read(libraryControllerProvider).value?.likedTrackIds ??
        const <String>{};
    return PlayerState(likedIds: {...initialLiked, ..._inMemoryLikes});
  }

  void _cancelSubscriptions() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
  }

  /// Plays a single [item], optionally replacing the queue with [queue].
  Future<void> playItem(PlayableItem item, {List<PlayableItem>? queue}) async {
    if (!item.isPlayable) {
      state = state.copyWith(
        errorMessage:
            '"${item.title}" has metadata only — no playable audio source.',
      );
      return;
    }

    final targetQueue = queue != null && queue.isNotEmpty
        ? queue.where((e) => e.isPlayable).toList()
        : _upsertIntoQueue(item);
    final index = targetQueue.indexWhere((e) => e.id == item.id);
    final safeIndex = index >= 0 ? index : 0;

    state = state.copyWith(
      queue: targetQueue,
      currentIndex: safeIndex,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: item.duration ?? Duration.zero,
      clearError: true,
    );

    await _startCurrentItem();
  }

  /// Replaces the queue with [items] and begins playback at [startIndex].
  Future<void> playQueue(List<PlayableItem> items, {int startIndex = 0}) async {
    final playable = items.where((e) => e.isPlayable).toList();
    if (playable.isEmpty) {
      state = state.copyWith(
        errorMessage: 'No playable sources found in this selection.',
      );
      return;
    }

    final safeIndex = startIndex.clamp(0, playable.length - 1);
    final selected = playable[safeIndex];
    state = state.copyWith(
      queue: playable,
      currentIndex: safeIndex,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: selected.duration ?? Duration.zero,
      clearError: true,
    );

    await _startCurrentItem();
  }

  List<PlayableItem> _upsertIntoQueue(PlayableItem item) {
    final existingIndex = state.queue.indexWhere((e) => e.id == item.id);
    if (existingIndex >= 0) {
      return state.queue;
    }
    return [...state.queue, item];
  }

  Future<void> _startCurrentItem() async {
    final item = state.currentItem;
    if (item == null) return;

    final wasSkippedEarly =
        !item.isLiveStream &&
        state.duration > Duration.zero &&
        state.position.inMilliseconds < (state.duration.inMilliseconds * 0.85);
    _finalizeActiveHistory(completed: false, skipped: wasSkippedEarly);

    if (item.isYouTube) {
      try {
        await _engine.stop();
      } catch (_) {}
      if (_disposed) return;
      state = state.copyWith(
        activeBackend: ActivePlayerBackend.youtubeEmbedded,
        status: PlaybackStatus.playing,
        clearError: true,
      );
      _startHistoryForItem(item);
      return;
    }

    if (!item.hasDirectAudioUri) {
      try {
        await _engine.stop();
      } catch (_) {}
      if (_disposed) return;
      state = state.copyWith(
        activeBackend: ActivePlayerBackend.none,
        status: PlaybackStatus.paused,
        errorMessage:
            'Preview item "${item.title}" has no live stream URL. Search Radio Browser, Jamendo, or Local tracks for audio playback.',
      );
      return;
    }

    state = state.copyWith(
      activeBackend: ActivePlayerBackend.directAudio,
      status: PlaybackStatus.loading,
      clearError: true,
    );

    try {
      await _engine.setVolume(state.volume);
      await _engine.loadAndPlay(item);
      if (_disposed) return;
      state = state.copyWith(status: PlaybackStatus.playing);
      _startHistoryForItem(item);
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage:
            'Unable to play "${item.title}" from ${item.providerType.displayName}.',
      );
    }
  }

  Future<void> togglePlayPause() async {
    final item = state.currentItem;
    if (item == null) return;

    if (state.activeBackend == ActivePlayerBackend.youtubeEmbedded) {
      state = state.copyWith(
        status: state.isPlaying
            ? PlaybackStatus.paused
            : PlaybackStatus.playing,
      );
      return;
    }

    if (state.activeBackend != ActivePlayerBackend.directAudio) {
      await _startCurrentItem();
      return;
    }

    if (state.isPlaying) {
      await _engine.pause();
      if (!_disposed) state = state.copyWith(status: PlaybackStatus.paused);
    } else {
      await _engine.play();
      if (!_disposed) state = state.copyWith(status: PlaybackStatus.playing);
    }
  }

  Future<void> seek(Duration position) async {
    final item = state.currentItem;
    if (item == null || item.isLiveStream) return;

    final clampedMs = position.inMilliseconds.clamp(
      0,
      state.duration.inMilliseconds > 0
          ? state.duration.inMilliseconds
          : position.inMilliseconds,
    );
    final target = Duration(milliseconds: clampedMs);
    state = state.copyWith(position: target);

    if (state.activeBackend == ActivePlayerBackend.directAudio) {
      await _engine.seek(target);
    }
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(volume: clamped);
    await _engine.setVolume(clamped);
  }

  Future<void> skipToNext() async {
    if (state.queue.isEmpty) return;

    int nextIndex;
    if (state.shuffleEnabled && state.queue.length > 1) {
      do {
        nextIndex = _random.nextInt(state.queue.length);
      } while (nextIndex == state.currentIndex);
    } else if (state.currentIndex + 1 < state.queue.length) {
      nextIndex = state.currentIndex + 1;
    } else if (state.repeatMode == MuseRepeatMode.all) {
      nextIndex = 0;
    } else {
      return;
    }

    await skipToIndex(nextIndex);
  }

  Future<void> skipToPrevious() async {
    if (state.queue.isEmpty) return;

    // Standard player UX: if past 3 seconds, restart current track first.
    if (state.position > const Duration(seconds: 3) &&
        !(state.currentItem?.isLiveStream ?? false)) {
      await seek(Duration.zero);
      return;
    }

    int prevIndex;
    if (state.currentIndex - 1 >= 0) {
      prevIndex = state.currentIndex - 1;
    } else if (state.repeatMode == MuseRepeatMode.all) {
      prevIndex = state.queue.length - 1;
    } else {
      await seek(Duration.zero);
      return;
    }

    await skipToIndex(prevIndex);
  }

  Future<void> skipToIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    final target = state.queue[index];
    state = state.copyWith(
      currentIndex: index,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: target.duration ?? Duration.zero,
      clearError: true,
    );
    await _startCurrentItem();
  }

  void addToQueue(PlayableItem item) {
    if (!item.isPlayable) return;
    final updated = _upsertIntoQueue(item);
    state = state.copyWith(queue: updated);
    if (state.currentIndex == -1 && updated.isNotEmpty) {
      skipToIndex(0);
    }
  }

  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    final updated = List<PlayableItem>.from(state.queue)..removeAt(index);

    if (updated.isEmpty) {
      await clearQueue();
      return;
    }

    if (index == state.currentIndex) {
      final nextIndex = index.clamp(0, updated.length - 1);
      state = state.copyWith(queue: updated, currentIndex: nextIndex);
      await _startCurrentItem();
    } else {
      final adjustedIndex = index < state.currentIndex
          ? state.currentIndex - 1
          : state.currentIndex;
      state = state.copyWith(queue: updated, currentIndex: adjustedIndex);
    }
  }

  /// Reorders an item using Flutter's `onReorderItem` post-removal index.
  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.queue.length) return;
    final targetIndex = newIndex.clamp(0, state.queue.length - 1);

    final updated = List<PlayableItem>.from(state.queue);
    final moved = updated.removeAt(oldIndex);
    updated.insert(targetIndex, moved);

    var current = state.currentIndex;
    if (current == oldIndex) {
      current = targetIndex;
    } else if (oldIndex < current && targetIndex >= current) {
      current -= 1;
    } else if (oldIndex > current && targetIndex <= current) {
      current += 1;
    }

    state = state.copyWith(queue: updated, currentIndex: current);
  }

  Future<void> clearQueue() async {
    try {
      await _engine.stop();
    } catch (_) {}
    if (_disposed) return;
    state = state.copyWith(
      queue: const [],
      currentIndex: -1,
      status: PlaybackStatus.idle,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: Duration.zero,
      activeBackend: ActivePlayerBackend.none,
      clearError: true,
    );
  }

  void toggleShuffle() {
    state = state.copyWith(shuffleEnabled: !state.shuffleEnabled);
  }

  void cycleRepeatMode() {
    state = state.copyWith(repeatMode: state.repeatMode.next);
  }

  void _applyOptimisticLike(String id) {
    final updated = Set<String>.from(state.likedIds);
    if (!updated.add(id)) {
      updated.remove(id);
    }
    state = state.copyWith(likedIds: updated);
  }

  /// Toggles like for [id], persisting to SQLite when the matching item is in
  /// the queue. Prefer [toggleLikeTrack] when a full [Track] is available.
  Future<void> toggleLike(String id) async {
    PlayableItem? matched;
    if (state.currentItem?.id == id) {
      matched = state.currentItem;
    } else {
      for (final item in state.queue) {
        if (item.id == id) {
          matched = item;
          break;
        }
      }
    }

    if (matched != null) {
      await toggleLikeTrack(matched.toTrack());
      return;
    }

    if (!_inMemoryLikes.add(id)) {
      _inMemoryLikes.remove(id);
    }
    _applyOptimisticLike(id);
  }

  Future<void> toggleLikeItem(PlayableItem item) {
    return toggleLikeTrack(item.toTrack());
  }

  Future<void> toggleLikeTrack(Track track) async {
    _inMemoryLikes.remove(track.id);
    _applyOptimisticLike(track.id);
    try {
      await ref.read(libraryControllerProvider.notifier).toggleLikeTrack(track);
    } catch (_) {}
  }

  void _startHistoryForItem(PlayableItem item) {
    if (_disposed) return;
    final notifier = ref.read(libraryControllerProvider.notifier);
    final track = item.toTrack();
    unawaited(
      notifier.recordPlayStart(track, sourceProvider: item.providerType).then((
        historyId,
      ) {
        if (!_disposed && state.currentItem?.id == item.id) {
          _activeHistoryId = historyId;
        }
      }),
    );
  }

  void _finalizeActiveHistory({
    required bool completed,
    required bool skipped,
  }) {
    final historyId = _activeHistoryId;
    _activeHistoryId = null;
    if (historyId == null || _disposed) return;
    final listenedMs = state.position.inMilliseconds;
    final notifier = ref.read(libraryControllerProvider.notifier);
    unawaited(
      notifier.updatePlayOutcome(
        historyId: historyId,
        durationListenedMs: listenedMs,
        completed: completed,
        skipped: skipped,
      ),
    );
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<void> _handleTrackCompleted() async {
    if (_handlingCompletion) return;
    _handlingCompletion = true;
    try {
      _finalizeActiveHistory(completed: true, skipped: false);
      if (state.repeatMode == MuseRepeatMode.one) {
        await seek(Duration.zero);
        await _engine.play();
        if (state.currentItem != null) {
          _startHistoryForItem(state.currentItem!);
        }
        return;
      }

      if (state.hasNext) {
        await skipToNext();
      } else {
        state = state.copyWith(status: PlaybackStatus.completed);
      }
    } finally {
      _handlingCompletion = false;
    }
  }
}

final playerProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);

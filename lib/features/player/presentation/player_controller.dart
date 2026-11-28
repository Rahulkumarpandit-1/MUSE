import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/audius_provider.dart';
import '../../../data/providers/itunes_provider.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../recommendations/presentation/recommendations_controller.dart';
import '../data/audio_engine.dart';
import '../domain/playback_models.dart';

/// Signature for fetching related songs to power MUSE Infinite Queue.
typedef InfiniteQueueFetcher =
    Future<List<PlayableItem>> Function({
      required PlayableItem seed,
      required Set<String> excludeKeys,
    });

/// Platform audio engine injected during `bootstrap()`.
///
/// Defaults to [NoopAudioEngine] so widget and unit tests run safely without
/// native media channels.
final audioEngineProvider = Provider<AudioEngine>((ref) {
  final engine = NoopAudioEngine();
  ref.onDispose(engine.dispose);
  return engine;
});

/// Optional artwork & album enricher using keyless public metadata so
/// streaming songs display clean 1:1 album artwork without watermarks or
/// letterbox black bars.
final squareArtworkEnricherProvider =
    Provider<
      Future<({String? artworkUrl, String? albumTitle, String? genre})>
      Function(PlayableItem)
    >((ref) {
      return (PlayableItem item) async {
        if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
          return (artworkUrl: null, albumTitle: null, genre: null);
        }
        return ITunesProvider(
          httpClient: ref.read(museHttpClientProvider),
        ).lookupSquareArtwork(item.title, item.artist);
      };
    });

/// Optional resolver that upgrades preview clips or metadata tracks to
/// full-length songs when a Music API key is configured.
final previewToYoutubeResolverProvider =
    Provider<Future<PlayableItem?> Function(PlayableItem)>((ref) {
      return (PlayableItem item) async {
        if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
          return null;
        }
        final config = ref.read(museConfigProvider).value ?? const MuseConfig();
        if (item.isYouTube) return null;
        final http = ref.read(museHttpClientProvider);

        if (config.hasYoutubeKey &&
            !YouTubeProvider.isKeyInCooldown(config.youtubeApiKey)) {
          try {
            final yt = YouTubeProvider(
              httpClient: http,
              apiKey: config.youtubeApiKey,
            );
            final ytTrack = await yt.findPlayableMatch(
              '${item.artist} ${item.title} official audio'.trim(),
            );
            if (ytTrack != null && ytTrack.isPlayable) {
              final upgraded = PlayableItem.fromTrack(ytTrack);
              return upgraded.copyWith(
                artworkUrl:
                    (item.artworkUrl != null && item.artworkUrl!.isNotEmpty)
                    ? item.artworkUrl
                    : upgraded.artworkUrl,
                album: (item.album != null && item.album!.isNotEmpty)
                    ? item.album
                    : upgraded.album,
                genres: item.genres.isNotEmpty ? item.genres : upgraded.genres,
              );
            }
          } catch (_) {}
        }

        // Zero-quota fallback: check Audius for a full-length direct MP3 stream.
        try {
          final audius = AudiusProvider(httpClient: http);
          final out = await audius.search(
            SearchQuery(
              text: '${item.title} ${item.artist}'.trim(),
              entityType: SearchEntityType.tracks,
              limitPerProvider: 3,
            ),
          );
          final lowerTitle = item.title.trim().toLowerCase();
          for (final t in out.tracks) {
            if (t.isPlayable &&
                (t.title.toLowerCase().contains(lowerTitle) ||
                    lowerTitle.contains(t.title.toLowerCase()))) {
              return PlayableItem.fromTrack(t);
            }
          }
        } catch (_) {}

        return null;
      };
    });

String _normalizedSongKey(String title, String artist) =>
    '${title.trim().toLowerCase()}::${artist.trim().toLowerCase()}';

/// Fetches related songs when the playback queue approaches its end.
final infiniteQueueFetcherProvider = Provider<InfiniteQueueFetcher>((ref) {
  return ({
    required PlayableItem seed,
    required Set<String> excludeKeys,
  }) async {
    final selected = <PlayableItem>[];
    final seen = Set<String>.from(excludeKeys);

    void tryAdd(PlayableItem candidate) {
      if (!candidate.isPlayable || candidate.isLiveStream) return;
      final norm = _normalizedSongKey(candidate.title, candidate.artist);
      final vid = candidate.youtubeVideoId;
      if (seen.contains(candidate.id) ||
          seen.contains(norm) ||
          (vid != null && vid.isNotEmpty && seen.contains(vid))) {
        return;
      }
      seen
        ..add(candidate.id)
        ..add(norm);
      if (vid != null && vid.isNotEmpty) seen.add(vid);
      selected.add(candidate);
    }

    // 1. Pull locally scored matches from Home + Library first (zero quota).
    try {
      final recs = ref.read(recommendationsProvider);
      for (final ranked in recs.rankedTracks) {
        if (selected.length >= 5) break;
        if (!ranked.track.isPlayable) continue;
        tryAdd(PlayableItem.fromTrack(ranked.track));
      }
    } catch (_) {}

    if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
      return selected.take(5).toList();
    }

    // 2. Fetch fresh similar songs via keyless Audius first (0 YouTube quota),
    // falling back to YouTube only when key is healthy and not in cooldown.
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (selected.length < 4) {
      try {
        final audius = AudiusProvider(
          httpClient: ref.read(museHttpClientProvider),
        );
        final genreSeed = seed.genres.isNotEmpty
            ? seed.genres.first
            : 'Electronic';
        final out = await audius.search(
          SearchQuery(
            text: seed.artist.trim().isNotEmpty ? seed.artist : genreSeed,
            entityType: SearchEntityType.tracks,
            limitPerProvider: 6,
          ),
        );
        for (final track in out.tracks) {
          if (selected.length >= 6) break;
          tryAdd(PlayableItem.fromTrack(track));
        }
      } catch (_) {}
    }

    if (config.hasYoutubeKey &&
        !YouTubeProvider.isKeyInCooldown(config.youtubeApiKey) &&
        selected.length < 3) {
      try {
        final yt = YouTubeProvider(
          httpClient: ref.read(museHttpClientProvider),
          apiKey: config.youtubeApiKey,
        );
        final artistSeed = seed.artist.trim();
        final genreSeed = seed.genres.isNotEmpty ? seed.genres.first : 'Pop';
        final queryText = artistSeed.isNotEmpty
            ? '$artistSeed official audio'
            : '$genreSeed official audio';

        final outcome = await yt.search(
          SearchQuery(
            text: queryText,
            entityType: SearchEntityType.tracks,
            limitPerProvider: 6,
          ),
          skipDurationsLookup: true,
        );
        for (final track in outcome.tracks) {
          if (selected.length >= 6) break;
          tryAdd(PlayableItem.fromTrack(track));
        }
      } catch (_) {
        // Non-fatal: keep any locally matched items gracefully.
      }
    }

    return selected.take(6).toList();
  };
});

/// Central playback and queue state controller for MUSE.
class PlayerNotifier extends Notifier<PlayerState> {
  static const String _diskResolvedCacheKey = 'muse_yt_resolved_cache_v1';

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Random _random = Random();
  final Set<String> _inMemoryLikes = {};
  final Map<String, PlayableItem> _resolvedCache = {};
  final Map<String, Set<String>> _failedVideoIds = {};
  final Set<String> _enrichedArtworkIds = {};
  bool _diskCacheLoaded = false;
  int? _activeHistoryId;
  bool _handlingCompletion = false;
  bool _fetchingInfiniteQueue = false;
  bool _disposed = false;

  AudioEngine get _engine => ref.read(audioEngineProvider);

  @override
  PlayerState build() {
    _disposed = false;
    _cancelSubscriptions();
    final engine = _engine;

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

    final librarySnapshot = ref.read(libraryControllerProvider).value;
    final initialLikes = {
      ...?librarySnapshot?.likedTrackIds,
      ..._inMemoryLikes,
    };

    _subscriptions.add(
      engine.positionStream.listen((position) {
        if (_disposed ||
            state.activeBackend != ActivePlayerBackend.directAudio) {
          return;
        }
        state = state.copyWith(position: position);
      }),
    );

    _subscriptions.add(
      engine.bufferedPositionStream.listen((buffered) {
        if (_disposed ||
            state.activeBackend != ActivePlayerBackend.directAudio) {
          return;
        }
        state = state.copyWith(bufferedPosition: buffered);
      }),
    );

    _subscriptions.add(
      engine.durationStream.listen((duration) {
        if (_disposed ||
            state.activeBackend != ActivePlayerBackend.directAudio) {
          return;
        }
        if (duration != null && duration > Duration.zero) {
          state = state.copyWith(duration: duration);
        }
      }),
    );

    _subscriptions.add(
      engine.playingStream.listen((playing) {
        if (_disposed ||
            state.activeBackend != ActivePlayerBackend.directAudio) {
          return;
        }
        if (state.status == PlaybackStatus.completed && !playing) {
          return;
        }
        state = state.copyWith(
          status: playing ? PlaybackStatus.playing : PlaybackStatus.paused,
        );
      }),
    );

    _subscriptions.add(
      engine.processingStateStream.listen((procState) {
        if (_disposed ||
            state.activeBackend != ActivePlayerBackend.directAudio) {
          return;
        }
        switch (procState) {
          case EngineProcessingState.loading:
            state = state.copyWith(status: PlaybackStatus.loading);
          case EngineProcessingState.buffering:
            state = state.copyWith(status: PlaybackStatus.buffering);
          case EngineProcessingState.completed:
            unawaited(_handleTrackCompleted());
          case EngineProcessingState.idle:
            if (state.status != PlaybackStatus.paused) {
              state = state.copyWith(status: PlaybackStatus.idle);
            }
          case EngineProcessingState.ready:
            break;
        }
      }),
    );

    _subscriptions.add(
      engine.errorStream.listen((message) {
        if (_disposed ||
            state.activeBackend != ActivePlayerBackend.directAudio) {
          return;
        }
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage: message,
        );
      }),
    );

    engine.onSkipNext = () async {
      if (!_disposed) await skipToNext();
    };
    engine.onSkipPrevious = () async {
      if (!_disposed) await skipToPrevious();
    };

    ref.onDispose(() {
      _disposed = true;
      engine.onSkipNext = null;
      engine.onSkipPrevious = null;
      _cancelSubscriptions();
    });

    return PlayerState(likedIds: initialLikes);
  }

  void _cancelSubscriptions() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
  }

  /// Plays a single [item], optionally replacing the queue with [queue].
  Future<void> playItem(PlayableItem item, {List<PlayableItem>? queue}) async {
    var effectiveItem = _substituteDownloadedIfPresent(item);
    final rawQueue = queue != null && queue.isNotEmpty
        ? queue.where((e) => e.isPlayable).toList()
        : _upsertIntoQueue(effectiveItem);
    final safeQueue = [
      for (final e in rawQueue)
        e.id == item.id ? effectiveItem : _substituteDownloadedIfPresent(e),
    ];

    if (effectiveItem.isPreviewClip && !effectiveItem.isYouTube) {
      await _ensureDiskCacheLoaded();
      final normKey = _normalizedSongKey(
        effectiveItem.title,
        effectiveItem.artist,
      );
      final cached =
          _resolvedCache[effectiveItem.id] ?? _resolvedCache[normKey];
      if (cached != null) {
        effectiveItem = _mergeItemMetadata(cached, effectiveItem);
      } else {
        // Surface immediate loading state cleanly while upgrading.
        state = state.copyWith(
          status: PlaybackStatus.loading,
          clearError: true,
        );
        final upgraded = await ref.read(previewToYoutubeResolverProvider)(
          effectiveItem,
        );
        if (_disposed) return;
        if (upgraded != null) {
          effectiveItem = upgraded;
          _rememberResolved(item, upgraded);
        } else if (!effectiveItem.hasDirectAudioUri &&
            (ref.read(museConfigProvider).value?.hasYoutubeKey ?? false) &&
            !Platform.environment.containsKey('FLUTTER_TEST')) {
          state = state.copyWith(
            status: PlaybackStatus.error,
            errorMessage:
                'Full song stream unavailable for "${effectiveItem.title}" right now.',
          );
          return;
        }
      }
    }

    if (!effectiveItem.isPlayable) {
      state = state.copyWith(
        errorMessage:
            '"${effectiveItem.title}" has metadata only — no playable audio source.',
      );
      return;
    }

    final targetQueue = [
      for (final e in safeQueue)
        if (e.id == item.id) effectiveItem else e,
    ];
    final index = targetQueue.indexWhere((e) => e.id == effectiveItem.id);
    final safeIndex = index >= 0 ? index : 0;

    state = state.copyWith(
      queue: targetQueue,
      currentIndex: safeIndex,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: effectiveItem.duration ?? Duration.zero,
      clearError: true,
    );

    await _startCurrentItem();
  }

  PlayableItem _substituteDownloadedIfPresent(PlayableItem item) {
    try {
      final rec = ref.read(downloadControllerProvider).recordFor(item.id);
      if (rec != null) {
        return PlayableItem.fromTrack(rec.toTrack());
      }
    } catch (_) {}
    return item;
  }

  /// Shuffles from [candidates] (plus current library likes/history) to start
  /// music immediately when the listener isn't sure what to pick first.
  Future<bool> playSomething(List<Track> candidates) async {
    final playable = candidates.where((t) => t.isPlayable).toList();
    if (playable.isEmpty) return false;
    final shuffled = List<Track>.from(playable)..shuffle(_random);
    final queue = shuffled.take(15).map(PlayableItem.fromTrack).toList();
    await playQueue(queue, startIndex: 0);
    return true;
  }

  /// Attempts to upgrade the currently playing preview clip to a full song.
  Future<bool> upgradeCurrentToYoutube() async {
    final current = state.currentItem;
    if (current == null || !current.isPreviewClip || current.isYouTube) {
      return false;
    }
    final upgraded = await ref.read(previewToYoutubeResolverProvider)(current);
    if (_disposed || upgraded == null || !upgraded.isPlayable) return false;

    final updatedQueue = [
      for (int i = 0; i < state.queue.length; i++)
        if (i == state.currentIndex) upgraded else state.queue[i],
    ];
    state = state.copyWith(
      queue: updatedQueue,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: upgraded.duration ?? Duration.zero,
      clearError: true,
    );
    await _startCurrentItem();
    return true;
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
    var item = state.currentItem;
    if (item == null) return;

    final wasSkippedEarly =
        !item.isLiveStream &&
        state.duration > Duration.zero &&
        state.position.inMilliseconds < (state.duration.inMilliseconds * 0.85);
    _finalizeActiveHistory(completed: false, skipped: wasSkippedEarly);

    // Upgrade preview tracks (e.g. when skipping in chart/album queues) using
    // memory + disk cache first for instant transitions.
    if (item.isPreviewClip && !item.isYouTube) {
      await _ensureDiskCacheLoaded();
      final normKey = _normalizedSongKey(item.title, item.artist);
      final cached = _resolvedCache[item.id] ?? _resolvedCache[normKey];
      PlayableItem? upgraded = cached != null
          ? _mergeItemMetadata(cached, item)
          : null;
      if (upgraded == null) {
        state = state.copyWith(status: PlaybackStatus.loading);
        upgraded = await ref.read(previewToYoutubeResolverProvider)(item);
        if (_disposed) return;
        if (upgraded != null) {
          _rememberResolved(item, upgraded);
        }
      }
      if (upgraded != null) {
        final originalId = item.id;
        item = upgraded;
        final updatedQueue = [
          for (int i = 0; i < state.queue.length; i++)
            if (i == state.currentIndex || state.queue[i].id == originalId)
              upgraded
            else
              state.queue[i],
        ];
        state = state.copyWith(
          queue: updatedQueue,
          duration: upgraded.duration ?? state.duration,
        );
      } else if (!item.hasDirectAudioUri &&
          (ref.read(museConfigProvider).value?.hasYoutubeKey ?? false) &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage:
              'Full song stream unavailable for "${item.title}". Skipping…',
        );
        return;
      }
    }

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
      unawaited(_enrichActiveArtwork(item));
      unawaited(_prefetchUpcomingPreviewTrack());
      unawaited(_maybePrefetchInfiniteQueue());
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
            'No live stream URL available for "${item.title}". Try searching Songs, Radio, or Local files.',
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
      unawaited(_prefetchUpcomingPreviewTrack());
      unawaited(_maybePrefetchInfiniteQueue());
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage: 'Unable to play "${item.title}".',
      );
    }
  }

  /// Only warms disk cache silently without firing automatic background YouTube
  /// searches so the daily 10k API quota stays reserved for user actions.
  Future<void> _prefetchUpcomingPreviewTrack() async {
    if (_disposed) return;
    await _ensureDiskCacheLoaded();
  }

  /// Preloads local cache entries cleanly without burning YouTube search quota.
  Future<void> prefetchTracks(List<Track> tracks) async {
    if (_disposed || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    await _ensureDiskCacheLoaded();
  }

  /// Retries an alternative embeddable upload when a stream fails or blocks
  /// embedded playback in the WebView.
  Future<bool> fallbackCurrentYoutubeTrack({
    required String failedVideoId,
  }) async {
    final current = state.currentItem;
    if (_disposed || current == null || !current.isYouTube) return false;

    final normKey = _normalizedSongKey(current.title, current.artist);
    final excluded = _failedVideoIds.putIfAbsent(normKey, () => <String>{});
    excluded.add(failedVideoId);

    // Avoid rapid cycling loops on a single track (max 1 automatic alternate).
    if (excluded.length > 1) {
      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage:
            'Playback blocked for "${current.title}". Skip to next or try another track.',
      );
      return false;
    }

    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (!config.hasYoutubeKey) {
      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage: 'Unable to stream "${current.title}" in embedded player.',
      );
      return false;
    }

    try {
      final yt = YouTubeProvider(
        httpClient: ref.read(museHttpClientProvider),
        apiKey: config.youtubeApiKey,
      );
      final altTrack = await yt.findPlayableMatch(
        '${current.artist} ${current.title} lyric audio'.trim(),
        excludeVideoIds: excluded,
      );
      if (_disposed || altTrack == null || !altTrack.isPlayable) {
        if (!_disposed) {
          state = state.copyWith(
            status: PlaybackStatus.error,
            errorMessage:
                'Stream unavailable for "${current.title}". Try skipping to the next song.',
          );
        }
        return false;
      }
      final altItem = _mergeItemMetadata(
        PlayableItem.fromTrack(altTrack),
        current,
      );
      final updatedQueue = [
        for (int i = 0; i < state.queue.length; i++)
          if (i == state.currentIndex) altItem else state.queue[i],
      ];
      _rememberResolved(current, altItem);
      state = state.copyWith(
        queue: updatedQueue,
        position: Duration.zero,
        status: PlaybackStatus.playing,
        clearError: true,
      );
      return true;
    } catch (_) {
      if (!_disposed) {
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Unable to load stream for "${current.title}".',
        );
      }
      return false;
    }
  }

  void reportPlaybackError(String message) {
    if (_disposed) return;
    state = state.copyWith(status: PlaybackStatus.error, errorMessage: message);
  }

  PlayableItem _mergeItemMetadata(
    PlayableItem upgraded,
    PlayableItem fallbackMeta,
  ) {
    return upgraded.copyWith(
      artworkUrl:
          (fallbackMeta.artworkUrl != null &&
              fallbackMeta.artworkUrl!.isNotEmpty)
          ? fallbackMeta.artworkUrl
          : upgraded.artworkUrl,
      album: (fallbackMeta.album != null && fallbackMeta.album!.isNotEmpty)
          ? fallbackMeta.album
          : upgraded.album,
      genres: fallbackMeta.genres.isNotEmpty
          ? fallbackMeta.genres
          : upgraded.genres,
    );
  }

  void _rememberResolved(PlayableItem original, PlayableItem upgraded) {
    final normKey = _normalizedSongKey(original.title, original.artist);
    _resolvedCache[original.id] = upgraded;
    _resolvedCache[normKey] = upgraded;
    unawaited(_persistDiskCacheEntry(normKey, upgraded));
  }

  Future<void> _ensureDiskCacheLoaded() async {
    if (_diskCacheLoaded) return;
    _diskCacheLoaded = true;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_diskResolvedCacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        final v = entry.value;
        if (v is! Map<String, dynamic>) continue;
        final vid = (v['vid'] as String?) ?? '';
        if (vid.isEmpty) continue;
        _resolvedCache.putIfAbsent(
          entry.key,
          () => PlayableItem(
            id: 'yt_vid_$vid',
            title: (v['title'] as String?) ?? '',
            artist: (v['artist'] as String?) ?? '',
            providerType: MusicProviderType.youtube,
            availability: PlaybackAvailability.embeddedPlayer,
            accentColor: MusicProviderType.youtube.accentColor,
            artworkUrl: v['art'] as String?,
            youtubeVideoId: vid,
            externalUrl: 'https://www.youtube.com/watch?v=$vid',
            supportsBackgroundPlayback: false,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _persistDiskCacheEntry(String normKey, PlayableItem item) async {
    if (Platform.environment.containsKey('FLUTTER_TEST') || !item.isYouTube) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_diskResolvedCacheKey);
      final map = raw != null && raw.isNotEmpty
          ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
          : <String, dynamic>{};
      if (map.length > 150) {
        map.remove(map.keys.first);
      }
      map[normKey] = {
        'vid': item.youtubeVideoId,
        'title': item.title,
        'artist': item.artist,
        if (item.artworkUrl != null) 'art': item.artworkUrl,
      };
      await prefs.setString(_diskResolvedCacheKey, jsonEncode(map));
    } catch (_) {}
  }

  /// Replaces 4:3 letterboxed or watermarked thumbnails on active songs with
  /// crisp 1:1 studio album cover art without blocking playback.
  Future<void> _enrichActiveArtwork(PlayableItem item) async {
    if (_disposed ||
        item.isLiveStream ||
        item.providerType == MusicProviderType.local ||
        !_enrichedArtworkIds.add(item.id)) {
      return;
    }
    try {
      final meta = await ref.read(squareArtworkEnricherProvider)(item);
      if (_disposed) return;
      final newArt = meta.artworkUrl;
      final newAlbum = meta.albumTitle;
      if ((newArt == null || newArt.isEmpty) &&
          (newAlbum == null || newAlbum.isEmpty)) {
        return;
      }

      final current = state.currentItem;
      if (current == null || current.id != item.id) return;
      final updatedItem = current.copyWith(
        artworkUrl: (newArt != null && newArt.isNotEmpty) ? newArt : null,
        album: (current.album == null || current.album!.isEmpty)
            ? newAlbum
            : null,
        genres: current.genres.isEmpty && meta.genre != null
            ? [meta.genre!]
            : null,
      );
      final updatedQueue = [
        for (int i = 0; i < state.queue.length; i++)
          if (i == state.currentIndex) updatedItem else state.queue[i],
      ];
      state = state.copyWith(queue: updatedQueue);
    } catch (_) {}
  }

  /// Synchronizes playback telemetry emitted by the embedded song player
  /// so the glass seekbar, mini-player progress, and lyrics stay in sync.
  void updateExternalPlayback({
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
  }) {
    if (_disposed ||
        state.activeBackend != ActivePlayerBackend.youtubeEmbedded) {
      return;
    }
    state = state.copyWith(
      status: status ?? state.status,
      position: position ?? state.position,
      duration: (duration != null && duration > Duration.zero)
          ? duration
          : state.duration,
    );
  }

  /// Called by the embedded song player when the active track finishes.
  Future<void> onExternalPlaybackEnded() async {
    if (_disposed ||
        state.activeBackend != ActivePlayerBackend.youtubeEmbedded) {
      return;
    }
    await _handleTrackCompleted();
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
    state = state.copyWith(
      position: target,
      externalSeekRevision:
          state.activeBackend == ActivePlayerBackend.youtubeEmbedded
          ? state.externalSeekRevision + 1
          : state.externalSeekRevision,
    );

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

    int? nextIndex;
    if (state.shuffleEnabled && state.queue.length > 1) {
      int candidate;
      do {
        candidate = _random.nextInt(state.queue.length);
      } while (candidate == state.currentIndex);
      nextIndex = candidate;
    } else if (state.currentIndex + 1 < state.queue.length) {
      nextIndex = state.currentIndex + 1;
    } else if (state.repeatMode == MuseRepeatMode.all) {
      nextIndex = 0;
    } else if (state.infiniteQueueEnabled &&
        !(state.currentItem?.isLiveStream ?? false)) {
      final previousLength = state.queue.length;
      final appended = await _fetchAndAppendInfiniteQueue();
      if (!_disposed && appended > 0 && previousLength < state.queue.length) {
        nextIndex = previousLength;
      }
    }

    if (nextIndex == null) return;
    await skipToIndex(nextIndex);
  }

  Future<void> skipToPrevious() async {
    if (state.queue.isEmpty) return;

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

  /// Inserts [item] directly after the currently playing track so it plays next.
  void playNext(PlayableItem item) {
    if (!item.isPlayable) return;
    if (state.queue.isEmpty || state.currentIndex < 0) {
      unawaited(playItem(item));
      return;
    }
    final cleaned = [
      for (final q in state.queue)
        if (q.id != item.id) q,
    ];
    final currentId = state.currentItem?.id;
    var activeIdx = cleaned.indexWhere((e) => e.id == currentId);
    if (activeIdx < 0) activeIdx = 0;
    cleaned.insert(activeIdx + 1, item);
    state = state.copyWith(queue: cleaned, currentIndex: activeIdx);
  }

  /// Shuffles all tracks after the currently playing song without interrupting
  /// active audio.
  void shuffleQueue() {
    if (state.queue.length <= 2) return;
    final activeIdx = state.currentIndex.clamp(0, state.queue.length - 1);
    final beforeAndCurrent = state.queue.sublist(0, activeIdx + 1);
    final upcoming = state.queue.sublist(activeIdx + 1)..shuffle(_random);
    state = state.copyWith(queue: [...beforeAndCurrent, ...upcoming]);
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
      isLoadingInfiniteQueue: false,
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

  /// Toggles MUSE Infinite Queue (`∞ Autoplay`) and immediately prefetches
  /// related songs if already near the end of the queue.
  void toggleInfiniteQueue() {
    final next = !state.infiniteQueueEnabled;
    state = state.copyWith(infiniteQueueEnabled: next);
    if (next) {
      unawaited(_maybePrefetchInfiniteQueue());
    }
  }

  Set<String> _buildQueueExcludeKeys() {
    final keys = <String>{};
    for (final q in state.queue) {
      keys.add(q.id);
      keys.add(_normalizedSongKey(q.title, q.artist));
      if (q.youtubeVideoId != null && q.youtubeVideoId!.isNotEmpty) {
        keys.add(q.youtubeVideoId!);
      }
    }
    return keys;
  }

  Future<void> _maybePrefetchInfiniteQueue() async {
    if (_disposed ||
        !state.infiniteQueueEnabled ||
        state.repeatMode != MuseRepeatMode.off ||
        state.queue.isEmpty) {
      return;
    }
    final remaining = (state.queue.length - 1) - state.currentIndex;
    if (remaining > 1) return;
    await _fetchAndAppendInfiniteQueue();
  }

  Future<int> _fetchAndAppendInfiniteQueue() async {
    final seed = state.currentItem;
    if (_disposed ||
        seed == null ||
        seed.isLiveStream ||
        !state.infiniteQueueEnabled ||
        _fetchingInfiniteQueue) {
      return 0;
    }

    _fetchingInfiniteQueue = true;
    if (!_disposed) {
      state = state.copyWith(isLoadingInfiniteQueue: true);
    }

    try {
      final excludeKeys = _buildQueueExcludeKeys();
      final fetched = await ref.read(infiniteQueueFetcherProvider)(
        seed: seed,
        excludeKeys: excludeKeys,
      );
      if (_disposed || fetched.isEmpty) return 0;

      // Re-check against latest queue in case user reordered or added items.
      final freshKeys = _buildQueueExcludeKeys();
      final toAppend = <PlayableItem>[];
      for (final item in fetched) {
        if (!item.isPlayable || item.isLiveStream) continue;
        final norm = _normalizedSongKey(item.title, item.artist);
        final vid = item.youtubeVideoId;
        if (freshKeys.contains(item.id) ||
            freshKeys.contains(norm) ||
            (vid != null && vid.isNotEmpty && freshKeys.contains(vid))) {
          continue;
        }
        freshKeys
          ..add(item.id)
          ..add(norm);
        if (vid != null && vid.isNotEmpty) freshKeys.add(vid);
        toAppend.add(item);
      }

      if (toAppend.isEmpty) return 0;
      state = state.copyWith(queue: [...state.queue, ...toAppend]);
      return toAppend.length;
    } catch (_) {
      return 0;
    } finally {
      _fetchingInfiniteQueue = false;
      if (!_disposed) {
        state = state.copyWith(isLoadingInfiniteQueue: false);
      }
    }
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
        if (state.activeBackend == ActivePlayerBackend.directAudio) {
          await _engine.play();
        } else if (state.activeBackend == ActivePlayerBackend.youtubeEmbedded) {
          state = state.copyWith(status: PlaybackStatus.playing);
        }
        if (state.currentItem != null) {
          _startHistoryForItem(state.currentItem!);
        }
        return;
      }

      if (state.hasNext) {
        await skipToNext();
      } else if (state.infiniteQueueEnabled &&
          !(state.currentItem?.isLiveStream ?? false)) {
        final previousLength = state.queue.length;
        final appended = await _fetchAndAppendInfiniteQueue();
        if (!_disposed && appended > 0 && previousLength < state.queue.length) {
          await skipToIndex(previousLength);
        } else {
          state = state.copyWith(status: PlaybackStatus.completed);
        }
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

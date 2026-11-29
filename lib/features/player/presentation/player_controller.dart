import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/app_config.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../data/providers/youtube_stream_resolver.dart';
import '../../../shared/state/app_providers.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../recommendations/presentation/recommendations_controller.dart';
import '../../settings/presentation/settings_controller.dart';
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

/// Optional artwork & album metadata enricher hook.
final squareArtworkEnricherProvider =
    Provider<
      Future<({String? artworkUrl, String? albumTitle, String? genre})>
      Function(PlayableItem)
    >((ref) {
      return (PlayableItem item) async {
        if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
          return (artworkUrl: null, albumTitle: null, genre: null);
        }
        final curArt = (item.artworkUrl ?? '').toLowerCase();
        final isAlreadyCrisp =
            (curArt.contains('lh3.googleusercontent.com') &&
                (curArt.contains('w544') ||
                    curArt.contains('w720') ||
                    curArt.contains('w800'))) ||
            curArt.contains('600x600') ||
            curArt.contains('maxresdefault');
        if (isAlreadyCrisp) {
          return (artworkUrl: null, albumTitle: null, genre: null);
        }

        // 1. Try YouTube Music (`WEB_REMIX`) for official 1:1 =w720-h720 art.
        try {
          final resolver = ref.read(youtubeStreamResolverServiceProvider);
          final query = '${item.artist} ${item.title}'.trim();
          if (query.isNotEmpty) {
            final hits = await resolver
                .searchVideos(query, limit: 3)
                .timeout(const Duration(seconds: 4));
            final cleanTitle = item.title.toLowerCase().split('(').first.trim();
            for (final hit in hits) {
              final matchesVid =
                  item.youtubeVideoId != null &&
                  hit.videoId == item.youtubeVideoId;
              final matchesTitle =
                  cleanTitle.isNotEmpty &&
                  hit.title.toLowerCase().contains(cleanTitle);
              if ((matchesVid || matchesTitle) &&
                  hit.thumbnailUrl.contains('lh3.googleusercontent.com')) {
                return (
                  artworkUrl: hit.thumbnailUrl,
                  albumTitle: null,
                  genre: null,
                );
              }
            }
          }
        } catch (_) {}

        // 2. Fallback to iTunes Search API for crisp 600x600 1:1 studio art.
        try {
          final term = '${item.artist} ${item.title}'.trim();
          if (term.isNotEmpty) {
            final http = ref.read(museHttpClientProvider);
            final json = await http
                .getJsonMap(
                  Uri.https('itunes.apple.com', '/search', {
                    'term': term,
                    'media': 'music',
                    'entity': 'song',
                    'limit': '3',
                  }),
                  providerName: 'iTunes Artwork',
                  cacheTtl: const Duration(hours: 6),
                )
                .timeout(const Duration(seconds: 4));
            final results = json['results'];
            if (results is List && results.isNotEmpty) {
              final first = results.first;
              if (first is Map<String, dynamic>) {
                final raw100 = (first['artworkUrl100'] as String?)?.trim();
                final hdArt = raw100?.replaceAll('100x100bb', '600x600bb');
                final album = (first['collectionName'] as String?)?.trim();
                final genre = (first['primaryGenreName'] as String?)?.trim();
                if (hdArt != null && hdArt.isNotEmpty) {
                  return (artworkUrl: hdArt, albumTitle: album, genre: genre);
                }
              }
            }
          }
        } catch (_) {}

        return (artworkUrl: null, albumTitle: null, genre: null);
      };
    });

/// Shared resolver service caching resolved YouTube audio CDN URLs in memory.
final youtubeStreamResolverServiceProvider = Provider<YouTubeStreamResolver>((
  ref,
) {
  final service = YouTubeStreamResolver();
  ref.onDispose(service.dispose);
  return service;
});

/// Signature for resolving a YouTube video ID to a playable direct audio URL.
typedef YouTubeAudioResolver =
    Future<ResolvedStream?> Function(
      String videoId, {
      bool retryAlternativeClients,
    });

/// Resolves YouTube tracks to direct audio streams so `just_audio` /
/// `AudioService` can play full tracks in the background with OS controls.
///
/// Disabled by default in headless widget/unit tests unless overridden.
final youtubeStreamResolverProvider = Provider<YouTubeAudioResolver>((ref) {
  if (kIsWeb || Platform.environment.containsKey('FLUTTER_TEST')) {
    return (_, {bool retryAlternativeClients = false}) async => null;
  }
  final service = ref.read(youtubeStreamResolverServiceProvider);
  return (videoId, {bool retryAlternativeClients = false}) => service.resolve(
    videoId,
    retryAlternativeClients: retryAlternativeClients,
  );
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

        return null;
      };
    });

String _normalizedSongKey(String title, String artist) =>
    '${title.trim().toLowerCase()}::${artist.trim().toLowerCase()}';

bool _isRemixOrCloneVariant(String title, PlayableItem seed) {
  final seedLower = seed.title.toLowerCase();
  final seedHasRemix = seedLower.contains('remix') || seedLower.contains('mix');
  if (seedHasRemix) return false;
  final lower = title.toLowerCase();
  const junkTokens = [
    'remix',
    'slowed',
    'reverb',
    'nightcore',
    'sped up',
    'speed up',
    '8d',
    'bass boosted',
    'karaoke',
    'instrumental',
    'mashup',
    'cover by',
  ];
  return junkTokens.any(lower.contains);
}

bool _matchesSeedArtist(String candidateArtist, String seedArtist) {
  final c = candidateArtist.trim().toLowerCase();
  final s = seedArtist.trim().toLowerCase();
  if (c.isEmpty || s.isEmpty) return false;
  return c == s || c.contains(s) || s.contains(c);
}

/// Fetches a vibe-matched, collaborative-filtering radio queue using YouTube
/// Music's real "Up Next" graph (`RDAMVM`), strict official-artist verification,
/// skip penalties, and Spotify-style diversity + exploration spacing.
final infiniteQueueFetcherProvider = Provider<InfiniteQueueFetcher>((ref) {
  return ({
    required PlayableItem seed,
    required Set<String> excludeKeys,
  }) async {
    final rng = Random();
    final seen = Set<String>.from(excludeKeys);
    final rawArtist = seed.artist
        .split(
          RegExp(r'\s+(?:ft\.?|feat\.?|featuring)\s+', caseSensitive: false),
        )
        .first
        .split(',')
        .first
        .trim();

    final isTestEnv =
        kIsWeb || Platform.environment.containsKey('FLUTTER_TEST');
    final resolver = ref.read(youtubeStreamResolverServiceProvider);
    final langPref = ref.read(settingsPreferencesProvider).preferredLanguage;
    final countryCode = langPref == MuseMusicLanguagePref.hindi ? 'IN' : 'US';
    final library =
        ref.read(libraryControllerProvider).value ?? const LibrarySnapshot();
    final skippedIds = library.history
        .where((e) => e.skipped)
        .map((e) => e.track.id)
        .toSet();
    final skippedArtists = library.history
        .where((e) => e.skipped)
        .map((e) => e.track.artistName.trim().toLowerCase())
        .toSet();
    final likedArtists = library.likedTracks
        .map((e) => e.track.artistName.trim().toLowerCase())
        .toSet();

    // Detect session vibe keywords (Lo-Fi, Chill, EDM, Acoustic, Hindi, etc.)
    // dynamically from the seed track itself — never from hardcoded artist names.
    final seedText =
        '${seed.title.toLowerCase()} ${seed.artist.toLowerCase()} ${seed.genres.join(' ').toLowerCase()}';
    final isLofiVibe =
        seedText.contains('lofi') ||
        seedText.contains('lo-fi') ||
        seedText.contains('chill') ||
        seedText.contains('study') ||
        seedText.contains('ambient') ||
        seedText.contains('sleep');
    final isElectroVibe =
        seedText.contains('electro') ||
        seedText.contains('edm') ||
        seedText.contains('house') ||
        seedText.contains('synth') ||
        seedText.contains('techno') ||
        seedText.contains('trance') ||
        seedText.contains('dance');

    final scoredCandidates = <({PlayableItem item, double score})>[];

    void collect(PlayableItem candidate, {required double baseScore}) {
      if (!candidate.isPlayable || candidate.isLiveStream) return;
      if (_isRemixOrCloneVariant(candidate.title, seed)) return;
      if (skippedIds.contains(candidate.id)) return;
      if (YouTubeStreamResolver.isNonSongOrClipSpam(
        candidate.title,
        candidate.artist,
        duration: candidate.duration,
      )) {
        return;
      }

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

      var score = baseScore;
      final candArtistLower = candidate.artist.trim().toLowerCase();
      final candText =
          '${candidate.title.toLowerCase()} $candArtistLower ${candidate.genres.join(' ').toLowerCase()}';

      if (skippedArtists.contains(candArtistLower)) score -= 2.5;
      if (likedArtists.contains(candArtistLower)) score += 1.2;
      if (_matchesSeedArtist(candidate.artist, rawArtist)) {
        // Keep ~1-2 tracks from seed artist in the batch, not a wall of repeats.
        score += 0.6;
      }
      if (isLofiVibe &&
          (candText.contains('lofi') ||
              candText.contains('lo-fi') ||
              candText.contains('chill') ||
              candText.contains('ambient') ||
              candText.contains('beats'))) {
        score += 1.8;
      }
      if (isElectroVibe &&
          (candText.contains('electro') ||
              candText.contains('edm') ||
              candText.contains('house') ||
              candText.contains('synth') ||
              candText.contains('remix'))) {
        score += 1.4;
      }
      // Gentle exploration tie-breaker so successive fetches vary naturally.
      score += rng.nextDouble() * 0.45;
      scoredCandidates.add((item: candidate, score: score));
    }

    PlayableItem itemFromFallback(
      FallbackYouTubeVideo v, {
      List<String> inheritedGenres = const [],
    }) {
      return PlayableItem(
        id: 'yt_vid_${v.videoId}',
        title: v.title,
        artist: v.author,
        providerType: MusicProviderType.youtube,
        availability: PlaybackAvailability.embeddedPlayer,
        accentColor: MusicProviderType.youtube.accentColor,
        duration: v.duration,
        artworkUrl: v.thumbnailUrl,
        youtubeVideoId: v.videoId,
        externalUrl: 'https://www.youtube.com/watch?v=${v.videoId}',
        genres: inheritedGenres.isNotEmpty ? inheritedGenres : seed.genres,
        supportsBackgroundPlayback: false,
      );
    }

    if (!isTestEnv) {
      // Stage 1: Anchor onto a YouTube Music videoId even when started from
      // local audio / another provider.
      var seedVideoId = seed.youtubeVideoId;
      if (seedVideoId == null || seedVideoId.isEmpty) {
        try {
          final anchor = await resolver.searchVideos(
            '${seed.artist} ${seed.title}'.trim(),
            limit: 3,
          );
          if (anchor.isNotEmpty) {
            seedVideoId = anchor.first.videoId;
          }
        } catch (_) {}
      }

      // Stage 2: Real YouTube Music "Up Next" collaborative-filtering Radio!
      if (seedVideoId != null && seedVideoId.isNotEmpty) {
        try {
          final radioHits = await resolver.fetchUpNextRadio(
            seedVideoId,
            limit: 35,
            countryCode: countryCode,
            preferVerifiedArtists: true,
          );
          for (int i = 0; i < radioHits.length; i++) {
            final rankScore = 4.0 - (i * 0.06);
            collect(itemFromFallback(radioHits[i]), baseScore: rankScore);
          }
        } catch (_) {}
      }

      // Stage 3: Vibe-matched fallback expansion via YouTube Music verified
      // songs (zero API key needed) if Radio returned fewer than 10 new tracks.
      if (scoredCandidates.length < 10) {
        final genreToken = seed.genres.isNotEmpty ? seed.genres.first : '';
        final fallbackQuery = isLofiVibe
            ? '$rawArtist lofi chill beats'
            : isElectroVibe
            ? '$rawArtist electronic dance music'
            : '$rawArtist $genreToken'.trim();
        if (fallbackQuery.isNotEmpty) {
          try {
            final musicHits = await resolver.searchVideos(
              fallbackQuery,
              limit: 20,
            );
            final verifiedHits = musicHits.where((v) => v.isVerifiedArtist);
            final useHits = verifiedHits.isNotEmpty ? verifiedHits : musicHits;
            for (final hit in useHits) {
              collect(itemFromFallback(hit), baseScore: 2.2);
            }
          } catch (_) {}
        }
      }
    }

    // Stage 4: Offline / FLUTTER_TEST local fallback ONLY when live radio is
    // unavailable (never dumps unrelated Home songs over live Radio).
    if (scoredCandidates.isEmpty) {
      try {
        final recs = ref.read(recommendationsProvider);
        for (final ranked in recs.rankedTracks) {
          if (!ranked.track.isPlayable) continue;
          collect(PlayableItem.fromTrack(ranked.track), baseScore: 1.0);
        }
      } catch (_) {}
    }

    if (scoredCandidates.isEmpty) return const [];

    scoredCandidates.sort((a, b) => b.score.compareTo(a.score));

    // Spotify-style spacing: enforce artist diversity so consecutive tracks are
    // never by the same artist when multiple artists exist, capping repeats.
    final result = <PlayableItem>[];
    final artistCounts = <String, int>{};
    final pool = List<({PlayableItem item, double score})>.from(
      scoredCandidates,
    );

    while (result.length < 15 && pool.isNotEmpty) {
      int chosenIdx = -1;
      final lastArtist = result.isNotEmpty
          ? result.last.artist.trim().toLowerCase()
          : '';
      final prevArtist = result.length >= 2
          ? result[result.length - 2].artist.trim().toLowerCase()
          : '';

      for (int i = 0; i < pool.length; i++) {
        final cand = pool[i].item;
        final aKey = cand.artist.trim().toLowerCase();
        if ((artistCounts[aKey] ?? 0) >= 3) continue;
        if (aKey.isNotEmpty && (aKey == lastArtist || aKey == prevArtist)) {
          continue;
        }
        chosenIdx = i;
        break;
      }

      chosenIdx = chosenIdx >= 0 ? chosenIdx : 0;
      final picked = pool.removeAt(chosenIdx).item;
      final aKey = picked.artist.trim().toLowerCase();
      artistCounts[aKey] = (artistCounts[aKey] ?? 0) + 1;
      result.add(picked);
    }

    return result;
  };
});

/// Central playback and queue state controller for MUSE.
class PlayerNotifier extends Notifier<PlayerState> {
  static const String _diskResolvedCacheKey = 'muse_yt_resolved_cache_v1';
  static const String _lastSessionKey = 'muse_last_session_v1';

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Random _random = Random();
  final Set<String> _inMemoryLikes = {};
  final Map<String, PlayableItem> _resolvedCache = {};
  final Map<String, Set<String>> _failedVideoIds = {};
  final Set<String> _asyncRecoveryTried = {};
  final Set<String> _enrichedArtworkIds = {};
  bool _diskCacheLoaded = false;
  int? _activeHistoryId;
  int _userQueuedCount = 0;
  int _lastNotifSyncedSec = -1;
  int _playRequestSeq = 0;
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
        final item = state.currentItem;
        final vid = item?.youtubeVideoId;
        if (item != null &&
            item.providerType == MusicProviderType.youtube &&
            vid != null &&
            vid.isNotEmpty &&
            _asyncRecoveryTried.add('${item.id}::$vid')) {
          unawaited(_recoverDirectYoutubeStream(item, vid));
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
    engine.onPlayRequested = () async {
      if (!_disposed && !state.isPlaying) await togglePlayPause();
    };
    engine.onPauseRequested = () async {
      if (!_disposed && state.isPlaying) await togglePlayPause();
    };
    engine.onSeekRequested = (position) async {
      if (!_disposed) await seek(position);
    };

    ref.onDispose(() {
      _disposed = true;
      engine.onSkipNext = null;
      engine.onSkipPrevious = null;
      engine.onPlayRequested = null;
      engine.onPauseRequested = null;
      engine.onSeekRequested = null;
      _cancelSubscriptions();
    });

    if (kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST')) {
      Future.microtask(_restoreLastSession);
    }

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
    if (queue != null && queue.isNotEmpty) {
      _userQueuedCount = 0;
    }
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
        // Surface immediate loading state cleanly while resolving full song.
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
        } else if (!Platform.environment.containsKey('FLUTTER_TEST')) {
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

    _userQueuedCount = 0;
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

  PlayableItem _replaceActiveQueueItem(
    PlayableItem replacement,
    String matchId,
  ) {
    final updatedQueue = [
      for (int i = 0; i < state.queue.length; i++)
        if (i == state.currentIndex || state.queue[i].id == matchId)
          replacement
        else
          state.queue[i],
    ];
    state = state.copyWith(
      queue: updatedQueue,
      duration: replacement.duration ?? state.duration,
    );
    return replacement;
  }

  PlayableItem _toEmbeddedFallback(PlayableItem ytItem) {
    return PlayableItem(
      id: ytItem.id,
      title: ytItem.title,
      artist: ytItem.artist,
      providerType: ytItem.providerType,
      availability: PlaybackAvailability.embeddedPlayer,
      accentColor: ytItem.accentColor,
      album: ytItem.album,
      duration: ytItem.duration,
      artworkUrl: ytItem.artworkUrl,
      fallbackIcon: ytItem.fallbackIcon,
      streamUrl: null,
      localFilePath: ytItem.localFilePath,
      youtubeVideoId: ytItem.youtubeVideoId,
      externalUrl: ytItem.externalUrl,
      licenseName: ytItem.licenseName,
      attributionText: ytItem.attributionText,
      genres: ytItem.genres,
      language: ytItem.language,
      country: ytItem.country,
      supportsBackgroundPlayback: false,
      isLiveStream: ytItem.isLiveStream,
      isPreviewClip: ytItem.isPreviewClip,
    );
  }

  Future<void> _activateEmbeddedYoutube(PlayableItem item) async {
    try {
      await _engine.resetDirectPlayer();
    } catch (_) {}
    if (_disposed) return;
    _lastNotifSyncedSec = -1;
    state = state.copyWith(
      activeBackend: ActivePlayerBackend.youtubeEmbedded,
      status: PlaybackStatus.playing,
      clearError: true,
    );
    unawaited(
      _engine.syncExternalPlayback(
        item,
        isPlaying: true,
        position: Duration.zero,
        duration: item.duration,
      ),
    );
    _startHistoryForItem(item);
    unawaited(_persistLastSession());
    unawaited(_enrichActiveArtwork(item));
    unawaited(_prefetchUpcomingPreviewTrack());
    unawaited(_maybePrefetchInfiniteQueue());
  }

  Future<void> _startCurrentItem() async {
    var item = state.currentItem;
    if (item == null) return;
    final seq = ++_playRequestSeq;

    final wasSkippedEarly =
        !item.isLiveStream &&
        state.duration > Duration.zero &&
        state.position.inMilliseconds < (state.duration.inMilliseconds * 0.85);
    _finalizeActiveHistory(completed: false, skipped: wasSkippedEarly);

    // Upgrade preview tracks (e.g. when skipping in chart/album queues) using
    // memory + disk cache first for instant transitions.
    if (item.isPreviewClip && !item.isYouTube) {
      await _ensureDiskCacheLoaded();
      if (_disposed || seq != _playRequestSeq) return;
      final normKey = _normalizedSongKey(item.title, item.artist);
      final cached = _resolvedCache[item.id] ?? _resolvedCache[normKey];
      PlayableItem? upgraded = cached != null
          ? _mergeItemMetadata(cached, item)
          : null;
      if (upgraded == null) {
        state = state.copyWith(status: PlaybackStatus.loading);
        upgraded = await ref.read(previewToYoutubeResolverProvider)(item);
        if (_disposed || seq != _playRequestSeq) return;
        if (upgraded != null) {
          _rememberResolved(item, upgraded);
        }
      }
      if (upgraded != null) {
        final originalId = item.id;
        item = _replaceActiveQueueItem(upgraded, originalId);
      } else if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        // Never fall back to playing a 30-second preview clip.
        if (state.currentIndex + 1 < state.queue.length) {
          await skipToIndex(state.currentIndex + 1);
          return;
        }
        state = state.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Full song stream unavailable for "${item.title}".',
        );
        return;
      }
    }

    // Enrich active song's poster immediately in parallel with stream lookup
    // so the very first track renders sharp 1:1 HD artwork right away.
    unawaited(_enrichActiveArtwork(item));

    // Resolve YouTube tracks to direct audio URLs so just_audio / AudioService
    // handles playback natively in the background with OS lock-screen controls.
    final vid = item.youtubeVideoId;
    final needsYoutubeDirectResolve =
        item.providerType == MusicProviderType.youtube &&
        vid != null &&
        vid.isNotEmpty &&
        (!item.hasDirectAudioUri ||
            YouTubeStreamResolver.isStreamUrlExpired(item.streamUrl));

    if (needsYoutubeDirectResolve) {
      state = state.copyWith(status: PlaybackStatus.loading, clearError: true);
      final resolved = await ref.read(youtubeStreamResolverProvider)(
        vid,
        retryAlternativeClients: false,
      );
      if (_disposed || seq != _playRequestSeq) return;
      if (resolved != null && resolved.url.isNotEmpty) {
        final current = state.currentItem;
        final baseItem = (current != null && current.id == item.id)
            ? current
            : item;
        final directItem = baseItem.copyWith(
          availability: PlaybackAvailability.directAudio,
          streamUrl: resolved.url,
          supportsBackgroundPlayback: true,
        );
        item = _replaceActiveQueueItem(directItem, item.id);
      } else if (item.availability != PlaybackAvailability.embeddedPlayer) {
        final current = state.currentItem;
        final baseItem = (current != null && current.id == item.id)
            ? current
            : item;
        item = _replaceActiveQueueItem(_toEmbeddedFallback(baseItem), item.id);
      }
    }

    if (item.isYouTube) {
      await _activateEmbeddedYoutube(item);
      return;
    }

    if (!item.hasDirectAudioUri) {
      try {
        await _engine.stop();
      } catch (_) {}
      if (_disposed || seq != _playRequestSeq) return;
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
      if (_disposed || seq != _playRequestSeq) return;
      final latestBeforePlay = state.currentItem;
      final PlayableItem activeItem =
          (latestBeforePlay != null && latestBeforePlay.id == item.id)
          ? latestBeforePlay
          : item;
      state = state.copyWith(status: PlaybackStatus.playing);
      _startHistoryForItem(activeItem);
      unawaited(_persistLastSession());
      if (activeItem.providerType == MusicProviderType.youtube) {
        unawaited(_enrichActiveArtwork(activeItem));
      }
      unawaited(_prefetchUpcomingPreviewTrack());
      unawaited(_maybePrefetchInfiniteQueue());
    } catch (_) {
      if (_disposed || seq != _playRequestSeq) return;
      // If a resolved YouTube CDN URL rejected ExoPlayer/MediaKit (e.g. 403),
      // invalidate cache, retry once via alternative clients, else fall back to embed.
      if (item.providerType == MusicProviderType.youtube &&
          vid != null &&
          vid.isNotEmpty) {
        ref.read(youtubeStreamResolverServiceProvider).invalidate(vid);
        final retried = await ref.read(youtubeStreamResolverProvider)(
          vid,
          retryAlternativeClients: true,
        );
        if (_disposed || seq != _playRequestSeq) return;
        if (retried != null && retried.url.isNotEmpty) {
          final current = state.currentItem;
          final baseItem = (current != null && current.id == item.id)
              ? current
              : item;
          final retriedItem = _replaceActiveQueueItem(
            baseItem.copyWith(
              availability: PlaybackAvailability.directAudio,
              streamUrl: retried.url,
              supportsBackgroundPlayback: true,
            ),
            item.id,
          );
          try {
            await _engine.setVolume(state.volume);
            await _engine.loadAndPlay(retriedItem);
            if (_disposed || seq != _playRequestSeq) return;
            state = state.copyWith(status: PlaybackStatus.playing);
            _startHistoryForItem(retriedItem);
            unawaited(_persistLastSession());
            unawaited(_enrichActiveArtwork(retriedItem));
            unawaited(_prefetchUpcomingPreviewTrack());
            unawaited(_maybePrefetchInfiniteQueue());
            return;
          } catch (_) {
            if (_disposed || seq != _playRequestSeq) return;
          }
        }

        final current = state.currentItem;
        final baseItem = (current != null && current.id == item.id)
            ? current
            : item;
        final embeddedItem = _replaceActiveQueueItem(
          _toEmbeddedFallback(baseItem),
          item.id,
        );
        await _activateEmbeddedYoutube(embeddedItem);
        return;
      }

      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage: 'Unable to play "${item.title}".',
      );
    }
  }

  Future<void> _recoverDirectYoutubeStream(
    PlayableItem item,
    String videoId,
  ) async {
    final seq = _playRequestSeq;
    final resumePos = state.position;
    try {
      ref.read(youtubeStreamResolverServiceProvider).invalidate(videoId);
      final retried = await ref.read(youtubeStreamResolverProvider)(
        videoId,
        retryAlternativeClients: true,
      );
      if (_disposed || seq != _playRequestSeq) return;
      if (retried != null && retried.url.isNotEmpty) {
        final retriedItem = _replaceActiveQueueItem(
          item.copyWith(
            availability: PlaybackAvailability.directAudio,
            streamUrl: retried.url,
            supportsBackgroundPlayback: true,
          ),
          item.id,
        );
        await _engine.setVolume(state.volume);
        await _engine.loadAndPlay(retriedItem);
        if (resumePos > const Duration(seconds: 2)) {
          await _engine.seek(resumePos);
        }
        if (!_disposed && seq == _playRequestSeq) {
          state = state.copyWith(
            status: PlaybackStatus.playing,
            clearError: true,
          );
        }
        return;
      }
    } catch (_) {}
    if (!_disposed && seq == _playRequestSeq) {
      state = state.copyWith(
        status: PlaybackStatus.error,
        errorMessage: 'Unable to continue streaming "${item.title}".',
      );
    }
  }

  /// Warms local metadata cache and pre-resolves the upcoming YouTube track's
  /// audio URL silently so background / screen-off auto-advance starts cleanly.
  Future<void> _prefetchUpcomingPreviewTrack() async {
    if (_disposed) return;
    await _ensureDiskCacheLoaded();
    if (_disposed ||
        kIsWeb ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    final nextIdx = state.currentIndex + 1;
    if (nextIdx <= 0 || nextIdx >= state.queue.length) return;
    final nextItem = state.queue[nextIdx];
    final nextVid = nextItem.youtubeVideoId;
    if (nextItem.providerType == MusicProviderType.youtube &&
        nextVid != null &&
        nextVid.isNotEmpty) {
      unawaited(ref.read(youtubeStreamResolverProvider)(nextVid));
    }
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
      final sameYoutube =
          item.youtubeVideoId != null &&
          current?.youtubeVideoId == item.youtubeVideoId;
      if (current == null || (current.id != item.id && !sameYoutube)) return;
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
    final nextStatus = status ?? state.status;
    final nextPos = position ?? state.position;
    final nextDur = (duration != null && duration > Duration.zero)
        ? duration
        : state.duration;
    final statusChanged = nextStatus != state.status;
    final sec = nextPos.inSeconds;

    state = state.copyWith(
      status: nextStatus,
      position: nextPos,
      duration: nextDur,
    );

    final item = state.currentItem;
    if (item != null && (statusChanged || sec != _lastNotifSyncedSec)) {
      _lastNotifSyncedSec = sec;
      unawaited(
        _engine.syncExternalPlayback(
          item,
          isPlaying: nextStatus == PlaybackStatus.playing,
          position: nextPos,
          duration: nextDur,
          buffering:
              nextStatus == PlaybackStatus.loading ||
              nextStatus == PlaybackStatus.buffering,
        ),
      );
    }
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
      final nextStatus = state.isPlaying
          ? PlaybackStatus.paused
          : PlaybackStatus.playing;
      state = state.copyWith(status: nextStatus);
      unawaited(
        _engine.syncExternalPlayback(
          item,
          isPlaying: nextStatus == PlaybackStatus.playing,
          position: state.position,
          duration: state.duration,
        ),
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
    } else if (state.activeBackend == ActivePlayerBackend.youtubeEmbedded) {
      unawaited(
        _engine.syncExternalPlayback(
          item,
          isPlaying: state.isPlaying,
          position: target,
          duration: state.duration,
        ),
      );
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
    if (index > state.currentIndex && state.currentIndex >= 0) {
      final delta = index - state.currentIndex;
      _userQueuedCount = (_userQueuedCount - delta).clamp(
        0,
        state.queue.length,
      );
    }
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

  /// Plays [index] from the queue, promoting it to the top of the queue by
  /// removing any tracks listed above it.
  Future<void> playFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    if (index == 0) {
      await skipToIndex(0);
      return;
    }
    final trimmed = state.queue.sublist(index);
    final consumedPriority = (index - state.currentIndex).clamp(
      0,
      _userQueuedCount,
    );
    _userQueuedCount = (_userQueuedCount - consumedPriority).clamp(
      0,
      trimmed.length - 1,
    );
    final target = trimmed.first;
    state = state.copyWith(
      queue: trimmed,
      currentIndex: 0,
      position: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: target.duration ?? Duration.zero,
      clearError: true,
    );
    await _startCurrentItem();
  }

  /// Inserts [item] at the top of the upcoming queue (or immediately after any
  /// previously queued tracks) without removing any existing songs.
  void addToQueue(PlayableItem item) {
    if (!item.isPlayable) return;
    if (state.queue.isEmpty || state.currentIndex < 0) {
      _userQueuedCount = 0;
      unawaited(playItem(item));
      return;
    }

    final updated = List<PlayableItem>.from(state.queue);
    final activeIdx = state.currentIndex.clamp(0, updated.length - 1);
    final existingUpcomingIdx = updated.indexWhere(
      (e) => e.id == item.id,
      activeIdx + 1,
    );

    if (existingUpcomingIdx > activeIdx) {
      updated.removeAt(existingUpcomingIdx);
    }

    final maxUpcoming = updated.length;
    final insertIdx = (activeIdx + 1 + _userQueuedCount).clamp(
      activeIdx + 1,
      maxUpcoming,
    );
    updated.insert(insertIdx, item);
    _userQueuedCount += 1;
    state = state.copyWith(queue: updated);
    unawaited(_persistLastSession());
  }

  /// Inserts [item] directly after the currently playing track so it plays next.
  void playNext(PlayableItem item) {
    if (!item.isPlayable) return;
    if (state.queue.isEmpty || state.currentIndex < 0) {
      _userQueuedCount = 0;
      unawaited(playItem(item));
      return;
    }
    final activeIdx = state.currentIndex.clamp(0, state.queue.length - 1);
    final updated = List<PlayableItem>.from(state.queue);
    final existingUpcomingIdx = updated.indexWhere(
      (q) => q.id == item.id,
      activeIdx + 1,
    );
    if (existingUpcomingIdx > activeIdx) {
      updated.removeAt(existingUpcomingIdx);
    }
    updated.insert(activeIdx + 1, item);
    _userQueuedCount += 1;
    state = state.copyWith(queue: updated, currentIndex: activeIdx);
    unawaited(_persistLastSession());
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
    if (remaining > 4) return;
    await _fetchAndAppendInfiniteQueue();
  }

  /// Manually appends fresh related tracks onto the active queue cleanly.
  /// When [force] is true (e.g. tapping the bottom button in Queue), appends
  /// songs even if the Endless Queue toggle is currently off.
  Future<int> loadMoreQueueTracks({bool force = false}) =>
      _fetchAndAppendInfiniteQueue(force: force);

  int _queueExtendHop = 0;

  Future<int> _fetchAndAppendInfiniteQueue({bool force = false}) async {
    final current = state.currentItem;
    if (_disposed ||
        current == null ||
        current.isLiveStream ||
        (!force && !state.infiniteQueueEnabled) ||
        _fetchingInfiniteQueue) {
      return 0;
    }

    // When extending an already-populated queue (especially via "Add More"),
    // walk forward from the tail of the queue so successive taps explore new
    // collaborative-filtering neighbors rather than exhausting the first seed.
    PlayableItem seed = current;
    if (state.queue.length >= 6 || force && state.queue.length > 1) {
      final tailCandidates = state.queue.reversed
          .where((q) => !q.isLiveStream)
          .take(4)
          .toList();
      if (tailCandidates.isNotEmpty) {
        seed = tailCandidates[_queueExtendHop % tailCandidates.length];
        _queueExtendHop++;
      }
    }

    _fetchingInfiniteQueue = true;
    if (!_disposed) {
      state = state.copyWith(isLoadingInfiniteQueue: true);
    }

    try {
      final excludeKeys = _buildQueueExcludeKeys();
      var fetched = await ref.read(infiniteQueueFetcherProvider)(
        seed: seed,
        excludeKeys: excludeKeys,
      );
      if (!_disposed && fetched.isEmpty && seed.id != current.id) {
        fetched = await ref.read(infiniteQueueFetcherProvider)(
          seed: current,
          excludeKeys: excludeKeys,
        );
      }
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

      if (ref.read(settingsPreferencesProvider).sleepTimerEndOfTrack) {
        ref
            .read(settingsPreferencesProvider.notifier)
            .consumeEndOfTrackSleepTimer();
        state = state.copyWith(status: PlaybackStatus.paused);
        return;
      }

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

  Future<void> _persistLastSession() async {
    if (_disposed || Platform.environment.containsKey('FLUTTER_TEST')) return;
    final current = state.currentItem;
    if (current == null || current.isLiveStream) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final slice = state.queue.take(30).map(_serializeItem).toList();
      final payload = jsonEncode({
        'index': state.currentIndex.clamp(0, slice.length - 1),
        'queue': slice,
      });
      await prefs.setString(_lastSessionKey, payload);
    } catch (_) {}
  }

  Future<void> _restoreLastSession() async {
    if (_disposed ||
        state.queue.isNotEmpty ||
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastSessionKey);
      if (_disposed || state.queue.isNotEmpty || raw == null || raw.isEmpty) {
        return;
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final rawList = (map['queue'] as List?) ?? const [];
      final restored = <PlayableItem>[];
      for (final entry in rawList) {
        if (entry is Map<String, dynamic>) {
          final parsed = _deserializeItem(entry);
          if (parsed != null && parsed.isPlayable) restored.add(parsed);
        }
      }
      if (restored.isEmpty || _disposed || state.queue.isNotEmpty) return;
      final savedIndex = ((map['index'] as int?) ?? 0).clamp(
        0,
        restored.length - 1,
      );
      final current = restored[savedIndex];
      state = state.copyWith(
        queue: restored,
        currentIndex: savedIndex,
        status: PlaybackStatus.paused,
        position: Duration.zero,
        duration: current.duration ?? Duration.zero,
        activeBackend: ActivePlayerBackend.none,
      );
    } catch (_) {}
  }

  Map<String, dynamic> _serializeItem(PlayableItem item) {
    final isEphemeralYt =
        item.providerType == MusicProviderType.youtube &&
        item.youtubeVideoId != null &&
        item.youtubeVideoId!.isNotEmpty;
    return {
      'id': item.id,
      'title': item.title,
      'artist': item.artist,
      'provider': item.providerType.name,
      'availability': isEphemeralYt
          ? PlaybackAvailability.embeddedPlayer.name
          : item.availability.name,
      'color': item.accentColor.toARGB32(),
      if (item.album != null) 'album': item.album,
      if (item.duration != null) 'durationMs': item.duration!.inMilliseconds,
      if (item.artworkUrl != null) 'artworkUrl': item.artworkUrl,
      if (!isEphemeralYt && item.streamUrl != null) 'streamUrl': item.streamUrl,
      if (item.localFilePath != null) 'localFilePath': item.localFilePath,
      if (item.youtubeVideoId != null) 'youtubeVideoId': item.youtubeVideoId,
      if (item.externalUrl != null) 'externalUrl': item.externalUrl,
      if (item.genres.isNotEmpty) 'genres': item.genres,
      'supportsBg': isEphemeralYt ? false : item.supportsBackgroundPlayback,
      'isPreview': item.isPreviewClip,
    };
  }

  PlayableItem? _deserializeItem(Map<String, dynamic> m) {
    final id = (m['id'] as String?) ?? '';
    final title = (m['title'] as String?) ?? '';
    if (id.isEmpty || title.isEmpty) return null;
    final providerName = (m['provider'] as String?) ?? '';
    final provider = MusicProviderType.values.firstWhere(
      (p) => p.name == providerName,
      orElse: () => MusicProviderType.youtube,
    );
    final availName = (m['availability'] as String?) ?? '';
    final availability = PlaybackAvailability.values.firstWhere(
      (a) => a.name == availName,
      orElse: () => PlaybackAvailability.embeddedPlayer,
    );
    final durationMs = m['durationMs'] as int?;
    return PlayableItem(
      id: id,
      title: title,
      artist: (m['artist'] as String?) ?? 'Music Artist',
      providerType: provider,
      availability: availability,
      accentColor: Color((m['color'] as int?) ?? 0xFFE8A948),
      album: m['album'] as String?,
      duration: durationMs != null ? Duration(milliseconds: durationMs) : null,
      artworkUrl: m['artworkUrl'] as String?,
      streamUrl: m['streamUrl'] as String?,
      localFilePath: m['localFilePath'] as String?,
      youtubeVideoId: m['youtubeVideoId'] as String?,
      externalUrl: m['externalUrl'] as String?,
      genres: (m['genres'] as List?)?.whereType<String>().toList() ?? const [],
      supportsBackgroundPlayback: (m['supportsBg'] as bool?) ?? false,
      isPreviewClip: (m['isPreview'] as bool?) ?? false,
    );
  }
}

final playerProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);

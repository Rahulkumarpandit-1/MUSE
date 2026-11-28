import 'dart:async';

import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

/// A resolved direct audio stream URL with metadata.
class ResolvedStream {
  const ResolvedStream({
    required this.url,
    required this.expiresAt,
    this.bitrate,
    this.codec,
    this.size,
  });

  final String url;
  final DateTime expiresAt;
  final int? bitrate;
  final String? codec;
  final int? size;

  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 5)));
}

/// Search hit returned by zero-quota YouTube search fallback.
class FallbackYouTubeVideo {
  const FallbackYouTubeVideo({
    required this.videoId,
    required this.title,
    required this.author,
    required this.channelId,
    required this.thumbnailUrl,
    this.duration,
    this.publishYear,
  });

  final String videoId;
  final String title;
  final String author;
  final String channelId;
  final String thumbnailUrl;
  final Duration? duration;
  final int? publishYear;
}

/// Resolves YouTube video IDs to direct audio stream URLs via
/// `youtube_explode_dart` so `just_audio` / `AudioService` can play full tracks
/// cleanly in the background with lock-screen and notification controls.
///
/// Streams are resolved on-demand for real-time playback only — never saved
/// to disk. Also provides a zero-quota search fallback when YouTube Data API v3
/// keys exhaust their daily quota.
class YouTubeStreamResolver {
  YouTubeStreamResolver();

  static const int _maxCacheEntries = 80;
  final Map<String, ResolvedStream> _cache = {};
  yte.YoutubeExplode? _yt;

  yte.YoutubeExplode get _client => _yt ??= yte.YoutubeExplode();

  /// Removes any cached stream URL for [videoId] (e.g. if CDN returns 403).
  void invalidate(String videoId) {
    _cache.remove(videoId);
  }

  /// Checks whether a YouTube CDN stream [url] has an expired `expire=` query
  /// parameter.
  static bool isStreamUrlExpired(String? url) {
    if (url == null || url.isEmpty) return true;
    final uri = Uri.tryParse(url);
    final expRaw = uri?.queryParameters['expire'];
    if (expRaw == null) return false;
    final expSec = int.tryParse(expRaw);
    if (expSec == null) return false;
    final exp = DateTime.fromMillisecondsSinceEpoch(expSec * 1000);
    return DateTime.now().isAfter(exp.subtract(const Duration(minutes: 5)));
  }

  /// Resolves [videoId] to the best audio-only stream URL.
  ///
  /// Uses a short in-memory expiry cache unless [retryAlternativeClients] is
  /// true, in which case the cache is bypassed and alternative YouTube clients
  /// (`androidVr`, `ios`) are queried.
  Future<ResolvedStream?> resolve(
    String videoId, {
    bool retryAlternativeClients = false,
  }) async {
    if (videoId.trim().isEmpty) return null;

    if (!retryAlternativeClients) {
      final cached = _cache[videoId];
      if (cached != null && !cached.isExpired) {
        return cached;
      }
      _cache.remove(videoId);
    } else {
      _cache.remove(videoId);
    }

    final attempts = retryAlternativeClients
        ? <({List<yte.YoutubeApiClient>? clients, bool watchPage})>[
            (clients: null, watchPage: true),
            (clients: [yte.YoutubeApiClient.tv], watchPage: true),
            (clients: [yte.YoutubeApiClient.androidVr], watchPage: false),
          ]
        : <({List<yte.YoutubeApiClient>? clients, bool watchPage})>[
            // Fast no-watch-page call resolves in ~0.8-2s on mobile networks.
            (clients: null, watchPage: false),
            (clients: null, watchPage: true),
            (clients: [yte.YoutubeApiClient.tv], watchPage: true),
          ];

    for (final attempt in attempts) {
      try {
        final manifest = await _client.videos.streamsClient
            .getManifest(
              yte.VideoId(videoId),
              ytClients: attempt.clients,
              requireWatchPage: attempt.watchPage,
            )
            .timeout(const Duration(seconds: 15));

        final chosen = _pickBestStream(manifest);
        if (chosen != null) {
          if (_cache.length >= _maxCacheEntries) {
            _cache.remove(_cache.keys.first);
          }
          _cache[videoId] = chosen;
          return chosen;
        }
      } on yte.VideoUnavailableException {
        return null;
      } on TimeoutException {
        continue;
      } catch (_) {
        continue;
      }
    }

    return null;
  }

  ResolvedStream? _pickBestStream(yte.StreamManifest manifest) {
    final audioOnly = manifest.audioOnly.sortByBitrate();
    if (audioOnly.isNotEmpty) {
      // Prefer M4A/MP4 audio streams first for maximum ExoPlayer & desktop
      // hardware decoder reliability, falling back to highest-bitrate Opus/WebM.
      final mp4Audio = audioOnly.where(
        (s) =>
            s.container.name.toLowerCase() == 'mp4' ||
            s.audioCodec.toLowerCase().contains('mp4a'),
      );
      final best = mp4Audio.isNotEmpty ? mp4Audio.last : audioOnly.last;
      return _toResolvedStream(best);
    }

    final hlsAudio = manifest.streams.whereType<yte.HlsAudioStreamInfo>();
    if (hlsAudio.isNotEmpty) {
      return _toResolvedStream(hlsAudio.last);
    }

    final muxed = manifest.muxed.sortByBitrate();
    if (muxed.isNotEmpty) {
      return _toResolvedStream(muxed.first);
    }

    return null;
  }

  ResolvedStream _toResolvedStream(yte.StreamInfo stream) {
    final url = stream.url.toString();
    final uri = stream.url;
    final expSec = int.tryParse(uri.queryParameters['expire'] ?? '');
    final expiresAt = expSec != null
        ? DateTime.fromMillisecondsSinceEpoch(expSec * 1000)
        : DateTime.now().add(const Duration(minutes: 25));
    return ResolvedStream(
      url: url,
      expiresAt: expiresAt,
      bitrate: stream.bitrate.bitsPerSecond,
      codec: stream is yte.AudioStreamInfo ? stream.audioCodec : null,
      size: stream.size.totalBytes,
    );
  }

  /// Searches YouTube directly without consuming YouTube Data API v3 quota.
  Future<List<FallbackYouTubeVideo>> searchVideos(
    String query, {
    int limit = 15,
  }) async {
    if (query.trim().isEmpty) return const [];
    try {
      final list = await _client.search
          .search(query)
          .timeout(const Duration(seconds: 12));
      final out = <FallbackYouTubeVideo>[];
      for (final video in list) {
        if (video.isLive) continue;
        out.add(
          FallbackYouTubeVideo(
            videoId: video.id.value,
            title: video.title,
            author: video.author,
            channelId: video.channelId.value,
            thumbnailUrl: video.thumbnails.mediumResUrl,
            duration: video.duration,
            publishYear: video.publishDate?.year ?? video.uploadDate?.year,
          ),
        );
        if (out.length >= limit) break;
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Cleans up the underlying HTTP client. Safe to call multiple times.
  void dispose() {
    _cache.clear();
    _yt?.close();
    _yt = null;
  }
}

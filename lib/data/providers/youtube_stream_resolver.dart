import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yte;

import '../../features/player/data/youtube_audio_proxy.dart';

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
    this.isVerifiedArtist = false,
  });

  final String videoId;
  final String title;
  final String author;
  final String channelId;
  final String thumbnailUrl;
  final Duration? duration;
  final int? publishYear;
  final bool isVerifiedArtist;
}

/// Resolves YouTube video IDs to direct audio stream URLs (`just_audio` /
/// `AudioService` compatible) and performs fast zero-quota Innertube search
/// fallback when YouTube Data API v3 hits daily rate limits.
class YouTubeStreamResolver {
  YouTubeStreamResolver({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  static const int _maxCacheEntries = 80;
  static const int _smallStreamThreshold = 1048576; // 1 MiB
  static const int _throttleProbeOffset = 2097152; // 2 MiB DASH throttle guard
  static const List<String> _invidiousHosts = ['inv.nadeko.net'];

  final Map<String, ResolvedStream> _cache = {};
  final http.Client _http;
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

  /// Resolves [videoId] to the best direct audio stream URL using resilient
  /// multi-client fallback + Invidious proxy fallback.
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
            (clients: [yte.YoutubeApiClient.android], watchPage: false),
            (clients: [yte.YoutubeApiClient.ios], watchPage: false),
            (clients: null, watchPage: true),
            (clients: [yte.YoutubeApiClient.tv], watchPage: true),
          ]
        : <({List<yte.YoutubeApiClient>? clients, bool watchPage})>[
            (clients: null, watchPage: false),
            (clients: [yte.YoutubeApiClient.android], watchPage: false),
            (clients: [yte.YoutubeApiClient.ios], watchPage: false),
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
            .timeout(const Duration(seconds: 12));

        final chosen = await _pickVerifiedStream(manifest);
        if (chosen != null) {
          _remember(videoId, chosen);
          return chosen;
        }
      } on yte.VideoUnavailableException {
        break;
      } on TimeoutException {
        continue;
      } catch (_) {
        continue;
      }
    }

    // Final fallback: Invidious public instance API (bypasses carrier IP blocks).
    final invidiousStream = await _resolveViaInvidious(videoId);
    if (invidiousStream != null) {
      _remember(videoId, invidiousStream);
      return invidiousStream;
    }

    return null;
  }

  void _remember(String videoId, ResolvedStream stream) {
    if (_cache.length >= _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[videoId] = stream;
    final mime = Uri.tryParse(stream.url)?.queryParameters['mime'] ?? '';
    final contentType = mime.startsWith('video/mp4')
        ? 'video/mp4'
        : (stream.codec != null && stream.codec!.contains('opus')
              ? 'audio/webm'
              : 'audio/mp4');
    YouTubeAudioProxy.instance.rememberStreamMetadata(
      stream.url,
      totalBytes: stream.size,
      contentType: contentType,
    );
  }

  /// Probes [url] with a 1-byte range request at [offset] (defaulting to the
  /// 1 MiB boundary where YouTube returns HTTP 403 on un-authenticated DASH
  /// `audioOnly` streams) to confirm the full track can stream past ~64s.
  Future<bool> probeByteOffset(
    Uri url, {
    int offset = _throttleProbeOffset,
  }) async {
    try {
      final res = await _http
          .get(
            url,
            headers: {
              'Range': 'bytes=$offset-$offset',
              'User-Agent': 'Mozilla/5.0',
            },
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 206 || res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Selects the first stream among [audioCandidate] -> [muxedCandidate] ->
  /// [hlsCandidate] whose byte range past 1 MiB succeeds (avoiding the YouTube
  /// DASH `audioOnly` HTTP 403 cutoff at `1,048,576` bytes).
  Future<ResolvedStream?> selectVerifiedCandidate({
    ResolvedStream? audioCandidate,
    ResolvedStream? muxedCandidate,
    ResolvedStream? hlsCandidate,
  }) async {
    Future<bool> checkCandidate(ResolvedStream? candidate) async {
      if (candidate == null) return false;
      final size = candidate.size ?? 0;
      if (size > 0 && size <= _smallStreamThreshold) return true;
      final uri = Uri.tryParse(candidate.url);
      if (uri == null) return false;
      final offset = size > 0
          ? (size - 1 < _throttleProbeOffset ? size - 1 : _throttleProbeOffset)
          : 1572864;
      return probeByteOffset(uri, offset: offset);
    }

    final results = await Future.wait<bool>([
      checkCandidate(audioCandidate),
      checkCandidate(muxedCandidate),
    ]);

    if (audioCandidate != null && results[0]) return audioCandidate;
    if (muxedCandidate != null && results[1]) return muxedCandidate;
    if (hlsCandidate != null) return hlsCandidate;
    return null;
  }

  Future<ResolvedStream?> _pickVerifiedStream(
    yte.StreamManifest manifest,
  ) async {
    final audioOnly = manifest.audioOnly.sortByBitrate();
    ResolvedStream? bestAudio;
    if (audioOnly.isNotEmpty) {
      // Prefer standard AAC-LC MP4 (mp4a.40.2 / itag 140) for universal
      // Android ExoPlayer hardware decoding, then other MP4/M4A, else Opus.
      final aacLcMp4 = audioOnly.where(
        (s) => s.audioCodec.toLowerCase().contains('mp4a.40.2'),
      );
      if (aacLcMp4.isNotEmpty) {
        bestAudio = _toResolvedStream(aacLcMp4.last);
      } else {
        final mp4Audio = audioOnly.where(
          (s) =>
              s.container.name.toLowerCase() == 'mp4' ||
              s.audioCodec.toLowerCase().contains('mp4a'),
        );
        bestAudio = _toResolvedStream(
          mp4Audio.isNotEmpty ? mp4Audio.last : audioOnly.last,
        );
      }
    }

    final muxed = manifest.muxed.sortByBitrate();
    final bestMuxed = muxed.isNotEmpty ? _toResolvedStream(muxed.first) : null;

    final hlsAudio = manifest.streams.whereType<yte.HlsAudioStreamInfo>();
    final bestHls = hlsAudio.isNotEmpty
        ? _toResolvedStream(hlsAudio.last)
        : null;

    final verified = await selectVerifiedCandidate(
      audioCandidate: bestAudio,
      muxedCandidate: bestMuxed,
      hlsCandidate: bestHls,
    );
    if (verified != null) return verified;

    // Last resort if probes timed out transiently: prefer progressive muxed
    // over DASH audioOnly so playback still advances past 1 MiB when possible.
    return bestMuxed ?? bestAudio;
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

  Future<ResolvedStream?> _resolveViaInvidious(String videoId) async {
    for (final host in _invidiousHosts) {
      try {
        final res = await _http
            .get(Uri.https(host, '/api/v1/videos/$videoId'))
            .timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) continue;
        final json = jsonDecode(res.body);
        if (json is! Map<String, dynamic>) continue;
        final formats = json['adaptiveFormats'];
        if (formats is! List) continue;

        String? mp4Url;
        int mp4Bitrate = 0;
        String? anyAudioUrl;
        int anyBitrate = 0;
        for (final entry in formats) {
          if (entry is! Map<String, dynamic>) continue;
          final type = (entry['type'] as String?) ?? '';
          final url = (entry['url'] as String?) ?? '';
          if (!type.startsWith('audio/') || url.isEmpty) continue;
          final bitrate = int.tryParse('${entry['bitrate'] ?? 0}') ?? 0;
          if (type.contains('audio/mp4') && bitrate >= mp4Bitrate) {
            mp4Url = url;
            mp4Bitrate = bitrate;
          }
          if (bitrate >= anyBitrate) {
            anyAudioUrl = url;
            anyBitrate = bitrate;
          }
        }
        final chosenUrl = mp4Url ?? anyAudioUrl;
        if (chosenUrl != null && chosenUrl.isNotEmpty) {
          final resolvedUrl = chosenUrl.startsWith('/')
              ? 'https://$host$chosenUrl'
              : chosenUrl;
          return ResolvedStream(
            url: resolvedUrl,
            expiresAt: DateTime.now().add(const Duration(minutes: 25)),
            bitrate: mp4Url != null ? mp4Bitrate : anyBitrate,
          );
        }
      } catch (_) {}
    }
    return null;
  }

  /// Searches YouTube Music (`WEB_REMIX`) first for clean official songs,
  /// then falls back to Innertube `WEB` and Invidious, filtering out Shorts,
  /// reactions, and 1-hour+ mix spam when [allowLongMixes] is false.
  Future<List<FallbackYouTubeVideo>> searchVideos(
    String query, {
    int limit = 15,
    bool allowLongMixes = false,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    if (!allowLongMixes) {
      final ytMusicHits = await _searchViaYoutubeMusic(trimmed, limit: limit);
      if (ytMusicHits.isNotEmpty) return ytMusicHits;
    }

    final innertubeHits = await _searchViaInnertube(
      trimmed,
      limit: limit,
      allowLongMixes: allowLongMixes,
    );
    if (innertubeHits.isNotEmpty) return innertubeHits;

    return _searchViaInvidious(
      trimmed,
      limit: limit,
      allowLongMixes: allowLongMixes,
    );
  }

  static bool isNonSongOrClipSpam(
    String title,
    String author, {
    Duration? duration,
    bool allowLongMixes = false,
    bool allowRemixes = false,
  }) {
    if (!allowLongMixes &&
        duration != null &&
        duration > Duration.zero &&
        (duration < const Duration(seconds: 60) ||
            duration > const Duration(minutes: 10))) {
      return true;
    }
    final lowerTitle = title.toLowerCase();
    final lowerAuthor = author.toLowerCase();
    final combined = '$lowerTitle $lowerAuthor';
    const spamSignals = [
      'reaction',
      'reacts to',
      'reacting to',
      '#shorts',
      'interview',
      'podcast',
      'behind the scenes',
      'making of',
      'unboxing',
      'explained',
      'review',
      'whatsapp status',
      'status video',
      'full screen status',
      'ringtone',
      'karaoke',
      'type beat',
      'free beat',
      'fan made',
      'fanmade',
      'teaser',
      'trailer',
      'dialogue',
      '8d audio',
      '8d song',
      'bass boosted',
      'nightcore',
      'sped up',
      'speed up',
      'slowed + reverb',
      'slowed and reverb',
      'slowed reverb',
      'cover by',
      'acoustic cover',
      'piano cover',
      'guitar cover',
      'violin cover',
      'vocal cover',
      'tiktok',
      'tik tok',
      'mashup',
      'lyrical video',
      'lyrics video',
    ];
    if (spamSignals.any(combined.contains)) return true;

    const amateurChannelSignals = [
      'whatsapp',
      'ringtone',
      'karaoke',
      'fan club',
      'fanpage',
      'editz',
    ];
    if (amateurChannelSignals.any(lowerAuthor.contains)) return true;

    if (!allowRemixes &&
        !lowerTitle.contains('club mix') &&
        (lowerTitle.contains('dj remix') ||
            lowerTitle.contains('lofi flip') ||
            lowerTitle.contains('bootleg'))) {
      return true;
    }

    final coverPattern = RegExp(
      r'\((?:[^)]*\bcover\b[^)]*)\)|\[(?:[^\]]*\bcover\b[^\]]*)\]|\blyrics?\s+cover\b|\bcover\s+(?:by|version)\b|\b(?:acoustic|piano|guitar|violin|vocal|lofi|male|female|hindi|english)\s+cover\b',
    );
    if (coverPattern.hasMatch(lowerTitle)) return true;

    if (!allowLongMixes) {
      const mixSignals = [
        'nonstop',
        'non-stop',
        'jukebox',
        'megamix',
        'full album',
        '1 hour',
        '2 hour',
        'hits mix',
        'compilation',
        'top 100',
        'top 50',
        'playlist',
      ];
      if (mixSignals.any(lowerTitle.contains)) return true;
    }
    return false;
  }

  static final RegExp _artistNoiseToken = RegExp(
    r'^(?:unknown|various artists?|music artist)$',
    caseSensitive: false,
  );

  /// Calls YouTube Music's real "Up Next" Song Radio (`RDAMVM<videoId>`) to
  /// retrieve vibe-, mood-, tempo-, and language-matched official artist tracks
  /// for collaborative-filtering queue autoplay.
  Future<List<FallbackYouTubeVideo>> fetchUpNextRadio(
    String videoId, {
    int limit = 30,
    String countryCode = 'US',
    bool preferVerifiedArtists = true,
  }) async {
    final cleanId = videoId.trim();
    if (cleanId.isEmpty) return const [];
    try {
      final resp = await _http
          .post(
            Uri.parse(
              'https://music.youtube.com/youtubei/v1/next?prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': 'Mozilla/5.0',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': '1.20250312.01.00',
                  'hl': 'en',
                  'gl': countryCode,
                },
              },
              'videoId': cleanId,
              'playlistId': 'RDAMVM$cleanId',
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const [];

      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return const [];

      final verified = <FallbackYouTubeVideo>[];
      final fallback = <FallbackYouTubeVideo>[];
      final seenIds = <String>{cleanId};

      void walk(dynamic node) {
        if (verified.length + fallback.length >= limit * 2) return;
        if (node is Map<String, dynamic>) {
          final panel = node['playlistPanelVideoRenderer'];
          if (panel is Map<String, dynamic>) {
            final parsed = _parsePlaylistPanelVideoRenderer(panel);
            if (parsed != null &&
                seenIds.add(parsed.videoId) &&
                !isNonSongOrClipSpam(
                  parsed.title,
                  parsed.author,
                  duration: parsed.duration,
                  allowLongMixes: false,
                )) {
              if (parsed.isVerifiedArtist) {
                verified.add(parsed);
              } else if (!preferVerifiedArtists) {
                fallback.add(parsed);
              }
            }
            return;
          }
          for (final value in node.values) {
            walk(value);
          }
        } else if (node is List) {
          for (final value in node) {
            walk(value);
          }
        }
      }

      walk(data);
      final combined = verified.isNotEmpty
          ? verified
          : (fallback.isNotEmpty ? fallback : const <FallbackYouTubeVideo>[]);
      return combined.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Fetches live official trending singles from YouTube Music's Explore
  /// catalog (`FEmusic_explore`) for zero-hardcode Home discovery.
  Future<List<FallbackYouTubeVideo>> fetchExploreTrendingSongs({
    String countryCode = 'US',
    int limit = 25,
  }) async {
    try {
      final resp = await _http
          .post(
            Uri.parse(
              'https://music.youtube.com/youtubei/v1/browse?prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': 'Mozilla/5.0',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': '1.20250312.01.00',
                  'hl': 'en',
                  'gl': countryCode,
                },
              },
              'browseId': 'FEmusic_explore',
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const [];

      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return const [];

      final verified = <FallbackYouTubeVideo>[];
      final seenIds = <String>{};

      void walk(dynamic node) {
        if (verified.length >= limit) return;
        if (node is Map<String, dynamic>) {
          final listRenderer = node['musicResponsiveListItemRenderer'];
          if (listRenderer is Map<String, dynamic>) {
            final parsed = _parseMusicListItemRenderer(listRenderer);
            if (parsed != null &&
                parsed.isVerifiedArtist &&
                seenIds.add(parsed.videoId) &&
                !isNonSongOrClipSpam(
                  parsed.title,
                  parsed.author,
                  duration: parsed.duration,
                  allowLongMixes: false,
                )) {
              verified.add(parsed);
            }
            return;
          }
          final twoRow = node['musicTwoRowItemRenderer'];
          if (twoRow is Map<String, dynamic>) {
            final parsed = _parseMusicTwoRowItemRenderer(twoRow);
            if (parsed != null &&
                parsed.isVerifiedArtist &&
                seenIds.add(parsed.videoId) &&
                !isNonSongOrClipSpam(
                  parsed.title,
                  parsed.author,
                  duration: parsed.duration,
                  allowLongMixes: false,
                )) {
              verified.add(parsed);
            }
            return;
          }
          for (final value in node.values) {
            walk(value);
          }
        } else if (node is List) {
          for (final value in node) {
            walk(value);
          }
        }
      }

      walk(data);
      return verified.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Fetches live daily Top Songs artists/titles from Apple Music RSS Charts
  /// (`itunes.apple.com`) so Home discovery queries adapt dynamically every day
  /// with zero hardcoded artist lists.
  Future<List<({String title, String artist, String genre})>>
  fetchLiveChartEntries({String countryCode = 'us', int limit = 20}) async {
    try {
      final cc = countryCode.trim().toLowerCase();
      final uri = Uri.parse(
        'https://itunes.apple.com/$cc/rss/topsongs/limit=${limit.clamp(5, 50)}/json',
      );
      final resp = await _http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final data = jsonDecode(resp.body);
      final feed = (data is Map) ? data['feed'] : null;
      final entries = (feed is Map) ? feed['entry'] : null;
      if (entries is! List) return const [];

      final out = <({String title, String artist, String genre})>[];
      for (final raw in entries.whereType<Map>()) {
        final nameMap = raw['im:name'];
        final artistMap = raw['im:artist'];
        final categoryMap = raw['category'];
        final attrsMap = categoryMap is Map ? categoryMap['attributes'] : null;
        final title = nameMap is Map
            ? (nameMap['label'] as String?)?.trim() ?? ''
            : '';
        final artist = artistMap is Map
            ? (artistMap['label'] as String?)?.trim() ?? ''
            : '';
        final genre = attrsMap is Map
            ? (attrsMap['label'] as String?)?.trim() ?? 'Pop'
            : 'Pop';
        if (title.isEmpty || artist.isEmpty) continue;
        if (isNonSongOrClipSpam(title, artist, allowLongMixes: false)) continue;
        out.add((title: title, artist: artist, genre: genre));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  String _extractBestArtworkUrl(Map<String, dynamic> node, String videoId) {
    final thumbs =
        node['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'] ??
        node['thumbnail']?['thumbnails'] ??
        node['thumbnailRenderer']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails'];
    if (thumbs is List && thumbs.isNotEmpty) {
      for (final raw in thumbs.reversed) {
        if (raw is Map) {
          final url = (raw['url'] as String?)?.trim() ?? '';
          if (url.isNotEmpty) {
            if (url.contains('lh3.googleusercontent.com') &&
                url.contains('=w')) {
              return url.replaceAll(RegExp(r'=w\d+-h\d+'), '=w544-h544');
            }
            return url;
          }
        }
      }
    }
    return 'https://img.youtube.com/vi/$videoId/mqdefault.jpg';
  }

  FallbackYouTubeVideo? _parsePlaylistPanelVideoRenderer(
    Map<String, dynamic> panel,
  ) {
    final vid = (panel['videoId'] as String?)?.trim() ?? '';
    if (vid.isEmpty) return null;

    final titleRuns = panel['title']?['runs'];
    final title = titleRuns is List
        ? titleRuns
              .whereType<Map>()
              .map((r) => (r['text'] as String?) ?? '')
              .join()
              .trim()
        : '';
    if (title.isEmpty) return null;

    final lengthRuns = panel['lengthText']?['runs'];
    final lengthText = lengthRuns is List && lengthRuns.isNotEmpty
        ? ((lengthRuns.first as Map?)?['text'] as String?)?.trim()
        : null;
    final duration = lengthText != null
        ? _parseColonDuration(lengthText)
        : null;

    final bylineRuns = panel['longBylineText']?['runs'];
    final verifiedArtists = <String>[];
    final fallbackArtists = <String>[];
    var channelId = '';

    if (bylineRuns is List) {
      for (final run in bylineRuns.whereType<Map>()) {
        final text = ((run['text'] as String?) ?? '').trim();
        if (text.isEmpty || text == '•' || text == '&' || text == ',') continue;
        final browseId =
            (run['navigationEndpoint']?['browseEndpoint']?['browseId']
                    as String?)
                ?.trim() ??
            '';
        final pageType =
            (run['navigationEndpoint']?['browseEndpoint']?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
                    as String?)
                ?.trim() ??
            '';
        if (pageType == 'MUSIC_PAGE_TYPE_ARTIST') {
          verifiedArtists.add(text);
          if (channelId.isEmpty) channelId = browseId;
        } else if (fallbackArtists.isEmpty &&
            pageType.isEmpty &&
            !text.contains('views') &&
            !text.contains('plays') &&
            !RegExp(r'^\d{4}$').hasMatch(text)) {
          fallbackArtists.add(text);
        }
      }
    }

    final isVerified =
        verifiedArtists.isNotEmpty &&
        !_artistNoiseToken.hasMatch(verifiedArtists.first);
    final author = verifiedArtists.isNotEmpty
        ? verifiedArtists.join(', ')
        : (fallbackArtists.isNotEmpty ? fallbackArtists.first : 'Music Artist');

    return FallbackYouTubeVideo(
      videoId: vid,
      title: title,
      author: author,
      channelId: channelId,
      thumbnailUrl: _extractBestArtworkUrl(panel, vid),
      duration: duration,
      isVerifiedArtist: isVerified,
    );
  }

  FallbackYouTubeVideo? _parseMusicTwoRowItemRenderer(
    Map<String, dynamic> item,
  ) {
    final vid =
        (item['navigationEndpoint']?['watchEndpoint']?['videoId'] as String?)
            ?.trim() ??
        '';
    if (vid.isEmpty) return null;

    final titleRuns = item['title']?['runs'];
    final title = titleRuns is List
        ? titleRuns
              .whereType<Map>()
              .map((r) => (r['text'] as String?) ?? '')
              .join()
              .trim()
        : '';
    if (title.isEmpty) return null;

    final subRuns = item['subtitle']?['runs'];
    final verifiedArtists = <String>[];
    var channelId = '';
    if (subRuns is List) {
      for (final run in subRuns.whereType<Map>()) {
        final text = ((run['text'] as String?) ?? '').trim();
        if (text.isEmpty || text == '•') continue;
        final pageType =
            (run['navigationEndpoint']?['browseEndpoint']?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
                    as String?)
                ?.trim() ??
            '';
        final browseId =
            (run['navigationEndpoint']?['browseEndpoint']?['browseId']
                    as String?)
                ?.trim() ??
            '';
        if (pageType == 'MUSIC_PAGE_TYPE_ARTIST') {
          verifiedArtists.add(text);
          if (channelId.isEmpty) channelId = browseId;
        }
      }
    }
    if (verifiedArtists.isEmpty) return null;

    return FallbackYouTubeVideo(
      videoId: vid,
      title: title,
      author: verifiedArtists.join(', '),
      channelId: channelId,
      thumbnailUrl: _extractBestArtworkUrl(item, vid),
      isVerifiedArtist: true,
    );
  }

  Future<List<FallbackYouTubeVideo>> _searchViaYoutubeMusic(
    String query, {
    required int limit,
  }) async {
    try {
      final resp = await _http
          .post(
            Uri.parse(
              'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
            ),
            headers: const {
              'Content-Type': 'application/json',
              'Origin': 'https://music.youtube.com',
              'User-Agent': 'Mozilla/5.0',
            },
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB_REMIX',
                  'clientVersion': '1.20250312.01.00',
                  'hl': 'en',
                  'gl': 'US',
                },
              },
              'query': query,
              // Innertube Songs filter parameter (`EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D`).
              'params': 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D',
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode != 200) return const [];

      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return const [];

      final out = <FallbackYouTubeVideo>[];
      final fallback = <FallbackYouTubeVideo>[];
      final seenIds = <String>{};

      void walk(dynamic node) {
        if (out.length >= limit && fallback.length >= limit) return;
        if (node is Map<String, dynamic>) {
          final renderer = node['musicResponsiveListItemRenderer'];
          if (renderer is Map<String, dynamic>) {
            final parsed = _parseMusicListItemRenderer(renderer);
            if (parsed != null &&
                !isNonSongOrClipSpam(
                  parsed.title,
                  parsed.author,
                  duration: parsed.duration,
                  allowLongMixes: false,
                ) &&
                seenIds.add(parsed.videoId)) {
              if (parsed.isVerifiedArtist) {
                out.add(parsed);
              } else {
                fallback.add(parsed);
              }
            }
            return;
          }
          for (final value in node.values) {
            if (out.length >= limit && fallback.length >= limit) break;
            walk(value);
          }
        } else if (node is List) {
          for (final value in node) {
            if (out.length >= limit && fallback.length >= limit) break;
            walk(value);
          }
        }
      }

      walk(data);
      return out.isNotEmpty
          ? out.take(limit).toList()
          : fallback.take(limit).toList();
    } catch (_) {
      return const [];
    }
  }

  FallbackYouTubeVideo? _parseMusicListItemRenderer(
    Map<String, dynamic> renderer,
  ) {
    final vid =
        (renderer['playlistItemData']?['videoId'] as String?)?.trim() ?? '';
    if (vid.isEmpty) return null;

    final cols = renderer['flexColumns'];
    if (cols is! List || cols.isEmpty) return null;

    String? title;
    final verifiedArtistParts = <String>[];
    final fallbackArtistParts = <String>[];
    var channelId = '';
    Duration? duration;

    for (int colIdx = 0; colIdx < cols.length; colIdx++) {
      final col = cols[colIdx];
      if (col is! Map<String, dynamic>) continue;
      final runs =
          col['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs'];
      if (runs is! List) continue;

      if (colIdx == 0) {
        title = runs
            .whereType<Map>()
            .map((r) => (r['text'] as String?) ?? '')
            .join()
            .trim();
      } else if (colIdx == 1) {
        for (final run in runs.whereType<Map>()) {
          final text = ((run['text'] as String?) ?? '').trim();
          if (text.isEmpty || text == '•') continue;
          final dur = _parseColonDuration(text);
          if (dur != null) {
            duration = dur;
            continue;
          }
          final browseId =
              (run['navigationEndpoint']?['browseEndpoint']?['browseId']
                      as String?)
                  ?.trim() ??
              '';
          final pageType =
              (run['navigationEndpoint']?['browseEndpoint']?['browseEndpointContextSupportedConfigs']?['browseEndpointContextMusicConfig']?['pageType']
                      as String?)
                  ?.trim() ??
              '';
          if (pageType == 'MUSIC_PAGE_TYPE_ARTIST') {
            verifiedArtistParts.add(text);
            if (channelId.isEmpty) channelId = browseId;
          } else if (fallbackArtistParts.isEmpty &&
              pageType.isEmpty &&
              !text.contains('plays') &&
              !text.contains('views')) {
            fallbackArtistParts.add(text);
          }
        }
      }
    }

    if (title == null || title.isEmpty) return null;
    final isVerified =
        verifiedArtistParts.isNotEmpty &&
        !_artistNoiseToken.hasMatch(verifiedArtistParts.first);
    final author = verifiedArtistParts.isNotEmpty
        ? verifiedArtistParts.join(', ')
        : (fallbackArtistParts.isNotEmpty
              ? fallbackArtistParts.join(', ')
              : 'Music Artist');

    return FallbackYouTubeVideo(
      videoId: vid,
      title: title,
      author: author,
      channelId: channelId,
      thumbnailUrl: _extractBestArtworkUrl(renderer, vid),
      duration: duration,
      isVerifiedArtist: isVerified,
    );
  }

  Future<List<FallbackYouTubeVideo>> _searchViaInnertube(
    String query, {
    required int limit,
    bool allowLongMixes = false,
  }) async {
    try {
      final resp = await _http
          .post(
            Uri.parse(
              'https://www.youtube.com/youtubei/v1/search?prettyPrint=false',
            ),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'context': {
                'client': {
                  'clientName': 'WEB',
                  'clientVersion': '2.20250312.04.00',
                  'hl': 'en',
                  'gl': 'US',
                },
              },
              'query': query,
            }),
          )
          .timeout(const Duration(seconds: 14));
      if (resp.statusCode != 200) return const [];

      final data = jsonDecode(resp.body);
      if (data is! Map<String, dynamic>) return const [];

      final out = <FallbackYouTubeVideo>[];
      final seenIds = <String>{};

      void walk(dynamic node) {
        if (out.length >= limit) return;
        if (node is Map<String, dynamic>) {
          final vr = node['videoRenderer'];
          if (vr is Map<String, dynamic>) {
            final parsed = _parseVideoRenderer(vr);
            if (parsed != null &&
                !isNonSongOrClipSpam(
                  parsed.title,
                  parsed.author,
                  duration: parsed.duration,
                  allowLongMixes: allowLongMixes,
                ) &&
                seenIds.add(parsed.videoId)) {
              out.add(parsed);
            }
            return;
          }
          for (final value in node.values) {
            if (out.length >= limit) break;
            walk(value);
          }
        } else if (node is List) {
          for (final value in node) {
            if (out.length >= limit) break;
            walk(value);
          }
        }
      }

      walk(data);
      return out;
    } catch (_) {
      return const [];
    }
  }

  FallbackYouTubeVideo? _parseVideoRenderer(Map<String, dynamic> vr) {
    final vid = (vr['videoId'] as String?)?.trim() ?? '';
    if (vid.isEmpty) return null;

    // Skip live streams cleanly.
    final lengthText = (vr['lengthText']?['simpleText'] as String?)?.trim();
    if (lengthText == null || lengthText.isEmpty) return null;

    final titleRuns = vr['title']?['runs'];
    final title = titleRuns is List
        ? titleRuns
              .whereType<Map>()
              .map((r) => (r['text'] as String?) ?? '')
              .join()
              .trim()
        : ((vr['title']?['simpleText'] as String?)?.trim() ?? '');
    if (title.isEmpty) return null;

    final ownerRuns = vr['ownerText']?['runs'];
    var author = 'Music Artist';
    var channelId = '';
    if (ownerRuns is List && ownerRuns.isNotEmpty) {
      author = ownerRuns
          .whereType<Map>()
          .map((r) => (r['text'] as String?) ?? '')
          .join()
          .trim();
      final first = ownerRuns.first;
      if (first is Map) {
        channelId =
            (first['navigationEndpoint']?['browseEndpoint']?['browseId']
                    as String?)
                ?.trim() ??
            '';
      }
    }

    return FallbackYouTubeVideo(
      videoId: vid,
      title: title,
      author: author.isEmpty ? 'Music Artist' : author,
      channelId: channelId,
      thumbnailUrl: 'https://img.youtube.com/vi/$vid/mqdefault.jpg',
      duration: _parseColonDuration(lengthText),
    );
  }

  Duration? _parseColonDuration(String raw) {
    final parts = raw.split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return null;
    if (parts.length == 2) {
      return Duration(minutes: parts[0]!, seconds: parts[1]!);
    }
    if (parts.length == 3) {
      return Duration(hours: parts[0]!, minutes: parts[1]!, seconds: parts[2]!);
    }
    return null;
  }

  Future<List<FallbackYouTubeVideo>> _searchViaInvidious(
    String query, {
    required int limit,
    bool allowLongMixes = false,
  }) async {
    for (final host in _invidiousHosts) {
      try {
        final uri = Uri.https(host, '/api/v1/search', {
          'q': query,
          'type': 'video',
        });
        final res = await _http.get(uri).timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) continue;
        final list = jsonDecode(res.body);
        if (list is! List) continue;
        final out = <FallbackYouTubeVideo>[];
        for (final entry in list) {
          if (entry is! Map<String, dynamic>) continue;
          if ((entry['liveNow'] as bool?) == true) continue;
          final vid = (entry['videoId'] as String?)?.trim() ?? '';
          final title = (entry['title'] as String?)?.trim() ?? '';
          if (vid.isEmpty || title.isEmpty) continue;
          final lenSec = entry['lengthSeconds'] as int?;
          final dur = lenSec != null && lenSec > 0
              ? Duration(seconds: lenSec)
              : null;
          final author = (entry['author'] as String?)?.trim() ?? 'Music Artist';
          if (isNonSongOrClipSpam(
            title,
            author,
            duration: dur,
            allowLongMixes: allowLongMixes,
          )) {
            continue;
          }
          out.add(
            FallbackYouTubeVideo(
              videoId: vid,
              title: title,
              author: author,
              channelId: (entry['authorId'] as String?)?.trim() ?? '',
              thumbnailUrl: 'https://img.youtube.com/vi/$vid/mqdefault.jpg',
              duration: dur,
            ),
          );
          if (out.length >= limit) break;
        }
        if (out.isNotEmpty) return out;
      } catch (_) {}
    }
    return const [];
  }

  /// Cleans up underlying HTTP clients. Safe to call multiple times.
  void dispose() {
    _cache.clear();
    _yt?.close();
    _yt = null;
    _http.close();
  }
}

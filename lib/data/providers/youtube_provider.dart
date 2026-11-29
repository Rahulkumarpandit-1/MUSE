import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import '../../core/network/muse_http_client.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';
import 'youtube_stream_resolver.dart';

/// YouTube Music & Data API v3 search adapter with zero-quota fallback when
/// API keys reach daily limits.
class YouTubeProvider implements SearchableMusicProvider {
  YouTubeProvider({
    required this.httpClient,
    required this.apiKey,
    this.fallbackSearch,
  });

  static const String _host = 'www.googleapis.com';
  static const Duration _cacheTtl = Duration(minutes: 45);
  static final Map<String, DateTime> _quotaCooldownByKey = {};
  static final YouTubeStreamResolver _sharedFallbackResolver =
      YouTubeStreamResolver();

  final MuseHttpClient httpClient;
  final String apiKey;
  final Future<List<FallbackYouTubeVideo>> Function(String query, int limit)?
  fallbackSearch;

  List<String> get _configuredKeys => apiKey
      .split(RegExp(r'[\s,;]+'))
      .map((k) => k.trim())
      .where((k) => k.isNotEmpty)
      .toList();

  bool get isConfigured => _configuredKeys.isNotEmpty;

  String? get _activeKey {
    for (final k in _configuredKeys) {
      if (!isKeyInCooldown(k)) return k;
    }
    return null;
  }

  /// Returns true when all configured keys recently returned HTTP 429 / quotaExceeded.
  static bool isKeyInCooldown(String key) {
    final keys = key
        .split(RegExp(r'[\s,;]+'))
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList();
    if (keys.isEmpty) return false;
    final now = DateTime.now();
    var allBlocked = true;
    for (final clean in keys) {
      final until = _quotaCooldownByKey[clean];
      if (until == null) {
        allBlocked = false;
        continue;
      }
      if (now.isAfter(until)) {
        _quotaCooldownByKey.remove(clean);
        allBlocked = false;
      }
    }
    return allBlocked;
  }

  /// Clears any active rate-limit cooldown for [key] (e.g. when user updates key).
  static void clearCooldown([String? key]) {
    if (key == null) {
      _quotaCooldownByKey.clear();
    } else {
      for (final clean in key.split(RegExp(r'[\s,;]+'))) {
        final trimmed = clean.trim();
        if (trimmed.isNotEmpty) {
          _quotaCooldownByKey.remove(trimmed);
        }
      }
    }
  }

  void _markKeyRateLimited(
    String key, [
    Duration duration = const Duration(minutes: 20),
  ]) {
    final clean = key.trim();
    if (clean.isNotEmpty) {
      _quotaCooldownByKey[clean] = DateTime.now().add(duration);
    }
  }

  @override
  MusicProviderType get providerType => MusicProviderType.youtube;

  @override
  String get displayName => 'YouTube';

  @override
  bool get isLiveIntegration => true;

  @override
  Future<ProviderSearchOutcome> search(
    SearchQuery query, {
    bool skipDurationsLookup = false,
    bool? allowLongMixes,
  }) async {
    final includeMixes = allowLongMixes ?? query.allowLongMixes;
    final wantsTracks =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.tracks;
    final wantsArtists =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.artists;

    final includeFallback =
        fallbackSearch != null ||
        (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST'));

    if (!isConfigured || (!wantsTracks && !wantsArtists) || query.isEmpty) {
      if (includeFallback && (wantsTracks || wantsArtists) && !query.isEmpty) {
        final searchTerm = _normalizeSongSearchQuery(
          query.text,
          query.entityType,
          allowLongMixes: includeMixes,
        );
        return _runZeroQuotaFallback(
          searchTerm: searchTerm,
          limit: query.limitPerProvider.clamp(1, 30),
          wantsTracks: wantsTracks,
          wantsArtists: wantsArtists,
          includeMixes: includeMixes,
          stopwatch: Stopwatch()..start(),
        );
      }
      return ProviderSearchOutcome(providerType: providerType);
    }

    final stopwatch = Stopwatch()..start();
    final searchTerm = _normalizeSongSearchQuery(
      query.text,
      query.entityType,
      allowLongMixes: includeMixes,
    );

    if (isKeyInCooldown(apiKey)) {
      if (includeFallback) {
        return _runZeroQuotaFallback(
          searchTerm: searchTerm,
          limit: query.limitPerProvider.clamp(1, 30),
          wantsTracks: wantsTracks,
          wantsArtists: wantsArtists,
          includeMixes: includeMixes,
          stopwatch: stopwatch,
        );
      }
      throw const RateLimitFailure(
        message: 'YouTube daily quota reached (429).',
      );
    }

    final limit = query.limitPerProvider.clamp(1, 30).toString();

    Map<String, dynamic>? json;
    String? usedKey;
    RateLimitFailure? lastRateLimit;

    for (final candidateKey in _configuredKeys) {
      if (isKeyInCooldown(candidateKey)) continue;
      final searchUri = Uri.https(_host, '/youtube/v3/search', {
        'part': 'snippet',
        'type': 'video',
        'videoCategoryId': '10',
        'videoEmbeddable': 'true',
        'videoSyndicated': 'true',
        'maxResults': limit,
        'q': searchTerm,
        'key': candidateKey,
      });

      try {
        final responseJson = await httpClient.getJsonMap(
          searchUri,
          providerName: displayName,
          cacheTtl: _cacheTtl,
        );
        if (responseJson['error'] is Map<String, dynamic>) {
          final err = responseJson['error'] as Map<String, dynamic>;
          final msg =
              (err['message'] as String?) ??
              'YouTube Data API returned an error.';
          final lowerMsg = msg.toLowerCase();
          if (lowerMsg.contains('quota') ||
              lowerMsg.contains('rate limit') ||
              lowerMsg.contains('key') ||
              lowerMsg.contains('exceeded')) {
            _markKeyRateLimited(candidateKey);
            lastRateLimit = RateLimitFailure(message: msg);
            continue;
          }
          throw ProviderFailure(providerName: displayName, message: msg);
        }
        json = responseJson;
        usedKey = candidateKey;
        break;
      } on RateLimitFailure catch (e) {
        _markKeyRateLimited(
          candidateKey,
          e.retryAfter ?? const Duration(minutes: 20),
        );
        lastRateLimit = e;
      } on AppFailure catch (e) {
        final lowerMsg = e.message.toLowerCase();
        if (lowerMsg.contains('403') ||
            lowerMsg.contains('400') ||
            lowerMsg.contains('quota') ||
            lowerMsg.contains('exceeded') ||
            lowerMsg.contains('key')) {
          _markKeyRateLimited(candidateKey);
        }
        if (!includeFallback) rethrow;
      }
    }

    if (json == null) {
      if (includeFallback) {
        return _runZeroQuotaFallback(
          searchTerm: searchTerm,
          limit: query.limitPerProvider.clamp(1, 30),
          wantsTracks: wantsTracks,
          wantsArtists: wantsArtists,
          includeMixes: includeMixes,
          stopwatch: stopwatch,
        );
      }
      throw lastRateLimit ??
          const RateLimitFailure(message: 'YouTube daily quota reached (429).');
    }

    final items = json['items'];
    if (items is! List) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final rawTracks = <Track>[];
    final artistsByKey = <String, Artist>{};
    final videoIds = <String>[];
    final embedPreferred = <String>{};

    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final idObj = item['id'];
      final snippet = item['snippet'];
      if (idObj is! Map<String, dynamic> || snippet is! Map<String, dynamic>) {
        continue;
      }

      final videoId = (idObj['videoId'] as String?)?.trim() ?? '';
      final rawTitle = _decodeHtmlEntities(
        (snippet['title'] as String?)?.trim() ?? '',
      );
      if (videoId.isEmpty || rawTitle.isEmpty) continue;
      final rawChannel = _decodeHtmlEntities(
        (snippet['channelTitle'] as String?)?.trim() ?? 'Music Artist',
      );
      final allowRemixes = query.text.toLowerCase().contains('remix');
      if (!includeMixes &&
          YouTubeStreamResolver.isNonSongOrClipSpam(
            rawTitle,
            rawChannel,
            allowLongMixes: false,
            allowRemixes: allowRemixes,
          )) {
        continue;
      }
      final channelLower = rawChannel.toLowerCase();
      if (channelLower.contains('- topic') ||
          channelLower.contains('vevo') ||
          channelLower.contains('official') ||
          channelLower.contains('records') ||
          rawTitle.toLowerCase().contains('official audio')) {
        embedPreferred.add(videoId);
      }
      final channelTitle = _cleanChannelTitle(rawChannel);
      final channelId = (snippet['channelId'] as String?)?.trim() ?? videoId;
      final parsed = _extractSingerAndTitle(rawTitle, channelTitle);
      final artworkUrl = _extractThumbnailUrl(snippet['thumbnails']);
      final publishedAt = (snippet['publishedAt'] as String?)?.trim();

      if (wantsArtists && !isCompilationArtistName(parsed.artist)) {
        final artistKey = parsed.artist.toLowerCase();
        artistsByKey.putIfAbsent(
          artistKey,
          () => Artist(
            id: 'yt_art_${channelId.isNotEmpty ? channelId : artistKey.hashCode}',
            name: parsed.artist,
            providerType: providerType,
            providerArtistId: channelId,
            artworkUrl: artworkUrl,
            disambiguation: 'Singer / Artist',
          ),
        );
      }

      if (wantsTracks) {
        videoIds.add(videoId);
        rawTracks.add(
          Track(
            id: 'yt_vid_$videoId',
            title: parsed.title,
            artistName: parsed.artist,
            artworkUrl: artworkUrl,
            releaseYear: publishedAt != null && publishedAt.length >= 4
                ? int.tryParse(publishedAt.substring(0, 4))
                : null,
            sources: [
              TrackSource(
                providerType: providerType,
                providerTrackId: videoId,
                availability: PlaybackAvailability.embeddedPlayer,
                externalUrl: 'https://www.youtube.com/watch?v=$videoId',
                attributionText: includeMixes
                    ? 'Extended Mix'
                    : 'Full Song Stream',
                supportsBackgroundPlayback: false,
              ),
            ],
          ),
        );
      }
    }

    // Best-effort lookup of video durations via `videos.list` (1 quota unit).
    if (!skipDurationsLookup && videoIds.isNotEmpty && usedKey != null) {
      final durations = await _fetchDurations(videoIds, keyOverride: usedKey);
      for (int i = 0; i < rawTracks.length; i++) {
        final vid = rawTracks[i].sources.first.providerTrackId;
        final dur = durations[vid];
        if (dur != null) {
          rawTracks[i] = rawTracks[i].copyWith(duration: dur);
        }
      }
    }

    // Filter out >10 minute compilation/jukebox videos when building song/artist
    // feeds unless the caller explicitly requested Extended Mixes.
    final tracks = includeMixes
        ? rawTracks
        : rawTracks
              .where(
                (t) =>
                    t.duration == null ||
                    t.duration! <= const Duration(minutes: 10),
              )
              .toList();

    // Put official audio / Topic uploads first when not requesting long mixes.
    if (!includeMixes && embedPreferred.isNotEmpty && tracks.length > 1) {
      tracks.sort((a, b) {
        final aPref = embedPreferred.contains(
          a.sources.firstOrNull?.providerTrackId ?? '',
        );
        final bPref = embedPreferred.contains(
          b.sources.firstOrNull?.providerTrackId ?? '',
        );
        if (aPref == bPref) return 0;
        return aPref ? -1 : 1;
      });
    }

    final survivingArtistKeys = {
      for (final t in tracks) t.artistName.toLowerCase(),
    };
    final filteredArtists = (!includeMixes && wantsTracks)
        ? artistsByKey.entries
              .where((e) => survivingArtistKeys.contains(e.key))
              .map((e) => e.value)
              .toList()
        : artistsByKey.values.toList();

    stopwatch.stop();
    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: tracks,
      artists: filteredArtists,
      latency: stopwatch.elapsed,
    );
  }

  Future<ProviderSearchOutcome> _runZeroQuotaFallback({
    required String searchTerm,
    required int limit,
    required bool wantsTracks,
    required bool wantsArtists,
    required bool includeMixes,
    required Stopwatch stopwatch,
  }) async {
    final raw = fallbackSearch != null
        ? await fallbackSearch!(searchTerm, limit)
        : await _sharedFallbackResolver.searchVideos(
            searchTerm,
            limit: limit,
            allowLongMixes: includeMixes,
          );
    final verifiedOnly = raw.where((r) => r.isVerifiedArtist).toList();
    final filteredRaw = verifiedOnly.isNotEmpty ? verifiedOnly : raw;
    final tracks = <Track>[];
    final artistsByKey = <String, Artist>{};

    for (final item in filteredRaw) {
      if (item.videoId.isEmpty || item.title.isEmpty) continue;
      if (!includeMixes &&
          YouTubeStreamResolver.isNonSongOrClipSpam(
            item.title,
            item.author,
            duration: item.duration,
            allowLongMixes: false,
          )) {
        continue;
      }
      final channelTitle = _cleanChannelTitle(item.author);
      final parsed = _extractSingerAndTitle(item.title, channelTitle);

      if (wantsArtists && !isCompilationArtistName(parsed.artist)) {
        final artistKey = parsed.artist.toLowerCase();
        artistsByKey.putIfAbsent(
          artistKey,
          () => Artist(
            id: 'yt_art_${item.channelId.isNotEmpty ? item.channelId : artistKey.hashCode}',
            name: parsed.artist,
            providerType: providerType,
            providerArtistId: item.channelId,
            artworkUrl: item.thumbnailUrl,
            disambiguation: 'Singer / Artist',
          ),
        );
      }

      if (wantsTracks) {
        tracks.add(
          Track(
            id: 'yt_vid_${item.videoId}',
            title: parsed.title,
            artistName: parsed.artist,
            artworkUrl: item.thumbnailUrl,
            duration: item.duration,
            releaseYear: item.publishYear,
            sources: [
              TrackSource(
                providerType: providerType,
                providerTrackId: item.videoId,
                availability: PlaybackAvailability.embeddedPlayer,
                externalUrl: 'https://www.youtube.com/watch?v=${item.videoId}',
                attributionText: includeMixes
                    ? 'Extended Mix'
                    : 'Full Song Stream',
                supportsBackgroundPlayback: false,
              ),
            ],
          ),
        );
      }
    }

    stopwatch.stop();
    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: tracks,
      artists: artistsByKey.values.toList(),
      latency: stopwatch.elapsed,
    );
  }

  /// Fetches longer community/DJ mix sessions for the Stations Extended Mixes shelf.
  Future<List<Track>> fetchExtendedMixes(
    String queryText, {
    int limit = 12,
  }) async {
    if (!isConfigured || queryText.trim().isEmpty) return const [];
    final outcome = await search(
      SearchQuery(
        text: '${queryText.trim()} non stop mix playlist',
        entityType: SearchEntityType.tracks,
        limitPerProvider: limit,
      ),
      allowLongMixes: true,
    );
    return outcome.tracks;
  }

  /// Returns true when a title looks like a multi-song compilation, jukebox, or megamix.
  static bool isCompilationTitle(String title) {
    final lower = title.toLowerCase();
    const spamTokens = [
      'nonstop',
      'non-stop',
      'jukebox',
      'megamix',
      'mashup',
      'full album',
      '1 hour',
      '2 hour',
      'songs 202',
      'hits mix',
      'back to back',
      'compilation',
      'top 50',
      'top 40',
      'top 20',
      'top 100',
      'playlist',
      'best of 202',
    ];
    return spamTokens.any(lower.contains);
  }

  /// Returns true when a parsed channel/artist name looks like an aggregator channel.
  static bool isCompilationArtistName(String name) {
    final lower = name.toLowerCase();
    const aggregatorTokens = [
      'radio',
      'jukebox',
      'playlist',
      'top songs',
      'trending songs',
      'hits mix',
      'music mix',
      'club mix',
      'lyrics channel',
    ];
    return aggregatorTokens.any(lower.contains);
  }

  /// Fast single-roundtrip resolver for finding an embeddable audio/lyric
  /// stream while skipping any previously blocked [excludeVideoIds].
  Future<Track?> findPlayableMatch(
    String queryText, {
    Set<String> excludeVideoIds = const {},
  }) async {
    final outcome = await search(
      SearchQuery(
        text: queryText,
        entityType: SearchEntityType.tracks,
        limitPerProvider: excludeVideoIds.isEmpty ? 4 : 6,
      ),
      skipDurationsLookup: true,
    );
    for (final track in outcome.tracks) {
      final vid = track.sources.firstOrNull?.providerTrackId ?? '';
      if (vid.isNotEmpty && !excludeVideoIds.contains(vid)) {
        return track;
      }
    }
    return null;
  }

  /// Biases user searches toward official audio / song uploads rather than
  /// music-video interviews or reaction clips unless explicitly requested.
  String _normalizeSongSearchQuery(
    String raw,
    SearchEntityType entityType, {
    bool allowLongMixes = false,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || entityType == SearchEntityType.artists) {
      return trimmed;
    }
    if (allowLongMixes) return trimmed;
    final lower = trimmed.toLowerCase();
    const qualifiers = [
      'audio',
      'song',
      'lyrics',
      'lyric',
      'video',
      'live',
      'acoustic',
      'remix',
      'cover',
      'instrumental',
    ];
    if (qualifiers.any(lower.contains)) {
      return trimmed;
    }
    return '$trimmed official audio';
  }

  String _cleanChannelTitle(String channel) {
    return channel
        .replaceFirst(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceFirst(RegExp(r'\s*VEVO$', caseSensitive: false), '')
        .trim();
  }

  /// Splits common `"Singer - Song Title (Official Video)"` uploads cleanly.
  ({String artist, String title}) _extractSingerAndTitle(
    String rawTitle,
    String channelFallback,
  ) {
    final cleanedTitle = rawTitle
        .replaceAll(
          RegExp(
            r'\s*[\(\[](Official\s+(Music\s+|Lyric\s+)?(Video|Audio|Visualizer|MV)|Official(\s+Audio|\s+Video)?|M/?V|Full\s+(Song|Audio)|Lyrics?|Audio|Visuali[sz]er|HD|4K)[\)\]]',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    final parts = cleanedTitle.split(' - ');
    if (parts.length == 2 &&
        parts[0].trim().isNotEmpty &&
        parts[1].trim().isNotEmpty) {
      return (artist: parts[0].trim(), title: parts[1].trim());
    }
    return (
      artist: channelFallback.isEmpty ? 'Music Artist' : channelFallback,
      title: cleanedTitle.isEmpty ? rawTitle : cleanedTitle,
    );
  }

  Future<Map<String, Duration>> _fetchDurations(
    List<String> videoIds, {
    String? keyOverride,
  }) async {
    final key = keyOverride ?? _activeKey;
    if (key == null || key.isEmpty) return const {};
    try {
      final uri = Uri.https(_host, '/youtube/v3/videos', {
        'part': 'contentDetails',
        'id': videoIds.join(','),
        'key': key,
      });
      final json = await httpClient.getJsonMap(
        uri,
        providerName: displayName,
        cacheTtl: _cacheTtl,
      );
      final items = json['items'];
      if (items is! List) return const {};

      final map = <String, Duration>{};
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final id = item['id'] as String?;
        final details = item['contentDetails'];
        if (id == null || details is! Map<String, dynamic>) continue;
        final iso = details['duration'] as String?;
        final parsed = parseIso8601Duration(iso);
        if (parsed != null) map[id] = parsed;
      }
      return map;
    } catch (_) {
      return const {};
    }
  }

  /// Parses YouTube ISO-8601 durations like `PT4M12S` or `PT1H2M5S`.
  static Duration? parseIso8601Duration(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    final match = RegExp(
      r'^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$',
    ).firstMatch(iso);
    if (match == null) return null;
    final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
    return Duration(hours: hours, minutes: minutes, seconds: seconds);
  }

  String? _extractThumbnailUrl(Object? thumbnails) {
    if (thumbnails is! Map<String, dynamic>) return null;
    // Prefer 16:9 letterbox-free artwork ('maxres' / 'medium') over 'high'
    // (hqdefault.jpg bakes 4:3 black top/bottom letterbox bars into images).
    for (final key in const ['maxres', 'medium', 'high', 'default']) {
      final entry = thumbnails[key];
      if (entry is Map<String, dynamic>) {
        final url = (entry['url'] as String?)?.trim();
        if (url != null && url.isNotEmpty) return url;
      }
    }
    return null;
  }

  String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}

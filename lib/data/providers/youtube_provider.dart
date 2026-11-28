import '../../core/errors/app_failure.dart';
import '../../core/network/muse_http_client.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Official YouTube Data API v3 search adapter.
///
/// Respects YouTube Terms of Service: searches only via authorized API key and
/// emits [PlaybackAvailability.embeddedPlayer] (`supportsBackgroundPlayback: false`)
/// so playback occurs strictly via the official embedded player — never
/// extracting or downloading audio URLs.
class YouTubeProvider implements SearchableMusicProvider {
  YouTubeProvider({required this.httpClient, required this.apiKey});

  static const String _host = 'www.googleapis.com';
  static const Duration _cacheTtl = Duration(minutes: 30);

  final MuseHttpClient httpClient;
  final String apiKey;

  bool get isConfigured => apiKey.trim().isNotEmpty;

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
  }) async {
    final wantsTracks =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.tracks;
    final wantsArtists =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.artists;

    if (!isConfigured || (!wantsTracks && !wantsArtists) || query.isEmpty) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final stopwatch = Stopwatch()..start();
    final limit = query.limitPerProvider.clamp(1, 15).toString();
    final searchTerm = _normalizeSongSearchQuery(query.text, query.entityType);

    final searchUri = Uri.https(_host, '/youtube/v3/search', {
      'part': 'snippet',
      'type': 'video',
      'videoCategoryId': '10',
      'videoEmbeddable': 'true',
      'videoSyndicated': 'true',
      'maxResults': limit,
      'q': searchTerm,
      'key': apiKey.trim(),
    });

    final json = await httpClient.getJsonMap(
      searchUri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
    );

    if (json['error'] is Map<String, dynamic>) {
      final err = json['error'] as Map<String, dynamic>;
      throw ProviderFailure(
        providerName: displayName,
        message:
            (err['message'] as String?) ??
            'YouTube Data API returned an error.',
      );
    }

    final items = json['items'];
    if (items is! List) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final tracks = <Track>[];
    final artistsByKey = <String, Artist>{};
    final videoIds = <String>[];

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

      final channelTitle = _cleanChannelTitle(
        _decodeHtmlEntities(
          (snippet['channelTitle'] as String?)?.trim() ?? 'Music Artist',
        ),
      );
      final channelId = (snippet['channelId'] as String?)?.trim() ?? videoId;
      final parsed = _extractSingerAndTitle(rawTitle, channelTitle);
      final artworkUrl = _extractThumbnailUrl(snippet['thumbnails']);
      final publishedAt = (snippet['publishedAt'] as String?)?.trim();

      if (wantsArtists) {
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
        tracks.add(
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
                attributionText: 'Full Song Stream',
                supportsBackgroundPlayback: false,
              ),
            ],
          ),
        );
      }
    }

    // Best-effort lookup of video durations via `videos.list` (1 quota unit).
    if (!skipDurationsLookup && videoIds.isNotEmpty) {
      final durations = await _fetchDurations(videoIds);
      for (int i = 0; i < tracks.length; i++) {
        final vid = tracks[i].sources.first.providerTrackId;
        final dur = durations[vid];
        if (dur != null) {
          tracks[i] = tracks[i].copyWith(duration: dur);
        }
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
        limitPerProvider: excludeVideoIds.isEmpty ? 3 : 5,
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
  String _normalizeSongSearchQuery(String raw, SearchEntityType entityType) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || entityType == SearchEntityType.artists) {
      return trimmed;
    }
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

  Future<Map<String, Duration>> _fetchDurations(List<String> videoIds) async {
    try {
      final uri = Uri.https(_host, '/youtube/v3/videos', {
        'part': 'contentDetails',
        'id': videoIds.join(','),
        'key': apiKey.trim(),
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

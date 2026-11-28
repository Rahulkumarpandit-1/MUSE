import '../../core/network/muse_http_client.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Free, open Audius API v1 adapter (`https://api.audius.co/v1`).
///
/// Works without an API key (passing `app_name=MUSE`) for full-length direct
/// audio streaming across indie, electronic, pop, hip-hop, and remix artists.
class AudiusProvider implements SearchableMusicProvider {
  AudiusProvider({required this.httpClient, this.apiKey = ''});

  static const String _host = 'api.audius.co';
  static const String _appName = 'MUSE';
  static const Duration _cacheTtl = Duration(minutes: 15);

  final MuseHttpClient httpClient;
  final String apiKey;

  @override
  MusicProviderType get providerType => MusicProviderType.audius;

  @override
  String get displayName => 'Audius';

  @override
  bool get isLiveIntegration => true;

  Map<String, String>? get _headers =>
      apiKey.trim().isNotEmpty ? {'X-API-Key': apiKey.trim()} : null;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    if (query.isEmpty) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final stopwatch = Stopwatch()..start();
    final q = query.text.trim();
    final limit = query.limitPerProvider.clamp(1, 20).toString();

    final wantTracks =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.tracks;
    final wantArtists =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.artists;

    final results = await Future.wait([
      if (wantTracks)
        _searchTracks(q, limit)
      else
        Future.value(const <Track>[]),
      if (wantArtists)
        _searchArtists(q, limit)
      else
        Future.value(const <Artist>[]),
    ]);

    stopwatch.stop();
    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: results[0] as List<Track>,
      artists: results[1] as List<Artist>,
      latency: stopwatch.elapsed,
    );
  }

  /// Fetches trending full-length tracks on Audius (optionally by [genre]).
  Future<List<Track>> fetchTrendingTracks({
    String? genre,
    int limit = 12,
  }) async {
    final uri = Uri.https(_host, '/v1/tracks/trending', {
      'app_name': _appName,
      'time': 'week',
      if (genre != null && genre.trim().isNotEmpty) 'genre': genre.trim(),
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      headers: _headers,
      cacheTtl: _cacheTtl,
    );
    return _parseTracks(json['data']).take(limit).toList();
  }

  Future<List<Track>> _searchTracks(String q, String limit) async {
    final uri = Uri.https(_host, '/v1/tracks/search', {
      'query': q,
      'limit': limit,
      'app_name': _appName,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      headers: _headers,
      cacheTtl: _cacheTtl,
    );
    return _parseTracks(json['data']);
  }

  Future<List<Artist>> _searchArtists(String q, String limit) async {
    final uri = Uri.https(_host, '/v1/users/search', {
      'query': q,
      'limit': limit,
      'app_name': _appName,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      headers: _headers,
      cacheTtl: _cacheTtl,
    );
    final data = json['data'];
    if (data is! List) return const [];

    final artists = <Artist>[];
    for (final item in data) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      final name = (item['name'] as String?)?.trim() ?? '';
      if (id.isEmpty || name.isEmpty) continue;

      artists.add(
        Artist(
          id: 'aud_art_$id',
          name: name,
          providerType: providerType,
          providerArtistId: id,
          artworkUrl: _extractArtwork(item['profile_picture']),
          country: _nonEmpty(item['location']),
        ),
      );
    }
    return artists;
  }

  List<Track> _parseTracks(Object? data) {
    if (data is! List) return const [];
    final tracks = <Track>[];

    for (final item in data) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      final title = (item['title'] as String?)?.trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;

      // Respect artists who opt out of API streaming.
      final streamable = item['is_streamable'] != false;

      final user = item['user'];
      final artistName = user is Map<String, dynamic>
          ? ((user['name'] as String?)?.trim() ?? 'Audius Artist')
          : 'Audius Artist';
      final artistId = user is Map<String, dynamic>
          ? '${user['id'] ?? ''}'.trim()
          : '';

      final durationSec = item['duration'] is int
          ? item['duration'] as int
          : int.tryParse('${item['duration']}');
      final genre = _nonEmpty(item['genre']);
      final permalink = _nonEmpty(item['permalink']);
      final streamUrl = streamable
          ? 'https://$_host/v1/tracks/$id/stream?app_name=$_appName'
          : null;

      tracks.add(
        Track(
          id: 'aud_trk_$id',
          title: title,
          artistName: artistName,
          artistId: artistId.isNotEmpty ? 'aud_art_$artistId' : null,
          duration: durationSec != null && durationSec > 0
              ? Duration(seconds: durationSec)
              : null,
          genres: [?genre],
          artworkUrl:
              _extractArtwork(item['artwork']) ??
              (user is Map<String, dynamic>
                  ? _extractArtwork(user['profile_picture'])
                  : null),
          releaseYear: _parseYear(item['release_date'] as String?),
          sources: [
            TrackSource(
              providerType: providerType,
              providerTrackId: id,
              availability: streamable
                  ? PlaybackAvailability.directAudio
                  : PlaybackAvailability.metadataOnly,
              streamUrl: streamUrl,
              externalUrl: permalink != null
                  ? 'https://audius.co$permalink'
                  : null,
              licenseName: 'Audius Full Stream',
              attributionText: '$artistName via Audius',
              supportsBackgroundPlayback: streamable,
            ),
          ],
        ),
      );
    }
    return tracks;
  }

  String? _extractArtwork(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    for (final key in const ['480x480', '1000x1000', '150x150']) {
      final url = _nonEmpty(raw[key]);
      if (url != null) return url;
    }
    return null;
  }

  int? _parseYear(String? dateStr) {
    if (dateStr == null || dateStr.length < 4) return null;
    return int.tryParse(dateStr.substring(0, 4));
  }

  String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

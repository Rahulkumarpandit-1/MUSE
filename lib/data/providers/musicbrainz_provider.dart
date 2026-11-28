import '../../core/network/muse_http_client.dart';
import '../../core/network/rate_limiter.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Live MusicBrainz WS/2 metadata adapter (`https://musicbrainz.org/ws/2`).
///
/// Enforces MusicBrainz's strict 1 request/second rate limit via [RateLimiter],
/// caches responses, and strictly keeps metadata separate from playback sources
/// (`PlaybackAvailability.metadataOnly`, `supportsBackgroundPlayback: false`).
class MusicBrainzProvider implements SearchableMusicProvider, MetadataProvider {
  MusicBrainzProvider({required this.httpClient, RateLimiter? rateLimiter})
    : _rateLimiter =
          rateLimiter ??
          RateLimiter(minInterval: const Duration(milliseconds: 1100));

  static const String _host = 'musicbrainz.org';
  static const Duration _cacheTtl = Duration(minutes: 30);

  final MuseHttpClient httpClient;
  final RateLimiter _rateLimiter;

  @override
  MusicProviderType get providerType => MusicProviderType.musicBrainz;

  @override
  String get displayName => 'MusicBrainz';

  @override
  bool get isLiveIntegration => true;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    if (query.isEmpty) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final stopwatch = Stopwatch()..start();
    final q = query.text.trim();
    final limit = query.limitPerProvider.clamp(1, 15).toString();

    var tracks = const <Track>[];
    var artists = const <Artist>[];
    var albums = const <Album>[];

    // Query sequentially through _rateLimiter so MusicBrainz 1 req/sec rule
    // is respected cleanly.
    if (query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.tracks) {
      tracks = await _searchRecordings(q, limit);
    }

    if (query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.artists) {
      artists = await _searchArtists(q, limit);
    }

    if (query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.albums) {
      albums = await _searchReleaseGroups(q, limit);
    }

    stopwatch.stop();
    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: tracks,
      artists: artists,
      albums: albums,
      latency: stopwatch.elapsed,
    );
  }

  Future<List<Track>> _searchRecordings(String q, String limit) async {
    final uri = Uri.https(_host, '/ws/2/recording/', {
      'query': q,
      'limit': limit,
      'fmt': 'json',
    });

    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );

    final list = json['recordings'];
    if (list is! List) return const [];

    final tracks = <Track>[];
    for (final item in list) {
      if (item is! Map<String, dynamic>) continue;
      final mbid = (item['id'] as String?)?.trim() ?? '';
      final title = (item['title'] as String?)?.trim() ?? '';
      if (mbid.isEmpty || title.isEmpty) continue;

      final artistName = _extractArtistCredit(item['artist-credit']);
      final releases = item['releases'];
      String? albumTitle;
      String? releaseId;
      int? releaseYear;
      String? country;

      if (releases is List && releases.isNotEmpty) {
        final firstRelease = releases.first;
        if (firstRelease is Map<String, dynamic>) {
          albumTitle = (firstRelease['title'] as String?)?.trim();
          releaseId = (firstRelease['id'] as String?)?.trim();
          country = (firstRelease['country'] as String?)?.trim();
          releaseYear = _parseYear(firstRelease['date'] as String?);
        }
      }

      final artworkUrl = (releaseId != null && releaseId.isNotEmpty)
          ? 'https://coverartarchive.org/release/$releaseId/front-250'
          : null;

      final lengthMs = item['length'];
      final duration = lengthMs is int && lengthMs > 0
          ? Duration(milliseconds: lengthMs)
          : null;

      tracks.add(
        Track(
          id: 'mb_trk_$mbid',
          title: title,
          artistName: artistName,
          albumTitle: (albumTitle != null && albumTitle.isNotEmpty)
              ? albumTitle
              : null,
          duration: duration,
          genres: _extractTags(item['tags']),
          country: (country != null && country.isNotEmpty) ? country : null,
          artworkUrl: artworkUrl,
          releaseYear: releaseYear,
          sources: [
            TrackSource(
              providerType: providerType,
              providerTrackId: mbid,
              availability: PlaybackAvailability.metadataOnly,
              externalUrl: 'https://musicbrainz.org/recording/$mbid',
              supportsBackgroundPlayback: false,
            ),
          ],
        ),
      );
    }
    return tracks;
  }

  Future<List<Artist>> _searchArtists(String q, String limit) async {
    final uri = Uri.https(_host, '/ws/2/artist/', {
      'query': q,
      'limit': limit,
      'fmt': 'json',
    });

    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );

    final list = json['artists'];
    if (list is! List) return const [];

    final artists = <Artist>[];
    for (final item in list) {
      if (item is! Map<String, dynamic>) continue;
      final mbid = (item['id'] as String?)?.trim() ?? '';
      final name = (item['name'] as String?)?.trim() ?? '';
      if (mbid.isEmpty || name.isEmpty) continue;

      artists.add(
        Artist(
          id: 'mb_art_$mbid',
          name: name,
          providerType: providerType,
          providerArtistId: mbid,
          genres: _extractTags(item['tags']),
          country: _nonEmpty(item['country']),
          disambiguation: _nonEmpty(item['disambiguation']),
        ),
      );
    }
    return artists;
  }

  Future<List<Album>> _searchReleaseGroups(String q, String limit) async {
    final uri = Uri.https(_host, '/ws/2/release-group/', {
      'query': q,
      'limit': limit,
      'fmt': 'json',
    });

    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );

    final list = json['release-groups'];
    if (list is! List) return const [];

    final albums = <Album>[];
    for (final item in list) {
      if (item is! Map<String, dynamic>) continue;
      final mbid = (item['id'] as String?)?.trim() ?? '';
      final title = (item['title'] as String?)?.trim() ?? '';
      if (mbid.isEmpty || title.isEmpty) continue;

      albums.add(
        Album(
          id: 'mb_alb_$mbid',
          title: title,
          artistName: _extractArtistCredit(item['artist-credit']),
          providerType: providerType,
          providerAlbumId: mbid,
          releaseYear: _parseYear(item['first-release-date'] as String?),
          genres: _extractTags(item['tags']),
          artworkUrl:
              'https://coverartarchive.org/release-group/$mbid/front-250',
          availability: PlaybackAvailability.metadataOnly,
        ),
      );
    }
    return albums;
  }

  @override
  Future<Artist?> fetchArtistDetails(String providerArtistId) async {
    final uri = Uri.https(_host, '/ws/2/artist/$providerArtistId', {
      'inc': 'tags',
      'fmt': 'json',
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    final mbid = (json['id'] as String?)?.trim() ?? '';
    final name = (json['name'] as String?)?.trim() ?? '';
    if (mbid.isEmpty || name.isEmpty) return null;

    return Artist(
      id: 'mb_art_$mbid',
      name: name,
      providerType: providerType,
      providerArtistId: mbid,
      genres: _extractTags(json['tags']),
      country: _nonEmpty(json['country']),
      disambiguation: _nonEmpty(json['disambiguation']),
    );
  }

  @override
  Future<Album?> fetchAlbumDetails(String providerAlbumId) async {
    final uri = Uri.https(_host, '/ws/2/release-group/$providerAlbumId', {
      'inc': 'artists+tags',
      'fmt': 'json',
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    final mbid = (json['id'] as String?)?.trim() ?? '';
    final title = (json['title'] as String?)?.trim() ?? '';
    if (mbid.isEmpty || title.isEmpty) return null;

    return Album(
      id: 'mb_alb_$mbid',
      title: title,
      artistName: _extractArtistCredit(json['artist-credit']),
      providerType: providerType,
      providerAlbumId: mbid,
      releaseYear: _parseYear(json['first-release-date'] as String?),
      genres: _extractTags(json['tags']),
      artworkUrl: 'https://coverartarchive.org/release-group/$mbid/front-250',
      availability: PlaybackAvailability.metadataOnly,
    );
  }

  String _extractArtistCredit(Object? credit) {
    if (credit is! List || credit.isEmpty) return 'Unknown Artist';
    final buffer = StringBuffer();
    for (final entry in credit) {
      if (entry is! Map<String, dynamic>) continue;
      final name = (entry['name'] as String?)?.trim();
      final artistObj = entry['artist'];
      final artistName =
          name ??
          (artistObj is Map<String, dynamic>
              ? (artistObj['name'] as String?)?.trim()
              : null);
      if (artistName != null && artistName.isNotEmpty) {
        buffer.write(artistName);
        final joinPhrase = entry['joinphrase'] as String?;
        if (joinPhrase != null) buffer.write(joinPhrase);
      }
    }
    final result = buffer.toString().trim();
    return result.isEmpty ? 'Unknown Artist' : result;
  }

  List<String> _extractTags(Object? rawTags) {
    if (rawTags is! List) return const [];
    return rawTags
        .whereType<Map<String, dynamic>>()
        .map((t) => (t['name'] as String?)?.trim() ?? '')
        .where((name) => name.isNotEmpty)
        .take(4)
        .toList();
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

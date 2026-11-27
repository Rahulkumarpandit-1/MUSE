import '../../core/errors/app_failure.dart';
import '../../core/network/muse_http_client.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Live Jamendo API v3.0 adapter (`https://api.jamendo.com/v3.0`).
///
/// Requires a free Jamendo `client_id` configured via `--dart-define` or
/// Settings. Always preserves Creative Commons license URLs and artist
/// attribution requirements.
class JamendoProvider implements SearchableMusicProvider, MetadataProvider {
  JamendoProvider({required this.httpClient, required this.clientId});

  static const String _host = 'api.jamendo.com';
  static const Duration _cacheTtl = Duration(minutes: 10);

  final MuseHttpClient httpClient;
  final String clientId;

  bool get isConfigured => clientId.trim().isNotEmpty;

  @override
  MusicProviderType get providerType => MusicProviderType.jamendo;

  @override
  String get displayName => 'Jamendo';

  @override
  bool get isLiveIntegration => true;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    if (!isConfigured || query.isEmpty) {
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
    final wantAlbums =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.albums;

    final futures = await Future.wait([
      if (wantTracks)
        _searchTracks(q, limit, genre: query.genre)
      else
        Future.value(const <Track>[]),
      if (wantArtists)
        _searchArtists(q, limit)
      else
        Future.value(const <Artist>[]),
      if (wantAlbums)
        _searchAlbums(q, limit)
      else
        Future.value(const <Album>[]),
    ]);

    stopwatch.stop();
    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: futures[0] as List<Track>,
      artists: futures[1] as List<Artist>,
      albums: futures[2] as List<Album>,
      latency: stopwatch.elapsed,
    );
  }

  Future<List<Track>> _searchTracks(
    String q,
    String limit, {
    String? genre,
  }) async {
    final params = <String, String>{
      'client_id': clientId.trim(),
      'format': 'json',
      'limit': limit,
      'search': q,
      'include': 'musicinfo',
      'audioformat': 'mp32',
      if (genre != null && genre.trim().isNotEmpty) 'tags': genre.trim(),
    };

    final uri = Uri.https(_host, '/v3.0/tracks/', params);
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
    );
    _validateHeaders(json);

    final results = json['results'];
    if (results is! List) return const [];

    final tracks = <Track>[];
    for (final item in results) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      final name = (item['name'] as String?)?.trim() ?? '';
      if (id.isEmpty || name.isEmpty) continue;

      final artistName =
          (item['artist_name'] as String?)?.trim() ?? 'Unknown Artist';
      final audioUrl = (item['audio'] as String?)?.trim() ?? '';
      final licenseUrl = (item['license_ccurl'] as String?)?.trim();
      final durationSec = item['duration'] is int
          ? item['duration'] as int
          : int.tryParse('${item['duration']}');

      final musicInfo = item['musicinfo'];
      final genres = <String>[];
      if (musicInfo is Map<String, dynamic>) {
        final tags = musicInfo['tags'];
        if (tags is Map<String, dynamic>) {
          final tagGenres = tags['genres'];
          if (tagGenres is List) {
            for (final g in tagGenres) {
              if (g is String && g.trim().isNotEmpty) genres.add(g.trim());
            }
          }
        }
      }

      tracks.add(
        Track(
          id: 'jam_trk_$id',
          title: name,
          artistName: artistName,
          artistId: _nonEmpty('${item['artist_id'] ?? ''}'),
          albumTitle: _nonEmpty(item['album_name']),
          albumId: _nonEmpty('${item['album_id'] ?? ''}'),
          duration: durationSec != null && durationSec > 0
              ? Duration(seconds: durationSec)
              : null,
          genres: genres.take(4).toList(),
          artworkUrl: _nonEmpty(item['album_image'] ?? item['image']),
          releaseYear: _parseYear(item['releasedate'] as String?),
          sources: [
            TrackSource(
              providerType: providerType,
              providerTrackId: id,
              availability: audioUrl.isNotEmpty
                  ? PlaybackAvailability.directAudio
                  : PlaybackAvailability.unavailable,
              streamUrl: audioUrl.isNotEmpty ? audioUrl : null,
              externalUrl: _nonEmpty(item['shareurl']),
              licenseName: _formatLicenseLabel(licenseUrl),
              attributionText: '$artistName via Jamendo',
              supportsBackgroundPlayback: audioUrl.isNotEmpty,
            ),
          ],
        ),
      );
    }
    return tracks;
  }

  Future<List<Artist>> _searchArtists(String q, String limit) async {
    final uri = Uri.https(_host, '/v3.0/artists/', {
      'client_id': clientId.trim(),
      'format': 'json',
      'limit': limit,
      'namesearch': q,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
    );
    _validateHeaders(json);

    final results = json['results'];
    if (results is! List) return const [];

    return results
        .whereType<Map<String, dynamic>>()
        .map((item) {
          final id = '${item['id'] ?? ''}'.trim();
          final name = (item['name'] as String?)?.trim() ?? '';
          if (id.isEmpty || name.isEmpty) return null;
          return Artist(
            id: 'jam_art_$id',
            name: name,
            providerType: providerType,
            providerArtistId: id,
            artworkUrl: _nonEmpty(item['image']),
          );
        })
        .whereType<Artist>()
        .toList();
  }

  Future<List<Album>> _searchAlbums(String q, String limit) async {
    final uri = Uri.https(_host, '/v3.0/albums/', {
      'client_id': clientId.trim(),
      'format': 'json',
      'limit': limit,
      'namesearch': q,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
    );
    _validateHeaders(json);

    final results = json['results'];
    if (results is! List) return const [];

    return results
        .whereType<Map<String, dynamic>>()
        .map((item) {
          final id = '${item['id'] ?? ''}'.trim();
          final name = (item['name'] as String?)?.trim() ?? '';
          if (id.isEmpty || name.isEmpty) return null;
          return Album(
            id: 'jam_alb_$id',
            title: name,
            artistName:
                (item['artist_name'] as String?)?.trim() ?? 'Unknown Artist',
            artistId: _nonEmpty('${item['artist_id'] ?? ''}'),
            providerType: providerType,
            providerAlbumId: id,
            releaseYear: _parseYear(item['releasedate'] as String?),
            artworkUrl: _nonEmpty(item['image']),
            availability: PlaybackAvailability.directAudio,
          );
        })
        .whereType<Album>()
        .toList();
  }

  @override
  Future<Artist?> fetchArtistDetails(String providerArtistId) async {
    if (!isConfigured) return null;
    final uri = Uri.https(_host, '/v3.0/artists/', {
      'client_id': clientId.trim(),
      'format': 'json',
      'id': providerArtistId,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
    );
    _validateHeaders(json);
    final results = json['results'];
    if (results is! List || results.isEmpty) return null;
    final item = results.first;
    if (item is! Map<String, dynamic>) return null;
    final id = '${item['id'] ?? ''}'.trim();
    final name = (item['name'] as String?)?.trim() ?? '';
    if (id.isEmpty || name.isEmpty) return null;

    return Artist(
      id: 'jam_art_$id',
      name: name,
      providerType: providerType,
      providerArtistId: id,
      artworkUrl: _nonEmpty(item['image']),
    );
  }

  @override
  Future<Album?> fetchAlbumDetails(String providerAlbumId) async {
    if (!isConfigured) return null;
    final uri = Uri.https(_host, '/v3.0/albums/', {
      'client_id': clientId.trim(),
      'format': 'json',
      'id': providerAlbumId,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
    );
    _validateHeaders(json);
    final results = json['results'];
    if (results is! List || results.isEmpty) return null;
    final item = results.first;
    if (item is! Map<String, dynamic>) return null;
    final id = '${item['id'] ?? ''}'.trim();
    final name = (item['name'] as String?)?.trim() ?? '';
    if (id.isEmpty || name.isEmpty) return null;

    return Album(
      id: 'jam_alb_$id',
      title: name,
      artistName: (item['artist_name'] as String?)?.trim() ?? 'Unknown Artist',
      artistId: _nonEmpty('${item['artist_id'] ?? ''}'),
      providerType: providerType,
      providerAlbumId: id,
      releaseYear: _parseYear(item['releasedate'] as String?),
      artworkUrl: _nonEmpty(item['image']),
      availability: PlaybackAvailability.directAudio,
    );
  }

  void _validateHeaders(Map<String, dynamic> json) {
    final headers = json['headers'];
    if (headers is! Map<String, dynamic>) return;
    final status = headers['status'] as String?;
    if (status == 'failed') {
      final message =
          (headers['error_message'] as String?)?.trim() ??
          'Jamendo API returned an error.';
      throw ProviderFailure(providerName: displayName, message: message);
    }
  }

  String? _formatLicenseLabel(String? licenseUrl) {
    if (licenseUrl == null || licenseUrl.isEmpty) return null;
    final match = RegExp(r'licenses/([^/]+)/').firstMatch(licenseUrl);
    if (match != null) {
      return 'CC ${match.group(1)!.toUpperCase()}';
    }
    return 'Creative Commons';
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

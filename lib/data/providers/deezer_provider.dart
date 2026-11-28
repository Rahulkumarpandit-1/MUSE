import '../../core/network/muse_http_client.dart';
import '../../core/network/rate_limiter.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Public Deezer catalog adapter (`https://api.deezer.com`) requiring no API key.
///
/// Discovers mainstream commercial singers, albums, cover artwork, and
/// official **30-second MP3 preview clips** (`preview` field) for low-volume
/// personal discovery. Always marks tracks with `isPreviewClip: true` and
/// `licenseName: '30s Preview'` so previews are never misrepresented as full
/// streams.
class DeezerProvider implements SearchableMusicProvider {
  DeezerProvider({required this.httpClient, RateLimiter? rateLimiter})
    : _rateLimiter =
          rateLimiter ??
          RateLimiter(minInterval: const Duration(milliseconds: 250));

  static const String _host = 'api.deezer.com';
  static const Duration _cacheTtl = Duration(minutes: 15);

  final MuseHttpClient httpClient;
  final RateLimiter _rateLimiter;

  @override
  MusicProviderType get providerType => MusicProviderType.deezer;

  @override
  String get displayName => 'Deezer';

  @override
  bool get isLiveIntegration => true;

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
    final wantAlbums =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.albums;

    final futures = await Future.wait([
      if (wantTracks)
        _searchTracks(q, limit: limit)
      else
        Future.value(const <Track>[]),
      if (wantArtists)
        _searchArtists(q, limit: limit)
      else
        Future.value(const <Artist>[]),
      if (wantAlbums)
        _searchAlbums(q, limit: limit)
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

  /// Fetches trending Global tracks, singers, and albums from Deezer public
  /// charts for Home discovery.
  Future<({List<Track> tracks, List<Artist> artists, List<Album> albums})>
  fetchCharts({int limit = 12}) async {
    final uri = Uri.https(_host, '/chart/0', {'limit': limit.toString()});
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );

    final rawTracks = (json['tracks'] as Map<String, dynamic>?)?['data'];
    final rawArtists = (json['artists'] as Map<String, dynamic>?)?['data'];
    final rawAlbums = (json['albums'] as Map<String, dynamic>?)?['data'];

    return (
      tracks: _parseTracks(rawTracks),
      artists: _parseArtists(rawArtists),
      albums: _parseAlbums(rawAlbums),
    );
  }

  Future<List<Track>> searchTracks(String q, {int limit = 10}) {
    return _searchTracks(q, limit: limit.toString());
  }

  /// Fetches full tracks for a Deezer album ID.
  Future<List<Track>> fetchAlbumTracks(
    String providerAlbumId, {
    String? albumTitle,
    String? artworkUrl,
  }) async {
    final cleanId = providerAlbumId.replaceFirst('dz_alb_', '').trim();
    if (cleanId.isEmpty) return const [];
    final uri = Uri.https(_host, '/album/$cleanId');
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    final resolvedTitle = albumTitle ?? _nonEmpty(json['title']);
    final resolvedCover =
        artworkUrl ??
        _nonEmpty(json['cover_big'] ?? json['cover_medium'] ?? json['cover']);
    final rawTracks = (json['tracks'] as Map<String, dynamic>?)?['data'];
    final parsed = _parseTracks(rawTracks);
    if (resolvedTitle == null && resolvedCover == null) return parsed;
    return [
      for (final t in parsed)
        t.copyWith(
          albumTitle: t.albumTitle ?? resolvedTitle,
          artworkUrl: t.artworkUrl ?? resolvedCover,
        ),
    ];
  }

  /// Fetches Deezer top tracks + albums for an artist ID.
  Future<({List<Track> tracks, List<Album> albums})> fetchArtistDiscography(
    String providerArtistId,
  ) async {
    final cleanId = providerArtistId.replaceFirst('dz_art_', '').trim();
    if (cleanId.isEmpty) {
      return (tracks: const <Track>[], albums: const <Album>[]);
    }
    final results = await Future.wait([
      httpClient
          .getJsonMap(
            Uri.https(_host, '/artist/$cleanId/top', {'limit': '25'}),
            providerName: displayName,
            cacheTtl: _cacheTtl,
            rateLimiter: _rateLimiter,
          )
          .catchError((_) => const <String, dynamic>{}),
      httpClient
          .getJsonMap(
            Uri.https(_host, '/artist/$cleanId/albums', {'limit': '25'}),
            providerName: displayName,
            cacheTtl: _cacheTtl,
            rateLimiter: _rateLimiter,
          )
          .catchError((_) => const <String, dynamic>{}),
    ]);
    return (
      tracks: _parseTracks(results[0]['data']),
      albums: _parseAlbums(results[1]['data']),
    );
  }

  Future<List<Track>> _searchTracks(String q, {required String limit}) async {
    final uri = Uri.https(_host, '/search/track', {'q': q, 'limit': limit});
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    return _parseTracks(json['data']);
  }

  Future<List<Artist>> _searchArtists(String q, {required String limit}) async {
    final uri = Uri.https(_host, '/search/artist', {'q': q, 'limit': limit});
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    return _parseArtists(json['data']);
  }

  Future<List<Album>> _searchAlbums(String q, {required String limit}) async {
    final uri = Uri.https(_host, '/search/album', {'q': q, 'limit': limit});
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    return _parseAlbums(json['data']);
  }

  List<Album> _parseAlbums(Object? data) {
    if (data is! List) return const [];

    final albums = <Album>[];
    for (final item in data) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      final title = (item['title'] as String?)?.trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;

      final artist = item['artist'];
      final artistName = artist is Map<String, dynamic>
          ? ((artist['name'] as String?)?.trim() ?? 'Unknown Artist')
          : 'Unknown Artist';
      final artistId = artist is Map<String, dynamic>
          ? '${artist['id'] ?? ''}'.trim()
          : null;

      albums.add(
        Album(
          id: 'dz_alb_$id',
          title: title,
          artistName: artistName,
          artistId: artistId != null && artistId.isNotEmpty
              ? 'dz_art_$artistId'
              : null,
          providerType: providerType,
          providerAlbumId: id,
          trackCount: item['nb_tracks'] is int
              ? item['nb_tracks'] as int
              : null,
          artworkUrl:
              _nonEmpty(
                item['cover_big'] ?? item['cover_medium'] ?? item['cover'],
              ) ??
              _md5ArtworkUrl('cover', item['md5_image']),
          availability: PlaybackAvailability.directAudio,
        ),
      );
    }
    return albums;
  }

  List<Track> _parseTracks(Object? raw) {
    if (raw is! List) return const [];
    final tracks = <Track>[];

    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      final title = (item['title'] as String?)?.trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;

      final artistObj = item['artist'];
      final artistName = artistObj is Map<String, dynamic>
          ? ((artistObj['name'] as String?)?.trim() ?? 'Unknown Artist')
          : 'Unknown Artist';
      final artistId = artistObj is Map<String, dynamic>
          ? '${artistObj['id'] ?? ''}'.trim()
          : '';

      final albumObj = item['album'];
      final albumTitle = albumObj is Map<String, dynamic>
          ? _nonEmpty(albumObj['title'])
          : null;
      final albumId = albumObj is Map<String, dynamic>
          ? '${albumObj['id'] ?? ''}'.trim()
          : '';
      final coverUrl =
          (albumObj is Map<String, dynamic>
              ? _nonEmpty(
                  albumObj['cover_big'] ??
                      albumObj['cover_medium'] ??
                      albumObj['cover'],
                )
              : null) ??
          _md5ArtworkUrl('cover', item['md5_image']) ??
          (artistObj is Map<String, dynamic>
              ? _nonEmpty(
                  artistObj['picture_big'] ??
                      artistObj['picture_medium'] ??
                      artistObj['picture'],
                )
              : null);

      final previewUrl = _nonEmpty(item['preview']);
      final durationSec = item['duration'] is int
          ? item['duration'] as int
          : int.tryParse('${item['duration']}');

      tracks.add(
        Track(
          id: 'dz_trk_$id',
          title: title,
          artistName: artistName,
          artistId: artistId.isNotEmpty ? 'dz_art_$artistId' : null,
          albumTitle: albumTitle,
          albumId: albumId.isNotEmpty ? 'dz_alb_$albumId' : null,
          duration: previewUrl != null
              ? const Duration(seconds: 30)
              : (durationSec != null && durationSec > 0
                    ? Duration(seconds: durationSec)
                    : null),
          artworkUrl: coverUrl,
          sources: [
            TrackSource(
              providerType: providerType,
              providerTrackId: id,
              availability: previewUrl != null
                  ? PlaybackAvailability.directAudio
                  : PlaybackAvailability.metadataOnly,
              streamUrl: previewUrl,
              externalUrl: _nonEmpty(item['link']),
              licenseName: previewUrl != null ? '30s Preview' : null,
              attributionText: '$artistName via Deezer',
              supportsBackgroundPlayback: false,
              isPreviewClip: previewUrl != null,
            ),
          ],
        ),
      );
    }
    return tracks;
  }

  List<Artist> _parseArtists(Object? raw) {
    if (raw is! List) return const [];
    final artists = <Artist>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['id'] ?? ''}'.trim();
      final name = (item['name'] as String?)?.trim() ?? '';
      if (id.isEmpty || name.isEmpty) continue;

      artists.add(
        Artist(
          id: 'dz_art_$id',
          name: name,
          providerType: providerType,
          providerArtistId: id,
          artworkUrl:
              _nonEmpty(
                item['picture_big'] ??
                    item['picture_medium'] ??
                    item['picture'],
              ) ??
              _md5ArtworkUrl('artist', item['md5_image']),
        ),
      );
    }
    return artists;
  }

  String? _md5ArtworkUrl(String kind, Object? rawMd5) {
    final md5 = _nonEmpty(rawMd5);
    if (md5 == null) return null;
    return 'https://e-cdns-images.dzcdn.net/images/$kind/$md5/500x500-000000-80-0-0.jpg';
  }

  String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

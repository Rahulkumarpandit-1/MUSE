import '../../core/network/muse_http_client.dart';
import '../../core/network/rate_limiter.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Official public Apple iTunes Search API & Charts RSS adapter
/// (`https://itunes.apple.com`) requiring zero API key and working globally.
///
/// Discovers mainstream commercial singers, albums, 600×600 cover artwork,
/// and official **30-second AAC/M4A previews** (`previewUrl`), always labeled
/// transparently as `isPreviewClip: true` (`30s Preview`).
class ITunesProvider implements SearchableMusicProvider {
  ITunesProvider({required this.httpClient, RateLimiter? rateLimiter})
    : _rateLimiter =
          rateLimiter ??
          RateLimiter(minInterval: const Duration(milliseconds: 150));

  static const String _host = 'itunes.apple.com';
  static const Duration _cacheTtl = Duration(minutes: 15);

  final MuseHttpClient httpClient;
  final RateLimiter _rateLimiter;

  @override
  MusicProviderType get providerType => MusicProviderType.itunes;

  @override
  String get displayName => 'iTunes';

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
        query.entityType == SearchEntityType.tracks ||
        query.entityType == SearchEntityType.artists;
    final wantAlbums =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.albums;

    final results = await Future.wait([
      if (wantTracks)
        searchTracks(q, limit: int.parse(limit))
      else
        Future.value(const <Track>[]),
      if (wantAlbums)
        _searchAlbums(q, limit: limit)
      else
        Future.value(const <Album>[]),
    ]);

    final tracks = results[0] as List<Track>;
    final albums = results[1] as List<Album>;
    final derivedArtists =
        query.entityType == SearchEntityType.all ||
            query.entityType == SearchEntityType.artists
        ? _deriveArtists(tracks, albums)
        : const <Artist>[];

    stopwatch.stop();
    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: query.entityType == SearchEntityType.artists ? const [] : tracks,
      artists: derivedArtists,
      albums: albums,
      latency: stopwatch.elapsed,
    );
  }

  /// Fetches Top Songs & Top Albums from iTunes RSS charts (keyless & global)
  /// or genre-matched mainstream singer hits when [genreFilter] is active.
  Future<({List<Track> tracks, List<Artist> artists, List<Album> albums})>
  fetchCharts({
    String country = 'us',
    String? genreFilter,
    int limit = 15,
  }) async {
    final cleanGenre = genreFilter?.trim();
    if (cleanGenre != null &&
        cleanGenre.isNotEmpty &&
        cleanGenre.toLowerCase() != 'all') {
      final results = await Future.wait([
        searchTracks('$cleanGenre hits', limit: limit),
        _searchAlbums(cleanGenre, limit: '10'),
      ]);
      final tracks = results[0] as List<Track>;
      final albums = results[1] as List<Album>;
      return (
        tracks: tracks,
        artists: _deriveArtists(tracks, albums),
        albums: albums,
      );
    }

    final songsUri = Uri.https(
      _host,
      '/$country/rss/topsongs/limit=$limit/json',
    );
    final albumsUri = Uri.https(_host, '/$country/rss/topalbums/limit=10/json');

    final responses = await Future.wait([
      httpClient.getJsonMap(
        songsUri,
        providerName: displayName,
        cacheTtl: _cacheTtl,
        rateLimiter: _rateLimiter,
      ),
      httpClient
          .getJsonMap(
            albumsUri,
            providerName: displayName,
            cacheTtl: _cacheTtl,
            rateLimiter: _rateLimiter,
          )
          .catchError((_) => const <String, dynamic>{}),
    ]);

    final tracks = _parseRssTracks(responses[0]);
    final albums = _parseRssAlbums(responses[1]);
    return (
      tracks: tracks,
      artists: _deriveArtists(tracks, albums),
      albums: albums,
    );
  }

  Future<List<Track>> searchTracks(String q, {int limit = 12}) async {
    final uri = Uri.https(_host, '/search', {
      'term': q,
      'media': 'music',
      'entity': 'song',
      'limit': limit.clamp(1, 25).toString(),
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    return _parseSearchTracks(json['results']);
  }

  /// Fetches keyless global chart tracks (or a specific RSS genre ID such as
  /// `17` for Dance/Electronic) for discovery & Global Top Songs.
  Future<List<Track>> fetchRssTopSongs({
    String country = 'us',
    int? genreId,
    int limit = 20,
  }) async {
    final genreSegment = genreId != null ? '/genre=$genreId' : '';
    final uri = Uri.https(
      _host,
      '/$country/rss/topsongs/limit=${limit.clamp(1, 50)}$genreSegment/json',
    );
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: const Duration(minutes: 30),
      rateLimiter: _rateLimiter,
    );
    return _parseRssTracks(json);
  }

  /// Looks up a single song's clean 1:1 600×600 cover artwork and album name.
  Future<({String? artworkUrl, String? albumTitle, String? genre})>
  lookupSquareArtwork(String title, String artist) async {
    final query = '$artist $title'.trim();
    if (query.isEmpty) {
      return (artworkUrl: null, albumTitle: null, genre: null);
    }
    try {
      final tracks = await searchTracks(query, limit: 3);
      if (tracks.isEmpty) {
        return (artworkUrl: null, albumTitle: null, genre: null);
      }
      final lowerTitle = title.trim().toLowerCase();
      final match = tracks.firstWhere(
        (t) =>
            t.title.toLowerCase().contains(lowerTitle) ||
            lowerTitle.contains(t.title.toLowerCase()),
        orElse: () => tracks.first,
      );
      return (
        artworkUrl: match.artworkUrl,
        albumTitle: match.albumTitle,
        genre: match.genres.isNotEmpty ? match.genres.first : null,
      );
    } catch (_) {
      return (artworkUrl: null, albumTitle: null, genre: null);
    }
  }

  /// Fetches full discography (artist info, studio albums & songs) for an Artist Profile.
  Future<({Artist? artist, List<Album> albums, List<Track> songs})>
  fetchArtistDiscography(String artistName, {String? providerArtistId}) async {
    final cleanName = artistName.trim();
    final numericId = providerArtistId?.replaceFirst('it_art_', '').trim();

    if (numericId != null && int.tryParse(numericId) != null) {
      try {
        final lookupResults = await Future.wait([
          httpClient.getJsonMap(
            Uri.https(_host, '/lookup', {
              'id': numericId,
              'entity': 'album',
              'limit': '25',
            }),
            providerName: displayName,
            cacheTtl: _cacheTtl,
            rateLimiter: _rateLimiter,
          ),
          httpClient.getJsonMap(
            Uri.https(_host, '/lookup', {
              'id': numericId,
              'entity': 'song',
              'limit': '25',
            }),
            providerName: displayName,
            cacheTtl: _cacheTtl,
            rateLimiter: _rateLimiter,
          ),
        ]);
        final albums = _parseAlbumEntries(lookupResults[0]['results']);
        final songs = _parseSearchTracks(lookupResults[1]['results']);
        final derived = _deriveArtists(songs, albums);
        if (albums.isNotEmpty || songs.isNotEmpty) {
          return (
            artist: derived.isNotEmpty ? derived.first : null,
            albums: albums,
            songs: songs,
          );
        }
      } catch (_) {}
    }

    if (cleanName.isEmpty) {
      return (artist: null, albums: const <Album>[], songs: const <Track>[]);
    }

    final results = await Future.wait([
      _searchAlbums(cleanName, limit: '20'),
      searchTracks(cleanName, limit: 25),
    ]);
    final allAlbums = results[0] as List<Album>;
    final allSongs = results[1] as List<Track>;
    final lowerArtist = cleanName.toLowerCase();

    final filteredAlbums = allAlbums
        .where((a) => a.artistName.toLowerCase().contains(lowerArtist))
        .toList();
    final filteredSongs = allSongs
        .where((s) => s.artistName.toLowerCase().contains(lowerArtist))
        .toList();

    final albums = filteredAlbums.isNotEmpty ? filteredAlbums : allAlbums;
    final songs = filteredSongs.isNotEmpty ? filteredSongs : allSongs;
    final derived = _deriveArtists(songs, albums);

    return (
      artist: derived.isNotEmpty ? derived.first : null,
      albums: albums,
      songs: songs,
    );
  }

  /// Looks up all ordered tracks belonging to an iTunes album collection ID.
  Future<List<Track>> fetchAlbumTracks(String providerAlbumId) async {
    final cleanId = providerAlbumId.replaceFirst('it_alb_', '').trim();
    if (cleanId.isEmpty || int.tryParse(cleanId) == null) return const [];
    final uri = Uri.https(_host, '/lookup', {'id': cleanId, 'entity': 'song'});
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    return _parseSearchTracks(json['results']);
  }

  Future<List<Album>> _searchAlbums(String q, {required String limit}) async {
    final uri = Uri.https(_host, '/search', {
      'term': q,
      'media': 'music',
      'entity': 'album',
      'limit': limit,
    });
    final json = await httpClient.getJsonMap(
      uri,
      providerName: displayName,
      cacheTtl: _cacheTtl,
      rateLimiter: _rateLimiter,
    );
    return _parseAlbumEntries(json['results']);
  }

  List<Album> _parseAlbumEntries(Object? raw) {
    if (raw is! List) return const [];

    final albums = <Album>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final wrapper = item['wrapperType'] as String?;
      if (wrapper != null && wrapper != 'collection') continue;
      final id = '${item['collectionId'] ?? ''}'.trim();
      final title = _nonEmpty(item['collectionName']);
      if (id.isEmpty || title == null) continue;

      final artistName = _nonEmpty(item['artistName']) ?? 'Unknown Artist';
      final artistId = '${item['artistId'] ?? ''}'.trim();
      final genre = _nonEmpty(item['primaryGenreName']);

      albums.add(
        Album(
          id: 'it_alb_$id',
          title: title,
          artistName: artistName,
          artistId: artistId.isNotEmpty ? 'it_art_$artistId' : null,
          providerType: providerType,
          providerAlbumId: id,
          releaseYear: _parseYear(item['releaseDate'] as String?),
          trackCount: item['trackCount'] is int
              ? item['trackCount'] as int
              : null,
          genres: [?genre],
          artworkUrl: _upscaleArtwork(
            _nonEmpty(item['artworkUrl100']) ?? _nonEmpty(item['artworkUrl60']),
          ),
          availability: PlaybackAvailability.directAudio,
        ),
      );
    }
    return albums;
  }

  List<Track> _parseSearchTracks(Object? raw) {
    if (raw is! List) return const [];
    final tracks = <Track>[];

    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final id = '${item['trackId'] ?? ''}'.trim();
      final title = _nonEmpty(item['trackName']);
      if (id.isEmpty || title == null) continue;

      final artistName = _nonEmpty(item['artistName']) ?? 'Unknown Artist';
      final artistId = '${item['artistId'] ?? ''}'.trim();
      final albumTitle = _nonEmpty(item['collectionName']);
      final albumId = '${item['collectionId'] ?? ''}'.trim();
      final genre = _nonEmpty(item['primaryGenreName']);
      final previewUrl = _nonEmpty(item['previewUrl']);
      final externalUrl = _nonEmpty(item['trackViewUrl']);
      final artworkUrl = _upscaleArtwork(
        _nonEmpty(item['artworkUrl100']) ?? _nonEmpty(item['artworkUrl60']),
      );
      final durationMs = item['trackTimeMillis'] is int
          ? item['trackTimeMillis'] as int
          : int.tryParse('${item['trackTimeMillis']}');

      tracks.add(
        Track(
          id: 'it_trk_$id',
          title: title,
          artistName: artistName,
          artistId: artistId.isNotEmpty ? 'it_art_$artistId' : null,
          albumTitle: albumTitle,
          albumId: albumId.isNotEmpty ? 'it_alb_$albumId' : null,
          duration: previewUrl != null
              ? const Duration(seconds: 30)
              : (durationMs != null && durationMs > 0
                    ? Duration(milliseconds: durationMs)
                    : null),
          genres: [?genre],
          country: _nonEmpty(item['country']),
          artworkUrl: artworkUrl,
          releaseYear: _parseYear(item['releaseDate'] as String?),
          sources: [
            TrackSource(
              providerType: providerType,
              providerTrackId: id,
              availability: previewUrl != null
                  ? PlaybackAvailability.directAudio
                  : PlaybackAvailability.metadataOnly,
              streamUrl: previewUrl,
              externalUrl: externalUrl,
              licenseName: previewUrl != null ? '30s Preview' : null,
              attributionText: '$artistName via iTunes Preview',
              supportsBackgroundPlayback: false,
              isPreviewClip: previewUrl != null,
            ),
          ],
        ),
      );
    }
    return tracks;
  }

  List<Track> _parseRssTracks(Map<String, dynamic> json) {
    final feed = json['feed'];
    if (feed is! Map<String, dynamic>) return const [];
    final entries = _asList(feed['entry']);
    final tracks = <Track>[];

    for (final entry in entries) {
      if (entry is! Map<String, dynamic>) continue;
      final idMap = entry['id'];
      final attrs = idMap is Map<String, dynamic> ? idMap['attributes'] : null;
      final id = attrs is Map<String, dynamic>
          ? '${attrs['im:id'] ?? ''}'.trim()
          : '';
      final title = _labelOf(entry['im:name']);
      if (id.isEmpty || title == null) continue;

      final artistName = _labelOf(entry['im:artist']) ?? 'Unknown Artist';
      final coll = entry['im:collection'];
      final albumTitle = coll is Map<String, dynamic>
          ? _labelOf(coll['im:name'])
          : null;
      final genre = _attrOf(entry['category'], 'label');
      final artworkUrl = _extractRssArtwork(entry['im:image']);
      final previewUrl = _extractRssPreviewUrl(entry['link']);
      final externalUrl = _labelOf(idMap);
      final releaseStr = _labelOf(entry['im:releaseDate']);

      tracks.add(
        Track(
          id: 'it_trk_$id',
          title: title,
          artistName: artistName,
          albumTitle: albumTitle,
          duration: previewUrl != null ? const Duration(seconds: 30) : null,
          genres: [?genre],
          artworkUrl: artworkUrl,
          releaseYear: _parseYear(releaseStr),
          sources: [
            TrackSource(
              providerType: providerType,
              providerTrackId: id,
              availability: previewUrl != null
                  ? PlaybackAvailability.directAudio
                  : PlaybackAvailability.metadataOnly,
              streamUrl: previewUrl,
              externalUrl: externalUrl,
              licenseName: previewUrl != null ? '30s Preview' : null,
              attributionText: '$artistName via iTunes Preview',
              supportsBackgroundPlayback: false,
              isPreviewClip: previewUrl != null,
            ),
          ],
        ),
      );
    }
    return tracks;
  }

  List<Album> _parseRssAlbums(Map<String, dynamic> json) {
    final feed = json['feed'];
    if (feed is! Map<String, dynamic>) return const [];
    final entries = _asList(feed['entry']);
    final albums = <Album>[];

    for (final entry in entries) {
      if (entry is! Map<String, dynamic>) continue;
      final idMap = entry['id'];
      final attrs = idMap is Map<String, dynamic> ? idMap['attributes'] : null;
      final id = attrs is Map<String, dynamic>
          ? '${attrs['im:id'] ?? ''}'.trim()
          : '';
      final title = _labelOf(entry['im:name']);
      if (id.isEmpty || title == null) continue;

      final artistName = _labelOf(entry['im:artist']) ?? 'Unknown Artist';
      final genre = _attrOf(entry['category'], 'label');
      final countStr = _labelOf(entry['im:itemCount']);
      final releaseStr = _labelOf(entry['im:releaseDate']);

      albums.add(
        Album(
          id: 'it_alb_$id',
          title: title,
          artistName: artistName,
          providerType: providerType,
          providerAlbumId: id,
          releaseYear: _parseYear(releaseStr),
          trackCount: int.tryParse(countStr ?? ''),
          genres: [?genre],
          artworkUrl: _extractRssArtwork(entry['im:image']),
          availability: PlaybackAvailability.directAudio,
        ),
      );
    }
    return albums;
  }

  List<Artist> _deriveArtists(List<Track> tracks, List<Album> albums) {
    final byName = <String, Artist>{};
    for (final track in tracks) {
      final key = track.artistName.trim().toLowerCase();
      if (key.isEmpty || key == 'unknown artist') continue;
      byName.putIfAbsent(
        key,
        () => Artist(
          id: track.artistId ?? 'it_art_${key.hashCode}',
          name: track.artistName,
          providerType: providerType,
          providerArtistId: track.artistId ?? key,
          genres: track.genres,
          country: track.country,
          artworkUrl: track.artworkUrl,
        ),
      );
    }
    for (final album in albums) {
      final key = album.artistName.trim().toLowerCase();
      if (key.isEmpty || key == 'unknown artist') continue;
      byName.putIfAbsent(
        key,
        () => Artist(
          id: album.artistId ?? 'it_art_${key.hashCode}',
          name: album.artistName,
          providerType: providerType,
          providerArtistId: album.artistId ?? key,
          genres: album.genres,
          artworkUrl: album.artworkUrl,
        ),
      );
    }
    return byName.values.toList();
  }

  List<dynamic> _asList(Object? raw) {
    if (raw is List) return raw;
    if (raw is Map<String, dynamic>) return [raw];
    return const [];
  }

  String? _labelOf(Object? raw) {
    if (raw is Map<String, dynamic>) return _nonEmpty(raw['label']);
    return null;
  }

  String? _attrOf(Object? raw, String attrKey) {
    if (raw is Map<String, dynamic>) {
      final attrs = raw['attributes'];
      if (attrs is Map<String, dynamic>) return _nonEmpty(attrs[attrKey]);
    }
    return null;
  }

  String? _extractRssArtwork(Object? rawImages) {
    final list = _asList(rawImages);
    String? best;
    for (final img in list) {
      final url = _labelOf(img);
      if (url != null) best = url;
    }
    return _upscaleArtwork(best);
  }

  String? _extractRssPreviewUrl(Object? rawLinks) {
    for (final item in _asList(rawLinks)) {
      if (item is! Map<String, dynamic>) continue;
      final attrs = item['attributes'];
      if (attrs is! Map<String, dynamic>) continue;
      final assetType = _nonEmpty(attrs['im:assetType']);
      final mime = _nonEmpty(attrs['type']);
      if (assetType == 'preview' ||
          (mime != null && mime.startsWith('audio/'))) {
        return _nonEmpty(attrs['href']);
      }
    }
    return null;
  }

  String? _upscaleArtwork(String? url) {
    if (url == null || url.isEmpty) return null;
    return url.replaceAll(
      RegExp(r'/\d+x\d+bb\.(jpg|png)$', caseSensitive: false),
      '/600x600bb.jpg',
    );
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

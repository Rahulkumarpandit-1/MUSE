import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../../core/storage/muse_database.dart';
import '../../sync/data/library_serializer.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/track.dart';
import '../domain/library_models.dart';

/// SQLite-backed persistence repository for MUSE's Library, Playlists, Likes,
/// Saved Albums, Followed Artists, Saved Stations, and Listening History.
class LibraryRepository {
  LibraryRepository({
    MuseDatabase? database,
    Future<MuseDatabase> Function()? openDatabase,
  }) : _injectedDb = database,
       _openDatabaseFn = openDatabase ?? MuseDatabase.openDefault;

  final MuseDatabase? _injectedDb;
  final Future<MuseDatabase> Function() _openDatabaseFn;
  Future<MuseDatabase>? _dbFuture;
  bool _disposed = false;

  Future<MuseDatabase> _getDb() {
    if (_injectedDb != null) {
      return Future.value(_injectedDb);
    }
    return _dbFuture ??= _openDatabaseFn();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final db = _injectedDb ?? await _dbFuture;
    if (_injectedDb == null && db != null) {
      await db.close();
    }
  }

  // ── Track Normalization & Hydration ────────────────────────────────────

  Future<void> _upsertTrackTx(Transaction txn, Track track) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await txn.rawInsert(
      '''
      INSERT INTO tracks (
        id, canonical_key, title, artist_name, artist_id, album_title,
        album_id, duration_ms, genres_json, language, country, artwork_url,
        release_year, updated_at
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        canonical_key = excluded.canonical_key,
        title = excluded.title,
        artist_name = excluded.artist_name,
        artist_id = COALESCE(excluded.artist_id, tracks.artist_id),
        album_title = COALESCE(excluded.album_title, tracks.album_title),
        album_id = COALESCE(excluded.album_id, tracks.album_id),
        duration_ms = COALESCE(excluded.duration_ms, tracks.duration_ms),
        genres_json = CASE
          WHEN excluded.genres_json != '[]' THEN excluded.genres_json
          ELSE tracks.genres_json
        END,
        language = COALESCE(excluded.language, tracks.language),
        country = COALESCE(excluded.country, tracks.country),
        artwork_url = COALESCE(excluded.artwork_url, tracks.artwork_url),
        release_year = COALESCE(excluded.release_year, tracks.release_year),
        updated_at = excluded.updated_at
      ''',
      [
        track.id,
        track.canonicalKey,
        track.title,
        track.artistName,
        track.artistId,
        track.albumTitle,
        track.albumId,
        track.duration?.inMilliseconds,
        jsonEncode(track.genres),
        track.language,
        track.country,
        track.artworkUrl,
        track.releaseYear,
        now,
      ],
    );

    for (final source in track.sources) {
      await txn.rawInsert(
        '''
        INSERT INTO track_sources (
          source_key, track_id, provider_type, provider_track_id,
          availability, stream_url, external_url, license_name,
          attribution_text, bitrate_kbps, supports_background_playback
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(provider_type, provider_track_id) DO UPDATE SET
          track_id = excluded.track_id,
          availability = excluded.availability,
          stream_url = COALESCE(excluded.stream_url, track_sources.stream_url),
          external_url = COALESCE(excluded.external_url, track_sources.external_url),
          license_name = COALESCE(excluded.license_name, track_sources.license_name),
          attribution_text = COALESCE(excluded.attribution_text, track_sources.attribution_text),
          bitrate_kbps = COALESCE(excluded.bitrate_kbps, track_sources.bitrate_kbps),
          supports_background_playback = excluded.supports_background_playback
        ''',
        [
          source.sourceKey,
          track.id,
          source.providerType.id,
          source.providerTrackId,
          source.availability.name,
          source.streamUrl,
          source.externalUrl,
          source.licenseName,
          source.attributionText,
          source.bitrateKbps,
          source.supportsBackgroundPlayback ? 1 : 0,
        ],
      );
    }
  }

  Future<Map<String, Track>> _loadTracksByIds(
    Database db,
    List<String> trackIds,
  ) async {
    if (trackIds.isEmpty) return const {};
    final uniqueIds = trackIds.toSet().toList();
    final trackRows = <Map<String, Object?>>[];
    final sourceRows = <Map<String, Object?>>[];

    const chunkSize = 400;
    for (int i = 0; i < uniqueIds.length; i += chunkSize) {
      final chunk = uniqueIds.sublist(i, min(i + chunkSize, uniqueIds.length));
      final placeholders = List.filled(chunk.length, '?').join(',');
      trackRows.addAll(
        await db.query(
          'tracks',
          where: 'id IN ($placeholders)',
          whereArgs: chunk,
        ),
      );
      sourceRows.addAll(
        await db.query(
          'track_sources',
          where: 'track_id IN ($placeholders)',
          whereArgs: chunk,
        ),
      );
    }

    final sourcesByTrack = <String, List<TrackSource>>{};
    for (final row in sourceRows) {
      final trackId = row['track_id']! as String;
      sourcesByTrack.putIfAbsent(trackId, () => []).add(_sourceFromRow(row));
    }

    return {
      for (final row in trackRows)
        row['id']! as String: _trackFromRow(
          row,
          sourcesByTrack[row['id']! as String] ?? const [],
        ),
    };
  }

  // ── Liked Tracks ───────────────────────────────────────────────────────

  Future<bool> toggleLikeTrack(Track track) async {
    final museDb = await _getDb();
    return museDb.db.transaction((txn) async {
      await _upsertTrackTx(txn, track);
      final existing = await txn.query(
        'liked_tracks',
        columns: ['track_id'],
        where: 'track_id = ?',
        whereArgs: [track.id],
      );
      if (existing.isNotEmpty) {
        await txn.delete(
          'liked_tracks',
          where: 'track_id = ?',
          whereArgs: [track.id],
        );
        return false;
      }
      await txn.insert('liked_tracks', {
        'track_id': track.id,
        'liked_at': DateTime.now().millisecondsSinceEpoch,
      });
      return true;
    });
  }

  Future<List<LikedTrackEntry>> loadLikedTracks() async {
    final museDb = await _getDb();
    final rows = await museDb.db.query(
      'liked_tracks',
      orderBy: 'liked_at DESC',
    );
    if (rows.isEmpty) return const [];
    final ids = [for (final r in rows) r['track_id']! as String];
    final tracksById = await _loadTracksByIds(museDb.db, ids);

    return [
      for (final row in rows)
        if (tracksById[row['track_id'] as String] case final track?)
          LikedTrackEntry(
            track: track,
            likedAt: DateTime.fromMillisecondsSinceEpoch(
              row['liked_at']! as int,
            ),
          ),
    ];
  }

  // ── Saved Albums ───────────────────────────────────────────────────────

  Future<bool> toggleSaveAlbum(Album album) async {
    final museDb = await _getDb();
    return museDb.db.transaction((txn) async {
      final existing = await txn.query(
        'albums',
        columns: ['is_saved'],
        where: 'id = ?',
        whereArgs: [album.id],
      );
      final currentlySaved =
          existing.isNotEmpty && (existing.first['is_saved'] as int? ?? 0) == 1;
      final nextSaved = !currentlySaved;
      final now = DateTime.now().millisecondsSinceEpoch;

      await txn.rawInsert(
        '''
        INSERT INTO albums (
          id, title, artist_name, artist_id, provider_type, provider_album_id,
          release_year, track_count, genres_json, country, artwork_url,
          availability, is_saved, saved_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          title = excluded.title,
          artist_name = excluded.artist_name,
          artist_id = COALESCE(excluded.artist_id, albums.artist_id),
          release_year = COALESCE(excluded.release_year, albums.release_year),
          track_count = COALESCE(excluded.track_count, albums.track_count),
          genres_json = excluded.genres_json,
          country = COALESCE(excluded.country, albums.country),
          artwork_url = COALESCE(excluded.artwork_url, albums.artwork_url),
          availability = excluded.availability,
          is_saved = excluded.is_saved,
          saved_at = excluded.saved_at,
          updated_at = excluded.updated_at
        ''',
        [
          album.id,
          album.title,
          album.artistName,
          album.artistId,
          album.providerType.id,
          album.providerAlbumId,
          album.releaseYear,
          album.trackCount,
          jsonEncode(album.genres),
          album.country,
          album.artworkUrl,
          album.availability.name,
          nextSaved ? 1 : 0,
          nextSaved ? now : null,
          now,
        ],
      );
      return nextSaved;
    });
  }

  Future<List<SavedAlbumEntry>> loadSavedAlbums() async {
    final museDb = await _getDb();
    final rows = await museDb.db.query(
      'albums',
      where: 'is_saved = 1',
      orderBy: 'saved_at DESC',
    );
    return [
      for (final row in rows)
        SavedAlbumEntry(
          album: Album(
            id: row['id']! as String,
            title: row['title']! as String,
            artistName: row['artist_name']! as String,
            providerType: MusicProviderType.fromId(
              row['provider_type']! as String,
            ),
            providerAlbumId: row['provider_album_id']! as String,
            artistId: row['artist_id'] as String?,
            releaseYear: row['release_year'] as int?,
            trackCount: row['track_count'] as int?,
            genres: _decodeStringList(row['genres_json']),
            country: row['country'] as String?,
            artworkUrl: row['artwork_url'] as String?,
            availability: PlaybackAvailability.fromName(
              row['availability']! as String,
            ),
          ),
          savedAt: DateTime.fromMillisecondsSinceEpoch(
            (row['saved_at'] as int?) ?? (row['updated_at']! as int),
          ),
        ),
    ];
  }

  // ── Followed Artists ───────────────────────────────────────────────────

  Future<bool> toggleFollowArtist(Artist artist) async {
    final museDb = await _getDb();
    return museDb.db.transaction((txn) async {
      final existing = await txn.query(
        'artists',
        columns: ['is_followed'],
        where: 'id = ?',
        whereArgs: [artist.id],
      );
      final currentlyFollowed =
          existing.isNotEmpty &&
          (existing.first['is_followed'] as int? ?? 0) == 1;
      final nextFollowed = !currentlyFollowed;
      final now = DateTime.now().millisecondsSinceEpoch;

      await txn.rawInsert(
        '''
        INSERT INTO artists (
          id, name, provider_type, provider_artist_id, genres_json,
          country, language, artwork_url, disambiguation,
          is_followed, followed_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          name = excluded.name,
          genres_json = excluded.genres_json,
          country = COALESCE(excluded.country, artists.country),
          language = COALESCE(excluded.language, artists.language),
          artwork_url = COALESCE(excluded.artwork_url, artists.artwork_url),
          disambiguation = COALESCE(excluded.disambiguation, artists.disambiguation),
          is_followed = excluded.is_followed,
          followed_at = excluded.followed_at,
          updated_at = excluded.updated_at
        ''',
        [
          artist.id,
          artist.name,
          artist.providerType.id,
          artist.providerArtistId,
          jsonEncode(artist.genres),
          artist.country,
          artist.language,
          artist.artworkUrl,
          artist.disambiguation,
          nextFollowed ? 1 : 0,
          nextFollowed ? now : null,
          now,
        ],
      );
      return nextFollowed;
    });
  }

  Future<List<FollowedArtistEntry>> loadFollowedArtists() async {
    final museDb = await _getDb();
    final rows = await museDb.db.query(
      'artists',
      where: 'is_followed = 1',
      orderBy: 'followed_at DESC',
    );
    return [
      for (final row in rows)
        FollowedArtistEntry(
          artist: Artist(
            id: row['id']! as String,
            name: row['name']! as String,
            providerType: MusicProviderType.fromId(
              row['provider_type']! as String,
            ),
            providerArtistId: row['provider_artist_id']! as String,
            genres: _decodeStringList(row['genres_json']),
            country: row['country'] as String?,
            language: row['language'] as String?,
            artworkUrl: row['artwork_url'] as String?,
            disambiguation: row['disambiguation'] as String?,
          ),
          followedAt: DateTime.fromMillisecondsSinceEpoch(
            (row['followed_at'] as int?) ?? (row['updated_at']! as int),
          ),
        ),
    ];
  }

  // ── Saved Radio Stations ───────────────────────────────────────────────

  Future<bool> toggleSaveRadioStation(RadioStation station) async {
    final museDb = await _getDb();
    return museDb.db.transaction((txn) async {
      final existing = await txn.query(
        'saved_radio_stations',
        columns: ['id'],
        where: 'id = ? OR station_uuid = ?',
        whereArgs: [station.id, station.stationUuid],
      );
      if (existing.isNotEmpty) {
        await txn.delete(
          'saved_radio_stations',
          where: 'id = ?',
          whereArgs: [existing.first['id']],
        );
        return false;
      }
      await txn.insert('saved_radio_stations', {
        'id': station.id,
        'station_uuid': station.stationUuid,
        'name': station.name,
        'stream_url': station.streamUrl,
        'country': station.country,
        'country_code': station.countryCode,
        'language': station.language,
        'tags_json': jsonEncode(station.tags),
        'codec': station.codec,
        'bitrate_kbps': station.bitrateKbps,
        'homepage_url': station.homepageUrl,
        'artwork_url': station.artworkUrl,
        'votes': station.votes,
        'is_playable': station.isPlayable ? 1 : 0,
        'saved_at': DateTime.now().millisecondsSinceEpoch,
      });
      return true;
    });
  }

  Future<List<SavedRadioStationEntry>> loadSavedStations() async {
    final museDb = await _getDb();
    final rows = await museDb.db.query(
      'saved_radio_stations',
      orderBy: 'saved_at DESC',
    );
    return [
      for (final row in rows)
        SavedRadioStationEntry(
          station: RadioStation(
            id: row['id']! as String,
            stationUuid: row['station_uuid']! as String,
            name: row['name']! as String,
            streamUrl: row['stream_url']! as String,
            country: row['country'] as String?,
            countryCode: row['country_code'] as String?,
            language: row['language'] as String?,
            tags: _decodeStringList(row['tags_json']),
            codec: row['codec'] as String?,
            bitrateKbps: row['bitrate_kbps'] as int?,
            homepageUrl: row['homepage_url'] as String?,
            artworkUrl: row['artwork_url'] as String?,
            votes: (row['votes'] as int?) ?? 0,
            isPlayable: (row['is_playable'] as int? ?? 1) == 1,
          ),
          savedAt: DateTime.fromMillisecondsSinceEpoch(row['saved_at']! as int),
        ),
    ];
  }

  // ── Listening History ──────────────────────────────────────────────────

  Future<int> recordListeningEvent({
    required Track track,
    required MusicProviderType sourceProvider,
    int durationListenedMs = 0,
    bool completed = false,
    bool skipped = false,
  }) async {
    final museDb = await _getDb();
    return museDb.db.transaction((txn) async {
      await _upsertTrackTx(txn, track);
      return txn.insert('listening_history', {
        'track_id': track.id,
        'played_at': DateTime.now().millisecondsSinceEpoch,
        'duration_listened_ms': durationListenedMs,
        'completed': completed ? 1 : 0,
        'skipped': skipped ? 1 : 0,
        'source_provider': sourceProvider.id,
      });
    });
  }

  Future<void> updateListeningOutcome({
    required int historyId,
    required int durationListenedMs,
    bool completed = false,
    bool skipped = false,
  }) async {
    final museDb = await _getDb();
    await museDb.db.update(
      'listening_history',
      {
        'duration_listened_ms': durationListenedMs,
        'completed': completed ? 1 : 0,
        'skipped': skipped ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [historyId],
    );
  }

  Future<List<ListeningHistoryEntry>> loadListeningHistory({
    int limit = 100,
  }) async {
    final museDb = await _getDb();
    final rows = await museDb.db.query(
      'listening_history',
      orderBy: 'played_at DESC, id DESC',
      limit: limit,
    );
    if (rows.isEmpty) return const [];
    final tracksById = await _loadTracksByIds(museDb.db, [
      for (final r in rows) r['track_id']! as String,
    ]);

    return [
      for (final row in rows)
        if (tracksById[row['track_id'] as String] case final track?)
          ListeningHistoryEntry(
            id: row['id']! as int,
            track: track,
            playedAt: DateTime.fromMillisecondsSinceEpoch(
              row['played_at']! as int,
            ),
            durationListenedMs: (row['duration_listened_ms'] as int?) ?? 0,
            completed: (row['completed'] as int? ?? 0) == 1,
            skipped: (row['skipped'] as int? ?? 0) == 1,
            sourceProvider: MusicProviderType.fromId(
              row['source_provider']! as String,
            ),
          ),
    ];
  }

  Future<void> deleteHistoryEntry(int historyId) async {
    final museDb = await _getDb();
    await museDb.db.delete(
      'listening_history',
      where: 'id = ?',
      whereArgs: [historyId],
    );
  }

  Future<void> clearListeningHistory() async {
    final museDb = await _getDb();
    await museDb.db.delete('listening_history');
  }

  // ── Playlists ──────────────────────────────────────────────────────────

  Future<MusePlaylist> createPlaylist({
    required String name,
    String description = '',
  }) async {
    final museDb = await _getDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanName = name.trim().isEmpty ? 'Untitled Playlist' : name.trim();
    final id = 'pl_${now}_${Random().nextInt(9999)}';

    await museDb.db.insert('playlists', {
      'id': id,
      'name': cleanName,
      'description': description.trim(),
      'created_at': now,
      'updated_at': now,
    });

    final ts = DateTime.fromMillisecondsSinceEpoch(now);
    return MusePlaylist(
      id: id,
      name: cleanName,
      description: description.trim(),
      trackCount: 0,
      createdAt: ts,
      updatedAt: ts,
    );
  }

  Future<void> renamePlaylist({
    required String playlistId,
    required String name,
    String? description,
  }) async {
    final museDb = await _getDb();
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;

    await museDb.db.update(
      'playlists',
      {
        'name': cleanName,
        'description': ?description?.trim(),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  Future<void> deletePlaylist(String playlistId) async {
    final museDb = await _getDb();
    await museDb.db.delete(
      'playlists',
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  Future<bool> addTrackToPlaylist({
    required String playlistId,
    required Track track,
  }) async {
    final museDb = await _getDb();
    return museDb.db.transaction((txn) async {
      await _upsertTrackTx(txn, track);
      final existing = await txn.query(
        'playlist_tracks',
        columns: ['track_id'],
        where: 'playlist_id = ? AND track_id = ?',
        whereArgs: [playlistId, track.id],
      );
      if (existing.isNotEmpty) return false;

      final maxPosRows = await txn.rawQuery(
        'SELECT COALESCE(MAX(position), -1) AS max_pos FROM playlist_tracks WHERE playlist_id = ?',
        [playlistId],
      );
      final nextPos = ((maxPosRows.first['max_pos'] as int?) ?? -1) + 1;
      final now = DateTime.now().millisecondsSinceEpoch;

      await txn.insert('playlist_tracks', {
        'playlist_id': playlistId,
        'track_id': track.id,
        'position': nextPos,
        'added_at': now,
      });
      await txn.update(
        'playlists',
        {'updated_at': now},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
      return true;
    });
  }

  Future<void> removeTrackFromPlaylist({
    required String playlistId,
    required String trackId,
  }) async {
    final museDb = await _getDb();
    await museDb.db.transaction((txn) async {
      await txn.delete(
        'playlist_tracks',
        where: 'playlist_id = ? AND track_id = ?',
        whereArgs: [playlistId, trackId],
      );
      final remaining = await txn.query(
        'playlist_tracks',
        columns: ['track_id'],
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
        orderBy: 'position ASC',
      );
      for (int i = 0; i < remaining.length; i++) {
        await txn.update(
          'playlist_tracks',
          {'position': i},
          where: 'playlist_id = ? AND track_id = ?',
          whereArgs: [playlistId, remaining[i]['track_id']],
        );
      }
      await txn.update(
        'playlists',
        {'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
  }

  /// Reorders tracks using Flutter's `onReorderItem` post-removal [newIndex].
  Future<void> reorderPlaylistTracks({
    required String playlistId,
    required int oldIndex,
    required int newIndex,
  }) async {
    final museDb = await _getDb();
    await museDb.db.transaction((txn) async {
      final rows = await txn.query(
        'playlist_tracks',
        columns: ['track_id'],
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
        orderBy: 'position ASC',
      );
      if (oldIndex < 0 || oldIndex >= rows.length) return;
      final ids = [for (final r in rows) r['track_id']! as String];
      final target = newIndex.clamp(0, ids.length - 1);
      final moved = ids.removeAt(oldIndex);
      ids.insert(target, moved);

      for (int i = 0; i < ids.length; i++) {
        await txn.update(
          'playlist_tracks',
          {'position': i},
          where: 'playlist_id = ? AND track_id = ?',
          whereArgs: [playlistId, ids[i]],
        );
      }
      await txn.update(
        'playlists',
        {'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
  }

  Future<List<MusePlaylist>> loadPlaylists() async {
    final museDb = await _getDb();
    final rows = await museDb.db.rawQuery('''
      SELECT
        p.*,
        (SELECT COUNT(*) FROM playlist_tracks pt WHERE pt.playlist_id = p.id) AS track_count,
        (
          SELECT t.artwork_url
          FROM playlist_tracks pt
          JOIN tracks t ON t.id = pt.track_id
          WHERE pt.playlist_id = p.id AND t.artwork_url IS NOT NULL
          ORDER BY pt.position ASC
          LIMIT 1
        ) AS cover_artwork_url
      FROM playlists p
      ORDER BY p.updated_at DESC
    ''');

    return [for (final row in rows) _playlistFromRow(row)];
  }

  Future<MusePlaylistDetail?> loadPlaylistDetail(String playlistId) async {
    final museDb = await _getDb();
    final pRows = await museDb.db.rawQuery(
      '''
      SELECT
        p.*,
        (SELECT COUNT(*) FROM playlist_tracks pt WHERE pt.playlist_id = p.id) AS track_count,
        NULL AS cover_artwork_url
      FROM playlists p
      WHERE p.id = ?
      ''',
      [playlistId],
    );
    if (pRows.isEmpty) return null;

    final linkRows = await museDb.db.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position ASC',
    );
    final tracksById = await _loadTracksByIds(museDb.db, [
      for (final r in linkRows) r['track_id']! as String,
    ]);

    final entries = [
      for (final row in linkRows)
        if (tracksById[row['track_id'] as String] case final track?)
          PlaylistTrackEntry(
            track: track,
            position: row['position']! as int,
            addedAt: DateTime.fromMillisecondsSinceEpoch(
              row['added_at']! as int,
            ),
          ),
    ];

    return MusePlaylistDetail(
      playlist: _playlistFromRow(pRows.first),
      entries: entries,
    );
  }

  // ── User Preferences ───────────────────────────────────────────────────

  Future<void> setPreference(String key, String value) async {
    final museDb = await _getDb();
    await museDb.db.rawInsert(
      '''
      INSERT INTO user_preferences (pref_key, pref_value, updated_at)
      VALUES (?, ?, ?)
      ON CONFLICT(pref_key) DO UPDATE SET
        pref_value = excluded.pref_value,
        updated_at = excluded.updated_at
      ''',
      [key, value, DateTime.now().millisecondsSinceEpoch],
    );
  }

  Future<String?> getPreference(String key) async {
    final museDb = await _getDb();
    final rows = await museDb.db.query(
      'user_preferences',
      columns: ['pref_value'],
      where: 'pref_key = ?',
      whereArgs: [key],
    );
    if (rows.isEmpty) return null;
    return rows.first['pref_value'] as String?;
  }

  // ── Export / Import (Cloud Sync & Local Backup) ─────────────────────

  /// Serializes all library tables into a JSON-safe map for backup.
  Future<Map<String, dynamic>> exportAllData() async {
    final museDb = await _getDb();
    return LibrarySerializer.exportDatabase(museDb);
  }

  /// Replaces the entire local library with data from a backup map.
  Future<ImportResult> importAllData(Map<String, dynamic> data) async {
    final museDb = await _getDb();
    return LibrarySerializer.importDatabase(museDb, data);
  }

  // ── Snapshot ───────────────────────────────────────────────────────────

  Future<LibrarySnapshot> loadSnapshot() async {
    final results = await Future.wait<dynamic>([
      loadLikedTracks(),
      loadSavedAlbums(),
      loadFollowedArtists(),
      loadSavedStations(),
      loadPlaylists(),
      loadListeningHistory(),
    ]);
    return LibrarySnapshot(
      likedTracks: results[0] as List<LikedTrackEntry>,
      savedAlbums: results[1] as List<SavedAlbumEntry>,
      followedArtists: results[2] as List<FollowedArtistEntry>,
      savedStations: results[3] as List<SavedRadioStationEntry>,
      playlists: results[4] as List<MusePlaylist>,
      history: results[5] as List<ListeningHistoryEntry>,
    );
  }

  // ── Row Mappers ────────────────────────────────────────────────────────

  TrackSource _sourceFromRow(Map<String, Object?> row) {
    final providerType = MusicProviderType.fromId(
      row['provider_type']! as String,
    );
    final licenseName = row['license_name'] as String?;
    return TrackSource(
      providerType: providerType,
      providerTrackId: row['provider_track_id']! as String,
      availability: PlaybackAvailability.fromName(
        row['availability']! as String,
      ),
      streamUrl: row['stream_url'] as String?,
      externalUrl: row['external_url'] as String?,
      licenseName: licenseName,
      attributionText: row['attribution_text'] as String?,
      bitrateKbps: row['bitrate_kbps'] as int?,
      supportsBackgroundPlayback:
          (row['supports_background_playback'] as int? ?? 0) == 1,
      isPreviewClip:
          providerType == MusicProviderType.deezer ||
          providerType == MusicProviderType.itunes ||
          licenseName == '30s Preview',
    );
  }

  Track _trackFromRow(Map<String, Object?> row, List<TrackSource> sources) {
    final durationMs = row['duration_ms'] as int?;
    return Track(
      id: row['id']! as String,
      title: row['title']! as String,
      artistName: row['artist_name']! as String,
      artistId: row['artist_id'] as String?,
      albumTitle: row['album_title'] as String?,
      albumId: row['album_id'] as String?,
      duration: durationMs != null ? Duration(milliseconds: durationMs) : null,
      genres: _decodeStringList(row['genres_json']),
      language: row['language'] as String?,
      country: row['country'] as String?,
      artworkUrl: row['artwork_url'] as String?,
      releaseYear: row['release_year'] as int?,
      sources: sources,
    );
  }

  MusePlaylist _playlistFromRow(Map<String, Object?> row) {
    return MusePlaylist(
      id: row['id']! as String,
      name: row['name']! as String,
      description: (row['description'] as String?) ?? '',
      trackCount: (row['track_count'] as int?) ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at']! as int),
      coverArtworkUrl: row['cover_artwork_url'] as String?,
    );
  }

  List<String> _decodeStringList(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } catch (_) {}
    return const [];
  }
}

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Normalized local SQLite database for MUSE (Phase 6).
///
/// Supports Android (`sqflite` native SQLite) and Windows/macOS/Linux
/// (`sqflite_common_ffi` + bundled `sqlite3`), plus isolated in-memory
/// instances for unit and widget tests.
class MuseDatabase {
  MuseDatabase._(this.db);

  static const int schemaVersion = 1;
  static const String databaseFileName = 'muse_library.db';

  static bool _ffiInitialized = false;

  final Database db;

  /// Ensures FFI SQLite is initialized once on desktop and test VMs.
  static void ensureFfiInitialized() {
    if (_ffiInitialized) return;
    sqfliteFfiInit();
    _ffiInitialized = true;
  }

  static bool get _shouldUseFfi =>
      !kIsWeb &&
      (Platform.isWindows ||
          Platform.isLinux ||
          Platform.isMacOS ||
          Platform.environment.containsKey('FLUTTER_TEST'));

  /// Opens the default platform database (or an isolated in-memory database
  /// automatically when running inside `flutter test`).
  static Future<MuseDatabase> openDefault() async {
    if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) {
      return openInMemory();
    }

    if (_shouldUseFfi) {
      ensureFfiInitialized();
      final dbPath = await _resolveDesktopDatabasePath();
      return _openWithFactory(databaseFactoryFfi, dbPath, singleInstance: true);
    }

    final baseDir = await databaseFactorySqflitePlugin.getDatabasesPath();
    final dbPath = p.join(baseDir, databaseFileName);
    return _openWithFactory(
      databaseFactorySqflitePlugin,
      dbPath,
      singleInstance: true,
    );
  }

  /// Opens an isolated in-memory SQLite database (ideal for unit & widget tests).
  static Future<MuseDatabase> openInMemory() async {
    ensureFfiInitialized();
    return _openWithFactory(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
      singleInstance: false,
    );
  }

  static Future<String> _resolveDesktopDatabasePath() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final dbDir = Directory(p.join(supportDir.path, 'databases'));
      if (!dbDir.existsSync()) {
        dbDir.createSync(recursive: true);
      }
      return p.join(dbDir.path, databaseFileName);
    } catch (_) {
      final fallbackDir = await databaseFactoryFfi.getDatabasesPath();
      return p.join(fallbackDir, databaseFileName);
    }
  }

  static Future<MuseDatabase> _openWithFactory(
    DatabaseFactory factory,
    String path, {
    required bool singleInstance,
  }) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: singleInstance,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _createSchemaV1(db);
        },
      ),
    );
    return MuseDatabase._(db);
  }

  static Future<void> _createSchemaV1(Database db) async {
    final batch = db.batch();

    batch.execute('''
      CREATE TABLE artists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        provider_type TEXT NOT NULL,
        provider_artist_id TEXT NOT NULL,
        genres_json TEXT NOT NULL DEFAULT '[]',
        country TEXT,
        language TEXT,
        artwork_url TEXT,
        disambiguation TEXT,
        is_followed INTEGER NOT NULL DEFAULT 0,
        followed_at INTEGER,
        updated_at INTEGER NOT NULL,
        UNIQUE(provider_type, provider_artist_id)
      )
    ''');

    batch.execute('''
      CREATE TABLE albums (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        artist_name TEXT NOT NULL,
        artist_id TEXT,
        provider_type TEXT NOT NULL,
        provider_album_id TEXT NOT NULL,
        release_year INTEGER,
        track_count INTEGER,
        genres_json TEXT NOT NULL DEFAULT '[]',
        country TEXT,
        artwork_url TEXT,
        availability TEXT NOT NULL,
        is_saved INTEGER NOT NULL DEFAULT 0,
        saved_at INTEGER,
        updated_at INTEGER NOT NULL,
        UNIQUE(provider_type, provider_album_id)
      )
    ''');

    batch.execute('''
      CREATE TABLE tracks (
        id TEXT PRIMARY KEY,
        canonical_key TEXT NOT NULL,
        title TEXT NOT NULL,
        artist_name TEXT NOT NULL,
        artist_id TEXT,
        album_title TEXT,
        album_id TEXT,
        duration_ms INTEGER,
        genres_json TEXT NOT NULL DEFAULT '[]',
        language TEXT,
        country TEXT,
        artwork_url TEXT,
        release_year INTEGER,
        updated_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE track_sources (
        source_key TEXT PRIMARY KEY,
        track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
        provider_type TEXT NOT NULL,
        provider_track_id TEXT NOT NULL,
        availability TEXT NOT NULL,
        stream_url TEXT,
        external_url TEXT,
        license_name TEXT,
        attribution_text TEXT,
        bitrate_kbps INTEGER,
        supports_background_playback INTEGER NOT NULL DEFAULT 0,
        UNIQUE(provider_type, provider_track_id)
      )
    ''');

    batch.execute('''
      CREATE TABLE liked_tracks (
        track_id TEXT PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
        liked_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE playlist_tracks (
        playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
        track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, track_id)
      )
    ''');

    batch.execute('''
      CREATE TABLE listening_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
        played_at INTEGER NOT NULL,
        duration_listened_ms INTEGER NOT NULL DEFAULT 0,
        completed INTEGER NOT NULL DEFAULT 0,
        skipped INTEGER NOT NULL DEFAULT 0,
        source_provider TEXT NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE saved_radio_stations (
        id TEXT PRIMARY KEY,
        station_uuid TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        stream_url TEXT NOT NULL,
        country TEXT,
        country_code TEXT,
        language TEXT,
        tags_json TEXT NOT NULL DEFAULT '[]',
        codec TEXT,
        bitrate_kbps INTEGER,
        homepage_url TEXT,
        artwork_url TEXT,
        votes INTEGER NOT NULL DEFAULT 0,
        is_playable INTEGER NOT NULL DEFAULT 1,
        saved_at INTEGER NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE user_preferences (
        pref_key TEXT PRIMARY KEY,
        pref_value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    batch.execute(
      'CREATE INDEX idx_track_sources_track ON track_sources(track_id)',
    );
    batch.execute(
      'CREATE INDEX idx_liked_tracks_time ON liked_tracks(liked_at DESC)',
    );
    batch.execute(
      'CREATE INDEX idx_playlist_tracks_pos ON playlist_tracks(playlist_id, position)',
    );
    batch.execute(
      'CREATE INDEX idx_history_played_at ON listening_history(played_at DESC)',
    );

    await batch.commit(noResult: true);
  }

  Future<void> close() => db.close();
}

import 'package:sqflite/sqflite.dart';

import '../../../core/storage/muse_database.dart';

/// Serializes and deserializes the entire MUSE SQLite library to/from a
/// JSON-compatible Map for cloud backup and local file export/import.
class LibrarySerializer {
  static const int backupFormatVersion = 1;

  static const _exportTables = [
    'tracks',
    'track_sources',
    'albums',
    'artists',
    'liked_tracks',
    'playlists',
    'playlist_tracks',
    'saved_radio_stations',
    'listening_history',
    'user_preferences',
  ];

  /// Exports the full SQLite library to a serializable map.
  static Future<Map<String, dynamic>> exportDatabase(
    MuseDatabase museDb,
  ) async {
    final db = museDb.db;
    final data = <String, dynamic>{
      'format_version': backupFormatVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'app_version': '1.0.0',
    };

    for (final table in _exportTables) {
      try {
        final rows = await db.query(table);
        data[table] = rows;
      } catch (_) {
        data[table] = <Map<String, dynamic>>[];
      }
    }

    return data;
  }

  /// Imports a previously exported backup into the SQLite library.
  ///
  /// **Replaces** all existing data. Runs inside a transaction with
  /// foreign keys temporarily disabled to avoid ordering issues.
  static Future<ImportResult> importDatabase(
    MuseDatabase museDb,
    Map<String, dynamic> data,
  ) async {
    final hasAnyExportTable = _exportTables.any((t) => data[t] is List);
    if (!hasAnyExportTable) {
      return const ImportResult(totalRows: 0);
    }

    final db = museDb.db;
    int totalImported = 0;

    // Import in FK-safe order: parent tables first.
    const importOrder = [
      'user_preferences',
      'tracks',
      'track_sources',
      'albums',
      'artists',
      'liked_tracks',
      'playlists',
      'playlist_tracks',
      'saved_radio_stations',
      'listening_history',
    ];

    await db.transaction((txn) async {
      await txn.execute('PRAGMA foreign_keys = OFF');

      for (final table in importOrder) {
        final rows = data[table];
        if (rows is! List) continue;

        await txn.delete(table);

        for (final row in rows) {
          if (row is! Map) continue;
          final cleanRow = <String, Object?>{
            for (final e in row.entries)
              if (e.key is String)
                e.key as String: e.value is bool
                    ? ((e.value as bool) ? 1 : 0)
                    : e.value,
          };
          try {
            await txn.insert(
              table,
              cleanRow,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            totalImported++;
          } catch (_) {
            // Skip malformed rows silently.
          }
        }
      }

      await txn.execute('PRAGMA foreign_keys = ON');
    });

    return ImportResult(totalRows: totalImported);
  }
}

/// Result of a library import operation.
class ImportResult {
  const ImportResult({this.totalRows = 0});

  final int totalRows;
}

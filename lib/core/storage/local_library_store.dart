import 'dart:convert';
import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/music_source.dart';
import '../../data/models/track.dart';

/// Persisted metadata record for an imported local audio file.
@immutable
class LocalTrackRecord {
  const LocalTrackRecord({
    required this.filePath,
    required this.title,
    required this.artist,
    this.album,
    this.durationMs,
    this.genres = const [],
    this.language,
    this.releaseYear,
    this.bitrateKbps,
    this.hasEmbeddedLyrics = false,
  });

  final String filePath;
  final String title;
  final String artist;
  final String? album;
  final int? durationMs;
  final List<String> genres;
  final String? language;
  final int? releaseYear;
  final int? bitrateKbps;
  final bool hasEmbeddedLyrics;

  Track toTrack() {
    return Track(
      id: 'loc_${filePath.hashCode.toUnsigned(32)}',
      title: title,
      artistName: artist,
      albumTitle: album,
      duration: durationMs != null && durationMs! > 0
          ? Duration(milliseconds: durationMs!)
          : null,
      genres: genres,
      language: language,
      releaseYear: releaseYear,
      sources: [
        TrackSource(
          providerType: MusicProviderType.local,
          providerTrackId: filePath,
          availability: PlaybackAvailability.directAudio,
          streamUrl: Uri.file(filePath).toString(),
          bitrateKbps: bitrateKbps,
          supportsBackgroundPlayback: true,
        ),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'filePath': filePath,
    'title': title,
    'artist': artist,
    'album': album,
    'durationMs': durationMs,
    'genres': genres,
    'language': language,
    'releaseYear': releaseYear,
    'bitrateKbps': bitrateKbps,
    'hasEmbeddedLyrics': hasEmbeddedLyrics,
  };

  factory LocalTrackRecord.fromJson(Map<String, dynamic> json) {
    final rawGenres = json['genres'];
    return LocalTrackRecord(
      filePath: (json['filePath'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Untitled',
      artist: (json['artist'] as String?) ?? 'Unknown Artist',
      album: json['album'] as String?,
      durationMs: json['durationMs'] as int?,
      genres: rawGenres is List ? rawGenres.whereType<String>().toList() : [],
      language: json['language'] as String?,
      releaseYear: json['releaseYear'] as int?,
      bitrateKbps: json['bitrateKbps'] as int?,
      hasEmbeddedLyrics: json['hasEmbeddedLyrics'] == true,
    );
  }
}

/// Manages local audio metadata extraction and persistence across Android &
/// Windows.
class LocalLibraryStore {
  LocalLibraryStore({this._prefs});

  static const String _storageKey = 'muse_local_tracks_v1';
  static const List<String> supportedExtensions = [
    'mp3',
    'flac',
    'm4a',
    'aac',
    'ogg',
    'opus',
    'wav',
  ];

  final SharedPreferencesAsync? _prefs;

  Future<List<LocalTrackRecord>> loadTracks() async {
    String? raw;
    if (_prefs != null) {
      raw = await _prefs.getString(_storageKey);
    } else {
      final prefs = await SharedPreferences.getInstance();
      raw = prefs.getString(_storageKey);
    }
    if (raw == null || raw.trim().isEmpty) return const [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(LocalTrackRecord.fromJson)
          .where((r) => r.filePath.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveTracks(List<LocalTrackRecord> records) async {
    final encoded = jsonEncode(records.map((r) => r.toJson()).toList());
    if (_prefs != null) {
      await _prefs.setString(_storageKey, encoded);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, encoded);
  }

  /// Parses tags from [filePaths], merges into saved local tracks, and persists.
  Future<List<LocalTrackRecord>> importFilePaths(List<String> filePaths) async {
    final existing = await loadTracks();
    final byPath = <String, LocalTrackRecord>{
      for (final r in existing) r.filePath: r,
    };

    for (final path in filePaths) {
      if (path.trim().isEmpty) continue;
      final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
      if (!supportedExtensions.contains(ext)) continue;
      final parsed = await readTrackMetadata(path);
      if (parsed != null) {
        byPath[parsed.filePath] = parsed;
      }
    }

    final updated = byPath.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    await _saveTracks(updated);
    return updated;
  }

  /// Scans a local directory recursively when filesystem access is permitted.
  Future<List<LocalTrackRecord>> scanDirectory(String directoryPath) async {
    final dir = Directory(directoryPath);
    if (!await dir.exists()) return loadTracks();

    final discoveredPaths = <String>[];
    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          final ext = p
              .extension(entity.path)
              .toLowerCase()
              .replaceFirst('.', '');
          if (supportedExtensions.contains(ext)) {
            discoveredPaths.add(entity.path);
          }
        }
      }
    } on FileSystemException {
      // Gracefully return what was readable so far if restricted folders exist.
    }

    return importFilePaths(discoveredPaths);
  }

  Future<List<LocalTrackRecord>> removeTrack(String filePath) async {
    final existing = await loadTracks();
    final updated = existing.where((r) => r.filePath != filePath).toList();
    await _saveTracks(updated);
    return updated;
  }

  Future<List<LocalTrackRecord>> clearAll() async {
    await _saveTracks(const []);
    return const [];
  }

  /// Reads ID3/Vorbis/MP4 tags via `audio_metadata_reader` with clean filename
  /// fallback (`Artist - Title.mp3`).
  Future<LocalTrackRecord?> readTrackMetadata(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return null;

    final fallback = _parseFilename(filePath);
    try {
      final metadata = readMetadata(file, getImage: false);
      final title = metadata.title?.trim();
      final artist = metadata.artist?.trim();
      final album = metadata.album?.trim();

      return LocalTrackRecord(
        filePath: filePath,
        title: (title != null && title.isNotEmpty) ? title : fallback.$2,
        artist: (artist != null && artist.isNotEmpty) ? artist : fallback.$1,
        album: (album != null && album.isNotEmpty) ? album : null,
        durationMs: metadata.duration?.inMilliseconds,
        genres: metadata.genres
            .map((g) => g.trim())
            .where((g) => g.isNotEmpty)
            .toList(),
        language: metadata.language?.trim(),
        releaseYear: metadata.year?.year,
        bitrateKbps: metadata.bitrate != null && metadata.bitrate! > 0
            ? (metadata.bitrate! > 1000
                  ? metadata.bitrate! ~/ 1000
                  : metadata.bitrate!)
            : null,
        hasEmbeddedLyrics:
            metadata.lyrics != null && metadata.lyrics!.trim().isNotEmpty,
      );
    } catch (_) {
      return LocalTrackRecord(
        filePath: filePath,
        title: fallback.$2,
        artist: fallback.$1,
      );
    }
  }

  /// Extracts embedded cover artwork bytes on demand (avoids bloating metadata
  /// cache during library scans).
  Future<Uint8List?> readEmbeddedArtwork(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return null;
    try {
      final metadata = readMetadata(file, getImage: true);
      if (metadata.pictures.isEmpty) return null;
      return metadata.pictures.first.bytes;
    } catch (_) {
      return null;
    }
  }

  (String artist, String title) _parseFilename(String filePath) {
    final baseName = p.basenameWithoutExtension(filePath).trim();
    final parts = baseName.split(' - ');
    if (parts.length >= 2) {
      final artist = parts.first.trim();
      final title = parts.sublist(1).join(' - ').trim();
      if (artist.isNotEmpty && title.isNotEmpty) {
        return (artist, title);
      }
    }
    return ('Local Artist', baseName.isEmpty ? 'Unknown Track' : baseName);
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';
import '../domain/download_models.dart';

/// Persisted download storage & HTTP file downloader for legally downloadable
/// direct-audio tracks (Creative Commons Jamendo, Audius streamable tracks,
/// direct MP3/M4A URLs). Never extracts or bypasses protected YouTube streams.
class DownloadRepository {
  DownloadRepository({
    http.Client? httpClient,
    Future<Directory> Function()? directoryProvider,
    this._prefs,
  }) : _httpClient = httpClient ?? http.Client(),
       _directoryProvider = directoryProvider ?? _defaultDirectoryProvider;

  static const String _storageKey = 'muse_downloaded_tracks_v1';

  final http.Client _httpClient;
  final Future<Directory> Function() _directoryProvider;
  final SharedPreferencesAsync? _prefs;

  static Future<Directory> _defaultDirectoryProvider() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'muse_downloads'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Loads persisted download records and prunes entries whose file vanished.
  Future<List<DownloadedTrackRecord>> loadRecords() async {
    try {
      String? raw;
      if (_prefs != null) {
        raw = await _prefs.getString(_storageKey);
      } else {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(_storageKey);
      }
      if (raw == null || raw.trim().isEmpty) return const [];

      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final records = <DownloadedTrackRecord>[];
      for (final item in decoded.whereType<Map<String, dynamic>>()) {
        final record = DownloadedTrackRecord.fromJson(item);
        if (record.trackId.isEmpty || record.filePath.isEmpty) continue;
        if (kIsWeb || File(record.filePath).existsSync()) {
          records.add(record);
        }
      }
      return records;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveRecords(List<DownloadedTrackRecord> records) async {
    try {
      final encoded = jsonEncode(records.map((r) => r.toJson()).toList());
      if (_prefs != null) {
        await _prefs.setString(_storageKey, encoded);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, encoded);
    } catch (_) {}
  }

  /// Returns the legal downloadable [TrackSource] when [track] provides a full
  /// direct audio URL (excluding previews & infinite live radio streams).
  TrackSource? findDownloadableSource(Track track) {
    for (final s in track.sources) {
      if (s.availability == PlaybackAvailability.directAudio &&
          !s.isPreviewClip &&
          s.providerType != MusicProviderType.radioBrowser &&
          s.streamUrl != null &&
          s.streamUrl!.startsWith('http')) {
        return s;
      }
    }
    return null;
  }

  /// Downloads [track] to local app storage, streaming progress via
  /// [onProgress] (`0.0..1.0`).
  Future<DownloadAttemptResult> downloadTrack(
    Track track, {
    void Function(double progress)? onProgress,
  }) async {
    if (kIsWeb) {
      return const DownloadAttemptResult(
        status: DownloadOutcomeStatus.requiresDirectSource,
        message: 'Offline file downloads are supported on Android & desktop.',
      );
    }

    final existing = await loadRecords();
    for (final rec in existing) {
      if (rec.trackId == track.id && File(rec.filePath).existsSync()) {
        return DownloadAttemptResult(
          status: DownloadOutcomeStatus.alreadyDownloaded,
          message: '"${track.title}" is already saved offline.',
          record: rec,
        );
      }
    }

    final source = findDownloadableSource(track);
    if (source == null || source.streamUrl == null) {
      return const DownloadAttemptResult(
        status: DownloadOutcomeStatus.requiresDirectSource,
        message:
            'Offline download is supported for Creative Commons / direct-audio songs and imported files. Online stream tracks cannot be saved under provider terms.',
      );
    }

    final uri = Uri.tryParse(source.streamUrl!);
    if (uri == null) {
      return const DownloadAttemptResult(
        status: DownloadOutcomeStatus.failed,
        message: 'Invalid audio download URL.',
      );
    }

    final dir = await _directoryProvider();
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }

    final safeId = track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final ext = _inferExtension(uri);
    final targetPath = p.join(dir.path, '$safeId.$ext');
    final tempFile = File('$targetPath.part');

    try {
      final request = http.Request('GET', uri);
      final response = await _httpClient
          .send(request)
          .timeout(const Duration(seconds: 30));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return DownloadAttemptResult(
          status: DownloadOutcomeStatus.failed,
          message: 'Download failed (HTTP ${response.statusCode}).',
        );
      }

      final totalBytes = response.contentLength ?? 0;
      var receivedBytes = 0;
      final sink = tempFile.openWrite();

      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          if (totalBytes > 0) {
            onProgress?.call((receivedBytes / totalBytes).clamp(0.05, 0.99));
          } else {
            onProgress?.call(0.5);
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final finalFile = File(targetPath);
      if (finalFile.existsSync()) {
        await finalFile.delete();
      }
      await tempFile.rename(targetPath);
      final statSize = await finalFile.length();
      onProgress?.call(1.0);

      final record = DownloadedTrackRecord(
        trackId: track.id,
        title: track.title,
        artist: track.artistName,
        albumTitle: track.albumTitle,
        artworkUrl: track.artworkUrl,
        durationMs: track.duration?.inMilliseconds,
        genres: track.genres,
        filePath: targetPath,
        fileSizeBytes: statSize,
        downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
        sourceProviderName: source.providerType.displayName,
        licenseName: source.licenseName,
      );

      final updated = [record, ...existing.where((r) => r.trackId != track.id)];
      await _saveRecords(updated);

      return DownloadAttemptResult(
        status: DownloadOutcomeStatus.downloaded,
        message: 'Downloaded "${track.title}" for offline playback.',
        record: record,
      );
    } catch (e) {
      if (tempFile.existsSync()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      return DownloadAttemptResult(
        status: DownloadOutcomeStatus.failed,
        message: 'Unable to download "${track.title}": $e',
      );
    }
  }

  Future<List<DownloadedTrackRecord>> removeDownload(String trackId) async {
    final existing = await loadRecords();
    final remaining = <DownloadedTrackRecord>[];
    for (final rec in existing) {
      if (rec.trackId == trackId) {
        final f = File(rec.filePath);
        if (f.existsSync()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      } else {
        remaining.add(rec);
      }
    }
    await _saveRecords(remaining);
    return remaining;
  }

  String _inferExtension(Uri uri) {
    final ext = p.extension(uri.path).toLowerCase().replaceFirst('.', '');
    if (const [
      'mp3',
      'm4a',
      'aac',
      'ogg',
      'flac',
      'opus',
      'wav',
    ].contains(ext)) {
      return ext;
    }
    return 'mp3';
  }
}

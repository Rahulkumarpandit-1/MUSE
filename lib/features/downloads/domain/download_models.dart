import 'package:flutter/foundation.dart';

import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';

/// Persisted offline downloaded audio track stored inside MUSE's app documents
/// directory and playable completely offline via `just_audio`.
@immutable
class DownloadedTrackRecord {
  const DownloadedTrackRecord({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.filePath,
    required this.downloadedAtMs,
    this.albumTitle,
    this.artworkUrl,
    this.durationMs,
    this.genres = const [],
    this.fileSizeBytes = 0,
    this.sourceProviderName,
    this.licenseName,
  });

  final String trackId;
  final String title;
  final String artist;
  final String filePath;
  final int downloadedAtMs;
  final String? albumTitle;
  final String? artworkUrl;
  final int? durationMs;
  final List<String> genres;
  final int fileSizeBytes;
  final String? sourceProviderName;
  final String? licenseName;

  DateTime get downloadedAt =>
      DateTime.fromMillisecondsSinceEpoch(downloadedAtMs);

  String get formattedSize {
    if (fileSizeBytes <= 0) return 'Offline';
    final mb = fileSizeBytes / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    final kb = (fileSizeBytes / 1024).round();
    return '$kb KB';
  }

  Track toTrack() {
    return Track(
      id: trackId,
      title: title,
      artistName: artist,
      albumTitle: albumTitle,
      duration: durationMs != null && durationMs! > 0
          ? Duration(milliseconds: durationMs!)
          : null,
      genres: genres,
      artworkUrl: artworkUrl,
      sources: [
        TrackSource(
          providerType: MusicProviderType.local,
          providerTrackId: filePath,
          availability: PlaybackAvailability.directAudio,
          streamUrl: Uri.file(filePath).toString(),
          licenseName: licenseName ?? 'Offline',
          attributionText: sourceProviderName != null
              ? 'Downloaded from $sourceProviderName'
              : 'Offline Download',
          supportsBackgroundPlayback: true,
        ),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'title': title,
    'artist': artist,
    'filePath': filePath,
    'downloadedAtMs': downloadedAtMs,
    'albumTitle': albumTitle,
    'artworkUrl': artworkUrl,
    'durationMs': durationMs,
    'genres': genres,
    'fileSizeBytes': fileSizeBytes,
    'sourceProviderName': sourceProviderName,
    'licenseName': licenseName,
  };

  factory DownloadedTrackRecord.fromJson(Map<String, dynamic> json) {
    final rawGenres = json['genres'];
    return DownloadedTrackRecord(
      trackId: (json['trackId'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Untitled',
      artist: (json['artist'] as String?) ?? 'Unknown Artist',
      filePath: (json['filePath'] as String?) ?? '',
      downloadedAtMs: (json['downloadedAtMs'] as int?) ?? 0,
      albumTitle: json['albumTitle'] as String?,
      artworkUrl: json['artworkUrl'] as String?,
      durationMs: json['durationMs'] as int?,
      genres: rawGenres is List ? rawGenres.whereType<String>().toList() : [],
      fileSizeBytes: (json['fileSizeBytes'] as int?) ?? 0,
      sourceProviderName: json['sourceProviderName'] as String?,
      licenseName: json['licenseName'] as String?,
    );
  }
}

/// Result of attempting to download a track for offline playback.
enum DownloadOutcomeStatus {
  downloaded,
  alreadyDownloaded,
  requiresDirectSource,
  failed,
}

@immutable
class DownloadAttemptResult {
  const DownloadAttemptResult({
    required this.status,
    required this.message,
    this.record,
  });

  final DownloadOutcomeStatus status;
  final String message;
  final DownloadedTrackRecord? record;

  bool get isSuccess =>
      status == DownloadOutcomeStatus.downloaded ||
      status == DownloadOutcomeStatus.alreadyDownloaded;
}

/// Reactive state of MUSE's offline download manager.
@immutable
class DownloadManagerState {
  const DownloadManagerState({
    this.records = const [],
    this.progressByTrackId = const {},
    this.isLoaded = false,
  });

  final List<DownloadedTrackRecord> records;
  final Map<String, double> progressByTrackId;
  final bool isLoaded;

  bool isDownloaded(String trackId) => records.any((r) => r.trackId == trackId);

  bool isDownloading(String trackId) => progressByTrackId.containsKey(trackId);

  double? progressFor(String trackId) => progressByTrackId[trackId];

  DownloadedTrackRecord? recordFor(String trackId) {
    for (final r in records) {
      if (r.trackId == trackId) return r;
    }
    return null;
  }

  int get totalBytes => records.fold<int>(0, (sum, r) => sum + r.fileSizeBytes);

  DownloadManagerState copyWith({
    List<DownloadedTrackRecord>? records,
    Map<String, double>? progressByTrackId,
    bool? isLoaded,
  }) {
    return DownloadManagerState(
      records: records ?? this.records,
      progressByTrackId: progressByTrackId ?? this.progressByTrackId,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

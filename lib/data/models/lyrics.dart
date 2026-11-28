import 'package:flutter/foundation.dart';

/// Identifies which source supplied lyrics for a track.
enum LyricsSourceType {
  embedded('Embedded Tag'),
  lrclib('LRCLIB'),
  netease('NetEase Music'),
  lyrist('Lyrist'),
  lyricsOvh('lyrics.ovh');

  const LyricsSourceType(this.displayName);

  final String displayName;
}

/// User-selectable primary lyrics provider preference.
enum MuseLyricsProviderPref {
  auto('auto', 'Auto (Synced First)'),
  lrclib('lrclib', 'LRCLIB (Synced)'),
  netease('netease', 'NetEase Music (Synced)'),
  lyrist('lyrist', 'Lyrist'),
  lyricsOvh('lyrics_ovh', 'lyrics.ovh');

  const MuseLyricsProviderPref(this.id, this.label);

  final String id;
  final String label;

  static MuseLyricsProviderPref fromId(String? id) {
    return MuseLyricsProviderPref.values.firstWhere(
      (p) => p.id == id,
      orElse: () => MuseLyricsProviderPref.auto,
    );
  }
}

/// Single timestamped line parsed from standard LRC `[mm:ss.xx]` format.
@immutable
class SyncedLyricLine {
  const SyncedLyricLine({required this.timestamp, required this.text});

  final Duration timestamp;
  final String text;
}

/// Result returned by a [LyricsProvider] and cached by [LyricsRepository].
@immutable
class LyricsResult {
  const LyricsResult({
    required this.trackTitle,
    required this.artistName,
    required this.source,
    this.plainLyrics,
    this.syncedLyrics,
    this.syncedLines = const [],
    this.isInstrumental = false,
    this.attemptedProviders = const [],
    this.providerErrors = const [],
  });

  final String trackTitle;
  final String artistName;
  final LyricsSourceType source;
  final String? plainLyrics;
  final String? syncedLyrics;
  final List<SyncedLyricLine> syncedLines;
  final bool isInstrumental;
  final List<String> attemptedProviders;
  final List<String> providerErrors;

  bool get hasSyncedLyrics => syncedLines.isNotEmpty;

  bool get hasLyrics =>
      isInstrumental ||
      (plainLyrics != null && plainLyrics!.trim().isNotEmpty) ||
      syncedLines.isNotEmpty;

  /// Returns plain text for display even when only synced LRC was returned.
  String get displayPlainText {
    if (plainLyrics != null && plainLyrics!.trim().isNotEmpty) {
      return plainLyrics!.trim();
    }
    if (syncedLines.isNotEmpty) {
      return syncedLines.map((l) => l.text).join('\n');
    }
    return '';
  }

  LyricsResult copyWith({
    List<String>? attemptedProviders,
    List<String>? providerErrors,
  }) {
    return LyricsResult(
      trackTitle: trackTitle,
      artistName: artistName,
      source: source,
      plainLyrics: plainLyrics,
      syncedLyrics: syncedLyrics,
      syncedLines: syncedLines,
      isInstrumental: isInstrumental,
      attemptedProviders: attemptedProviders ?? this.attemptedProviders,
      providerErrors: providerErrors ?? this.providerErrors,
    );
  }

  /// Parses standard LRC timestamps (`[01:23.45] text`) into sorted lines.
  static List<SyncedLyricLine> parseLrc(String? rawLrc) {
    if (rawLrc == null || rawLrc.trim().isEmpty) return const [];
    final lineRegex = RegExp(r'^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)$');
    final lines = <SyncedLyricLine>[];

    for (final rawLine in rawLrc.split('\n')) {
      final match = lineRegex.firstMatch(rawLine.trim());
      if (match == null) continue;
      final minutes = int.parse(match.group(1)!);
      final seconds = int.parse(match.group(2)!);
      final fracStr = match.group(3) ?? '0';
      final millis = int.parse(fracStr.padRight(3, '0').substring(0, 3));
      final text = match.group(4)!.trim();
      if (text.isEmpty) continue;
      lines.add(
        SyncedLyricLine(
          timestamp: Duration(
            minutes: minutes,
            seconds: seconds,
            milliseconds: millis,
          ),
          text: text,
        ),
      );
    }

    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }
}

/// Query parameters for resolving track lyrics across providers.
@immutable
class LyricsQuery {
  const LyricsQuery({
    required this.title,
    required this.artist,
    this.album,
    this.duration,
    this.localFilePath,
  });

  final String title;
  final String artist;
  final String? album;
  final Duration? duration;
  final String? localFilePath;

  String get cacheKey =>
      '${artist.trim().toLowerCase()}::${title.trim().toLowerCase()}::${localFilePath ?? ""}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LyricsQuery &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          duration == other.duration &&
          localFilePath == other.localFilePath;

  @override
  int get hashCode =>
      Object.hash(title, artist, album, duration, localFilePath);
}

/// Outcome returned by [LyricsRepository] after trying the fallback chain.
@immutable
class LyricsLookupOutcome {
  const LyricsLookupOutcome({
    this.result,
    this.attemptedProviders = const [],
    this.providerErrors = const [],
  });

  final LyricsResult? result;
  final List<String> attemptedProviders;
  final List<String> providerErrors;

  bool get found => result != null && result!.hasLyrics;
}

import '../models/lyrics.dart';

/// Contract implemented by every lyrics source in MUSE.
///
/// Multiple [LyricsProvider]s are chained inside [LyricsRepository] so if one
/// fails, rate-limits, or has no lyrics, the next provider is queried
/// automatically.
abstract interface class LyricsProvider {
  String get providerName;

  LyricsSourceType get sourceType;

  /// Returns [LyricsResult] if lyrics (or an instrumental marker) are found,
  /// or `null` when this source has no match for [query].
  Future<LyricsResult?> fetchLyrics(LyricsQuery query);
}

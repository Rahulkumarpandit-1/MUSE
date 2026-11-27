import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

import '../../core/errors/app_failure.dart';
import '../../core/network/muse_http_client.dart';
import '../models/lyrics.dart';
import 'lyrics_provider.dart';

/// Reads embedded lyrics (`USLT` / Vorbis `LYRICS` / MP4 `©lyr`) from a local
/// audio file when [LyricsQuery.localFilePath] is provided.
class EmbeddedLocalLyricsProvider implements LyricsProvider {
  const EmbeddedLocalLyricsProvider();

  @override
  String get providerName => 'Embedded Tag';

  @override
  LyricsSourceType get sourceType => LyricsSourceType.embedded;

  @override
  Future<LyricsResult?> fetchLyrics(LyricsQuery query) async {
    final path = query.localFilePath;
    if (path == null || path.trim().isEmpty) return null;

    final file = File(path);
    if (!await file.exists()) return null;

    try {
      final metadata = readMetadata(file, getImage: false);
      final raw = metadata.lyrics?.trim();
      if (raw == null || raw.isEmpty) return null;

      final parsedLrc = LyricsResult.parseLrc(raw);
      return LyricsResult(
        trackTitle: query.title,
        artistName: query.artist,
        source: sourceType,
        plainLyrics: parsedLrc.isEmpty ? raw : null,
        syncedLyrics: parsedLrc.isNotEmpty ? raw : null,
        syncedLines: parsedLrc,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Primary online lyrics provider powered by LRCLIB (`https://lrclib.net`).
///
/// Free, open-source, zero API key required. Supports both plain and synced
/// LRC lyrics as well as instrumental detection.
class LrclibLyricsProvider implements LyricsProvider {
  const LrclibLyricsProvider({required this.httpClient});

  static const String _host = 'lrclib.net';
  static const Duration _cacheTtl = Duration(minutes: 30);

  final MuseHttpClient httpClient;

  @override
  String get providerName => 'LRCLIB';

  @override
  LyricsSourceType get sourceType => LyricsSourceType.lrclib;

  @override
  Future<LyricsResult?> fetchLyrics(LyricsQuery query) async {
    final title = query.title.trim();
    final artist = query.artist.trim();
    if (title.isEmpty || artist.isEmpty) return null;

    // 1. Try exact match via `/api/get` first when album or duration is known,
    //    or try direct lookup before falling back to `/api/search`.
    final exactParams = <String, String>{
      'track_name': title,
      'artist_name': artist,
      if (query.album != null && query.album!.trim().isNotEmpty)
        'album_name': query.album!.trim(),
      if (query.duration != null && query.duration!.inSeconds > 0)
        'duration': query.duration!.inSeconds.toString(),
    };

    try {
      final exactUri = Uri.https(_host, '/api/get', exactParams);
      final json = await httpClient.getJsonMap(
        exactUri,
        providerName: providerName,
        cacheTtl: _cacheTtl,
      );
      final parsed = _parseRecord(json, query);
      if (parsed != null && parsed.hasLyrics) return parsed;
    } on ProviderFailure catch (e) {
      // 404 simply means no exact match — continue to `/api/search`.
      if (!e.message.contains('404')) rethrow;
    }

    // 2. Fallback to fuzzy search `/api/search`.
    final searchUri = Uri.https(_host, '/api/search', {
      'track_name': title,
      'artist_name': artist,
    });
    final list = await httpClient.getJsonList(
      searchUri,
      providerName: providerName,
      cacheTtl: _cacheTtl,
    );

    for (final item in list) {
      if (item is! Map<String, dynamic>) continue;
      final parsed = _parseRecord(item, query);
      if (parsed != null && parsed.hasLyrics) return parsed;
    }
    return null;
  }

  LyricsResult? _parseRecord(Map<String, dynamic> json, LyricsQuery query) {
    final instrumental = json['instrumental'] == true;
    final plain = (json['plainLyrics'] as String?)?.trim();
    final synced = (json['syncedLyrics'] as String?)?.trim();
    final syncedLines = LyricsResult.parseLrc(synced);

    final hasText =
        (plain != null && plain.isNotEmpty) || syncedLines.isNotEmpty;
    if (!instrumental && !hasText) return null;

    return LyricsResult(
      trackTitle: (json['trackName'] as String?)?.trim().isNotEmpty == true
          ? (json['trackName'] as String).trim()
          : query.title,
      artistName: (json['artistName'] as String?)?.trim().isNotEmpty == true
          ? (json['artistName'] as String).trim()
          : query.artist,
      source: sourceType,
      plainLyrics: plain?.isNotEmpty == true ? plain : null,
      syncedLyrics: synced?.isNotEmpty == true ? synced : null,
      syncedLines: syncedLines,
      isInstrumental: instrumental,
    );
  }
}

/// Secondary online fallback lyrics provider (`https://api.lyrics.ovh`).
///
/// Free REST endpoint requiring no API key; queried automatically whenever
/// primary providers fail or return no match.
class LyricsOvhProvider implements LyricsProvider {
  const LyricsOvhProvider({required this.httpClient});

  static const String _host = 'api.lyrics.ovh';
  static const Duration _cacheTtl = Duration(minutes: 30);

  final MuseHttpClient httpClient;

  @override
  String get providerName => 'lyrics.ovh';

  @override
  LyricsSourceType get sourceType => LyricsSourceType.lyricsOvh;

  @override
  Future<LyricsResult?> fetchLyrics(LyricsQuery query) async {
    final artist = query.artist.trim();
    final title = query.title.trim();
    if (artist.isEmpty || title.isEmpty) return null;

    final uri = Uri.https(
      _host,
      '/v1/${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}',
    );

    try {
      final json = await httpClient.getJsonMap(
        uri,
        providerName: providerName,
        cacheTtl: _cacheTtl,
      );
      final rawLyrics = (json['lyrics'] as String?)?.trim();
      if (rawLyrics == null || rawLyrics.isEmpty) return null;

      return LyricsResult(
        trackTitle: title,
        artistName: artist,
        source: sourceType,
        plainLyrics: rawLyrics,
      );
    } on ProviderFailure catch (e) {
      if (e.message.contains('404')) return null;
      rethrow;
    }
  }
}

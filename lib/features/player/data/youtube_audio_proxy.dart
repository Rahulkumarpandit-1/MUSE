import 'dart:async';
import 'dart:io';
import 'dart:math';

class _ProxyEntry {
  _ProxyEntry({
    required this.id,
    required this.upstreamUri,
    this.totalBytes,
    this.contentType = 'audio/mp4',
  });

  final String id;
  final Uri upstreamUri;
  int? totalBytes;
  String contentType;
}

/// Localhost (`127.0.0.1`) HTTP range-translating streaming proxy for YouTube
/// CDN audio streams.
///
/// Android's ExoPlayer (`just_audio`) issues unbounded `GET` requests that
/// YouTube's `googlevideo.com` CDN rejects with HTTP `403` on mobile carrier
/// networks (or on IPv4/IPv6 dual-stack mismatches). This proxy binds locally on
/// `127.0.0.1` and translates incoming requests into bounded `512 KB`
/// `Range: bytes=start-end` requests via `dart:io`'s [HttpClient], keeping full
/// background playback, seeking, and `AudioService` lock-screen controls active.
class YouTubeAudioProxy {
  YouTubeAudioProxy._();

  static final YouTubeAudioProxy instance = YouTubeAudioProxy._();

  static const int _chunkSize = 512 * 1024;
  static const int _maxEntries = 48;
  static const String _youtubeUserAgent =
      'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip';

  final Map<String, _ProxyEntry> _entriesById = {};
  final Map<String, _ProxyEntry> _entriesByUrl = {};
  final Map<String, ({int? totalBytes, String? contentType})> _hintsByUrl = {};

  HttpServer? _server;
  HttpClient? _httpClient;
  Future<void>? _starting;
  int _nextId = 0;

  /// Records known container metadata for [upstreamUrl] from `StreamManifest`
  /// so playback starts immediately without an initial probe request.
  void rememberStreamMetadata(
    String upstreamUrl, {
    int? totalBytes,
    String? contentType,
  }) {
    if (_hintsByUrl.length >= _maxEntries) {
      _hintsByUrl.remove(_hintsByUrl.keys.first);
    }
    _hintsByUrl[upstreamUrl] = (
      totalBytes: totalBytes != null && totalBytes > 0 ? totalBytes : null,
      contentType: contentType,
    );
    final existing = _entriesByUrl[upstreamUrl];
    if (existing != null) {
      if (totalBytes != null && totalBytes > 0) {
        existing.totalBytes = totalBytes;
      }
      if (contentType != null && contentType.isNotEmpty) {
        existing.contentType = contentType;
      }
    }
  }

  /// Ensures the loopback server is listening and returns a local `127.0.0.1`
  /// streaming URI for [upstreamUri].
  Future<Uri> proxiedUri(
    Uri upstreamUri, {
    int? knownSize,
    String? contentType,
  }) async {
    await _ensureStarted();

    final urlStr = upstreamUri.toString();
    final hint = _hintsByUrl[urlStr];
    final effectiveSize = (knownSize != null && knownSize > 0)
        ? knownSize
        : hint?.totalBytes;
    final effectiveType = (contentType != null && contentType.isNotEmpty)
        ? contentType
        : (hint?.contentType ?? _guessContentType(upstreamUri));

    final existing = _entriesByUrl[urlStr];
    if (existing != null) {
      if (effectiveSize != null) existing.totalBytes = effectiveSize;
      existing.contentType = effectiveType;
      return Uri.parse(
        'http://127.0.0.1:${_server!.port}/stream?id=${existing.id}',
      );
    }

    if (_entriesById.length >= _maxEntries) {
      final oldestKey = _entriesById.keys.first;
      final removed = _entriesById.remove(oldestKey);
      if (removed != null) {
        _entriesByUrl.remove(removed.upstreamUri.toString());
      }
    }

    final id = '${++_nextId}_${DateTime.now().millisecondsSinceEpoch}';
    final entry = _ProxyEntry(
      id: id,
      upstreamUri: upstreamUri,
      totalBytes: effectiveSize,
      contentType: effectiveType,
    );
    _entriesById[id] = entry;
    _entriesByUrl[urlStr] = entry;

    return Uri.parse('http://127.0.0.1:${_server!.port}/stream?id=$id');
  }

  String _guessContentType(Uri uri) {
    final mime = uri.queryParameters['mime']?.toLowerCase() ?? '';
    if (mime.contains('webm')) return 'audio/webm';
    return 'audio/mp4';
  }

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    if (_starting != null) {
      await _starting;
      return;
    }

    final completer = Completer<void>();
    _starting = completer.future;
    try {
      _httpClient ??= HttpClient()
        ..connectionTimeout = const Duration(seconds: 12)
        ..idleTimeout = const Duration(seconds: 20);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.idleTimeout = const Duration(minutes: 5);
      _server = server;
      unawaited(_serveRequests(server));
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      _starting = null;
    }
  }

  Future<void> _serveRequests(HttpServer server) async {
    await for (final req in server) {
      unawaited(_handleRequest(req));
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    final id = req.uri.queryParameters['id'];
    final entry = id != null ? _entriesById[id] : null;
    if (entry == null) {
      req.response.statusCode = HttpStatus.notFound;
      await _safeClose(req.response);
      return;
    }

    var clientClosed = false;
    StreamSubscription<List<int>>? activeUpSub;
    unawaited(
      req.response.done.then<void>(
        (_) {
          clientClosed = true;
          activeUpSub?.cancel();
        },
        onError: (_) {
          clientClosed = true;
          activeUpSub?.cancel();
        },
      ),
    );

    try {
      // Discover totalBytes via a 1-byte upstream range probe if unknown.
      if (entry.totalBytes == null || entry.totalBytes! <= 0) {
        final probed = await _openRange(entry.upstreamUri, 0, 0);
        if (probed == null) {
          req.response.statusCode = HttpStatus.badGateway;
          await _safeClose(req.response);
          return;
        }
        final parsedTotal = _parseTotalFromContentRange(
          probed.headers.value(HttpHeaders.contentRangeHeader),
        );
        if (parsedTotal != null && parsedTotal > 0) {
          entry.totalBytes = parsedTotal;
        }
        final probedMime = probed.headers.contentType?.mimeType;
        if (probedMime != null && probedMime.startsWith('audio/')) {
          entry.contentType = probedMime;
        }
        await probed.drain<void>();
      }

      final total = entry.totalBytes;
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      final parsedRange = _parseRange(rangeHeader, total);
      final start = parsedRange.start;
      final requestedEnd = parsedRange.end;

      final isHead = req.method.toUpperCase() == 'HEAD';
      final firstChunkEnd = requestedEnd != null
          ? min(start + _chunkSize - 1, requestedEnd)
          : start + _chunkSize - 1;
      HttpClientResponse? prefetchedChunk;
      if (!isHead) {
        // Validate the first upstream range BEFORE committing 206 +
        // Content-Length headers, so upstream 403/EOF fails cleanly with 502
        // instead of breaking the socket mid-header (`EOFException`).
        prefetchedChunk = await _openRange(
          entry.upstreamUri,
          start,
          firstChunkEnd,
        );
        if (prefetchedChunk == null) {
          req.response.statusCode = HttpStatus.badGateway;
          await _safeClose(req.response);
          return;
        }
      }

      req.response.statusCode = rangeHeader != null
          ? HttpStatus.partialContent
          : HttpStatus.ok;
      // Disable HTTP/1.1 keep-alive on loopback responses so Android OkHttp's
      // connection pool never reuses a half-closed socket (`EOFException`).
      req.response.persistentConnection = false;
      req.response.headers.set(HttpHeaders.connectionHeader, 'close');
      req.response.headers.set(
        HttpHeaders.contentTypeHeader,
        entry.contentType,
      );
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (total != null && requestedEnd != null) {
        final len = (requestedEnd - start + 1).clamp(0, total);
        req.response.contentLength = len;
        if (rangeHeader != null) {
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$requestedEnd/$total',
          );
        }
      }

      if (isHead) {
        await _safeClose(req.response);
        return;
      }

      var cursor = start;
      while (!clientClosed) {
        if (requestedEnd != null && cursor > requestedEnd) break;
        final chunkEnd = requestedEnd != null
            ? min(cursor + _chunkSize - 1, requestedEnd)
            : cursor + _chunkSize - 1;

        final upRes =
            prefetchedChunk ??
            await _openRange(entry.upstreamUri, cursor, chunkEnd);
        prefetchedChunk = null;
        if (upRes == null) {
          break;
        }

        // Update total if learned mid-stream cleanly.
        if (entry.totalBytes == null) {
          final parsedTotal = _parseTotalFromContentRange(
            upRes.headers.value(HttpHeaders.contentRangeHeader),
          );
          if (parsedTotal != null && parsedTotal > 0) {
            entry.totalBytes = parsedTotal;
          }
        }

        var received = 0;
        final chunkCompleter = Completer<void>();
        late StreamSubscription<List<int>> upSub;
        upSub = upRes.listen(
          (chunk) {
            if (clientClosed) {
              unawaited(upSub.cancel());
              if (!chunkCompleter.isCompleted) chunkCompleter.complete();
              return;
            }
            req.response.add(chunk);
            received += chunk.length;
          },
          onError: (_) {
            if (!chunkCompleter.isCompleted) chunkCompleter.complete();
          },
          onDone: () {
            if (!chunkCompleter.isCompleted) chunkCompleter.complete();
          },
          cancelOnError: true,
        );
        activeUpSub = upSub;
        await chunkCompleter.future;
        activeUpSub = null;

        if (clientClosed || received == 0) break;
        if (!clientClosed) {
          try {
            await req.response.flush();
          } catch (_) {
            clientClosed = true;
            break;
          }
        }
        cursor += received;
        if (entry.totalBytes != null && cursor >= entry.totalBytes!) break;
      }

      if (!clientClosed) {
        await req.response.flush();
      }
    } catch (_) {
      // Client aborted (seek/skip/dispose) or upstream closed cleanly.
    } finally {
      await _safeClose(req.response);
    }
  }

  Future<HttpClientResponse?> _openRange(Uri uri, int start, int end) async {
    final client = _httpClient;
    if (client == null) return null;

    // Try default client + YouTube Android UA, with one fresh-socket retry on
    // transient mobile-network drops so mid-song chunks never terminate early.
    const attempts = [
      (ytUa: false, closeSocket: false),
      (ytUa: true, closeSocket: false),
      (ytUa: true, closeSocket: true),
    ];
    for (final attempt in attempts) {
      try {
        final req = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 12));
        if (attempt.closeSocket) {
          req.persistentConnection = false;
        }
        if (attempt.ytUa) {
          req.headers.set(HttpHeaders.userAgentHeader, _youtubeUserAgent);
        }
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
        final res = await req.close().timeout(const Duration(seconds: 12));
        if (res.statusCode == HttpStatus.partialContent ||
            res.statusCode == HttpStatus.ok) {
          return res;
        }
        await res.drain<void>();
        if (res.statusCode != HttpStatus.forbidden && res.statusCode < 500) {
          return null;
        }
      } catch (_) {
        // Continue to next retry attempt on transient socket/timeout errors.
      }
    }
    return null;
  }

  ({int start, int? end}) _parseRange(String? header, int? totalBytes) {
    if (header == null || !header.startsWith('bytes=')) {
      return (start: 0, end: totalBytes != null ? totalBytes - 1 : null);
    }
    final spec = header.substring(6).split(',').first.trim();
    final parts = spec.split('-');
    final start = int.tryParse(parts.first.trim()) ?? 0;
    final rawEnd = parts.length > 1 ? int.tryParse(parts[1].trim()) : null;
    if (totalBytes != null) {
      final safeStart = start.clamp(0, totalBytes - 1);
      final safeEnd = (rawEnd ?? (totalBytes - 1)).clamp(
        safeStart,
        totalBytes - 1,
      );
      return (start: safeStart, end: safeEnd);
    }
    return (start: start, end: rawEnd);
  }

  int? _parseTotalFromContentRange(String? contentRange) {
    if (contentRange == null) return null;
    final slashIdx = contentRange.lastIndexOf('/');
    if (slashIdx < 0 || slashIdx + 1 >= contentRange.length) return null;
    return int.tryParse(contentRange.substring(slashIdx + 1).trim());
  }

  Future<void> _safeClose(HttpResponse response) async {
    try {
      await response.close();
    } catch (_) {}
  }

  Future<void> dispose() async {
    _entriesById.clear();
    _entriesByUrl.clear();
    _hintsByUrl.clear();
    _httpClient?.close(force: true);
    _httpClient = null;
    final s = _server;
    _server = null;
    if (s != null) {
      await s.close(force: true);
    }
  }
}

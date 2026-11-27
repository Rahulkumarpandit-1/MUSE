import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../errors/app_failure.dart';
import 'rate_limiter.dart';

class _CacheEntry<T> {
  const _CacheEntry(this.value, this.expiresAt);

  final T value;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Lightweight bounded in-memory TTL cache for API metadata responses.
class ResponseCache<T> {
  ResponseCache({this.maxEntries = 150});

  final int maxEntries;
  final Map<String, _CacheEntry<T>> _entries = {};

  T? get(String key) {
    final entry = _entries[key];
    if (entry == null) return null;
    if (entry.isExpired) {
      _entries.remove(key);
      return null;
    }
    return entry.value;
  }

  void set(String key, T value, {Duration ttl = const Duration(minutes: 10)}) {
    if (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = _CacheEntry(value, DateTime.now().add(ttl));
  }

  void clear() => _entries.clear();
}

/// Shared HTTP JSON client with response validation, TTL caching, in-flight
/// request deduplication, optional rate limiting, and typed error mapping.
class MuseHttpClient {
  MuseHttpClient({
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
    this.userAgent = 'MUSE/0.4.0 (personal-music-streaming-app)',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;
  final String userAgent;

  final ResponseCache<dynamic> _jsonCache = ResponseCache<dynamic>();
  final Map<String, Future<dynamic>> _inFlight = {};

  /// Fetches JSON (`Map<String, dynamic>` or `List<dynamic>`) from [uri].
  Future<dynamic> getJson(
    Uri uri, {
    required String providerName,
    Map<String, String>? headers,
    Duration? cacheTtl,
    RateLimiter? rateLimiter,
  }) async {
    final cacheKey = uri.toString();

    if (cacheTtl != null) {
      final cached = _jsonCache.get(cacheKey);
      if (cached != null) return cached;
    }

    // Deduplicate concurrent identical requests.
    final pending = _inFlight[cacheKey];
    if (pending != null) return pending;

    Future<dynamic> execute() async {
      final mergedHeaders = {
        'Accept': 'application/json',
        'User-Agent': userAgent,
        ...?headers,
      };

      final http.Response response;
      try {
        response = await _client
            .get(uri, headers: mergedHeaders)
            .timeout(timeout);
      } on TimeoutException catch (e) {
        throw TimeoutFailure(
          message: '$providerName request timed out.',
          cause: e,
        );
      } on SocketException catch (e) {
        throw NetworkFailure(
          message: '$providerName unreachable: network unavailable.',
          cause: e,
        );
      } on http.ClientException catch (e) {
        throw NetworkFailure(
          message: '$providerName HTTP client error.',
          cause: e,
        );
      }

      if (response.statusCode == 429 || response.statusCode == 503) {
        final retryAfterSeconds = int.tryParse(
          response.headers['retry-after'] ?? '',
        );
        throw RateLimitFailure(
          retryAfter: retryAfterSeconds != null
              ? Duration(seconds: retryAfterSeconds)
              : null,
          message: '$providerName rate limit reached (${response.statusCode}).',
        );
      }

      if (response.statusCode == 404) {
        throw ProviderFailure(
          providerName: providerName,
          message: '$providerName resource not found (404).',
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ProviderFailure(
          providerName: providerName,
          message: '$providerName returned HTTP ${response.statusCode}.',
        );
      }

      final dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } on FormatException catch (e) {
        throw ValidationFailure(
          message: '$providerName returned invalid JSON.',
          cause: e,
        );
      }

      if (cacheTtl != null) {
        _jsonCache.set(cacheKey, decoded, ttl: cacheTtl);
      }
      return decoded;
    }

    final future = rateLimiter != null
        ? rateLimiter.schedule(execute)
        : execute();

    _inFlight[cacheKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  /// Helper that validates the response is a JSON object.
  Future<Map<String, dynamic>> getJsonMap(
    Uri uri, {
    required String providerName,
    Map<String, String>? headers,
    Duration? cacheTtl,
    RateLimiter? rateLimiter,
  }) async {
    final decoded = await getJson(
      uri,
      providerName: providerName,
      headers: headers,
      cacheTtl: cacheTtl,
      rateLimiter: rateLimiter,
    );
    if (decoded is! Map<String, dynamic>) {
      throw ValidationFailure(
        message:
            '$providerName expected JSON object but got ${decoded.runtimeType}.',
      );
    }
    return decoded;
  }

  /// Helper that validates the response is a JSON array.
  Future<List<dynamic>> getJsonList(
    Uri uri, {
    required String providerName,
    Map<String, String>? headers,
    Duration? cacheTtl,
    RateLimiter? rateLimiter,
  }) async {
    final decoded = await getJson(
      uri,
      providerName: providerName,
      headers: headers,
      cacheTtl: cacheTtl,
      rateLimiter: rateLimiter,
    );
    if (decoded is! List<dynamic>) {
      throw ValidationFailure(
        message:
            '$providerName expected JSON list but got ${decoded.runtimeType}.',
      );
    }
    return decoded;
  }

  void clearCache() => _jsonCache.clear();

  void dispose() => _client.close();
}

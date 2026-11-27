import 'package:flutter/foundation.dart';

/// Base failure type used across repositories, providers, and storage.
///
/// Using a `sealed class` lets callers handle failure variants exhaustively
/// via Dart 3 pattern matching without catching raw strings or dynamic errors.
@immutable
sealed class AppFailure implements Exception {
  const AppFailure({required this.message, this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// Failure originating from a specific external or local music provider.
final class ProviderFailure extends AppFailure {
  const ProviderFailure({
    required this.providerName,
    required super.message,
    super.cause,
  });

  final String providerName;
}

/// Network connectivity or DNS failure.
final class NetworkFailure extends AppFailure {
  const NetworkFailure({
    super.message = 'Network connection failed.',
    super.cause,
  });
}

/// Request exceeded the allowed timeout window.
final class TimeoutFailure extends AppFailure {
  const TimeoutFailure({
    super.message = 'Request timed out. Please try again.',
    super.cause,
  });
}

/// Remote API rejected the request due to rate limiting (e.g. HTTP 429).
final class RateLimitFailure extends AppFailure {
  const RateLimitFailure({
    this.retryAfter,
    super.message = 'Rate limit reached. Please wait briefly.',
    super.cause,
  });

  final Duration? retryAfter;
}

/// Invalid or malformed response data from a provider API.
final class ValidationFailure extends AppFailure {
  const ValidationFailure({required super.message, super.cause});
}

/// Local SQLite / SharedPreferences read or write error.
final class StorageFailure extends AppFailure {
  const StorageFailure({required super.message, super.cause});
}

/// Source cannot be played directly inside MUSE's audio engine.
final class UnsupportedPlaybackFailure extends AppFailure {
  const UnsupportedPlaybackFailure({
    super.message = 'This item has no supported playback source.',
    super.cause,
  });
}

import 'dart:async';

/// Serialized rate limiter that enforces a minimum delay between operations.
///
/// Essential for APIs such as MusicBrainz that strictly enforce 1 request per
/// second per client and reject bursts with HTTP 503.
class RateLimiter {
  RateLimiter({required this.minInterval});

  final Duration minInterval;
  DateTime? _lastInvocation;
  Future<void> _queue = Future<void>.value();

  /// Runs [action] once the rate-limit slot is available.
  Future<T> schedule<T>(Future<T> Function() action) {
    final completer = Completer<T>();

    _queue = _queue.then((_) async {
      final now = DateTime.now();
      if (_lastInvocation != null) {
        final elapsed = now.difference(_lastInvocation!);
        if (elapsed < minInterval) {
          await Future<void>.delayed(minInterval - elapsed);
        }
      }
      _lastInvocation = DateTime.now();

      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });

    return completer.future;
  }
}

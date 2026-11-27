import '../../core/errors/app_failure.dart';
import '../../core/network/muse_http_client.dart';
import '../models/lyrics.dart';
import '../providers/lyrics_provider.dart';

/// Multi-provider lyrics repository with automatic fallback and caching.
///
/// Queries configured [LyricsProvider]s in priority order. If a provider fails
/// (network timeout, HTTP error, rate limit) or returns no match, the next
/// provider is tried automatically.
class LyricsRepository {
  LyricsRepository({required this._providers});

  final List<LyricsProvider> _providers;
  final ResponseCache<LyricsLookupOutcome> _cache =
      ResponseCache<LyricsLookupOutcome>(maxEntries: 100);

  Future<LyricsLookupOutcome> fetchLyrics(LyricsQuery query) async {
    if (query.title.trim().isEmpty || query.artist.trim().isEmpty) {
      return const LyricsLookupOutcome();
    }

    final cached = _cache.get(query.cacheKey);
    if (cached != null) return cached;

    final attempted = <String>[];
    final errors = <String>[];

    for (final provider in _providers) {
      attempted.add(provider.providerName);
      try {
        final result = await provider.fetchLyrics(query);
        if (result != null && result.hasLyrics) {
          final outcome = LyricsLookupOutcome(
            result: result.copyWith(
              attemptedProviders: List.unmodifiable(attempted),
              providerErrors: List.unmodifiable(errors),
            ),
            attemptedProviders: List.unmodifiable(attempted),
            providerErrors: List.unmodifiable(errors),
          );
          _cache.set(query.cacheKey, outcome, ttl: const Duration(minutes: 30));
          return outcome;
        }
      } on AppFailure catch (e) {
        errors.add('${provider.providerName}: ${e.message}');
      } catch (e) {
        errors.add('${provider.providerName}: $e');
      }
    }

    final miss = LyricsLookupOutcome(
      attemptedProviders: List.unmodifiable(attempted),
      providerErrors: List.unmodifiable(errors),
    );
    // Only cache misses when no provider experienced a transient network error.
    if (errors.isEmpty) {
      _cache.set(query.cacheKey, miss, ttl: const Duration(minutes: 5));
    }
    return miss;
  }

  void clearCache() => _cache.clear();
}

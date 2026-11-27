import 'package:shared_preferences/shared_preferences.dart';

/// Persists recent search queries locally.
abstract interface class SearchHistoryStore {
  Future<List<String>> loadHistory();

  Future<List<String>> addQuery(String query);

  Future<List<String>> removeQuery(String query);

  Future<List<String>> clearHistory();
}

/// SharedPreferences-backed [SearchHistoryStore].
///
/// Works on Android, Windows, iOS, and macOS with zero extra setup.
class SharedPreferencesSearchHistoryStore implements SearchHistoryStore {
  SharedPreferencesSearchHistoryStore({this._prefs, this.maxEntries = 12});

  static const String _storageKey = 'muse_search_history_v1';

  final SharedPreferencesAsync? _prefs;
  final int maxEntries;

  Future<SharedPreferences> _legacyPrefs() => SharedPreferences.getInstance();

  @override
  Future<List<String>> loadHistory() async {
    if (_prefs != null) {
      return (await _prefs.getStringList(_storageKey)) ?? const [];
    }
    final prefs = await _legacyPrefs();
    return prefs.getStringList(_storageKey) ?? const [];
  }

  Future<void> _save(List<String> history) async {
    if (_prefs != null) {
      await _prefs.setStringList(_storageKey, history);
      return;
    }
    final prefs = await _legacyPrefs();
    await prefs.setStringList(_storageKey, history);
  }

  @override
  Future<List<String>> addQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return loadHistory();

    final current = await loadHistory();
    final updated = [
      trimmed,
      ...current.where((item) => item.toLowerCase() != trimmed.toLowerCase()),
    ].take(maxEntries).toList();

    await _save(updated);
    return updated;
  }

  @override
  Future<List<String>> removeQuery(String query) async {
    final current = await loadHistory();
    final updated = current
        .where((item) => item.toLowerCase() != query.trim().toLowerCase())
        .toList();
    await _save(updated);
    return updated;
  }

  @override
  Future<List<String>> clearHistory() async {
    await _save(const []);
    return const [];
  }
}

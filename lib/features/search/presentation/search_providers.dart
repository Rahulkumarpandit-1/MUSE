import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/storage/search_history_store.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/search_models.dart';
import '../../../data/providers/deezer_provider.dart';
import '../../../data/providers/itunes_provider.dart';
import '../../../data/providers/local_music_provider.dart';
import '../../../data/providers/music_provider.dart';
import '../../../data/providers/musicbrainz_provider.dart';
import '../../../data/providers/radio_browser_provider.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../data/repositories/unified_search_repository.dart';
import '../../../shared/state/app_providers.dart';

/// Storage provider for persisted search queries.
final searchHistoryStoreProvider = Provider<SearchHistoryStore>((ref) {
  return SharedPreferencesSearchHistoryStore();
});

/// Active searchable providers registered in MUSE's unified Search.
///
/// Keyless singer & music sources (Apple iTunes charts/30s previews, Deezer,
/// Radio Browser, MusicBrainz + Cover Art Archive, and Local music) plus
/// optional YouTube. Indie/non-mainstream catalogs are excluded from Search.
final searchableProvidersProvider = Provider<List<SearchableMusicProvider>>((
  ref,
) {
  final httpClient = ref.watch(museHttpClientProvider);
  final localStore = ref.watch(localLibraryStoreProvider);
  final config = ref.watch(museConfigProvider).value ?? const MuseConfig();

  return [
    ITunesProvider(httpClient: httpClient),
    DeezerProvider(httpClient: httpClient),
    RadioBrowserProvider(httpClient: httpClient),
    MusicBrainzProvider(httpClient: httpClient),
    LocalMusicProvider(store: localStore),
    if (config.hasYoutubeKey)
      YouTubeProvider(httpClient: httpClient, apiKey: config.youtubeApiKey),
  ];
});

/// Unified search aggregator repository.
final unifiedSearchRepositoryProvider = Provider<UnifiedSearchRepository>((
  ref,
) {
  final providers = ref.watch(searchableProvidersProvider);
  return DefaultUnifiedSearchRepository(providers: providers);
});

/// Immutable UI state for [SearchScreen].
@immutable
class SearchState {
  const SearchState({
    this.queryText = '',
    this.entityFilter = SearchEntityType.all,
    this.providerFilter,
    this.isLoading = false,
    this.results,
    this.history = const [],
    this.errorMessage,
  });

  final String queryText;
  final SearchEntityType entityFilter;
  final MusicProviderType? providerFilter;
  final bool isLoading;
  final UnifiedSearchResults? results;
  final List<String> history;
  final String? errorMessage;

  bool get hasQuery => queryText.trim().isNotEmpty;

  SearchState copyWith({
    String? queryText,
    SearchEntityType? entityFilter,
    MusicProviderType? providerFilter,
    bool clearProviderFilter = false,
    bool? isLoading,
    UnifiedSearchResults? results,
    bool clearResults = false,
    List<String>? history,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SearchState(
      queryText: queryText ?? this.queryText,
      entityFilter: entityFilter ?? this.entityFilter,
      providerFilter: clearProviderFilter
          ? null
          : (providerFilter ?? this.providerFilter),
      isLoading: isLoading ?? this.isLoading,
      results: clearResults ? null : (results ?? this.results),
      history: history ?? this.history,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages unified search input debouncing, provider filtering, and history.
class SearchNotifier extends Notifier<SearchState> {
  Timer? _debounce;
  int _requestSequence = 0;
  bool _disposed = false;

  @override
  SearchState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _debounce?.cancel();
    });

    Future.microtask(_loadHistory);
    return const SearchState();
  }

  Future<void> _loadHistory() async {
    try {
      final history = await ref.read(searchHistoryStoreProvider).loadHistory();
      if (!_disposed) {
        state = state.copyWith(history: history);
      }
    } catch (_) {
      // Non-fatal: keep empty history if local storage fails.
    }
  }

  void onQueryChanged(String value) {
    _debounce?.cancel();
    state = state.copyWith(queryText: value, clearError: true);

    if (value.trim().isEmpty) {
      _requestSequence++;
      state = state.copyWith(isLoading: false, clearResults: true);
      return;
    }

    _debounce = Timer(
      const Duration(milliseconds: 280),
      () => _performSearch(saveHistory: false),
    );
  }

  Future<void> submitSearch(String value) async {
    _debounce?.cancel();
    state = state.copyWith(queryText: value, clearError: true);

    if (value.trim().isEmpty) {
      _requestSequence++;
      state = state.copyWith(isLoading: false, clearResults: true);
      return;
    }

    await _performSearch(saveHistory: true);
  }

  Future<void> setEntityFilter(SearchEntityType filter) async {
    if (state.entityFilter == filter) return;
    state = state.copyWith(entityFilter: filter);
    if (state.hasQuery) {
      await _performSearch(saveHistory: false);
    }
  }

  Future<void> setProviderFilter(MusicProviderType? provider) async {
    if (state.providerFilter == provider) {
      state = state.copyWith(clearProviderFilter: true);
    } else {
      state = state.copyWith(
        providerFilter: provider,
        clearProviderFilter: provider == null,
      );
    }
    if (state.hasQuery) {
      await _performSearch(saveHistory: false);
    }
  }

  Future<void> resetFilters() async {
    state = state.copyWith(
      entityFilter: SearchEntityType.all,
      clearProviderFilter: true,
    );
    if (state.hasQuery) {
      await _performSearch(saveHistory: false);
    }
  }

  void clearSearch() {
    _debounce?.cancel();
    _requestSequence++;
    state = state.copyWith(
      queryText: '',
      isLoading: false,
      clearResults: true,
      clearError: true,
    );
  }

  Future<void> removeHistoryEntry(String query) async {
    try {
      final updated = await ref
          .read(searchHistoryStoreProvider)
          .removeQuery(query);
      if (!_disposed) {
        state = state.copyWith(history: updated);
      }
    } catch (_) {
      // Ignore non-fatal storage failures.
    }
  }

  Future<void> clearHistory() async {
    try {
      final updated = await ref.read(searchHistoryStoreProvider).clearHistory();
      if (!_disposed) {
        state = state.copyWith(history: updated);
      }
    } catch (_) {
      // Ignore non-fatal storage failures.
    }
  }

  Future<void> _performSearch({required bool saveHistory}) async {
    final trimmed = state.queryText.trim();
    if (trimmed.isEmpty) return;

    final requestId = ++_requestSequence;
    state = state.copyWith(isLoading: true, clearError: true);

    if (saveHistory) {
      try {
        final updatedHistory = await ref
            .read(searchHistoryStoreProvider)
            .addQuery(trimmed);
        if (!_disposed) {
          state = state.copyWith(history: updatedHistory);
        }
      } catch (_) {
        // Non-fatal: continue search even if persistence fails.
      }
    }

    try {
      Set<MusicProviderType>? enabled;
      if (state.providerFilter != null) {
        enabled = {state.providerFilter!};
      } else if (!saveHistory) {
        // Protect YouTube's 100/day free search quota during typing debounce;
        // YouTube runs cleanly once the user submits/presses Enter.
        final active = ref.read(searchableProvidersProvider);
        enabled = {
          for (final p in active)
            if (p.providerType != MusicProviderType.youtube) p.providerType,
        };
      }

      final query = SearchQuery(
        text: trimmed,
        entityType: state.entityFilter,
        enabledProviders: enabled,
      );
      final results = await ref
          .read(unifiedSearchRepositoryProvider)
          .search(query);

      if (_disposed || requestId != _requestSequence) return;
      state = state.copyWith(isLoading: false, results: results);
    } catch (_) {
      if (_disposed || requestId != _requestSequence) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to complete search right now.',
      );
    }
  }
}

final searchProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);

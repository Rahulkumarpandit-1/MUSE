import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/network/muse_http_client.dart';
import '../../core/storage/local_library_store.dart';
import '../../data/models/lyrics.dart';
import '../../data/providers/lyrics_provider.dart';
import '../../data/providers/lyrics_providers_impl.dart';
import '../../data/repositories/lyrics_repository.dart';
import '../../features/settings/presentation/settings_controller.dart';

/// Shared HTTP client reused across all MUSE providers and lyrics lookups.
final museHttpClientProvider = Provider<MuseHttpClient>((ref) {
  final client = MuseHttpClient();
  ref.onDispose(client.dispose);
  return client;
});

/// Configuration store provider (`--dart-define` + local preferences).
final museConfigStoreProvider = Provider<MuseConfigStore>((ref) {
  return MuseConfigStore();
});

/// Loads and updates optional API credentials cleanly.
class MuseConfigNotifier extends AsyncNotifier<MuseConfig> {
  @override
  Future<MuseConfig> build() {
    return ref.read(museConfigStoreProvider).load();
  }

  Future<void> saveLocalKeys({
    required String jamendoClientId,
    required String youtubeApiKey,
    String? supabaseUrl,
    String? supabaseAnonKey,
  }) async {
    await ref
        .read(museConfigStoreProvider)
        .saveLocalKeys(
          jamendoClientId: jamendoClientId,
          youtubeApiKey: youtubeApiKey,
          supabaseUrl: supabaseUrl,
          supabaseAnonKey: supabaseAnonKey,
        );
    state = AsyncData(await ref.read(museConfigStoreProvider).load());
  }
}

final museConfigProvider =
    AsyncNotifierProvider<MuseConfigNotifier, MuseConfig>(
      MuseConfigNotifier.new,
    );

/// Local audio metadata store provider.
final localLibraryStoreProvider = Provider<LocalLibraryStore>((ref) {
  return LocalLibraryStore();
});

/// Manages imported local music files and directory scanning.
class LocalLibraryNotifier extends AsyncNotifier<List<LocalTrackRecord>> {
  @override
  Future<List<LocalTrackRecord>> build() {
    return ref.read(localLibraryStoreProvider).loadTracks();
  }

  Future<int> importAudioFiles() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Import local music files',
      type: FileType.custom,
      allowedExtensions: LocalLibraryStore.supportedExtensions,
    );
    if (files.isEmpty) return 0;

    final paths = files
        .map((f) => f.path)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toList();
    if (paths.isEmpty) return 0;

    final previousCount = state.value?.length ?? 0;
    final updated = await ref
        .read(localLibraryStoreProvider)
        .importFilePaths(paths);
    state = AsyncData(updated);
    return (updated.length - previousCount).clamp(0, paths.length);
  }

  /// Picks a directory and scans it recursively when readable on the OS.
  ///
  /// Returns `null` when canceled, `>= 0` for newly added track count, or `-1`
  /// when Android SAF returns a `content://` URI requiring individual file
  /// import.
  Future<int?> scanFolder() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Select music folder to scan',
    );
    if (uri == null) return null;

    if (!uri.isScheme('file')) {
      return -1;
    }

    final dirPath = uri.toFilePath(windows: Platform.isWindows);
    final previousCount = state.value?.length ?? 0;
    final updated = await ref
        .read(localLibraryStoreProvider)
        .scanDirectory(dirPath);
    state = AsyncData(updated);
    return (updated.length - previousCount).clamp(0, updated.length);
  }

  Future<void> removeTrack(String filePath) async {
    final updated = await ref
        .read(localLibraryStoreProvider)
        .removeTrack(filePath);
    state = AsyncData(updated);
  }

  Future<void> clearAll() async {
    final updated = await ref.read(localLibraryStoreProvider).clearAll();
    state = AsyncData(updated);
  }
}

final localLibraryProvider =
    AsyncNotifierProvider<LocalLibraryNotifier, List<LocalTrackRecord>>(
      LocalLibraryNotifier.new,
    );

/// Registered lyrics providers in priority fallback order:
/// 1. Embedded audio file tags (instant, offline)
/// 2. User-selected primary provider (default Auto: LRCLIB -> NetEase Music -> Lyrist -> lyrics.ovh)
final lyricsProvidersProvider = Provider<List<LyricsProvider>>((ref) {
  final client = ref.watch(museHttpClientProvider);
  final pref = ref.watch(
    settingsPreferencesProvider.select((p) => p.primaryLyricsProvider),
  );
  final lrclib = LrclibLyricsProvider(httpClient: client);
  final netease = NeteaseLyricsProvider(httpClient: client);
  final lyrist = LyristLyricsProvider(httpClient: client);
  final ovh = LyricsOvhProvider(httpClient: client);

  final onlineChain = switch (pref) {
    MuseLyricsProviderPref.auto ||
    MuseLyricsProviderPref.lrclib => [lrclib, netease, lyrist, ovh],
    MuseLyricsProviderPref.netease => [netease, lrclib, lyrist, ovh],
    MuseLyricsProviderPref.lyrist => [lyrist, lrclib, netease, ovh],
    MuseLyricsProviderPref.lyricsOvh => [ovh, lrclib, netease, lyrist],
  };

  return [const EmbeddedLocalLyricsProvider(), ...onlineChain];
});

final lyricsRepositoryProvider = Provider<LyricsRepository>((ref) {
  final providers = ref.watch(lyricsProvidersProvider);
  return LyricsRepository(providers: providers);
});

/// Fetches lyrics for any song across the multi-provider fallback chain.
final lyricsLookupProvider = FutureProvider.autoDispose
    .family<LyricsLookupOutcome, LyricsQuery>((ref, query) {
      return ref.read(lyricsRepositoryProvider).fetchLyrics(query);
    });

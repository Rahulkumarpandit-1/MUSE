import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../shared/state/app_providers.dart';
import '../../library/data/library_repository.dart';
import '../../library/presentation/library_controller.dart';
import '../data/supabase_sync_service.dart';
import '../domain/sync_models.dart';

/// Provides a [SupabaseSyncService] when Supabase is configured, or `null`.
final syncServiceProvider = Provider.autoDispose<SupabaseSyncService?>((ref) {
  final config = ref.watch(museConfigProvider).value;
  if (config == null || !config.hasSupabaseConfig) return null;

  final service = SupabaseSyncService(
    supabaseUrl: config.supabaseUrl,
    supabaseAnonKey: config.supabaseAnonKey,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Manages cloud sync and local backup/restore operations.
class SyncController extends Notifier<SyncState> {
  @override
  SyncState build() => const SyncState();

  SupabaseSyncService? get _syncService => ref.read(syncServiceProvider);
  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  // ── Session ─────────────────────────────────────────────────────────

  /// Restores a previously saved Supabase session on app launch.
  Future<void> restoreSession() async {
    final service = _syncService;
    if (service == null) return;

    try {
      await service.restoreSession();
      if (service.isAuthenticated) {
        state = state.copyWith(
          isAuthenticated: true,
          userId: service.userId,
          email: service.email,
        );
      }
    } catch (_) {}
  }

  /// Signs in anonymously to Supabase. The anonymous user ID persists
  /// across sessions so backups are always tied to the same account.
  Future<void> signInAnonymously() async {
    final service = _syncService;
    if (service == null) {
      state = state.copyWith(
        status: SyncStatus.error,
        errorMessage: 'Add Supabase URL and anon key in Settings first.',
      );
      return;
    }

    state = state.copyWith(status: SyncStatus.syncing);
    try {
      await service.signInAnonymously();
      state = state.copyWith(
        status: SyncStatus.success,
        isAuthenticated: true,
        userId: service.userId,
      );
    } catch (e) {
      state = state.copyWith(status: SyncStatus.error, errorMessage: '$e');
    }
  }

  /// Signs in or registers with email and password.
  Future<void> signInWithEmail(String email, String password) async {
    final service = _syncService;
    if (service == null) {
      state = state.copyWith(
        status: SyncStatus.error,
        errorMessage: 'Add Supabase URL and anon key in Settings first.',
      );
      return;
    }

    state = state.copyWith(status: SyncStatus.syncing);
    try {
      await service.signInWithEmail(email, password);
      state = state.copyWith(
        status: SyncStatus.success,
        isAuthenticated: true,
        userId: service.userId,
        email: email,
      );
    } catch (e) {
      state = state.copyWith(status: SyncStatus.error, errorMessage: '$e');
    }
  }

  // ── Cloud Sync ──────────────────────────────────────────────────────

  /// Serializes the local SQLite library and uploads it to Supabase.
  Future<void> pushToCloud() async {
    final service = _syncService;
    if (service == null || !service.isAuthenticated) return;

    state = state.copyWith(status: SyncStatus.syncing);
    try {
      final data = await _repo.exportAllData();
      await service.uploadBackup(data);
      state = state.copyWith(
        status: SyncStatus.success,
        lastSyncAt: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(status: SyncStatus.error, errorMessage: '$e');
    }
  }

  /// Downloads the latest cloud backup and replaces the local library.
  Future<void> pullFromCloud() async {
    final service = _syncService;
    if (service == null || !service.isAuthenticated) return;

    state = state.copyWith(status: SyncStatus.syncing);
    try {
      final data = await service.downloadLatestBackup();
      if (data == null) {
        state = state.copyWith(
          status: SyncStatus.error,
          errorMessage: 'No cloud backup found for this account.',
        );
        return;
      }

      await _repo.importAllData(data);
      await ref.read(libraryControllerProvider.notifier).refresh();
      state = state.copyWith(
        status: SyncStatus.success,
        lastSyncAt: DateTime.now(),
      );
    } catch (e) {
      state = state.copyWith(status: SyncStatus.error, errorMessage: '$e');
    }
  }

  // ── Local File Backup ───────────────────────────────────────────────

  /// Exports the full library to a JSON file on the device.
  /// Returns the file path on success, or `null` on failure.
  Future<String?> exportToFile() async {
    state = state.copyWith(status: SyncStatus.syncing);
    try {
      final data = await _repo.exportAllData();
      final json = const JsonEncoder.withIndent('  ').convert(data);

      final dir = await getApplicationDocumentsDirectory();
      final ts = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final file = File('${dir.path}/muse_backup_$ts.json');
      await file.writeAsString(json);

      state = state.copyWith(status: SyncStatus.success);
      return file.path;
    } catch (e) {
      state = state.copyWith(status: SyncStatus.error, errorMessage: '$e');
      return null;
    }
  }

  /// Picks a JSON backup file and replaces the local library with its data.
  /// Returns the number of imported rows on success, or `null` on cancel/error.
  Future<int?> importFromFile() async {
    state = state.copyWith(status: SyncStatus.syncing);
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: 'Select MUSE backup file',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (files.isEmpty) {
        state = state.copyWith(status: SyncStatus.idle);
        return null;
      }

      final path = files.first.path;
      if (path == null || path.isEmpty) {
        state = state.copyWith(status: SyncStatus.idle);
        return null;
      }

      final json = await File(path).readAsString();
      final data = jsonDecode(json) as Map<String, dynamic>;
      final result = await _repo.importAllData(data);

      await ref.read(libraryControllerProvider.notifier).refresh();
      state = state.copyWith(status: SyncStatus.success);
      return result.totalRows;
    } catch (e) {
      state = state.copyWith(status: SyncStatus.error, errorMessage: '$e');
      return null;
    }
  }

  // ── Sign Out ────────────────────────────────────────────────────────

  /// Signs out of Supabase and clears persisted tokens.
  Future<void> signOut() async {
    await _syncService?.signOut();
    state = const SyncState();
  }
}

/// Global sync controller provider.
final syncControllerProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

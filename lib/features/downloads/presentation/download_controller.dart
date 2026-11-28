import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/audius_provider.dart';
import '../../../data/providers/jamendo_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../data/download_repository.dart';
import '../domain/download_models.dart';

/// Shared download repository provider.
final downloadRepositoryProvider = Provider<DownloadRepository>((ref) {
  return DownloadRepository();
});

/// Reactive manager for offline track downloads & progress indicators.
class DownloadController extends Notifier<DownloadManagerState> {
  bool _disposed = false;

  DownloadRepository get _repo => ref.read(downloadRepositoryProvider);

  @override
  DownloadManagerState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    Future.microtask(_load);
    return const DownloadManagerState();
  }

  Future<void> _load() async {
    final records = await _repo.loadRecords();
    if (!_disposed) {
      state = state.copyWith(records: records, isLoaded: true);
    }
  }

  /// Attempts to download [track] directly, or checks Jamendo / Audius for a
  /// legal downloadable full-length match if [track] only holds a stream/preview.
  Future<DownloadAttemptResult> downloadTrack(Track track) async {
    if (state.isDownloading(track.id)) {
      return DownloadAttemptResult(
        status: DownloadOutcomeStatus.downloaded,
        message: '"${track.title}" download is already in progress.',
      );
    }

    _setProgress(track.id, 0.05);
    try {
      var candidate = track;
      if (_repo.findDownloadableSource(candidate) == null) {
        final resolved = await _findLegalDirectEquivalent(track);
        if (resolved != null) {
          candidate = track.mergeWith(resolved);
        }
      }

      final result = await _repo.downloadTrack(
        candidate,
        onProgress: (p) => _setProgress(track.id, p),
      );
      final updated = await _repo.loadRecords();
      if (!_disposed) {
        final nextProgress = Map<String, double>.from(state.progressByTrackId)
          ..remove(track.id);
        state = state.copyWith(
          records: updated,
          progressByTrackId: nextProgress,
          isLoaded: true,
        );
      }
      return result;
    } finally {
      _clearProgress(track.id);
    }
  }

  Future<Track?> _findLegalDirectEquivalent(Track target) async {
    final client = ref.read(museHttpClientProvider);
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    final cleanTitle = target.title
        .replaceAll(RegExp(r'[\(\[].*?[\)\]]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final cleanArtist = target.artistName
        .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
        .trim();
    final query = '$cleanTitle $cleanArtist'.trim();
    if (query.isEmpty) return null;

    bool matches(Track candidate) {
      if (_repo.findDownloadableSource(candidate) == null) return false;
      final t1 = cleanTitle.toLowerCase();
      final t2 = candidate.title.trim().toLowerCase();
      final a1 = cleanArtist.toLowerCase();
      final a2 = candidate.artistName.trim().toLowerCase();
      final titleMatch = t1 == t2 || t2.contains(t1) || t1.contains(t2);
      final artistMatch = a1 == a2 || a2.contains(a1) || a1.contains(a2);
      return titleMatch && artistMatch;
    }

    if (config.hasJamendoKey) {
      try {
        final jamendo = JamendoProvider(
          httpClient: client,
          clientId: config.jamendoClientId,
        );
        final out = await jamendo.search(
          SearchQuery(
            text: query,
            entityType: SearchEntityType.tracks,
            limitPerProvider: 5,
          ),
        );
        for (final t in out.tracks) {
          if (matches(t)) return t;
        }
      } catch (_) {}
    }

    try {
      final audius = AudiusProvider(httpClient: client);
      final out = await audius.search(
        SearchQuery(
          text: query,
          entityType: SearchEntityType.tracks,
          limitPerProvider: 5,
        ),
      );
      for (final t in out.tracks) {
        if (matches(t)) return t;
      }
    } catch (_) {}

    return null;
  }

  Future<void> removeDownload(String trackId) async {
    final updated = await _repo.removeDownload(trackId);
    if (!_disposed) {
      state = state.copyWith(records: updated);
    }
  }

  void _setProgress(String trackId, double progress) {
    if (_disposed) return;
    final next = Map<String, double>.from(state.progressByTrackId)
      ..[trackId] = progress;
    state = state.copyWith(progressByTrackId: next);
  }

  void _clearProgress(String trackId) {
    if (_disposed) return;
    if (!state.progressByTrackId.containsKey(trackId)) return;
    final next = Map<String, double>.from(state.progressByTrackId)
      ..remove(trackId);
    state = state.copyWith(progressByTrackId: next);
  }
}

final downloadControllerProvider =
    NotifierProvider<DownloadController, DownloadManagerState>(
      DownloadController.new,
    );

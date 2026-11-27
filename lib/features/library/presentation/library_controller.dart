import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/track.dart';
import '../data/library_repository.dart';
import '../domain/library_models.dart';

/// Shared SQLite repository provider for persisted library, playlists, likes,
/// saved collections, and listening history.
final libraryRepositoryProvider = Provider<LibraryRepository>((ref) {
  final repo = LibraryRepository();
  ref.onDispose(() {
    repo.dispose();
  });
  return repo;
});

/// Reactive library state backed by SQLite across Android and Windows.
class LibraryController extends AsyncNotifier<LibrarySnapshot> {
  bool _disposed = false;

  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  @override
  Future<LibrarySnapshot> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return _repo.loadSnapshot();
  }

  Future<void> refresh() async {
    try {
      final snapshot = await _repo.loadSnapshot();
      if (!_disposed) {
        state = AsyncData(snapshot);
      }
    } catch (error, stackTrace) {
      if (!_disposed) {
        state = AsyncError(error, stackTrace);
      }
    }
  }

  Future<bool> toggleLikeTrack(Track track) async {
    final liked = await _repo.toggleLikeTrack(track);
    await refresh();
    return liked;
  }

  Future<bool> toggleSaveAlbum(Album album) async {
    final saved = await _repo.toggleSaveAlbum(album);
    await refresh();
    return saved;
  }

  Future<bool> toggleFollowArtist(Artist artist) async {
    final followed = await _repo.toggleFollowArtist(artist);
    await refresh();
    return followed;
  }

  Future<bool> toggleSaveStation(RadioStation station) async {
    final saved = await _repo.toggleSaveRadioStation(station);
    await refresh();
    return saved;
  }

  Future<int?> recordPlayStart(
    Track track, {
    required MusicProviderType sourceProvider,
  }) async {
    try {
      final id = await _repo.recordListeningEvent(
        track: track,
        sourceProvider: sourceProvider,
      );
      await refresh();
      return id;
    } catch (_) {
      return null;
    }
  }

  Future<void> updatePlayOutcome({
    required int historyId,
    required int durationListenedMs,
    bool completed = false,
    bool skipped = false,
  }) async {
    try {
      await _repo.updateListeningOutcome(
        historyId: historyId,
        durationListenedMs: durationListenedMs,
        completed: completed,
        skipped: skipped,
      );
      await refresh();
    } catch (_) {}
  }

  Future<void> deleteHistoryEntry(int historyId) async {
    await _repo.deleteHistoryEntry(historyId);
    await refresh();
  }

  Future<void> clearListeningHistory() async {
    await _repo.clearListeningHistory();
    await refresh();
  }

  Future<MusePlaylist> createPlaylist({
    required String name,
    String description = '',
  }) async {
    final created = await _repo.createPlaylist(
      name: name,
      description: description,
    );
    await refresh();
    return created;
  }

  Future<void> renamePlaylist({
    required String playlistId,
    required String name,
    String? description,
  }) async {
    await _repo.renamePlaylist(
      playlistId: playlistId,
      name: name,
      description: description,
    );
    await refresh();
  }

  Future<void> deletePlaylist(String playlistId) async {
    await _repo.deletePlaylist(playlistId);
    await refresh();
  }

  Future<bool> addTrackToPlaylist({
    required String playlistId,
    required Track track,
  }) async {
    final added = await _repo.addTrackToPlaylist(
      playlistId: playlistId,
      track: track,
    );
    await refresh();
    return added;
  }

  Future<void> removeTrackFromPlaylist({
    required String playlistId,
    required String trackId,
  }) async {
    await _repo.removeTrackFromPlaylist(
      playlistId: playlistId,
      trackId: trackId,
    );
    await refresh();
  }

  Future<void> reorderPlaylistTracks({
    required String playlistId,
    required int oldIndex,
    required int newIndex,
  }) async {
    await _repo.reorderPlaylistTracks(
      playlistId: playlistId,
      oldIndex: oldIndex,
      newIndex: newIndex,
    );
    await refresh();
  }
}

final libraryControllerProvider =
    AsyncNotifierProvider<LibraryController, LibrarySnapshot>(
      LibraryController.new,
    );

/// Reactive detail provider for a single playlist's metadata and ordered tracks.
final playlistDetailProvider = FutureProvider.autoDispose
    .family<MusePlaylistDetail?, String>((ref, playlistId) async {
      ref.watch(libraryControllerProvider);
      return ref.read(libraryRepositoryProvider).loadPlaylistDetail(playlistId);
    });

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import 'playlist_dialogs.dart';

/// Displays an individual SQLite playlist with ordered/reorderable tracks,
/// play/shuffle controls, rename, and delete actions.
class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({required this.playlistId, super.key});

  final String playlistId;

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    MusePlaylist playlist,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: MuseColors.surface,
        title: const Text('Delete Playlist'),
        content: Text(
          'Delete "${playlist.name}"? Tracks stay in your Library.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: MuseColors.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(libraryControllerProvider.notifier)
          .deletePlaylist(playlist.id);
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  void _playTracks(
    BuildContext context,
    WidgetRef ref,
    List<Track> tracks, {
    int startIndex = 0,
    bool shuffle = false,
  }) {
    final playable = tracks
        .where((t) => t.isPlayable)
        .map(PlayableItem.fromTrack)
        .toList();
    if (playable.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('No playable audio tracks in this playlist yet.'),
          ),
        );
      return;
    }

    if (shuffle) {
      playable.shuffle();
    }

    final notifier = ref.read(playerProvider.notifier);
    if (shuffle) {
      notifier.playQueue(playable, startIndex: 0);
    } else {
      final clicked = tracks[startIndex];
      final targetIndex = playable.indexWhere((e) => e.id == clicked.id);
      if (targetIndex < 0) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '"${clicked.title}" has metadata only — no playable source.',
              ),
            ),
          );
        return;
      }
      notifier.playQueue(playable, startIndex: targetIndex);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncDetail = ref.watch(playlistDetailProvider(playlistId));
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);
    final libNotifier = ref.read(libraryControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: MuseColors.background,
      appBar: AppBar(
        backgroundColor: MuseColors.background,
        title: Text(
          asyncDetail.value?.playlist.name ?? 'Playlist',
          style: textTheme.headlineSmall,
        ),
        actions: [
          if (asyncDetail.value != null) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit playlist',
              onPressed: () => showEditPlaylistDialog(
                context,
                ref,
                asyncDetail.value!.playlist,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: 'Delete playlist',
              onPressed: () =>
                  _confirmDelete(context, ref, asyncDetail.value!.playlist),
            ),
          ],
        ],
      ),
      body: asyncDetail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Text(
            'Unable to load playlist: $err',
            style: textTheme.bodySmall,
          ),
        ),
        data: (detail) {
          if (detail == null) {
            return Center(
              child: Text('Playlist not found.', style: textTheme.titleMedium),
            );
          }

          final tracks = detail.tracks;

          return Column(
            children: [
              // ── Header & Playback Controls ───────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MuseSpacing.lg,
                  MuseSpacing.sm,
                  MuseSpacing.lg,
                  MuseSpacing.md,
                ),
                child: Container(
                  padding: const EdgeInsets.all(MuseSpacing.lg),
                  decoration: BoxDecoration(
                    color: MuseColors.surfaceVariant,
                    borderRadius: MuseSpacing.borderRadiusLg,
                    border: Border.all(color: MuseColors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          MuseArtwork(
                            size: 64,
                            accentColor: MuseColors.primary,
                            imageUrl: detail.playlist.coverArtworkUrl,
                            fallbackIcon: Icons.queue_music_rounded,
                            borderRadius: MuseSpacing.borderRadiusMd,
                          ),
                          const SizedBox(width: MuseSpacing.lg),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  detail.playlist.name,
                                  style: textTheme.titleLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (detail.playlist.description.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    detail.playlist.description,
                                    style: textTheme.bodySmall,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                                const SizedBox(height: MuseSpacing.xs),
                                Text(
                                  '${tracks.length} track(s) · Drag handle to reorder',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: MuseColors.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.sm,
                        children: [
                          ElevatedButton.icon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () => _playTracks(context, ref, tracks),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: const Text('Play'),
                          ),
                          OutlinedButton.icon(
                            onPressed: tracks.isEmpty
                                ? null
                                : () => _playTracks(
                                    context,
                                    ref,
                                    tracks,
                                    shuffle: true,
                                  ),
                            icon: const Icon(Icons.shuffle_rounded, size: 18),
                            label: const Text('Shuffle'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // ── Track List ───────────────────────────────────
              Expanded(
                child: detail.entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(MuseSpacing.xxl),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.library_music_outlined,
                                size: 48,
                                color: MuseColors.textTertiary,
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              Text(
                                'No tracks in "${detail.playlist.name}" yet',
                                style: textTheme.titleMedium,
                              ),
                              const SizedBox(height: MuseSpacing.xs),
                              Text(
                                'Use the "Add to playlist" button on any track in Search, Home, Library, or Now Playing.',
                                style: textTheme.bodySmall,
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      )
                    : ReorderableListView.builder(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MuseSpacing.lg,
                          vertical: MuseSpacing.xs,
                        ),
                        buildDefaultDragHandles: false,
                        itemCount: detail.entries.length,
                        onReorderItem: (oldIndex, newIndex) =>
                            libNotifier.reorderPlaylistTracks(
                              playlistId: playlistId,
                              oldIndex: oldIndex,
                              newIndex: newIndex,
                            ),
                        itemBuilder: (context, index) {
                          final entry = detail.entries[index];
                          final track = entry.track;
                          final primary = track.primarySource;
                          final isCurrent =
                              playerState.currentItem?.id == track.id;
                          final isLiked = playerState.isLiked(track.id);

                          return Padding(
                            key: ValueKey(track.id),
                            padding: const EdgeInsets.only(
                              bottom: MuseSpacing.sm,
                            ),
                            child: Material(
                              color: isCurrent
                                  ? MuseColors.primaryContainer.withValues(
                                      alpha: 0.45,
                                    )
                                  : MuseColors.surfaceVariant,
                              shape: RoundedRectangleBorder(
                                borderRadius: MuseSpacing.borderRadiusMd,
                                side: BorderSide(
                                  color: isCurrent
                                      ? MuseColors.primary.withValues(
                                          alpha: 0.5,
                                        )
                                      : MuseColors.borderSubtle,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                onTap: () => _playTracks(
                                  context,
                                  ref,
                                  tracks,
                                  startIndex: index,
                                ),
                                leading: MuseArtwork(
                                  size: 44,
                                  accentColor:
                                      primary?.providerType.accentColor ??
                                      MuseColors.primary,
                                  imageUrl: track.artworkUrl,
                                  borderRadius: MuseSpacing.borderRadiusSm,
                                ),
                                title: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    color: isCurrent
                                        ? MuseColors.primaryLight
                                        : MuseColors.textPrimary,
                                  ),
                                ),
                                subtitle: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        track.artistName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall,
                                      ),
                                    ),
                                    if (primary?.providerType !=
                                        MusicProviderType.youtube) ...[
                                      const SizedBox(width: MuseSpacing.sm),
                                      SourceBadge(
                                        label:
                                            primary?.providerType.uiLabel ??
                                            'Metadata',
                                        accentColor:
                                            primary?.providerType.accentColor ??
                                            MuseColors.tertiary,
                                        compact: true,
                                      ),
                                    ],
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      onPressed: () =>
                                          playerNotifier.toggleLikeTrack(track),
                                      icon: Icon(
                                        isLiked
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                        size: 18,
                                        color: isLiked
                                            ? MuseColors.error
                                            : MuseColors.textTertiary,
                                      ),
                                      tooltip: isLiked ? 'Unlike' : 'Like',
                                    ),
                                    IconButton(
                                      onPressed: () {
                                        final localSource = track.sources
                                            .where(
                                              (s) =>
                                                  s.providerType ==
                                                  MusicProviderType.local,
                                            )
                                            .firstOrNull;
                                        showMuseLyricsSheet(
                                          context,
                                          title: track.title,
                                          artist: track.artistName,
                                          album: track.albumTitle,
                                          duration: track.duration,
                                          localFilePath:
                                              localSource?.providerTrackId,
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.lyrics_outlined,
                                        size: 18,
                                        color: MuseColors.textSecondary,
                                      ),
                                      tooltip: 'Lyrics',
                                    ),
                                    IconButton(
                                      onPressed: () =>
                                          libNotifier.removeTrackFromPlaylist(
                                            playlistId: playlistId,
                                            trackId: track.id,
                                          ),
                                      icon: const Icon(
                                        Icons.remove_circle_outline_rounded,
                                        size: 18,
                                        color: MuseColors.textTertiary,
                                      ),
                                      tooltip: 'Remove from playlist',
                                    ),
                                    ReorderableDragStartListener(
                                      index: index,
                                      child: const Icon(
                                        Icons.drag_handle_rounded,
                                        color: MuseColors.textTertiary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

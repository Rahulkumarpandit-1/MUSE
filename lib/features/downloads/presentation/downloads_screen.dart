import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/track.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../domain/download_models.dart';
import 'download_controller.dart';

/// Displays offline downloaded audio tracks stored locally for offline playback.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  String _formatTotalBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB offline';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(downloadControllerProvider);
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);

    final tracks = [for (final rec in state.records) rec.toTrack()];

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('Downloads', style: textTheme.headlineSmall),
        actions: [
          IconButton(
            tooltip: 'Import audio files',
            icon: const Icon(Icons.audio_file_outlined),
            onPressed: () =>
                ref.read(localLibraryProvider.notifier).importAudioFiles(),
          ),
          if (tracks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: MuseSpacing.sm),
              child: TextButton.icon(
                onPressed: () {
                  final queue = tracks.map(PlayableItem.fromTrack).toList();
                  playerNotifier.playQueue(queue);
                },
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Play All'),
              ),
            ),
        ],
      ),
      body: state.records.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(MuseSpacing.xxl),
                child: GlassContainer(
                  padding: const EdgeInsets.all(MuseSpacing.xxl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.download_for_offline_outlined,
                        size: 52,
                        color: MuseColors.secondary,
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      Text(
                        'No offline downloads yet',
                        style: textTheme.titleMedium,
                      ),
                      const SizedBox(height: MuseSpacing.xs),
                      Text(
                        'Tap the download icon on Creative Commons / direct-audio tracks, or import your own MP3/FLAC/M4A files for offline listening.',
                        style: textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: MuseSpacing.lg),
                      OutlinedButton.icon(
                        onPressed: () => ref
                            .read(localLibraryProvider.notifier)
                            .importAudioFiles(),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Import Offline Audio'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(MuseSpacing.lg),
              itemCount: state.records.length + 1,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: MuseSpacing.sm),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return GlassContainer(
                    padding: const EdgeInsets.all(MuseSpacing.lg),
                    margin: const EdgeInsets.only(bottom: MuseSpacing.sm),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: MuseColors.secondary.withValues(alpha: 0.16),
                            borderRadius: MuseSpacing.borderRadiusSm,
                          ),
                          child: const Icon(
                            Icons.offline_pin_rounded,
                            color: MuseColors.secondary,
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${state.records.length} offline song(s)',
                                style: textTheme.titleSmall,
                              ),
                              Text(
                                _formatTotalBytes(state.totalBytes),
                                style: textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }

                final rec = state.records[index - 1];
                final track = rec.toTrack();
                return MuseTrackTile(
                  title: rec.title,
                  subtitle: '${rec.artist} · ${rec.formattedSize}',
                  accentColor: MuseColors.secondary,
                  imageUrl: rec.artworkUrl,
                  sourceLabel: 'Offline',
                  sourceColor: MuseColors.secondary,
                  isPlayable: true,
                  isActive: playerState.currentItem?.id == track.id,
                  isPlaying: playerState.isPlaying,
                  isLiked: playerState.isLiked(track.id),
                  isDownloaded: true,
                  onDownload: () => ref
                      .read(downloadControllerProvider.notifier)
                      .removeDownload(rec.trackId),
                  duration: track.duration,
                  onTap: () {
                    final queue = tracks.map(PlayableItem.fromTrack).toList();
                    playerNotifier.playItem(
                      PlayableItem.fromTrack(track),
                      queue: queue,
                    );
                  },
                  onToggleLike: () => playerNotifier.toggleLikeTrack(track),
                  onAddToPlaylist: () => showAddToPlaylistSheet(context, track),
                  onViewLyrics: () => showMuseLyricsSheet(
                    context,
                    title: rec.title,
                    artist: rec.artist,
                    album: rec.albumTitle,
                    duration: track.duration,
                    localFilePath: rec.filePath,
                  ),
                );
              },
            ),
    );
  }
}

/// Shared UI helper to trigger download + show clean outcome feedback.
Future<void> triggerTrackDownload(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  final dlState = ref.read(downloadControllerProvider);
  if (dlState.isDownloaded(track.id)) {
    final removed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: MuseColors.surfaceElevated,
        title: const Text('Remove Download?'),
        content: Text('Delete offline copy of "${track.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: MuseColors.error),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (removed == true) {
      await ref
          .read(downloadControllerProvider.notifier)
          .removeDownload(track.id);
    }
    return;
  }

  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text('Preparing offline save for "${track.title}"…')),
    );

  final outcome = await ref
      .read(downloadControllerProvider.notifier)
      .downloadTrack(track);
  if (!context.mounted) return;

  if (outcome.status == DownloadOutcomeStatus.requiresDirectSource) {
    messenger?.hideCurrentSnackBar();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: MuseColors.surfaceElevated,
        title: const Text('Offline Save Unavailable'),
        content: Text(outcome.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              ref.read(localLibraryProvider.notifier).importAudioFiles();
            },
            icon: const Icon(Icons.audio_file_outlined, size: 18),
            label: const Text('Import Audio'),
          ),
        ],
      ),
    );
    return;
  }

  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(outcome.message)));
}

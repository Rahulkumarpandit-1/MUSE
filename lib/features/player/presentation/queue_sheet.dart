import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../domain/playback_models.dart';
import 'player_controller.dart';

/// Opens a frosted glass bottom sheet displaying the current playback queue,
/// shuffle queue control, triple-dot options, drag-to-reorder handles, and
/// instant track jumping.
Future<void> showMuseQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => const _MuseQueueSheetBody(),
  );
}

class _MuseQueueSheetBody extends ConsumerWidget {
  const _MuseQueueSheetBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(playerProvider.select((s) => s.queue));
    final currentIndex = ref.watch(
      playerProvider.select((s) => s.currentIndex),
    );
    final infiniteQueueEnabled = ref.watch(
      playerProvider.select((s) => s.infiniteQueueEnabled),
    );
    final isLoadingInfiniteQueue = ref.watch(
      playerProvider.select((s) => s.isLoadingInfiniteQueue),
    );
    final notifier = ref.read(playerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.68,
      minChildSize: 0.42,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollController) {
        return GlassContainer(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MuseSpacing.radiusXl),
          ),
          enableBlur: false,
          fillAlpha: 0.96,
          borderColor: Colors.white.withValues(alpha: 0.14),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: MuseSpacing.sm),
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.24),
                    borderRadius: MuseSpacing.borderRadiusRound,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MuseSpacing.xl,
                  MuseSpacing.md,
                  MuseSpacing.md,
                  MuseSpacing.sm,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Playback Queue', style: textTheme.titleLarge),
                          Text(
                            queue.isEmpty
                                ? 'No tracks queued'
                                : infiniteQueueEnabled
                                ? '${queue.length} track(s) · Auto-expanding · Tap to move top'
                                : '${queue.length} track(s) · Drag to reorder',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (queue.isNotEmpty)
                      TextButton.icon(
                        onPressed: isLoadingInfiniteQueue
                            ? null
                            : () async {
                                final added = await notifier
                                    .loadMoreQueueTracks();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          added > 0
                                              ? 'Added $added more song(s) to queue.'
                                              : 'No additional tracks found right now.',
                                        ),
                                      ),
                                    );
                                }
                              },
                        icon: isLoadingInfiniteQueue
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_rounded, size: 17),
                        label: const Text('More'),
                      ),
                    if (queue.length > 2)
                      IconButton(
                        onPressed: notifier.shuffleQueue,
                        icon: Icon(
                          Icons.shuffle_rounded,
                          size: 20,
                          color: context.musePrimaryLight,
                        ),
                        tooltip: 'Shuffle upcoming queue',
                      ),
                    if (queue.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          notifier.clearQueue();
                          Navigator.of(context).pop();
                        },
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (queue.isEmpty)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(MuseSpacing.xxl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.queue_music_rounded,
                            size: 48,
                            color: MuseColors.textTertiary,
                          ),
                          const SizedBox(height: MuseSpacing.md),
                          Text(
                            'Your queue is empty',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: MuseSpacing.xs),
                          Text(
                            'Pick any playlist, category, or song to start listening right away.',
                            style: textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ReorderableListView.builder(
                    scrollController: scrollController,
                    padding: const EdgeInsets.symmetric(
                      horizontal: MuseSpacing.md,
                      vertical: MuseSpacing.sm,
                    ),
                    itemCount: queue.length,
                    onReorderItem: notifier.reorderQueue,
                    itemBuilder: (context, index) {
                      final item = queue[index];
                      final isActive = index == currentIndex;

                      return RepaintBoundary(
                        key: ValueKey('q_${item.id}_$index'),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: MuseSpacing.xs),
                          decoration: museGlassCardDecoration(
                            highlighted: isActive,
                            accentColor: isActive
                                ? context.musePrimary
                                : item.accentColor,
                          ),
                          child: ListTile(
                            onTap: () => notifier.playFromQueue(index),
                            leading: MuseArtwork(
                              size: 46,
                              accentColor: item.accentColor,
                              imageUrl: item.artworkUrl,
                              fallbackIcon: item.fallbackIcon,
                              borderRadius: MuseSpacing.borderRadiusSm,
                            ),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(
                                color: isActive
                                    ? context.musePrimaryLight
                                    : MuseColors.textPrimary,
                              ),
                            ),
                            subtitle: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    item.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall,
                                  ),
                                ),
                                if (item.showBadge) ...[
                                  const SizedBox(width: MuseSpacing.xs),
                                  SourceBadge(
                                    label: item.uiBadgeLabel,
                                    accentColor: item.accentColor,
                                    compact: true,
                                  ),
                                ],
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  onPressed: () => showTrackActionsSheet(
                                    context,
                                    ref,
                                    track: item.toTrack(),
                                  ),
                                  icon: const Icon(
                                    Icons.more_vert_rounded,
                                    size: 18,
                                    color: MuseColors.textSecondary,
                                  ),
                                  tooltip: 'More options',
                                ),
                                IconButton(
                                  onPressed: () =>
                                      notifier.removeFromQueue(index),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  tooltip: 'Remove from queue',
                                ),
                                ReorderableDragStartListener(
                                  index: index,
                                  child: const Padding(
                                    padding: EdgeInsets.all(MuseSpacing.xs),
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      color: MuseColors.textTertiary,
                                    ),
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
          ),
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../domain/playback_models.dart';
import 'player_controller.dart';

/// Opens a frosted glass bottom sheet displaying the current playback queue,
/// Infinite Queue (`∞ Autoplay`) control, drag-to-reorder handles, and remove actions.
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
    final state = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (_, scrollController) {
        return GlassContainer(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MuseSpacing.radiusXl),
          ),
          blurSigma: 24,
          fillAlpha: 0.84,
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
                            state.queue.isEmpty
                                ? 'No tracks queued'
                                : state.infiniteQueueEnabled
                                ? '${state.queue.length} track(s) · Autoplay active'
                                : '${state.queue.length} track(s) · Stops at end',
                            style: textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: notifier.toggleInfiniteQueue,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: MuseSpacing.sm + 2,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: state.infiniteQueueEnabled
                              ? MuseColors.primary.withValues(alpha: 0.2)
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: MuseSpacing.borderRadiusRound,
                          border: Border.all(
                            color: state.infiniteQueueEnabled
                                ? MuseColors.primary
                                : Colors.white.withValues(alpha: 0.15),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.all_inclusive_rounded,
                              size: 14,
                              color: state.infiniteQueueEnabled
                                  ? MuseColors.primaryLight
                                  : MuseColors.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Autoplay',
                              style: textTheme.labelSmall?.copyWith(
                                color: state.infiniteQueueEnabled
                                    ? MuseColors.primaryLight
                                    : MuseColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (state.queue.isNotEmpty)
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
              if (state.queue.isEmpty)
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
                            'Tap any song or station to start listening. Infinite Queue will automatically queue similar tracks.',
                            style: textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else ...[
                Expanded(
                  child: ReorderableListView.builder(
                    scrollController: scrollController,
                    padding: const EdgeInsets.symmetric(
                      horizontal: MuseSpacing.md,
                      vertical: MuseSpacing.sm,
                    ),
                    itemCount: state.queue.length,
                    onReorderItem: notifier.reorderQueue,
                    itemBuilder: (context, index) {
                      final item = state.queue[index];
                      final isActive = index == state.currentIndex;

                      return Container(
                        key: ValueKey('q_${item.id}_$index'),
                        margin: const EdgeInsets.only(bottom: MuseSpacing.xs),
                        decoration: museGlassCardDecoration(
                          highlighted: isActive,
                          accentColor: item.accentColor,
                        ),
                        child: ListTile(
                          onTap: () => notifier.skipToIndex(index),
                          leading: MuseArtwork(
                            size: 44,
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
                                  ? MuseColors.primaryLight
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
                                onPressed: () =>
                                    notifier.removeFromQueue(index),
                                icon: const Icon(Icons.close_rounded, size: 18),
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
                      );
                    },
                  ),
                ),
                if (state.isLoadingInfiniteQueue)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MuseSpacing.xl,
                      vertical: MuseSpacing.sm,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: MuseColors.primaryLight,
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.sm),
                        Text(
                          'Finding similar songs for Infinite Queue...',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

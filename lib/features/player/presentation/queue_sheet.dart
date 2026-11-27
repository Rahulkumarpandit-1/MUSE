import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import 'player_controller.dart';

/// Displays the active playback queue with reorder, jump-to-track, remove, and
/// clear actions.
Future<void> showMuseQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: MuseColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MuseSpacing.radiusXl),
      ),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.65,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      builder: (_, scrollController) =>
          _MuseQueueSheetBody(scrollController: scrollController),
    ),
  );
}

class _MuseQueueSheetBody extends ConsumerWidget {
  const _MuseQueueSheetBody({required this.scrollController});

  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MuseSpacing.lg,
          MuseSpacing.md,
          MuseSpacing.lg,
          MuseSpacing.lg,
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: const BoxDecoration(
                color: MuseColors.surfaceHighlight,
                borderRadius: MuseSpacing.borderRadiusRound,
              ),
            ),
            const SizedBox(height: MuseSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Playback Queue', style: textTheme.headlineSmall),
                      Text(
                        '${state.queue.length} track(s) · Drag handle to reorder',
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (state.queue.isNotEmpty)
                  TextButton(
                    onPressed: notifier.clearQueue,
                    child: const Text('Clear'),
                  ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.sm),
            const Divider(),
            Expanded(
              child: state.queue.isEmpty
                  ? Center(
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
                            'Play any supported track or radio station to start listening.',
                            style: textTheme.bodySmall,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    )
                  : ReorderableListView.builder(
                      scrollController: scrollController,
                      buildDefaultDragHandles: false,
                      itemCount: state.queue.length,
                      onReorderItem: notifier.reorderQueue,
                      itemBuilder: (context, index) {
                        final item = state.queue[index];
                        final isCurrent = index == state.currentIndex;

                        return Padding(
                          key: ValueKey('${item.id}_$index'),
                          padding: const EdgeInsets.only(top: MuseSpacing.sm),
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
                                    ? MuseColors.primary.withValues(alpha: 0.5)
                                    : MuseColors.borderSubtle,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              onTap: () => notifier.skipToIndex(index),
                              leading: MuseArtwork(
                                size: 42,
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
                                  color: isCurrent
                                      ? MuseColors.primaryLight
                                      : MuseColors.textPrimary,
                                ),
                              ),
                              subtitle: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodySmall,
                                    ),
                                  ),
                                  const SizedBox(width: MuseSpacing.sm),
                                  SourceBadge(
                                    label: item.providerType.displayName,
                                    accentColor: item.providerType.accentColor,
                                    compact: true,
                                  ),
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () =>
                                        notifier.removeFromQueue(index),
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: MuseColors.textTertiary,
                                    ),
                                    tooltip: 'Remove from queue',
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
        ),
      ),
    );
  }
}

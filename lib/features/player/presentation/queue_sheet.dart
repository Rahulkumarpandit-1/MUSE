import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/artist.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../domain/playback_models.dart';
import 'player_controller.dart';

/// Opens a frosted Apple-Music-inspired Queue sheet featuring the active song
/// header, 4 quick-action pills (Info, Add More, Shuffle, Repeat), Endless Queue
/// switch, borderless smooth-scrolling queue rows, and integrated transport controls.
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
    final currentItem = (currentIndex >= 0 && currentIndex < queue.length)
        ? queue[currentIndex]
        : null;
    final infiniteQueueEnabled = ref.watch(
      playerProvider.select((s) => s.infiniteQueueEnabled),
    );
    final isLoadingInfiniteQueue = ref.watch(
      playerProvider.select((s) => s.isLoadingInfiniteQueue),
    );
    final shuffleEnabled = ref.watch(
      playerProvider.select((s) => s.shuffleEnabled),
    );
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    final isLiked =
        currentItem != null &&
        ref.watch(playerProvider.select((s) => s.isLiked(currentItem.id)));
    final notifier = ref.read(playerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;
    final accent = currentItem?.accentColor ?? context.musePrimary;

    return DraggableScrollableSheet(
      initialChildSize: 0.84,
      minChildSize: 0.45,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollController) {
        return Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(MuseSpacing.radiusXl),
            ),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(const Color(0xFF17212B), accent, 0.24)!,
                const Color(0xFF101319),
                const Color(0xFF0A0B0F),
              ],
              stops: const [0.0, 0.45, 1.0],
            ),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: MuseSpacing.sm + 2),
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.28),
                      borderRadius: MuseSpacing.borderRadiusRound,
                    ),
                  ),
                ),
                if (currentItem != null) ...[
                  // ── Active Song Header ──────────────────────────
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MuseSpacing.lg,
                      MuseSpacing.md,
                      MuseSpacing.sm,
                      MuseSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        MuseArtwork(
                          size: 48,
                          accentColor: currentItem.accentColor,
                          imageUrl: currentItem.artworkUrl,
                          fallbackIcon: currentItem.fallbackIcon,
                          borderRadius: MuseSpacing.borderRadiusSm,
                        ),
                        const SizedBox(width: MuseSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                currentItem.title,
                                style: textTheme.titleMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                currentItem.artist,
                                style: textTheme.bodySmall?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.7),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => notifier.toggleLikeItem(currentItem),
                          icon: Icon(
                            isLiked
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            color: isLiked
                                ? context.musePrimaryLight
                                : Colors.white.withValues(alpha: 0.85),
                          ),
                          tooltip: isLiked ? 'Unlike' : 'Like',
                        ),
                        IconButton(
                          onPressed: () => showTrackActionsSheet(
                            context,
                            ref,
                            track: currentItem.toTrack(),
                          ),
                          icon: Icon(
                            Icons.more_vert_rounded,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                          tooltip: 'More options',
                        ),
                      ],
                    ),
                  ),

                  // ── 4 Apple-Style Action Pill Buttons ───────────
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MuseSpacing.lg,
                      vertical: MuseSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _QueuePillButton(
                            icon: Icons.info_outline_rounded,
                            tooltip: 'Artist info',
                            onTap: () => showArtistDetailSheet(
                              context,
                              Artist(
                                id: 'q_art_${currentItem.artist.toLowerCase().hashCode}',
                                name: currentItem.artist,
                                providerType: currentItem.providerType,
                                providerArtistId: currentItem.artist,
                                genres: currentItem.genres,
                                artworkUrl: currentItem.artworkUrl,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.sm),
                        Expanded(
                          child: _QueuePillButton(
                            icon: Icons.playlist_add_rounded,
                            tooltip: 'Load more songs',
                            isLoading: isLoadingInfiniteQueue,
                            onTap: isLoadingInfiniteQueue
                                ? null
                                : () async {
                                    final added = await notifier
                                        .loadMoreQueueTracks(force: true);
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
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.sm),
                        Expanded(
                          child: _QueuePillButton(
                            icon: Icons.shuffle_rounded,
                            tooltip: 'Shuffle queue',
                            active: shuffleEnabled,
                            onTap: () {
                              notifier.toggleShuffle();
                              if (queue.length > 2) notifier.shuffleQueue();
                            },
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.sm),
                        Expanded(
                          child: _QueuePillButton(
                            icon: repeatMode == MuseRepeatMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded,
                            tooltip: repeatMode.label,
                            active: repeatMode != MuseRepeatMode.off,
                            onTap: notifier.cycleRepeatMode,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // ── Queue Section Header + Endless Queue Switch ───
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MuseSpacing.lg,
                    MuseSpacing.sm,
                    MuseSpacing.md,
                    MuseSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Playing Next',
                              style: textTheme.labelSmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                            Text(
                              queue.isEmpty
                                  ? 'Playback Queue'
                                  : 'Queue · ${queue.length} songs',
                              style: textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'Endless queue',
                        style: textTheme.labelSmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                      const SizedBox(width: MuseSpacing.xs),
                      Switch.adaptive(
                        value: infiniteQueueEnabled,
                        onChanged: (_) => notifier.toggleInfiniteQueue(),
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
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification.metrics.axis == Axis.vertical &&
                            notification.metrics.extentAfter < 180 &&
                            infiniteQueueEnabled &&
                            !isLoadingInfiniteQueue &&
                            currentItem != null &&
                            !currentItem.isLiveStream) {
                          notifier.loadMoreQueueTracks();
                        }
                        return false;
                      },
                      child: ReorderableListView.builder(
                        scrollController: scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: MuseSpacing.sm,
                          vertical: MuseSpacing.xs,
                        ),
                        footer:
                            (currentItem != null && !currentItem.isLiveStream)
                            ? _QueueLoadMoreFooter(
                                isLoading: isLoadingInfiniteQueue,
                                onLoadMore: () =>
                                    notifier.loadMoreQueueTracks(force: true),
                              )
                            : null,
                        itemCount: queue.length,
                        onReorderItem: notifier.reorderQueue,
                        itemBuilder: (context, index) {
                          final item = queue[index];
                          final isActive = index == currentIndex;

                          return RepaintBoundary(
                            key: ValueKey('q_${item.id}_$index'),
                            child: Material(
                              color: isActive
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : Colors.transparent,
                              borderRadius: MuseSpacing.borderRadiusMd,
                              child: InkWell(
                                borderRadius: MuseSpacing.borderRadiusMd,
                                onTap: () => notifier.playFromQueue(index),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: MuseSpacing.sm + 2,
                                    vertical: MuseSpacing.xs + 3,
                                  ),
                                  child: Row(
                                    children: [
                                      MuseArtwork(
                                        size: 46,
                                        accentColor: item.accentColor,
                                        imageUrl: item.artworkUrl,
                                        fallbackIcon: item.fallbackIcon,
                                        borderRadius:
                                            MuseSpacing.borderRadiusSm,
                                      ),
                                      const SizedBox(width: MuseSpacing.md),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    color: isActive
                                                        ? context
                                                              .musePrimaryLight
                                                        : Colors.white,
                                                    fontWeight: isActive
                                                        ? FontWeight.w700
                                                        : FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              item.artist,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.65,
                                                        ),
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () => showTrackActionsSheet(
                                          context,
                                          ref,
                                          track: item.toTrack(),
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          Icons.more_vert_rounded,
                                          size: 19,
                                          color: Colors.white.withValues(
                                            alpha: 0.72,
                                          ),
                                        ),
                                        tooltip: 'More options',
                                      ),
                                      ReorderableDragStartListener(
                                        index: index,
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                            size: 18,
                                            color: Colors.white.withValues(
                                              alpha: 0.35,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                // ── Integrated Bottom Transport Bar ───────────────
                if (currentItem != null)
                  _QueueBottomTransport(notifier: notifier),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _QueueLoadMoreFooter extends StatelessWidget {
  const _QueueLoadMoreFooter({
    required this.isLoading,
    required this.onLoadMore,
  });

  final bool isLoading;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('queue_load_more_footer'),
      padding: const EdgeInsets.fromLTRB(
        MuseSpacing.md,
        MuseSpacing.sm,
        MuseSpacing.md,
        MuseSpacing.lg,
      ),
      child: Center(
        child: isLoading
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                  const SizedBox(width: MuseSpacing.sm),
                  Text(
                    'Finding more related songs…',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              )
            : OutlinedButton.icon(
                onPressed: onLoadMore,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: MuseSpacing.lg,
                    vertical: MuseSpacing.sm,
                  ),
                ),
                icon: const Icon(Icons.playlist_add_rounded, size: 18),
                label: const Text('Add More Related Songs'),
              ),
      ),
    );
  }
}

class _QueuePillButton extends StatelessWidget {
  const _QueuePillButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.isLoading = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: MuseSpacing.borderRadiusRound,
        child: Container(
          height: 36,
          decoration: BoxDecoration(
            color: active
                ? context.musePrimary.withValues(alpha: 0.28)
                : Colors.white.withValues(alpha: 0.14),
            borderRadius: MuseSpacing.borderRadiusRound,
            border: active
                ? Border.all(
                    color: context.musePrimaryLight.withValues(alpha: 0.7),
                  )
                : null,
          ),
          child: Center(
            child: isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(
                    icon,
                    size: 19,
                    color: active ? context.musePrimaryLight : Colors.white,
                  ),
          ),
        ),
      ),
    );
  }
}

class _QueueBottomTransport extends ConsumerWidget {
  const _QueueBottomTransport({required this.notifier});

  final PlayerNotifier notifier;

  String _fmt(Duration d) {
    final s = d.inSeconds.clamp(0, 86400);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final hasQueue = ref.watch(playerProvider.select((s) => s.hasQueue));
    final hasNext = ref.watch(playerProvider.select((s) => s.hasNext));
    final volume = ref.watch(playerProvider.select((s) => s.volume));
    final remaining = duration > position ? duration - position : Duration.zero;
    final textTheme = Theme.of(context).textTheme;

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          MuseSpacing.lg,
          MuseSpacing.xs,
          MuseSpacing.lg,
          MuseSpacing.md,
        ),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.32),
          border: Border(
            top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              ),
              child: Slider(
                value: duration.inMilliseconds > 0
                    ? position.inMilliseconds
                          .clamp(0, duration.inMilliseconds)
                          .toDouble()
                    : 0.0,
                max: duration.inMilliseconds > 0
                    ? duration.inMilliseconds.toDouble()
                    : 1.0,
                onChanged: duration > Duration.zero
                    ? (v) => notifier.seek(Duration(milliseconds: v.round()))
                    : null,
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_fmt(position), style: textTheme.labelSmall),
                Text('-${_fmt(remaining)}', style: textTheme.labelSmall),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  onPressed: hasQueue ? notifier.skipToPrevious : null,
                  icon: const Icon(Icons.fast_rewind_rounded, size: 30),
                  color: Colors.white,
                ),
                IconButton(
                  onPressed: notifier.togglePlayPause,
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: 38,
                  ),
                  color: Colors.white,
                ),
                IconButton(
                  onPressed: hasNext ? notifier.skipToNext : null,
                  icon: const Icon(Icons.fast_forward_rounded, size: 30),
                  color: Colors.white,
                ),
              ],
            ),
            Row(
              children: [
                Icon(
                  volume == 0
                      ? Icons.volume_off_rounded
                      : Icons.volume_down_rounded,
                  size: 16,
                  color: Colors.white.withValues(alpha: 0.65),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 4.5,
                      ),
                    ),
                    child: Slider(value: volume, onChanged: notifier.setVolume),
                  ),
                ),
                Icon(
                  Icons.volume_up_rounded,
                  size: 16,
                  color: Colors.white.withValues(alpha: 0.65),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

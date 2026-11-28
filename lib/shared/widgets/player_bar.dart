import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import '../../core/theme/muse_theme.dart';
import '../../features/player/domain/playback_models.dart';
import '../../features/player/presentation/player_controller.dart';
import '../../features/player/presentation/queue_sheet.dart';
import 'glass_container.dart';
import 'lyrics_sheet.dart';
import 'muse_artwork.dart';
import 'source_badge.dart';
import 'track_actions_sheet.dart';

/// Persistent frosted-glass playback bar driven by [playerProvider].
///
/// Renders as a floating glass mini-player below [MuseSpacing.compactBreakpoint]
/// (hidden when the queue is empty) and as a wide frosted dock at or above it.
class MusePlayerBar extends ConsumerWidget {
  const MusePlayerBar({required this.isCompact, super.key});

  final bool isCompact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentItem = ref.watch(playerProvider.select((s) => s.currentItem));
    final notifier = ref.read(playerProvider.notifier);

    if (isCompact) {
      if (currentItem == null) {
        return const SizedBox.shrink();
      }
      return RepaintBoundary(
        child: _MobileMiniPlayer(
          ref: ref,
          item: currentItem,
          notifier: notifier,
          onOpenNowPlaying: () => context.push(RoutePaths.nowPlaying),
        ),
      );
    }

    return RepaintBoundary(
      child: _DesktopPlayerBar(
        ref: ref,
        item: currentItem,
        notifier: notifier,
        onOpenNowPlaying: () => context.push(RoutePaths.nowPlaying),
      ),
    );
  }
}

// ── Floating Glass Mobile Mini-Player ──────────────────────────────────

class _MobileMiniPlayer extends ConsumerWidget {
  const _MobileMiniPlayer({
    required this.ref,
    required this.item,
    required this.notifier,
    required this.onOpenNowPlaying,
  });

  final WidgetRef ref;
  final PlayableItem item;
  final PlayerNotifier notifier;
  final VoidCallback onOpenNowPlaying;

  @override
  Widget build(BuildContext context, WidgetRef childRef) {
    final textTheme = Theme.of(context).textTheme;
    final isLiked = childRef.watch(
      playerProvider.select((s) => s.isLiked(item.id)),
    );
    final isPlaying = childRef.watch(playerProvider.select((s) => s.isPlaying));
    final isLoading = childRef.watch(
      playerProvider.select((s) => s.isLoadingOrBuffering),
    );

    return GestureDetector(
      onTap: onOpenNowPlaying,
      child: GlassContainer(
        margin: const EdgeInsets.fromLTRB(
          MuseSpacing.sm,
          0,
          MuseSpacing.sm,
          MuseSpacing.xs,
        ),
        borderRadius: MuseSpacing.borderRadiusLg,
        enableBlur: false,
        fillAlpha: 0.92,
        tintColor: Color.lerp(const Color(0xFF14141A), item.accentColor, 0.14),
        borderColor: Colors.white.withValues(alpha: 0.14),
        glowColor: item.accentColor,
        glowBlur: 18,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: MuseSpacing.miniPlayerHeight - 4,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: MuseSpacing.md),
                child: Row(
                  children: [
                    MuseArtwork(
                      size: 44,
                      accentColor: item.accentColor,
                      imageUrl: item.artworkUrl,
                      fallbackIcon: item.fallbackIcon,
                      borderRadius: MuseSpacing.borderRadiusSm,
                    ),
                    const SizedBox(width: MuseSpacing.md),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 1),
                          Text(
                            item.uiBadgeLabel.isNotEmpty
                                ? '${item.artist} · ${item.uiBadgeLabel}'
                                : item.artist,
                            style: textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        size: 20,
                        color: MuseColors.textSecondary,
                      ),
                      tooltip: 'More options',
                    ),
                    IconButton(
                      onPressed: () => notifier.toggleLike(item.id),
                      icon: Icon(
                        isLiked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 20,
                        color: isLiked
                            ? MuseColors.error
                            : MuseColors.textSecondary,
                      ),
                      tooltip: isLiked ? 'Unlike' : 'Like',
                    ),
                    IconButton(
                      onPressed: item.isPlayable && !isLoading
                          ? notifier.togglePlayPause
                          : null,
                      icon: isLoading
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.musePrimary,
                              ),
                            )
                          : Icon(
                              isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 28,
                              color: item.isPlayable
                                  ? context.musePrimaryLight
                                  : MuseColors.textDisabled,
                            ),
                      tooltip: isPlaying ? 'Pause' : 'Play',
                    ),
                  ],
                ),
              ),
            ),
            if (!item.isLiveStream)
              _MiniProgressLine(accentColor: item.accentColor),
          ],
        ),
      ),
    );
  }
}

class _MiniProgressLine extends ConsumerWidget {
  const _MiniProgressLine({required this.accentColor});

  final Color accentColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(playerProvider.select((s) => s.progress));
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        bottomLeft: Radius.circular(MuseSpacing.radiusLg),
        bottomRight: Radius.circular(MuseSpacing.radiusLg),
      ),
      child: LinearProgressIndicator(
        value: progress,
        minHeight: 2.5,
        backgroundColor: Colors.white.withValues(alpha: 0.08),
        valueColor: AlwaysStoppedAnimation<Color>(accentColor),
      ),
    );
  }
}

// ── Desktop / Tablet Frosted Dock Player Bar ───────────────────────────

class _DesktopPlayerBar extends ConsumerWidget {
  const _DesktopPlayerBar({
    required this.ref,
    required this.item,
    required this.notifier,
    required this.onOpenNowPlaying,
  });

  final WidgetRef ref;
  final PlayableItem? item;
  final PlayerNotifier notifier;
  final VoidCallback onOpenNowPlaying;

  @override
  Widget build(BuildContext context, WidgetRef childRef) {
    final activeItem = item;
    final textTheme = Theme.of(context).textTheme;
    final isLiked =
        activeItem != null &&
        childRef.watch(playerProvider.select((s) => s.isLiked(activeItem.id)));
    final isPlaying = childRef.watch(playerProvider.select((s) => s.isPlaying));
    final isLoading = childRef.watch(
      playerProvider.select((s) => s.isLoadingOrBuffering),
    );
    final shuffleEnabled = childRef.watch(
      playerProvider.select((s) => s.shuffleEnabled),
    );
    final hasQueue = childRef.watch(playerProvider.select((s) => s.hasQueue));
    final hasNext = childRef.watch(playerProvider.select((s) => s.hasNext));
    final infiniteQueueEnabled = childRef.watch(
      playerProvider.select((s) => s.infiniteQueueEnabled),
    );
    final repeatMode = childRef.watch(
      playerProvider.select((s) => s.repeatMode),
    );
    final volume = childRef.watch(playerProvider.select((s) => s.volume));

    return GlassContainer(
      height: 82,
      borderRadius: BorderRadius.zero,
      enableBlur: false,
      fillAlpha: 0.92,
      borderColor: Colors.white.withValues(alpha: 0.09),
      padding: const EdgeInsets.symmetric(horizontal: MuseSpacing.lg),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showVolumeSlider =
              constraints.maxWidth >= MuseSpacing.mediumBreakpoint;

          return Row(
            children: [
              // ── Track info (left) ───────────────────────
              Expanded(
                flex: 3,
                child: activeItem == null
                    ? Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: MuseSpacing.borderRadiusSm,
                            ),
                            child: const Icon(
                              Icons.music_note_rounded,
                              color: MuseColors.textDisabled,
                            ),
                          ),
                          const SizedBox(width: MuseSpacing.md),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Nothing playing',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: MuseColors.textSecondary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Select any song or live station',
                                  style: textTheme.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          GestureDetector(
                            onTap: onOpenNowPlaying,
                            child: MuseArtwork(
                              size: 48,
                              accentColor: activeItem.accentColor,
                              imageUrl: activeItem.artworkUrl,
                              fallbackIcon: activeItem.fallbackIcon,
                              borderRadius: MuseSpacing.borderRadiusSm,
                            ),
                          ),
                          const SizedBox(width: MuseSpacing.md),
                          Expanded(
                            child: GestureDetector(
                              onTap: onOpenNowPlaying,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    activeItem.title,
                                    style: textTheme.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    activeItem.artist,
                                    style: textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => notifier.toggleLike(activeItem.id),
                            icon: Icon(
                              isLiked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 19,
                              color: isLiked
                                  ? MuseColors.error
                                  : MuseColors.textTertiary,
                            ),
                            tooltip: isLiked ? 'Unlike' : 'Like',
                          ),
                        ],
                      ),
              ),

              // ── Transport & progress (center) ───────────
              Expanded(
                flex: 4,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          onPressed: notifier.toggleShuffle,
                          iconSize: 18,
                          visualDensity: VisualDensity.compact,
                          color: shuffleEnabled
                              ? context.musePrimary
                              : MuseColors.textTertiary,
                          icon: const Icon(Icons.shuffle_rounded),
                          tooltip: 'Shuffle',
                        ),
                        IconButton(
                          onPressed: hasQueue ? notifier.skipToPrevious : null,
                          iconSize: 22,
                          visualDensity: VisualDensity.compact,
                          color: MuseColors.textSecondary,
                          icon: const Icon(Icons.skip_previous_rounded),
                          tooltip: 'Previous',
                        ),
                        const SizedBox(width: MuseSpacing.xs),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: activeItem == null || isLoading
                                ? null
                                : notifier.togglePlayPause,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                gradient:
                                    activeItem != null && activeItem.isPlayable
                                    ? context.musePrimaryGradient
                                    : null,
                                color:
                                    activeItem != null && activeItem.isPlayable
                                    ? null
                                    : MuseColors.surfaceHighlight,
                                shape: BoxShape.circle,
                                boxShadow:
                                    activeItem != null && activeItem.isPlayable
                                    ? [
                                        BoxShadow(
                                          color: context.musePrimary.withValues(
                                            alpha: 0.35,
                                          ),
                                          blurRadius: 12,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Center(
                                child: isLoading
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: MuseColors.background,
                                        ),
                                      )
                                    : Icon(
                                        isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 22,
                                        color:
                                            activeItem != null &&
                                                activeItem.isPlayable
                                            ? MuseColors.background
                                            : MuseColors.textTertiary,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.xs),
                        IconButton(
                          onPressed:
                              (hasNext ||
                                  (infiniteQueueEnabled &&
                                      activeItem != null &&
                                      !activeItem.isLiveStream))
                              ? notifier.skipToNext
                              : null,
                          iconSize: 22,
                          visualDensity: VisualDensity.compact,
                          color: MuseColors.textSecondary,
                          icon: const Icon(Icons.skip_next_rounded),
                          tooltip: 'Next',
                        ),
                        IconButton(
                          onPressed: notifier.cycleRepeatMode,
                          iconSize: 18,
                          visualDensity: VisualDensity.compact,
                          color: repeatMode != MuseRepeatMode.off
                              ? context.musePrimary
                              : MuseColors.textTertiary,
                          icon: Icon(
                            repeatMode == MuseRepeatMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded,
                          ),
                          tooltip: repeatMode.label,
                        ),
                      ],
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: activeItem != null && activeItem.isLiveStream
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: MuseColors.secondary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'LIVE RADIO',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: MuseColors.secondary,
                                  ),
                                ),
                              ],
                            )
                          : _DesktopSeekSlider(notifier: notifier),
                    ),
                  ],
                ),
              ),

              // ── Source, infinite queue, lyrics & volume (right) ──
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (activeItem != null && activeItem.showBadge)
                      SourceBadge(
                        label: activeItem.uiBadgeLabel,
                        accentColor: activeItem.accentColor,
                        compact: true,
                      ),
                    if (showVolumeSlider) ...[
                      const SizedBox(width: MuseSpacing.sm),
                      Icon(
                        volume == 0
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        size: 18,
                        color: MuseColors.textSecondary,
                      ),
                      SizedBox(
                        width: 84,
                        child: Slider(
                          value: volume,
                          onChanged: notifier.setVolume,
                        ),
                      ),
                    ],
                    if (activeItem != null)
                      IconButton(
                        onPressed: () => showTrackActionsSheet(
                          context,
                          ref,
                          track: activeItem.toTrack(),
                        ),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.more_vert_rounded, size: 18),
                        tooltip: 'More options',
                      ),
                    IconButton(
                      onPressed: activeItem == null
                          ? null
                          : () => showMuseLyricsSheet(
                              context,
                              title: activeItem.title,
                              artist: activeItem.artist,
                              album: activeItem.album,
                              duration: activeItem.duration,
                              localFilePath: activeItem.localFilePath,
                            ),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.lyrics_outlined, size: 18),
                      tooltip: 'Lyrics',
                    ),
                    IconButton(
                      onPressed: () => showMuseQueueSheet(context),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.queue_music_rounded, size: 19),
                      tooltip: 'Queue',
                    ),
                    IconButton(
                      onPressed: activeItem == null ? null : onOpenNowPlaying,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.open_in_full_rounded, size: 17),
                      tooltip: 'Now Playing',
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DesktopSeekSlider extends ConsumerWidget {
  const _DesktopSeekSlider({required this.notifier});

  final PlayerNotifier notifier;

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = totalSeconds ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final activeBackend = ref.watch(
      playerProvider.select((s) => s.activeBackend),
    );
    final isLive = ref.watch(
      playerProvider.select((s) => s.currentItem?.isLiveStream ?? false),
    );
    final canSeek =
        !isLive &&
        duration > Duration.zero &&
        (activeBackend == ActivePlayerBackend.directAudio ||
            activeBackend == ActivePlayerBackend.youtubeEmbedded);

    return Row(
      children: [
        Text(_formatDuration(position), style: textTheme.labelSmall),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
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
              onChanged: canSeek
                  ? (v) => notifier.seek(Duration(milliseconds: v.round()))
                  : null,
            ),
          ),
        ),
        Text(_formatDuration(duration), style: textTheme.labelSmall),
      ],
    );
  }
}

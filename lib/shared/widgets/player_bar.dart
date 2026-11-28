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
    final state = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);

    if (isCompact) {
      if (state.currentItem == null) {
        return const SizedBox.shrink();
      }
      return _MobileMiniPlayer(
        ref: ref,
        state: state,
        notifier: notifier,
        onOpenNowPlaying: () => context.push(RoutePaths.nowPlaying),
      );
    }

    return _DesktopPlayerBar(
      ref: ref,
      state: state,
      notifier: notifier,
      onOpenNowPlaying: () => context.push(RoutePaths.nowPlaying),
    );
  }
}

// ── Floating Glass Mobile Mini-Player ──────────────────────────────────

class _MobileMiniPlayer extends StatelessWidget {
  const _MobileMiniPlayer({
    required this.ref,
    required this.state,
    required this.notifier,
    required this.onOpenNowPlaying,
  });

  final WidgetRef ref;
  final PlayerState state;
  final PlayerNotifier notifier;
  final VoidCallback onOpenNowPlaying;

  @override
  Widget build(BuildContext context) {
    final item = state.currentItem!;
    final textTheme = Theme.of(context).textTheme;
    final isLiked = state.isLiked(item.id);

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
        blurSigma: 20,
        fillAlpha: 0.72,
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
                      onPressed: item.isPlayable && !state.isLoadingOrBuffering
                          ? notifier.togglePlayPause
                          : null,
                      icon: state.isLoadingOrBuffering
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: context.musePrimary,
                              ),
                            )
                          : Icon(
                              state.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 28,
                              color: item.isPlayable
                                  ? context.musePrimaryLight
                                  : MuseColors.textDisabled,
                            ),
                      tooltip: state.isPlaying ? 'Pause' : 'Play',
                    ),
                  ],
                ),
              ),
            ),
            if (!item.isLiveStream)
              ClipRRect(
                borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(MuseSpacing.radiusLg),
                  bottomRight: Radius.circular(MuseSpacing.radiusLg),
                ),
                child: LinearProgressIndicator(
                  value: state.progress,
                  minHeight: 2.5,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  valueColor: AlwaysStoppedAnimation<Color>(item.accentColor),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Desktop / Tablet Frosted Dock Player Bar ───────────────────────────

class _DesktopPlayerBar extends StatelessWidget {
  const _DesktopPlayerBar({
    required this.ref,
    required this.state,
    required this.notifier,
    required this.onOpenNowPlaying,
  });

  final WidgetRef ref;
  final PlayerState state;
  final PlayerNotifier notifier;
  final VoidCallback onOpenNowPlaying;

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = totalSeconds ~/ 60;
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final item = state.currentItem;
    final textTheme = Theme.of(context).textTheme;
    final isLiked = item != null && state.isLiked(item.id);
    final canSeek =
        item != null &&
        !item.isLiveStream &&
        state.duration > Duration.zero &&
        (state.activeBackend == ActivePlayerBackend.directAudio ||
            state.activeBackend == ActivePlayerBackend.youtubeEmbedded);

    return GlassContainer(
      height: 82,
      borderRadius: BorderRadius.zero,
      blurSigma: 22,
      fillAlpha: 0.72,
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
                child: item == null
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
                              accentColor: item.accentColor,
                              imageUrl: item.artworkUrl,
                              fallbackIcon: item.fallbackIcon,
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
                                    item.title,
                                    style: textTheme.titleSmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.artist,
                                    style: textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => notifier.toggleLike(item.id),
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
                          color: state.shuffleEnabled
                              ? context.musePrimary
                              : MuseColors.textTertiary,
                          icon: const Icon(Icons.shuffle_rounded),
                          tooltip: 'Shuffle',
                        ),
                        IconButton(
                          onPressed: state.hasQueue
                              ? notifier.skipToPrevious
                              : null,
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
                            onTap: item == null || state.isLoadingOrBuffering
                                ? null
                                : notifier.togglePlayPause,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                gradient: item != null && item.isPlayable
                                    ? context.musePrimaryGradient
                                    : null,
                                color: item != null && item.isPlayable
                                    ? null
                                    : MuseColors.surfaceHighlight,
                                shape: BoxShape.circle,
                                boxShadow: item != null && item.isPlayable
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
                                child: state.isLoadingOrBuffering
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: MuseColors.background,
                                        ),
                                      )
                                    : Icon(
                                        state.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 22,
                                        color: item != null && item.isPlayable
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
                              (state.hasNext ||
                                  (state.infiniteQueueEnabled &&
                                      item != null &&
                                      !item.isLiveStream))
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
                          color: state.repeatMode != MuseRepeatMode.off
                              ? MuseColors.primary
                              : MuseColors.textTertiary,
                          icon: Icon(
                            state.repeatMode == MuseRepeatMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded,
                          ),
                          tooltip: state.repeatMode.label,
                        ),
                      ],
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: item != null && item.isLiveStream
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
                          : Row(
                              children: [
                                Text(
                                  _formatDuration(state.position),
                                  style: textTheme.labelSmall,
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 2.5,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 4.5,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                            overlayRadius: 10,
                                          ),
                                    ),
                                    child: Slider(
                                      value: state.duration.inMilliseconds > 0
                                          ? state.position.inMilliseconds
                                                .clamp(
                                                  0,
                                                  state.duration.inMilliseconds,
                                                )
                                                .toDouble()
                                          : 0.0,
                                      max: state.duration.inMilliseconds > 0
                                          ? state.duration.inMilliseconds
                                                .toDouble()
                                          : 1.0,
                                      onChanged: canSeek
                                          ? (v) => notifier.seek(
                                              Duration(milliseconds: v.round()),
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                                Text(
                                  _formatDuration(state.duration),
                                  style: textTheme.labelSmall,
                                ),
                              ],
                            ),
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
                    if (item != null && item.showBadge)
                      SourceBadge(
                        label: item.uiBadgeLabel,
                        accentColor: item.accentColor,
                        compact: true,
                      ),
                    if (showVolumeSlider) ...[
                      const SizedBox(width: MuseSpacing.sm),
                      Icon(
                        state.volume == 0
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        size: 18,
                        color: MuseColors.textSecondary,
                      ),
                      SizedBox(
                        width: 84,
                        child: Slider(
                          value: state.volume,
                          onChanged: notifier.setVolume,
                        ),
                      ),
                    ],
                    if (item != null)
                      IconButton(
                        onPressed: () => showTrackActionsSheet(
                          context,
                          ref,
                          track: item.toTrack(),
                        ),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.more_vert_rounded, size: 18),
                        tooltip: 'More options',
                      ),
                    IconButton(
                      onPressed: item == null
                          ? null
                          : () => showMuseLyricsSheet(
                              context,
                              title: item.title,
                              artist: item.artist,
                              album: item.album,
                              duration: item.duration,
                              localFilePath: item.localFilePath,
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
                      onPressed: item == null ? null : onOpenNowPlaying,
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

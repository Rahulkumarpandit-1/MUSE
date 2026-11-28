import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import 'muse_artwork.dart';
import 'source_badge.dart';

/// Compact track row tile displaying title, artist, source badge, duration,
/// and like toggle.
class MuseTrackTile extends StatefulWidget {
  const MuseTrackTile({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.sourceLabel,
    required this.sourceColor,
    required this.isPlayable,
    required this.isActive,
    required this.isPlaying,
    required this.isLiked,
    required this.onTap,
    required this.onToggleLike,
    this.onViewLyrics,
    this.onAddToPlaylist,
    this.duration,
    this.imageUrl,
    this.fallbackIcon = Icons.music_note_rounded,
    super.key,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final String sourceLabel;
  final Color sourceColor;
  final bool isPlayable;
  final bool isActive;
  final bool isPlaying;
  final bool isLiked;
  final VoidCallback onTap;
  final VoidCallback onToggleLike;
  final VoidCallback? onViewLyrics;
  final VoidCallback? onAddToPlaylist;
  final Duration? duration;
  final String? imageUrl;
  final IconData fallbackIcon;

  @override
  State<MuseTrackTile> createState() => _MuseTrackTileState();
}

class _MuseTrackTileState extends State<MuseTrackTile> {
  bool _hovered = false;

  String _formatDuration(Duration? d) {
    if (d == null || d == Duration.zero) return 'LIVE';
    final minutes = d.inMinutes;
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.md,
            vertical: MuseSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: widget.isActive
                ? MuseColors.primaryContainer.withValues(alpha: 0.45)
                : _hovered
                ? MuseColors.surfaceElevated
                : MuseColors.surfaceVariant,
            borderRadius: MuseSpacing.borderRadiusMd,
            border: Border.all(
              color: widget.isActive
                  ? MuseColors.primary.withValues(alpha: 0.45)
                  : MuseColors.borderSubtle,
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  MuseArtwork(
                    size: 46,
                    accentColor: widget.accentColor,
                    imageUrl: widget.imageUrl,
                    fallbackIcon: widget.fallbackIcon,
                    borderRadius: MuseSpacing.borderRadiusSm,
                  ),
                  if (widget.isActive || _hovered)
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        borderRadius: MuseSpacing.borderRadiusSm,
                      ),
                      child: Icon(
                        !widget.isPlayable
                            ? Icons.info_outline_rounded
                            : (widget.isActive && widget.isPlaying)
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: widget.isActive
                            ? MuseColors.primary
                            : Colors.white,
                        size: 22,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: MuseSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: textTheme.titleSmall?.copyWith(
                        color: widget.isActive
                            ? MuseColors.primaryLight
                            : widget.isPlayable
                            ? MuseColors.textPrimary
                            : MuseColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: MuseSpacing.sm),
              SourceBadge(
                label: widget.sourceLabel,
                accentColor: widget.sourceColor,
                compact: true,
              ),
              if (widget.duration != null) ...[
                const SizedBox(width: MuseSpacing.sm),
                Text(
                  _formatDuration(widget.duration),
                  style: textTheme.labelSmall?.copyWith(
                    color: widget.duration == Duration.zero
                        ? MuseColors.secondary
                        : MuseColors.textTertiary,
                  ),
                ),
              ],
              if (widget.onAddToPlaylist != null)
                IconButton(
                  onPressed: widget.onAddToPlaylist,
                  icon: const Icon(
                    Icons.playlist_add_rounded,
                    size: 19,
                    color: MuseColors.textSecondary,
                  ),
                  tooltip: 'Add to playlist',
                ),
              if (widget.onViewLyrics != null)
                IconButton(
                  onPressed: widget.onViewLyrics,
                  icon: const Icon(
                    Icons.lyrics_outlined,
                    size: 18,
                    color: MuseColors.textSecondary,
                  ),
                  tooltip: 'View lyrics',
                ),
              IconButton(
                onPressed: widget.onToggleLike,
                icon: Icon(
                  widget.isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: 18,
                  color: widget.isLiked
                      ? MuseColors.error
                      : MuseColors.textTertiary,
                ),
                tooltip: widget.isLiked ? 'Remove from Liked' : 'Add to Liked',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import '../../core/theme/muse_theme.dart';
import 'glass_container.dart';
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
    this.onDownload,
    this.onMoreActions,
    this.isDownloaded = false,
    this.downloadProgress,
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
  final VoidCallback? onDownload;
  final VoidCallback? onMoreActions;
  final bool isDownloaded;
  final double? downloadProgress;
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
    final hasExtraActions =
        widget.onMoreActions != null ||
        widget.onDownload != null ||
        widget.onAddToPlaylist != null ||
        widget.onViewLyrics != null;

    return RepaintBoundary(
      child: MouseRegion(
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
            decoration: museGlassCardDecoration(
              highlighted: widget.isActive,
              hovered: _hovered,
              accentColor: widget.accentColor,
              borderRadius: MuseSpacing.borderRadiusMd,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compactRow = constraints.maxWidth < 460;
                final lowerLabel = widget.sourceLabel.toLowerCase();
                final showBadge =
                    widget.sourceLabel.isNotEmpty &&
                    widget.sourceLabel != 'Song' &&
                    !lowerLabel.contains('preview');

                return Row(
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
                                  ? context.musePrimary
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
                                  ? context.musePrimaryLight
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
                    if (showBadge) ...[
                      const SizedBox(width: MuseSpacing.sm),
                      SourceBadge(
                        label: widget.sourceLabel,
                        accentColor: widget.sourceColor,
                        compact: true,
                      ),
                    ],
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
                    if (!compactRow) ...[
                      if (widget.onDownload != null)
                        IconButton(
                          onPressed: widget.onDownload,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          icon: widget.downloadProgress != null
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    value: widget.downloadProgress! > 0
                                        ? widget.downloadProgress
                                        : null,
                                    strokeWidth: 2,
                                    color: MuseColors.secondary,
                                  ),
                                )
                              : Icon(
                                  widget.isDownloaded
                                      ? Icons.offline_pin_rounded
                                      : Icons.download_for_offline_outlined,
                                  size: 18,
                                  color: widget.isDownloaded
                                      ? MuseColors.secondary
                                      : MuseColors.textSecondary,
                                ),
                          tooltip: widget.isDownloaded
                              ? 'Downloaded offline'
                              : 'Download',
                        ),
                      if (widget.onAddToPlaylist != null)
                        IconButton(
                          onPressed: widget.onAddToPlaylist,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          icon: const Icon(
                            Icons.playlist_add_rounded,
                            size: 18,
                            color: MuseColors.textSecondary,
                          ),
                          tooltip: 'Add to playlist',
                        ),
                      if (widget.onViewLyrics != null)
                        IconButton(
                          onPressed: widget.onViewLyrics,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          icon: const Icon(
                            Icons.lyrics_outlined,
                            size: 17,
                            color: MuseColors.textSecondary,
                          ),
                          tooltip: 'View lyrics',
                        ),
                      if (widget.onMoreActions != null)
                        IconButton(
                          onPressed: widget.onMoreActions,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          icon: const Icon(
                            Icons.more_vert_rounded,
                            size: 18,
                            color: MuseColors.textSecondary,
                          ),
                          tooltip: 'More options',
                        ),
                    ],
                    IconButton(
                      onPressed: widget.onToggleLike,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      icon: Icon(
                        widget.isLiked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 18,
                        color: widget.isLiked
                            ? MuseColors.error
                            : MuseColors.textTertiary,
                      ),
                      tooltip: widget.isLiked
                          ? 'Remove from Liked'
                          : 'Add to Liked',
                    ),
                    if (compactRow && widget.onMoreActions != null)
                      IconButton(
                        onPressed: widget.onMoreActions,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: widget.downloadProgress != null
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: MuseColors.secondary,
                                ),
                              )
                            : const Icon(
                                Icons.more_vert_rounded,
                                size: 20,
                                color: MuseColors.textSecondary,
                              ),
                        tooltip: 'More options',
                      )
                    else if (compactRow && hasExtraActions)
                      PopupMenuButton<String>(
                        padding: const EdgeInsets.all(4),
                        icon: widget.downloadProgress != null
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: MuseColors.secondary,
                                ),
                              )
                            : const Icon(
                                Icons.more_vert_rounded,
                                size: 19,
                                color: MuseColors.textSecondary,
                              ),
                        tooltip: 'Track options',
                        onSelected: (action) {
                          if (action == 'download') widget.onDownload?.call();
                          if (action == 'playlist') {
                            widget.onAddToPlaylist?.call();
                          }
                          if (action == 'lyrics') widget.onViewLyrics?.call();
                        },
                        itemBuilder: (_) => [
                          if (widget.onDownload != null)
                            PopupMenuItem(
                              value: 'download',
                              child: Row(
                                children: [
                                  Icon(
                                    widget.isDownloaded
                                        ? Icons.offline_pin_rounded
                                        : Icons.download_for_offline_outlined,
                                    size: 18,
                                    color: widget.isDownloaded
                                        ? MuseColors.secondary
                                        : MuseColors.textSecondary,
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    widget.isDownloaded
                                        ? 'Remove Download'
                                        : 'Download Offline',
                                  ),
                                ],
                              ),
                            ),
                          if (widget.onAddToPlaylist != null)
                            const PopupMenuItem(
                              value: 'playlist',
                              child: Row(
                                children: [
                                  Icon(Icons.playlist_add_rounded, size: 18),
                                  SizedBox(width: 10),
                                  Text('Add to Playlist'),
                                ],
                              ),
                            ),
                          if (widget.onViewLyrics != null)
                            const PopupMenuItem(
                              value: 'lyrics',
                              child: Row(
                                children: [
                                  Icon(Icons.lyrics_outlined, size: 18),
                                  SizedBox(width: 10),
                                  Text('View Lyrics'),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

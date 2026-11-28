import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import 'glass_container.dart';
import 'muse_artwork.dart';
import 'source_badge.dart';

/// Reusable discovery card for albums, mixes, radio stations, and artists.
class MuseMediaCard extends StatefulWidget {
  const MuseMediaCard({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
    this.imageUrl,
    this.fallbackIcon = Icons.music_note_rounded,
    this.monogram,
    this.isCircular = false,
    this.badgeLabel,
    this.sourceLabel,
    this.sourceColor,
    this.width = 160,
    super.key,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;
  final String? imageUrl;
  final IconData fallbackIcon;
  final String? monogram;
  final bool isCircular;
  final String? badgeLabel;
  final String? sourceLabel;
  final Color? sourceColor;
  final double width;

  @override
  State<MuseMediaCard> createState() => _MuseMediaCardState();
}

class _MuseMediaCardState extends State<MuseMediaCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final artworkSize = widget.width - (MuseSpacing.md * 2);

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: widget.width,
            padding: const EdgeInsets.all(MuseSpacing.md),
            decoration: museGlassCardDecoration(
              hovered: _hovered,
              accentColor: widget.accentColor,
              borderRadius: MuseSpacing.borderRadiusLg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: widget.isCircular
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    MuseArtwork(
                      size: artworkSize,
                      accentColor: widget.accentColor,
                      imageUrl: widget.imageUrl,
                      fallbackIcon: widget.fallbackIcon,
                      monogram: widget.monogram,
                      isCircular: widget.isCircular,
                    ),
                    if (widget.badgeLabel != null)
                      Positioned(
                        top: MuseSpacing.sm,
                        left: MuseSpacing.sm,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MuseSpacing.sm,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: MuseColors.background.withValues(
                              alpha: 0.78,
                            ),
                            borderRadius: MuseSpacing.borderRadiusSm,
                          ),
                          child: Text(
                            widget.badgeLabel!,
                            style: textTheme.labelSmall?.copyWith(
                              color: MuseColors.primaryLight,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                      ),
                    if (!widget.isCircular && _hovered)
                      Positioned(
                        right: MuseSpacing.sm,
                        bottom: MuseSpacing.sm,
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            color: MuseColors.primary,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black45,
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: MuseColors.background,
                            size: 22,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: MuseSpacing.md),
                Text(
                  widget.title,
                  style: textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: widget.isCircular
                      ? TextAlign.center
                      : TextAlign.start,
                ),
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  style: textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: widget.isCircular
                      ? TextAlign.center
                      : TextAlign.start,
                ),
                if (widget.sourceLabel != null &&
                    widget.sourceLabel!.isNotEmpty &&
                    widget.sourceLabel != 'Song' &&
                    widget.sourceColor != null) ...[
                  const SizedBox(height: MuseSpacing.sm),
                  SourceBadge(
                    label: widget.sourceLabel!,
                    accentColor: widget.sourceColor!,
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme/muse_spacing.dart';

/// Displays album, artist, or station artwork cleanly.
///
/// When [imageUrl] is provided (Phases 3+), loads and caches the image with a
/// shimmer placeholder. When `null` (Phase 2 mock catalog or local tracks
/// without embedded art), renders a refined tonal cover using [accentColor],
/// [fallbackIcon], or [monogram].
class MuseArtwork extends StatelessWidget {
  const MuseArtwork({
    required this.size,
    required this.accentColor,
    this.imageUrl,
    this.fallbackIcon = Icons.music_note_rounded,
    this.monogram,
    this.isCircular = false,
    this.borderRadius,
    super.key,
  });

  final double size;
  final Color accentColor;
  final String? imageUrl;
  final IconData fallbackIcon;
  final String? monogram;
  final bool isCircular;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final effectiveRadius = isCircular
        ? BorderRadius.circular(size)
        : (borderRadius ?? MuseSpacing.borderRadiusMd);

    final memSize = (size * 3.0).round().clamp(96, 1080);

    return ClipRRect(
      borderRadius: effectiveRadius,
      child: SizedBox(
        width: size,
        height: size,
        child: imageUrl != null && imageUrl!.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: imageUrl!,
                fit: BoxFit.cover,
                memCacheWidth: memSize,
                memCacheHeight: memSize,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                filterQuality: FilterQuality.medium,
                placeholder: (_, _) => Container(
                  color: accentColor.withValues(alpha: 0.12),
                  child: Icon(
                    fallbackIcon,
                    color: Colors.white.withValues(alpha: 0.35),
                    size: size * 0.32,
                  ),
                ),
                errorWidget: (_, _, _) => _buildFallback(context),
              )
            : _buildFallback(context),
      ),
    );
  }

  Widget _buildFallback(BuildContext context) {
    final hsl = HSLColor.fromColor(accentColor);
    final darkTone = hsl
        .withLightness((hsl.lightness * 0.55).clamp(0.08, 0.25))
        .toColor();
    final lightTone = hsl
        .withLightness((hsl.lightness * 1.15).clamp(0.18, 0.42))
        .toColor();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [lightTone, darkTone],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1,
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Subtle inner vinyl ring motif for visual depth without clutter.
          Container(
            width: size * 0.62,
            height: size * 0.62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 1,
              ),
            ),
          ),
          if (monogram != null && monogram!.isNotEmpty)
            Text(
              monogram!,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: size * 0.24,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            Icon(
              fallbackIcon,
              color: Colors.white.withValues(alpha: 0.85),
              size: size * 0.34,
            ),
        ],
      ),
    );
  }
}

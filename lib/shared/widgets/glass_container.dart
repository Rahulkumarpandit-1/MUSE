import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';

/// Frosted obsidian glass surface with subtle top specular rim lighting.
///
/// Uses real [BackdropFilter] Gaussian blur paired with a translucent dark
/// gradient and hairline highlight border so floating docks, hero stages,
/// and sheets feel spatial and responsive without harsh chrome.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    required this.child,
    this.borderRadius = MuseSpacing.borderRadiusLg,
    this.blurSigma = 18,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.tintColor,
    this.borderColor,
    this.fillAlpha = 0.62,
    this.enableBlur = true,
    this.glowColor,
    this.glowBlur = 24,
    super.key,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final Color? tintColor;
  final Color? borderColor;
  final double fillAlpha;
  final bool enableBlur;
  final Color? glowColor;
  final double glowBlur;

  @override
  Widget build(BuildContext context) {
    final baseTint = tintColor ?? const Color(0xFF14141A);
    final resolvedBorder = borderColor ?? Colors.white.withValues(alpha: 0.11);

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(
              baseTint,
              Colors.white,
              0.06,
            )!.withValues(alpha: (fillAlpha + 0.08).clamp(0.0, 0.96)),
            baseTint.withValues(alpha: fillAlpha.clamp(0.0, 0.96)),
          ],
        ),
        borderRadius: borderRadius,
        border: Border.all(color: resolvedBorder, width: 1),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );

    final clipped = ClipRRect(
      borderRadius: borderRadius,
      child: enableBlur && blurSigma > 0
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: decorated,
            )
          : decorated,
    );

    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: glowColor == null
          ? null
          : BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: glowColor!.withValues(alpha: 0.22),
                  blurRadius: glowBlur,
                  spreadRadius: -4,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
      child: clipped,
    );
  }
}

/// Atmospheric ambient radial background wash behind MUSE pages so frosted
/// glass docks, cards, and headers pick up rich luminous depth.
class MuseAmbientBackdrop extends StatelessWidget {
  const MuseAmbientBackdrop({
    required this.child,
    this.primaryGlow,
    this.secondaryGlow,
    super.key,
  });

  final Widget child;
  final Color? primaryGlow;
  final Color? secondaryGlow;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final resolvedPrimary = primaryGlow ?? cs.primary;
    final resolvedSecondary = secondaryGlow ?? cs.secondary;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: MuseColors.background),
              Positioned(
                top: -120,
                left: -90,
                child: IgnorePointer(
                  child: Container(
                    width: 340,
                    height: 340,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          resolvedPrimary.withValues(alpha: 0.14),
                          resolvedPrimary.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 180,
                right: -140,
                child: IgnorePointer(
                  child: Container(
                    width: 320,
                    height: 320,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          resolvedSecondary.withValues(alpha: 0.10),
                          resolvedSecondary.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

/// Satin translucent surface used inside scrollable feeds where per-row blur
/// filters would be unnecessarily expensive.
BoxDecoration museGlassCardDecoration({
  bool highlighted = false,
  bool hovered = false,
  Color accentColor = MuseColors.primary,
  BorderRadius borderRadius = MuseSpacing.borderRadiusMd,
}) {
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: highlighted
          ? [
              accentColor.withValues(alpha: 0.22),
              MuseColors.surfaceElevated.withValues(alpha: 0.85),
            ]
          : hovered
          ? [
              Colors.white.withValues(alpha: 0.08),
              MuseColors.surfaceElevated.withValues(alpha: 0.9),
            ]
          : [
              Colors.white.withValues(alpha: 0.045),
              MuseColors.surfaceVariant.withValues(alpha: 0.72),
            ],
    ),
    borderRadius: borderRadius,
    border: Border.all(
      color: highlighted
          ? accentColor.withValues(alpha: 0.45)
          : hovered
          ? Colors.white.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.08),
      width: 1,
    ),
  );
}

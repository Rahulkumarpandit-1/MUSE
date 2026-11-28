import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_theme.dart';

/// Refined obsidian studio squircle emblem with a multi-band harmonic "M"
/// equalizer crest and luminous prism rim glow.
class MuseLogoMark extends StatelessWidget {
  const MuseLogoMark({this.size = 40, this.showGlow = true, super.key});

  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final primary = context.musePrimary;
    final primaryLight = context.musePrimaryLight;
    final secondary = context.museSecondary;
    final radius = BorderRadius.circular((size * 0.27).clamp(8.0, 28.0));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: const LinearGradient(
          colors: [Color(0xFF211E2D), Color(0xFF12121A), Color(0xFF0A0A0F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: primaryLight.withValues(alpha: 0.42),
          width: (size * 0.032).clamp(1.0, 2.5),
        ),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: primary.withValues(alpha: 0.36),
                  blurRadius: size * 0.44,
                  spreadRadius: -size * 0.08,
                ),
                BoxShadow(
                  color: secondary.withValues(alpha: 0.2),
                  blurRadius: size * 0.56,
                  offset: Offset(size * 0.08, size * 0.1),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: CustomPaint(
          size: Size.square(size),
          painter: _MuseHarmonicPainter(
            primary: primary,
            primaryLight: primaryLight,
            secondary: secondary,
          ),
        ),
      ),
    );
  }
}

class _MuseHarmonicPainter extends CustomPainter {
  const _MuseHarmonicPainter({
    required this.primary,
    required this.primaryLight,
    required this.secondary,
  });

  final Color primary;
  final Color primaryLight;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Subtle concentric vinyl groove rings.
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.015).clamp(0.7, 1.5);
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.37, ringPaint);
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.25, ringPaint);

    // Top-left studio glass specular sheen.
    final sheenPaint = Paint()
      ..shader =
          RadialGradient(
            colors: [
              Colors.white.withValues(alpha: 0.16),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(
            Rect.fromCircle(
              center: Offset(w * 0.24, h * 0.18),
              radius: w * 0.55,
            ),
          );
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), sheenPaint);

    final waveShader = LinearGradient(
      colors: [primaryLight, primary, const Color(0xFFFF6B8B), secondary],
      stops: const [0.0, 0.35, 0.72, 1.0],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ).createShader(Rect.fromLTWH(w * 0.18, h * 0.22, w * 0.64, h * 0.58));

    // Harmonic sculpted 'M' ribbon + bass/treble pill accents.
    final barPaint = Paint()
      ..shader = waveShader
      ..style = PaintingStyle.fill;

    final barWidth = (w * 0.095).clamp(2.2, 9.0);
    // Left harmonic pillar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.25, h * 0.52),
          width: barWidth,
          height: h * 0.42,
        ),
        Radius.circular(barWidth),
      ),
      barPaint,
    );
    // Right harmonic pillar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.75, h * 0.52),
          width: barWidth,
          height: h * 0.42,
        ),
        Radius.circular(barWidth),
      ),
      barPaint,
    );

    // Inner radiant 'M' arch strokes.
    final strokePaint = Paint()
      ..shader = waveShader
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.092).clamp(2.2, 8.8)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(w * 0.25, h * 0.36)
      ..lineTo(w * 0.39, h * 0.56)
      ..lineTo(w * 0.50, h * 0.30)
      ..lineTo(w * 0.61, h * 0.56)
      ..lineTo(w * 0.75, h * 0.36);
    canvas.drawPath(path, strokePaint);

    // Glowing resonance pulse below the center peak.
    final dotPaint = Paint()
      ..color = MuseColors.secondary
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.72),
      (w * 0.048).clamp(1.3, 4.4),
      dotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MuseHarmonicPainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.primaryLight != primaryLight ||
      oldDelegate.secondary != secondary;
}

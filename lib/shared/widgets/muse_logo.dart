import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_theme.dart';

/// Obsidian studio vinyl medallion featuring concentric sound grooves and a
/// glowing iridescent beamed musical note emblem.
class MuseLogoMark extends StatelessWidget {
  const MuseLogoMark({this.size = 40, this.showGlow = true, super.key});

  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    final primary = context.musePrimary;
    final primaryLight = context.musePrimaryLight;
    final secondary = context.museSecondary;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          colors: [Color(0xFF231E31), Color(0xFF12121A), Color(0xFF0A0A0F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: primaryLight.withValues(alpha: 0.48),
          width: (size * 0.036).clamp(1.0, 2.5),
        ),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: primary.withValues(alpha: 0.36),
                  blurRadius: size * 0.45,
                  spreadRadius: -size * 0.08,
                ),
                BoxShadow(
                  color: secondary.withValues(alpha: 0.22),
                  blurRadius: size * 0.56,
                  offset: Offset(size * 0.08, size * 0.1),
                ),
              ]
            : null,
      ),
      child: ClipOval(
        child: CustomPaint(
          size: Size.square(size),
          painter: _MuseNoteVinylPainter(
            primary: primary,
            primaryLight: primaryLight,
            secondary: secondary,
          ),
        ),
      ),
    );
  }
}

class _MuseNoteVinylPainter extends CustomPainter {
  const _MuseNoteVinylPainter({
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

    // Subtle concentric vinyl record grooves.
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.015).clamp(0.7, 1.5);
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.38, ringPaint);
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.29, ringPaint);

    final noteShader = LinearGradient(
      colors: [primaryLight, primary, const Color(0xFFFF6B8B), secondary],
      stops: const [0.0, 0.36, 0.72, 1.0],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ).createShader(Rect.fromLTWH(w * 0.22, h * 0.20, w * 0.56, h * 0.60));

    final notePaint = Paint()
      ..shader = noteShader
      ..style = PaintingStyle.fill;

    // Sculpted beamed eighth notes (♫).
    final stemWidth = (w * 0.075).clamp(1.8, 6.0);
    // Top angled beam
    final beam = Path()
      ..moveTo(w * 0.40, h * 0.27)
      ..lineTo(w * 0.71, h * 0.21)
      ..lineTo(w * 0.71, h * 0.31)
      ..lineTo(w * 0.40, h * 0.37)
      ..close();
    canvas.drawPath(beam, notePaint);

    // Left vertical stem
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.40, h * 0.29, stemWidth, h * 0.38),
        Radius.circular(stemWidth),
      ),
      notePaint,
    );
    // Right vertical stem
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.635, h * 0.23, stemWidth, h * 0.38),
        Radius.circular(stemWidth),
      ),
      notePaint,
    );

    // Tilted oval note heads
    canvas.save();
    canvas.translate(w * 0.36, h * 0.67);
    canvas.rotate(-0.32);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.21, height: h * 0.15),
      notePaint,
    );
    canvas.restore();

    canvas.save();
    canvas.translate(w * 0.60, h * 0.61);
    canvas.rotate(-0.32);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.21, height: h * 0.15),
      notePaint,
    );
    canvas.restore();

    // Specular studio sheen
    final sheen = Paint()
      ..shader =
          RadialGradient(
            colors: [
              MuseColors.textPrimary.withValues(alpha: 0.18),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCircle(
              center: Offset(w * 0.28, h * 0.22),
              radius: w * 0.48,
            ),
          );
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), sheen);
  }

  @override
  bool shouldRepaint(covariant _MuseNoteVinylPainter oldDelegate) =>
      oldDelegate.primary != primary ||
      oldDelegate.primaryLight != primaryLight ||
      oldDelegate.secondary != secondary;
}

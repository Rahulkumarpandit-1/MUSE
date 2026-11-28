import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';

/// Custom geometric vector emblem for MUSE combining an obsidian medallion
/// with an amber-to-teal stylized 'M' waveform prism.
class MuseLogoMark extends StatelessWidget {
  const MuseLogoMark({this.size = 40, this.showGlow = true, super.key});

  final double size;
  final bool showGlow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          colors: [Color(0xFF1F1B24), Color(0xFF101116)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(
          color: MuseColors.primary.withValues(alpha: 0.45),
          width: (size * 0.035).clamp(1.0, 2.5),
        ),
        boxShadow: showGlow
            ? [
                BoxShadow(
                  color: MuseColors.primary.withValues(alpha: 0.34),
                  blurRadius: size * 0.45,
                  spreadRadius: -size * 0.08,
                ),
                BoxShadow(
                  color: MuseColors.secondary.withValues(alpha: 0.16),
                  blurRadius: size * 0.55,
                  offset: Offset(size * 0.08, size * 0.1),
                ),
              ]
            : null,
      ),
      child: CustomPaint(
        size: Size.square(size),
        painter: const _MuseWavePainter(),
      ),
    );
  }
}

class _MuseWavePainter extends CustomPainter {
  const _MuseWavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final gradient = const LinearGradient(
      colors: [
        MuseColors.primaryLight,
        MuseColors.primary,
        MuseColors.secondary,
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ).createShader(Rect.fromLTWH(w * 0.18, h * 0.2, w * 0.64, h * 0.6));

    final strokePaint = Paint()
      ..shader = gradient
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.095).clamp(2.2, 8.5)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Signature geometric 'M' audio waveform crest.
    final path = Path()
      ..moveTo(w * 0.23, h * 0.68)
      ..lineTo(w * 0.23, h * 0.36)
      ..lineTo(w * 0.38, h * 0.54)
      ..lineTo(w * 0.50, h * 0.28)
      ..lineTo(w * 0.62, h * 0.54)
      ..lineTo(w * 0.77, h * 0.36)
      ..lineTo(w * 0.77, h * 0.68);

    canvas.drawPath(path, strokePaint);

    // Accent sound pulse dot underneath the center peak.
    final dotPaint = Paint()
      ..color = MuseColors.secondary
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(w * 0.50, h * 0.71),
      (w * 0.045).clamp(1.2, 4.0),
      dotPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

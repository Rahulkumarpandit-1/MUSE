import 'package:flutter/material.dart';

/// MUSE color palette.
///
/// Dark, premium music interface with charcoal foundations
/// and warm accent tones. Every shade is hand-picked so the
/// UI never fights the album artwork for attention.
abstract final class MuseColors {
  // ── Background layers ───────────────────────────────────
  static const Color background = Color(0xFF0D0D0F);
  static const Color surface = Color(0xFF161619);
  static const Color surfaceVariant = Color(0xFF1E1E22);
  static const Color surfaceElevated = Color(0xFF26262B);
  static const Color surfaceHighlight = Color(0xFF2F2F35);

  // ── Primary accent (warm amber / gold) ──────────────────
  static const Color primary = Color(0xFFE8A948);
  static const Color primaryLight = Color(0xFFF5C97A);
  static const Color primaryDark = Color(0xFFC48B2F);
  static const Color primaryContainer = Color(0xFF2A2110);

  // ── Secondary accent (cool teal) ────────────────────────
  static const Color secondary = Color(0xFF5BC5A7);
  static const Color secondaryLight = Color(0xFF8AD8C3);
  static const Color secondaryDark = Color(0xFF3DA885);
  static const Color secondaryContainer = Color(0xFF102A22);

  // ── Tertiary accent (soft lavender) ─────────────────────
  static const Color tertiary = Color(0xFF9B8FD4);
  static const Color tertiaryLight = Color(0xFFBDB4E6);
  static const Color tertiaryDark = Color(0xFF7B6EB8);
  static const Color tertiaryContainer = Color(0xFF1F1A30);

  // ── Text ────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFFF0F0F0);
  static const Color textSecondary = Color(0xFFB0B0B8);
  static const Color textTertiary = Color(0xFF78788A);
  static const Color textDisabled = Color(0xFF4A4A56);

  // ── Semantic ────────────────────────────────────────────
  static const Color error = Color(0xFFE85454);
  static const Color errorContainer = Color(0xFF2A1010);
  static const Color success = Color(0xFF4CAF6E);
  static const Color successContainer = Color(0xFF102A18);
  static const Color warning = Color(0xFFE8A948);
  static const Color warningContainer = Color(0xFF2A2110);

  // ── Borders & dividers ──────────────────────────────────
  static const Color border = Color(0xFF2A2A30);
  static const Color borderSubtle = Color(0xFF1F1F25);
  static const Color divider = Color(0xFF1A1A20);

  // ── Overlay ─────────────────────────────────────────────
  static const Color scrim = Color(0xCC000000);
  static const Color shimmerBase = Color(0xFF1E1E22);
  static const Color shimmerHighlight = Color(0xFF2F2F35);

  // ── Gradients ───────────────────────────────────────────
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, primaryLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient surfaceGradient = LinearGradient(
    colors: [surface, background],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static const LinearGradient playerGradient = LinearGradient(
    colors: [Color(0xFF1A1A20), Color(0xFF0D0D0F)],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
}

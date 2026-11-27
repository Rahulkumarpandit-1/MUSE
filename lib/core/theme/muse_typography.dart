import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'muse_colors.dart';

/// MUSE type scale built on **Inter** (body) and **Poppins** (headings).
///
/// Both are freely available via Google Fonts and render well on
/// Android, Windows, and future Apple platforms.
abstract final class MuseTypography {
  // ── Heading family ──────────────────────────────────────
  static String get _headingFamily => GoogleFonts.poppins().fontFamily!;
  static String get _bodyFamily => GoogleFonts.inter().fontFamily!;

  // ── Full text theme ─────────────────────────────────────
  static TextTheme get textTheme => TextTheme(
    // Display
    displayLarge: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 40,
      fontWeight: FontWeight.w700,
      letterSpacing: -1.0,
      height: 1.15,
      color: MuseColors.textPrimary,
    ),
    displayMedium: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 32,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.5,
      height: 1.2,
      color: MuseColors.textPrimary,
    ),
    displaySmall: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 28,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.25,
      height: 1.22,
      color: MuseColors.textPrimary,
    ),

    // Headline
    headlineLarge: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 24,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.25,
      color: MuseColors.textPrimary,
    ),
    headlineMedium: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 20,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.3,
      color: MuseColors.textPrimary,
    ),
    headlineSmall: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 18,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.33,
      color: MuseColors.textPrimary,
    ),

    // Title
    titleLarge: TextStyle(
      fontFamily: _headingFamily,
      fontSize: 18,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
      height: 1.33,
      color: MuseColors.textPrimary,
    ),
    titleMedium: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      height: 1.4,
      color: MuseColors.textPrimary,
    ),
    titleSmall: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      height: 1.4,
      color: MuseColors.textPrimary,
    ),

    // Body
    bodyLarge: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 16,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.15,
      height: 1.5,
      color: MuseColors.textPrimary,
    ),
    bodyMedium: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 14,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.15,
      height: 1.45,
      color: MuseColors.textSecondary,
    ),
    bodySmall: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 12,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.2,
      height: 1.4,
      color: MuseColors.textTertiary,
    ),

    // Label
    labelLarge: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      height: 1.4,
      color: MuseColors.textPrimary,
    ),
    labelMedium: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.5,
      height: 1.33,
      color: MuseColors.textSecondary,
    ),
    labelSmall: TextStyle(
      fontFamily: _bodyFamily,
      fontSize: 10,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.5,
      height: 1.4,
      color: MuseColors.textTertiary,
    ),
  );
}

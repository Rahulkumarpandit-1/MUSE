import 'package:flutter/material.dart';

import 'muse_colors.dart';
import 'muse_spacing.dart';
import 'muse_typography.dart';

/// Assembles the full Material 3 [ThemeData] for MUSE.
///
/// We override only what matters and let M3 defaults handle the rest,
/// keeping the theme small and maintainable.
abstract final class MuseTheme {
  static ThemeData get dark {
    final textTheme = MuseTypography.textTheme;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,

      // ── Seed-free custom color scheme ─────────────────
      colorScheme: const ColorScheme.dark(
        primary: MuseColors.primary,
        onPrimary: MuseColors.background,
        primaryContainer: MuseColors.primaryContainer,
        onPrimaryContainer: MuseColors.primaryLight,
        secondary: MuseColors.secondary,
        onSecondary: MuseColors.background,
        secondaryContainer: MuseColors.secondaryContainer,
        onSecondaryContainer: MuseColors.secondaryLight,
        tertiary: MuseColors.tertiary,
        onTertiary: MuseColors.background,
        tertiaryContainer: MuseColors.tertiaryContainer,
        onTertiaryContainer: MuseColors.tertiaryLight,
        error: MuseColors.error,
        onError: MuseColors.background,
        errorContainer: MuseColors.errorContainer,
        surface: MuseColors.surface,
        onSurface: MuseColors.textPrimary,
        surfaceContainerHighest: MuseColors.surfaceHighlight,
        outline: MuseColors.border,
        outlineVariant: MuseColors.borderSubtle,
        scrim: MuseColors.scrim,
      ),

      // ── Scaffold ─────────────────────────────────────
      scaffoldBackgroundColor: MuseColors.background,

      // ── Typography ───────────────────────────────────
      textTheme: textTheme,

      // ── AppBar ───────────────────────────────────────
      appBarTheme: AppBarTheme(
        backgroundColor: MuseColors.background,
        foregroundColor: MuseColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineMedium,
      ),

      // ── Bottom nav ───────────────────────────────────
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: MuseColors.surface,
        selectedItemColor: MuseColors.primary,
        unselectedItemColor: MuseColors.textTertiary,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        showUnselectedLabels: true,
      ),

      // ── Navigation rail (desktop sidebar) ────────────
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: MuseColors.surface,
        selectedIconTheme: IconThemeData(color: MuseColors.primary),
        unselectedIconTheme: IconThemeData(color: MuseColors.textTertiary),
        selectedLabelTextStyle: TextStyle(
          color: MuseColors.primary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: MuseColors.textTertiary,
          fontSize: 12,
        ),
        indicatorColor: MuseColors.primaryContainer,
      ),

      // ── Cards ────────────────────────────────────────
      cardTheme: const CardThemeData(
        color: MuseColors.surfaceVariant,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: MuseSpacing.borderRadiusMd),
        margin: EdgeInsets.zero,
      ),

      // ── Icon ─────────────────────────────────────────
      iconTheme: const IconThemeData(color: MuseColors.textSecondary, size: 24),

      // ── Input / search ───────────────────────────────
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: MuseColors.surfaceVariant,
        border: const OutlineInputBorder(
          borderRadius: MuseSpacing.borderRadiusRound,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: MuseSpacing.borderRadiusRound,
          borderSide: BorderSide.none,
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: MuseSpacing.borderRadiusRound,
          borderSide: BorderSide(color: MuseColors.primary, width: 1.5),
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: MuseColors.textTertiary,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.lg,
          vertical: MuseSpacing.md,
        ),
      ),

      // ── Elevated button ──────────────────────────────
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: MuseColors.primary,
          foregroundColor: MuseColors.background,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.xxl,
            vertical: MuseSpacing.md,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: MuseSpacing.borderRadiusRound,
          ),
          textStyle: textTheme.labelLarge,
        ),
      ),

      // ── Icon button ──────────────────────────────────
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: MuseColors.textSecondary),
      ),

      // ── Divider ──────────────────────────────────────
      dividerTheme: const DividerThemeData(
        color: MuseColors.divider,
        thickness: 1,
        space: 0,
      ),

      // ── Snackbar ─────────────────────────────────────
      snackBarTheme: SnackBarThemeData(
        backgroundColor: MuseColors.surfaceElevated,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: MuseColors.textPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(
          borderRadius: MuseSpacing.borderRadiusMd,
        ),
      ),

      // ── Slider (seek bar) ────────────────────────────
      sliderTheme: const SliderThemeData(
        activeTrackColor: MuseColors.primary,
        inactiveTrackColor: MuseColors.surfaceHighlight,
        thumbColor: MuseColors.primary,
        overlayColor: Color(0x22E8A948),
        trackHeight: 3,
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      ),

      // ── Progress indicator ───────────────────────────
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: MuseColors.primary,
        linearTrackColor: MuseColors.surfaceHighlight,
      ),

      // ── Tooltip ──────────────────────────────────────
      tooltipTheme: TooltipThemeData(
        decoration: const BoxDecoration(
          color: MuseColors.surfaceElevated,
          borderRadius: MuseSpacing.borderRadiusSm,
        ),
        textStyle: textTheme.bodySmall?.copyWith(color: MuseColors.textPrimary),
      ),
    );
  }
}

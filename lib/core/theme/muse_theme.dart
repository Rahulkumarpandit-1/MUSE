import 'package:flutter/material.dart';

import 'muse_colors.dart';
import 'muse_spacing.dart';
import 'muse_typography.dart';

/// Curated accent palettes selectable live in Settings.
enum MuseAccentPalette {
  amberGold(
    id: 'amber',
    label: 'Gold Amber',
    primary: Color(0xFFE8A948),
    primaryLight: Color(0xFFF5C97A),
    primaryContainer: Color(0xFF2A2110),
    secondary: Color(0xFF5BC5A7),
  ),
  violetPulse(
    id: 'violet',
    label: 'Violet Pulse',
    primary: Color(0xFF8B6DFF),
    primaryLight: Color(0xFFB39EFF),
    primaryContainer: Color(0xFF211B3B),
    secondary: Color(0xFF4CD4B0),
  ),
  emeraldCyan(
    id: 'emerald',
    label: 'Emerald Cyan',
    primary: Color(0xFF4CD4B0),
    primaryLight: Color(0xFF88E8CE),
    primaryContainer: Color(0xFF102A24),
    secondary: Color(0xFFE8A948),
  ),
  crimsonRose(
    id: 'crimson',
    label: 'Crimson Rose',
    primary: Color(0xFFEF5B78),
    primaryLight: Color(0xFFF78CA1),
    primaryContainer: Color(0xFF2F141C),
    secondary: Color(0xFF5BC5A7),
  ),
  oceanCobalt(
    id: 'cobalt',
    label: 'Ocean Blue',
    primary: Color(0xFF4D9BFF),
    primaryLight: Color(0xFF89BEFF),
    primaryContainer: Color(0xFF11233D),
    secondary: Color(0xFF4CD4B0),
  );

  const MuseAccentPalette({
    required this.id,
    required this.label,
    required this.primary,
    required this.primaryLight,
    required this.primaryContainer,
    required this.secondary,
  });

  final String id;
  final String label;
  final Color primary;
  final Color primaryLight;
  final Color primaryContainer;
  final Color secondary;

  static MuseAccentPalette fromId(String? id) {
    for (final p in values) {
      if (p.id == id) return p;
    }
    return MuseAccentPalette.amberGold;
  }
}

/// Convenient dynamic accent accessors tied to the active [MuseTheme] palette.
extension MuseThemeContextX on BuildContext {
  ColorScheme get _cs => Theme.of(this).colorScheme;
  Color get musePrimary => _cs.primary;
  Color get musePrimaryLight => _cs.onPrimaryContainer;
  Color get musePrimaryContainer => _cs.primaryContainer;
  Color get museSecondary => _cs.secondary;
  LinearGradient get musePrimaryGradient => LinearGradient(
    colors: [_cs.primary, _cs.onPrimaryContainer],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

/// Assembles the full Material 3 [ThemeData] for MUSE.
///
/// We override only what matters and let M3 defaults handle the rest,
/// keeping the theme small and maintainable.
abstract final class MuseTheme {
  static ThemeData get dark => buildDark(MuseAccentPalette.amberGold);

  static ThemeData buildDark(MuseAccentPalette palette) {
    final textTheme = MuseTypography.textTheme;
    final primary = palette.primary;
    final primaryLight = palette.primaryLight;
    final primaryContainer = palette.primaryContainer;
    final secondary = palette.secondary;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,

      // ── Seed-free custom color scheme ─────────────────
      colorScheme: ColorScheme.dark(
        primary: primary,
        onPrimary: MuseColors.background,
        primaryContainer: primaryContainer,
        onPrimaryContainer: primaryLight,
        secondary: secondary,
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
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: MuseColors.surface,
        selectedItemColor: primary,
        unselectedItemColor: MuseColors.textTertiary,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        showUnselectedLabels: true,
      ),

      // ── Navigation rail (desktop sidebar) ────────────
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: MuseColors.surface,
        selectedIconTheme: IconThemeData(color: primary),
        unselectedIconTheme: const IconThemeData(
          color: MuseColors.textTertiary,
        ),
        selectedLabelTextStyle: TextStyle(
          color: primary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: const TextStyle(
          color: MuseColors.textTertiary,
          fontSize: 12,
        ),
        indicatorColor: primaryContainer,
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
        focusedBorder: OutlineInputBorder(
          borderRadius: MuseSpacing.borderRadiusRound,
          borderSide: BorderSide(color: primary, width: 1.5),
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
          backgroundColor: primary,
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
      sliderTheme: SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: MuseColors.surfaceHighlight,
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: 0.14),
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),

      // ── Progress indicator ───────────────────────────
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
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

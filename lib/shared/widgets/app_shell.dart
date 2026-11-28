import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import 'glass_container.dart';
import 'player_bar.dart';

/// Navigation destinations shared between mobile bottom nav, tablet rail,
/// and desktop sidebar.
class _Destination {
  const _Destination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

const _destinations = [
  _Destination(
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    label: 'Home',
  ),
  _Destination(
    icon: Icons.search_rounded,
    selectedIcon: Icons.search_rounded,
    label: 'Search',
  ),
  _Destination(
    icon: Icons.radio_outlined,
    selectedIcon: Icons.radio_rounded,
    label: 'Radio',
  ),
  _Destination(
    icon: Icons.library_music_outlined,
    selectedIcon: Icons.library_music_rounded,
    label: 'Library',
  ),
];

/// Responsive application shell.
///
/// Adapts across three breakpoints from [MuseSpacing]:
/// - **Compact (< 600 px)**: bottom navigation bar + compact mini-player.
/// - **Medium (600–839 px)**: collapsed left rail + persistent bottom player.
/// - **Expanded (≥ 840 px)**: full left sidebar + persistent bottom player.
class AppShell extends StatelessWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  void _onDestinationSelected(BuildContext context, int index) {
    final location = GoRouterState.of(context).uri.path;
    final leavingSubRoute = location == RoutePaths.settings;

    navigationShell.goBranch(
      index,
      initialLocation: leavingSubRoute || index == navigationShell.currentIndex,
    );
  }

  void _openSettings(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location != RoutePaths.settings) {
      context.go(RoutePaths.settings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentPath = GoRouterState.of(context).uri.path;
    final isSettingsActive = currentPath == RoutePaths.settings;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isCompact = width < MuseSpacing.compactBreakpoint;
        final isExpanded = width >= MuseSpacing.mediumBreakpoint;

        if (isCompact) {
          return Scaffold(
            backgroundColor: MuseColors.background,
            body: MuseAmbientBackdrop(child: navigationShell),
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MusePlayerBar(isCompact: true),
                _MobileBottomNav(
                  selectedIndex: navigationShell.currentIndex,
                  onDestinationSelected: (i) =>
                      _onDestinationSelected(context, i),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          backgroundColor: MuseColors.background,
          body: MuseAmbientBackdrop(
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      if (isExpanded)
                        _DesktopSidebar(
                          selectedIndex: navigationShell.currentIndex,
                          isSettingsSelected: isSettingsActive,
                          onDestinationSelected: (i) =>
                              _onDestinationSelected(context, i),
                          onSettingsTap: () => _openSettings(context),
                        )
                      else
                        _MediumNavRail(
                          selectedIndex: navigationShell.currentIndex,
                          isSettingsSelected: isSettingsActive,
                          onDestinationSelected: (i) =>
                              _onDestinationSelected(context, i),
                          onSettingsTap: () => _openSettings(context),
                        ),
                      Container(
                        width: 1,
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                      Expanded(child: navigationShell),
                    ],
                  ),
                ),
                const MusePlayerBar(isCompact: false),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ── Brand mark shared by sidebar and rail ──────────────────────────────

class _MuseBrandEmblem extends StatelessWidget {
  const _MuseBrandEmblem({this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: MuseColors.primaryGradient,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: MuseColors.primary.withValues(alpha: 0.35),
            blurRadius: 14,
          ),
        ],
      ),
      child: Icon(
        Icons.music_note_rounded,
        color: MuseColors.background,
        size: size * 0.55,
      ),
    );
  }
}

// ── Medium collapsed rail (600–839 px) ─────────────────────────────────

class _MediumNavRail extends StatelessWidget {
  const _MediumNavRail({
    required this.selectedIndex,
    required this.isSettingsSelected,
    required this.onDestinationSelected,
    required this.onSettingsTap,
  });

  final int selectedIndex;
  final bool isSettingsSelected;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      width: MuseSpacing.sidebarCollapsedWidth,
      borderRadius: BorderRadius.zero,
      blurSigma: 20,
      fillAlpha: 0.55,
      borderColor: Colors.transparent,
      padding: const EdgeInsets.symmetric(vertical: MuseSpacing.lg),
      child: Column(
        children: [
          const _MuseBrandEmblem(),
          const SizedBox(height: MuseSpacing.xxl),
          ...List.generate(_destinations.length, (i) {
            final dest = _destinations[i];
            final selected = !isSettingsSelected && i == selectedIndex;

            return Tooltip(
              message: dest.label,
              child: IconButton(
                onPressed: () => onDestinationSelected(i),
                icon: Icon(selected ? dest.selectedIcon : dest.icon),
                color: selected ? MuseColors.primary : MuseColors.textSecondary,
                style: IconButton.styleFrom(
                  backgroundColor: selected
                      ? MuseColors.primaryContainer
                      : Colors.transparent,
                  minimumSize: const Size(48, 48),
                  shape: const RoundedRectangleBorder(
                    borderRadius: MuseSpacing.borderRadiusMd,
                  ),
                ),
              ),
            );
          }),
          const Spacer(),
          Tooltip(
            message: 'Settings',
            child: IconButton(
              onPressed: onSettingsTap,
              icon: Icon(
                isSettingsSelected
                    ? Icons.settings_rounded
                    : Icons.settings_outlined,
              ),
              color: isSettingsSelected
                  ? MuseColors.primary
                  : MuseColors.textSecondary,
              style: IconButton.styleFrom(
                backgroundColor: isSettingsSelected
                    ? MuseColors.primaryContainer
                    : Colors.transparent,
                minimumSize: const Size(48, 48),
                shape: const RoundedRectangleBorder(
                  borderRadius: MuseSpacing.borderRadiusMd,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Expanded desktop sidebar (≥ 840 px) ────────────────────────────────

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.selectedIndex,
    required this.isSettingsSelected,
    required this.onDestinationSelected,
    required this.onSettingsTap,
  });

  final int selectedIndex;
  final bool isSettingsSelected;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return GlassContainer(
      width: MuseSpacing.sidebarWidth,
      borderRadius: BorderRadius.zero,
      blurSigma: 20,
      fillAlpha: 0.55,
      borderColor: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MuseSpacing.xl,
              MuseSpacing.xxl,
              MuseSpacing.xl,
              MuseSpacing.lg,
            ),
            child: Row(
              children: [
                const _MuseBrandEmblem(size: 36),
                const SizedBox(width: MuseSpacing.md),
                Text(
                  AppStrings.appName,
                  style: textTheme.headlineMedium?.copyWith(
                    color: MuseColors.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),

          ...List.generate(_destinations.length, (i) {
            final dest = _destinations[i];
            final selected = !isSettingsSelected && i == selectedIndex;

            return _SidebarItem(
              icon: selected ? dest.selectedIcon : dest.icon,
              label: dest.label,
              selected: selected,
              onTap: () => onDestinationSelected(i),
            );
          }),

          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: MuseSpacing.lg,
              vertical: MuseSpacing.md,
            ),
            child: Divider(),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MuseSpacing.xl,
              vertical: MuseSpacing.xs,
            ),
            child: Text(
              'YOUR SPACE',
              style: textTheme.labelSmall?.copyWith(
                letterSpacing: 1.2,
                color: MuseColors.textTertiary,
              ),
            ),
          ),
          _SidebarItem(
            icon: Icons.favorite_outline_rounded,
            label: 'Liked Songs',
            selected: false,
            onTap: () => onDestinationSelected(3),
          ),
          _SidebarItem(
            icon: Icons.folder_outlined,
            label: 'Local Library',
            selected: false,
            onTap: () => onDestinationSelected(3),
          ),
          _SidebarItem(
            icon: Icons.explore_outlined,
            label: 'Personalized Mixes',
            selected: false,
            onTap: () => onDestinationSelected(0),
          ),

          const Spacer(),

          _SidebarItem(
            icon: isSettingsSelected
                ? Icons.settings_rounded
                : Icons.settings_outlined,
            label: 'Settings',
            selected: isSettingsSelected,
            onTap: onSettingsTap,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MuseSpacing.xl,
              MuseSpacing.xs,
              MuseSpacing.xl,
              MuseSpacing.md,
            ),
            child: Text(
              'MUSE v${AppStrings.appVersion}',
              style: textTheme.bodySmall?.copyWith(
                color: MuseColors.textDisabled,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.selected
        ? MuseColors.primaryLight
        : _hovered
        ? MuseColors.textPrimary
        : MuseColors.textSecondary;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.md,
            vertical: 2,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.lg,
            vertical: MuseSpacing.md,
          ),
          decoration: BoxDecoration(
            color: widget.selected
                ? MuseColors.primary.withValues(alpha: 0.16)
                : _hovered
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.transparent,
            borderRadius: MuseSpacing.borderRadiusMd,
            border: widget.selected
                ? Border.all(
                    color: MuseColors.primary.withValues(alpha: 0.35),
                    width: 1,
                  )
                : null,
          ),
          child: Row(
            children: [
              Icon(widget.icon, color: color, size: 21),
              const SizedBox(width: MuseSpacing.md),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Mobile frosted glass bottom navigation ─────────────────────────────

class _MobileBottomNav extends StatelessWidget {
  const _MobileBottomNav({
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: BorderRadius.zero,
      blurSigma: 22,
      fillAlpha: 0.72,
      borderColor: Colors.white.withValues(alpha: 0.08),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MuseSpacing.bottomNavHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(_destinations.length, (i) {
              final dest = _destinations[i];
              final selected = i == selectedIndex;

              return _MobileNavItem(
                icon: selected ? dest.selectedIcon : dest.icon,
                label: dest.label,
                selected: selected,
                onTap: () => onDestinationSelected(i),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _MobileNavItem extends StatelessWidget {
  const _MobileNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? MuseColors.primaryLight : MuseColors.textTertiary;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 68,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(
                color: selected
                    ? MuseColors.primary.withValues(alpha: 0.16)
                    : Colors.transparent,
                borderRadius: MuseSpacing.borderRadiusRound,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

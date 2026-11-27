import 'package:flutter/material.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';

/// Radio screen — discover internet radio stations and auto-generated radio.
///
/// Phase 1: shows category placeholders.
/// Phase 7 will add real Radio Browser integration.
class RadioScreen extends StatelessWidget {
  const RadioScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: MuseColors.background,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            backgroundColor: MuseColors.background,
            toolbarHeight: MuseSpacing.appBarHeight,
            title: Text('Radio', style: textTheme.headlineMedium),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: MuseSpacing.lg),
            sliver: SliverList.list(
              children: [
                // ── Featured radio ────────────────────────
                const _FeaturedRadioBanner(),
                const SizedBox(height: MuseSpacing.xxl),

                // ── Radio types ───────────────────────────
                Text('Radio Types', style: textTheme.titleLarge),
                const SizedBox(height: MuseSpacing.lg),
                const _RadioTypeList(),
                const SizedBox(height: MuseSpacing.xxl),

                // ── Popular stations ──────────────────────
                Text('Popular Stations', style: textTheme.titleLarge),
                const SizedBox(height: MuseSpacing.lg),
                const _StationPlaceholderList(),
                const SizedBox(height: MuseSpacing.huge),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Featured radio banner ──────────────────────────────────────────────

class _FeaturedRadioBanner extends StatelessWidget {
  const _FeaturedRadioBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 160),
      decoration: const BoxDecoration(
        borderRadius: MuseSpacing.borderRadiusLg,
        gradient: LinearGradient(
          colors: [Color(0xFF1A3A5C), Color(0xFF0D1B2A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.all(MuseSpacing.xxl),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Discover Radio',
                  style: Theme.of(
                    context,
                  ).textTheme.headlineMedium?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: MuseSpacing.sm),
                Text(
                  'Thousands of stations from around the world',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: MuseColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.radio_rounded, size: 64, color: MuseColors.primary),
        ],
      ),
    );
  }
}

// ── Radio types ────────────────────────────────────────────────────────

class _RadioTypeList extends StatelessWidget {
  const _RadioTypeList();

  static const _types = [
    ('Artist Radio', Icons.person_rounded, 'Based on your favorite artists'),
    ('Genre Radio', Icons.category_rounded, 'Explore music by genre'),
    ('Language Radio', Icons.translate_rounded, 'Music in any language'),
    ('Country Radio', Icons.language_rounded, 'Stations from every country'),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: _types.map((t) {
        return Padding(
          padding: const EdgeInsets.only(bottom: MuseSpacing.sm),
          child: _RadioTypeTile(title: t.$1, icon: t.$2, subtitle: t.$3),
        );
      }).toList(),
    );
  }
}

class _RadioTypeTile extends StatefulWidget {
  const _RadioTypeTile({
    required this.title,
    required this.icon,
    required this.subtitle,
  });

  final String title;
  final IconData icon;
  final String subtitle;

  @override
  State<_RadioTypeTile> createState() => _RadioTypeTileState();
}

class _RadioTypeTileState extends State<_RadioTypeTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () {},
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(MuseSpacing.lg),
          decoration: BoxDecoration(
            color: _hovered
                ? MuseColors.surfaceHighlight
                : MuseColors.surfaceVariant,
            borderRadius: MuseSpacing.borderRadiusMd,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: MuseColors.primaryContainer,
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                child: Icon(widget.icon, color: MuseColors.primary, size: 22),
              ),
              const SizedBox(width: MuseSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: MuseColors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Popular stations placeholder ───────────────────────────────────────

class _StationPlaceholderList extends StatelessWidget {
  const _StationPlaceholderList();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(5, (i) {
        return Padding(
          padding: const EdgeInsets.only(bottom: MuseSpacing.sm),
          child: Container(
            padding: const EdgeInsets.all(MuseSpacing.md),
            decoration: const BoxDecoration(
              color: MuseColors.surfaceVariant,
              borderRadius: MuseSpacing.borderRadiusMd,
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: HSLColor.fromAHSL(
                      1,
                      (i * 73.0) % 360,
                      0.3,
                      0.25,
                    ).toColor(),
                    borderRadius: MuseSpacing.borderRadiusSm,
                  ),
                  child: const Icon(
                    Icons.radio_rounded,
                    color: MuseColors.textTertiary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: MuseSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Station ${i + 1}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(
                        'Genre · Country',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.play_circle_outline_rounded),
                  color: MuseColors.primary,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/source_badge.dart';
import 'api_keys_dialog.dart';

/// Settings screen showing live provider configuration status, local API
/// key configuration (never hardcoded), and local library import actions.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final config = ref.watch(museConfigProvider).value ?? const MuseConfig();
    final localCount = ref.watch(localLibraryProvider).value?.length ?? 0;

    return Scaffold(
      backgroundColor: MuseColors.background,
      appBar: AppBar(
        title: Text('Settings', style: textTheme.headlineMedium),
        backgroundColor: MuseColors.background,
      ),
      body: ListView(
        padding: const EdgeInsets.all(MuseSpacing.lg),
        children: [
          _SettingsGroup(
            title: 'Music Providers (Phase 4 Live)',
            children: [
              const _SettingsRow(
                icon: Icons.music_note_rounded,
                title: 'Apple iTunes (Global Singers & 30s Previews)',
                subtitle:
                    'Mainstream singers, albums, 600×600 art & M4A previews · works worldwide key-free',
                badgeLabel: 'Live · Keyless',
                badgeColor: MuseColors.success,
              ),
              const _SettingsRow(
                icon: Icons.album_rounded,
                title: 'Deezer Catalog (Regional Previews)',
                subtitle:
                    'Additional mainstream catalog where regionally available · no key required',
                badgeLabel: 'Live · Keyless',
                badgeColor: MuseColors.success,
              ),
              const _SettingsRow(
                icon: Icons.radio_rounded,
                title: 'Radio Browser',
                subtitle: 'Live global stations · no API key required',
                badgeLabel: 'Live · Ready',
                badgeColor: MuseColors.success,
              ),
              const _SettingsRow(
                icon: Icons.album_outlined,
                title: 'MusicBrainz + Cover Art Archive',
                subtitle:
                    'Rate-limited 1 req/s metadata & album covers · no key required',
                badgeLabel: 'Live · Cached',
                badgeColor: MuseColors.success,
              ),
              _SettingsRow(
                icon: Icons.folder_open_rounded,
                title: 'Local Music Library',
                subtitle:
                    'Personal MP3/FLAC/M4A/OGG files with ID3/Vorbis tags',
                badgeLabel: '$localCount track(s)',
                badgeColor: MuseColors.primary,
                onTap: () =>
                    ref.read(localLibraryProvider.notifier).importAudioFiles(),
              ),
              _SettingsRow(
                icon: Icons.play_circle_outline_rounded,
                title: 'YouTube Data API v3',
                subtitle:
                    'Optional: paste AIza... key from Google Cloud → Credentials for full videos',
                badgeLabel: config.hasYoutubeKey
                    ? 'Configured'
                    : 'Optional Key',
                badgeColor: config.hasYoutubeKey
                    ? MuseColors.success
                    : MuseColors.textSecondary,
                onTap: () => showApiKeysDialog(context, ref),
              ),
              _SettingsRow(
                icon: Icons.eco_outlined,
                title: 'Jamendo (Indie & CC Section)',
                subtitle: 'Creative Commons audio only (kept out of main Home)',
                badgeLabel: config.hasJamendoKey
                    ? 'Configured'
                    : 'Optional Key',
                badgeColor: config.hasJamendoKey
                    ? MuseColors.success
                    : MuseColors.textSecondary,
                onTap: () => showApiKeysDialog(context, ref),
              ),
            ],
          ),
          const SizedBox(height: MuseSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => showApiKeysDialog(context, ref),
              icon: const Icon(Icons.key_rounded, size: 18),
              label: const Text('Configure YouTube & Jamendo Keys'),
            ),
          ),
          const SizedBox(height: MuseSpacing.xl),
          const _SettingsGroup(
            title: 'Multi-Provider Lyrics (Active)',
            children: [
              _SettingsRow(
                icon: Icons.lyrics_outlined,
                title: 'Automatic Lyrics Fallback Chain',
                subtitle:
                    '1. Embedded file tags  →  2. LRCLIB (synced/plain)  →  3. lyrics.ovh',
                badgeLabel: 'Active · 3 Sources',
                badgeColor: MuseColors.secondary,
              ),
            ],
          ),
          const SizedBox(height: MuseSpacing.xl),
          const _SettingsGroup(
            title: 'Playback & Upcoming Phases',
            children: [
              _SettingsRow(
                icon: Icons.audiotrack_rounded,
                title: 'Audio Playback Engine (just_audio + audio_service)',
                subtitle:
                    'Active for iTunes/Deezer previews, Radio & Local audio; official embed for YouTube',
                badgeLabel: 'Active',
                badgeColor: MuseColors.success,
              ),
              _SettingsRow(
                icon: Icons.storage_rounded,
                title: 'SQLite Personal Library & History',
                subtitle:
                    'Normalized local storage for likes, playlists, albums, artists & history',
                badgeLabel: 'Active',
                badgeColor: MuseColors.success,
              ),
              _SettingsRow(
                icon: Icons.radio_rounded,
                title: 'Radio & Discovery Engine',
                subtitle:
                    'Artist radio, genre/language/country radio & Radio Browser stations',
                badgeLabel: 'Active',
                badgeColor: MuseColors.success,
              ),
              _SettingsRow(
                icon: Icons.auto_awesome_outlined,
                title: 'Local Recommendation Engine',
                subtitle: 'Content-based scoring computed locally at zero cost',
                badgeLabel: 'Phase 8',
                badgeColor: MuseColors.secondary,
              ),
              _SettingsRow(
                icon: Icons.cloud_sync_outlined,
                title: 'Supabase Cloud Sync (Optional)',
                subtitle: 'Sync library & playlists between Android & Windows',
                badgeLabel: 'Phase 9',
                badgeColor: MuseColors.tertiary,
              ),
            ],
          ),
          const SizedBox(height: MuseSpacing.xl),
          const _SettingsGroup(
            title: 'About',
            children: [
              _SettingsRow(
                icon: Icons.info_outline_rounded,
                title: '${AppStrings.appName} v${AppStrings.appVersion}',
                subtitle:
                    'Phase 7 — Artist, genre, language, country radio & live stations',
                badgeLabel: 'Active',
                badgeColor: MuseColors.success,
              ),
            ],
          ),
          const SizedBox(height: MuseSpacing.huge),
        ],
      ),
    );
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: MuseSpacing.md),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        Container(
          decoration: BoxDecoration(
            color: MuseColors.surfaceVariant,
            borderRadius: MuseSpacing.borderRadiusLg,
            border: Border.all(color: MuseColors.borderSubtle),
          ),
          child: Column(
            children: [
              for (int i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.badgeColor,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final Color badgeColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: MuseSpacing.borderRadiusMd,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.lg,
          vertical: MuseSpacing.md,
        ),
        child: Row(
          children: [
            Icon(icon, color: MuseColors.textSecondary, size: 22),
            const SizedBox(width: MuseSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(subtitle, style: textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: MuseSpacing.sm),
            SourceBadge(
              label: badgeLabel,
              accentColor: badgeColor,
              compact: true,
            ),
          ],
        ),
      ),
    );
  }
}

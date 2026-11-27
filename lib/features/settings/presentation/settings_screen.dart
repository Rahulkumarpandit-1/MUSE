import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/source_badge.dart';

/// Settings screen showing live provider configuration status, local API
/// key configuration (never hardcoded), and local library import actions.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Future<void> _showApiKeysDialog(MuseConfig currentConfig) async {
    final jamendoCtrl = TextEditingController(
      text: currentConfig.jamendoFromEnv ? '' : currentConfig.jamendoClientId,
    );
    final youtubeCtrl = TextEditingController(
      text: currentConfig.youtubeFromEnv ? '' : currentConfig.youtubeApiKey,
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: MuseColors.surface,
        title: const Text('Provider API Keys'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Keys are optional and stored only locally on your device (never committed to source control). Radio Browser, MusicBrainz, Local Music, and Lyrics work without any keys.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: MuseSpacing.lg),
              TextField(
                controller: jamendoCtrl,
                enabled: !currentConfig.jamendoFromEnv,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Jamendo Client ID',
                  hintText: currentConfig.jamendoFromEnv
                      ? 'Provided via --dart-define'
                      : 'Free client_id from devportal.jamendo.com',
                ),
              ),
              const SizedBox(height: MuseSpacing.md),
              TextField(
                controller: youtubeCtrl,
                enabled: !currentConfig.youtubeFromEnv,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'YouTube Data API v3 Key',
                  hintText: currentConfig.youtubeFromEnv
                      ? 'Provided via --dart-define'
                      : 'Optional Google Cloud API key',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save Locally'),
          ),
        ],
      ),
    );

    if (saved == true) {
      await ref
          .read(museConfigProvider.notifier)
          .saveLocalKeys(
            jamendoClientId: jamendoCtrl.text,
            youtubeApiKey: youtubeCtrl.text,
          );
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Saved API configuration locally.')),
          );
      }
    }

    jamendoCtrl.dispose();
    youtubeCtrl.dispose();
  }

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
                icon: Icons.radio_rounded,
                title: 'Radio Browser',
                subtitle: 'Live global stations · no API key required',
                badgeLabel: 'Live · Ready',
                badgeColor: MuseColors.success,
              ),
              const _SettingsRow(
                icon: Icons.album_outlined,
                title: 'MusicBrainz',
                subtitle: 'Rate-limited 1 req/s metadata with TTL cache',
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
                icon: Icons.library_music_outlined,
                title: 'Jamendo',
                subtitle: 'Licensed Creative Commons discovery & streams',
                badgeLabel: config.hasJamendoKey
                    ? 'Configured'
                    : 'Needs Client ID',
                badgeColor: config.hasJamendoKey
                    ? MuseColors.success
                    : MuseColors.warning,
                onTap: () => _showApiKeysDialog(config),
              ),
              _SettingsRow(
                icon: Icons.play_circle_outline_rounded,
                title: 'YouTube Data API v3',
                subtitle: 'Authorized search + official embedded player',
                badgeLabel: config.hasYoutubeKey
                    ? 'Configured'
                    : 'Needs API Key',
                badgeColor: config.hasYoutubeKey
                    ? MuseColors.success
                    : MuseColors.warning,
                onTap: () => _showApiKeysDialog(config),
              ),
            ],
          ),
          const SizedBox(height: MuseSpacing.md),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _showApiKeysDialog(config),
              icon: const Icon(Icons.key_rounded, size: 18),
              label: const Text('Configure Jamendo / YouTube Keys'),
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
                    'Active for Jamendo, Radio Browser & Local audio; official embed for YouTube',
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
                    'Phase 6 — SQLite library, favorites, playlists & listening history',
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../sync/presentation/sync_controller.dart';
import '../../sync/presentation/sync_dialog.dart';
import 'api_keys_dialog.dart';

/// Settings screen showing active music integrations, API key management,
/// and local library configuration.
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
    final syncState = ref.watch(syncControllerProvider);

    return Scaffold(
      backgroundColor: MuseColors.background,
      appBar: AppBar(
        title: Text('Settings', style: textTheme.headlineMedium),
        backgroundColor: Colors.transparent,
      ),
      body: MuseAmbientBackdrop(
        child: ListView(
          padding: const EdgeInsets.all(MuseSpacing.lg),
          children: [
            _SettingsGroup(
              title: 'Active Music Sources',
              children: [
                _SettingsRow(
                  icon: Icons.music_note_rounded,
                  title: 'Songs Stream Engine',
                  subtitle:
                      'Powered by your Music Data API v3 key for full-length songs',
                  badgeLabel: config.hasYoutubeKey
                      ? 'Configured'
                      : 'Add API Key',
                  badgeColor: config.hasYoutubeKey
                      ? MuseColors.success
                      : MuseColors.warning,
                  onTap: () => showApiKeysDialog(context, ref),
                ),
                const _SettingsRow(
                  icon: Icons.radio_rounded,
                  title: 'Radio Browser',
                  subtitle: 'Live global stations · no API key required',
                  badgeLabel: 'Live · Ready',
                  badgeColor: MuseColors.success,
                ),
                _SettingsRow(
                  icon: Icons.folder_open_rounded,
                  title: 'Local Music Library',
                  subtitle:
                      'Personal MP3/FLAC/M4A/OGG files with ID3/Vorbis tags',
                  badgeLabel: '$localCount track(s)',
                  badgeColor: MuseColors.primary,
                  onTap: () => ref
                      .read(localLibraryProvider.notifier)
                      .importAudioFiles(),
                ),
                _SettingsRow(
                  icon: Icons.eco_outlined,
                  title: 'Indie & Creative Commons Section',
                  subtitle: 'Dedicated archive kept separate from main Home',
                  badgeLabel: config.hasJamendoKey ? 'Configured' : 'Optional',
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
                label: const Text('Manage Stream API Keys'),
              ),
            ),
            const SizedBox(height: MuseSpacing.xl),
            const _SettingsGroup(
              title: 'Lyrics & Discovery',
              children: [
                _SettingsRow(
                  icon: Icons.lyrics_outlined,
                  title: 'Automatic Lyrics Fallback Chain',
                  subtitle:
                      '1. Embedded file tags  →  2. LRCLIB (synced/plain)  →  3. lyrics.ovh',
                  badgeLabel: 'Active · 3 Sources',
                  badgeColor: MuseColors.secondary,
                ),
                _SettingsRow(
                  icon: Icons.all_inclusive_rounded,
                  title: 'Infinite Queue Autoplay',
                  subtitle:
                      'Automatically queues similar songs before your current playlist finishes',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.primary,
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.xl),
            _SettingsGroup(
              title: 'Playback & Personal Library',
              children: [
                const _SettingsRow(
                  icon: Icons.audiotrack_rounded,
                  title: 'Hybrid Audio Engine',
                  subtitle:
                      'Active across Radio, Local audio & synced full-length song streams',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.success,
                ),
                const _SettingsRow(
                  icon: Icons.storage_rounded,
                  title: 'SQLite Personal Library & History',
                  subtitle:
                      'Normalized local storage for likes, playlists, albums, artists & history',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.success,
                ),
                const _SettingsRow(
                  icon: Icons.radio_rounded,
                  title: 'Radio & Discovery Engine',
                  subtitle:
                      'Artist radio, genre/language/country radio & Radio Browser stations',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.success,
                ),
                const _SettingsRow(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Local Recommendation Engine',
                  subtitle:
                      'Content-based scoring computed locally at zero cost',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.success,
                ),
                const _SettingsRow(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Offline Downloads & Cache',
                  subtitle:
                      'Save Creative Commons & direct-audio tracks locally + instant home cache',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.secondary,
                ),
                _SettingsRow(
                  icon: Icons.cloud_sync_outlined,
                  title: 'Cloud Sync & Backup',
                  subtitle: syncState.isAuthenticated
                      ? 'Connected · ${syncState.email ?? "Anonymous"}'
                      : config.hasSupabaseConfig
                      ? 'Configured — tap to sign in and sync'
                      : 'Sync library across devices via Supabase',
                  badgeLabel: syncState.isAuthenticated
                      ? 'Connected'
                      : config.hasSupabaseConfig
                      ? 'Sign In'
                      : 'Setup',
                  badgeColor: syncState.isAuthenticated
                      ? MuseColors.success
                      : config.hasSupabaseConfig
                      ? MuseColors.warning
                      : MuseColors.tertiary,
                  onTap: () => showSyncDialog(context, ref),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.xl),
            _SettingsGroup(
              title: 'Library Backup',
              children: [
                _SettingsRow(
                  icon: Icons.file_download_outlined,
                  title: 'Export Library Backup',
                  subtitle: 'Save your entire library as a JSON file',
                  badgeLabel: 'Local',
                  badgeColor: MuseColors.secondary,
                  onTap: () async {
                    final path = await ref
                        .read(syncControllerProvider.notifier)
                        .exportToFile();
                    if (path != null && context.mounted) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(content: Text('Backup saved: $path')),
                        );
                    }
                  },
                ),
                _SettingsRow(
                  icon: Icons.file_upload_outlined,
                  title: 'Import Library Backup',
                  subtitle: 'Restore from a previously exported JSON file',
                  badgeLabel: 'Local',
                  badgeColor: MuseColors.secondary,
                  onTap: () async {
                    final rows = await ref
                        .read(syncControllerProvider.notifier)
                        .importFromFile();
                    if (rows != null && context.mounted) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              'Imported $rows row(s). Library refreshed.',
                            ),
                          ),
                        );
                    }
                  },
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
                      'Phase 10 — Cloud sync, library backup & final optimization',
                  badgeLabel: 'Active',
                  badgeColor: MuseColors.success,
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.huge),
          ],
        ),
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
          decoration: museGlassCardDecoration(
            borderRadius: MuseSpacing.borderRadiusLg,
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

// ── End settings row ──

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

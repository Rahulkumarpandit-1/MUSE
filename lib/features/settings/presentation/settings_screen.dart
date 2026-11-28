import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/muse_logo.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../sync/presentation/sync_controller.dart';
import '../../sync/presentation/sync_dialog.dart';
import 'api_keys_dialog.dart';

/// Settings screen showing music sources, cloud sync, library backup, and
/// app preferences without technical clutter.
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
                  title: 'Full-Length Song Engine',
                  subtitle: 'Configure your personal API key for full songs',
                  badgeLabel: config.hasYoutubeKey ? 'Connected' : 'Add Key',
                  badgeColor: config.hasYoutubeKey
                      ? MuseColors.success
                      : MuseColors.warning,
                  onTap: () => showApiKeysDialog(context, ref),
                ),
                const _SettingsRow(
                  icon: Icons.radio_rounded,
                  title: 'Singer Mixes & Live Stations',
                  subtitle: 'Curated singer mixes, charts & broadcast feeds',
                  badgeLabel: 'Ready',
                  badgeColor: MuseColors.success,
                ),
                _SettingsRow(
                  icon: Icons.folder_open_rounded,
                  title: 'Local Music Library',
                  subtitle:
                      'Play MP3, FLAC, M4A & OGG files stored on this device',
                  badgeLabel: '$localCount track(s)',
                  badgeColor: MuseColors.primary,
                  onTap: () => ref
                      .read(localLibraryProvider.notifier)
                      .importAudioFiles(),
                ),
                _SettingsRow(
                  icon: Icons.eco_outlined,
                  title: 'Indie & Creative Commons',
                  subtitle: 'Optional Archive ID for independent artists',
                  badgeLabel: config.hasJamendoKey ? 'Connected' : 'Optional',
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
            _SettingsGroup(
              title: 'Features & Library',
              children: [
                const _SettingsRow(
                  icon: Icons.lyrics_outlined,
                  title: 'Synced Lyrics',
                  subtitle: 'Word-for-word synced & plain lyrics lookup',
                  badgeLabel: 'Enabled',
                  badgeColor: MuseColors.secondary,
                ),
                const _SettingsRow(
                  icon: Icons.auto_awesome_outlined,
                  title: 'Personalized Recommendations',
                  subtitle:
                      'Custom mixes tuned from your likes, artists & Electro taste',
                  badgeLabel: 'Enabled',
                  badgeColor: MuseColors.success,
                ),
                const _SettingsRow(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Offline Downloads',
                  subtitle:
                      'Save downloadable songs locally for offline listening',
                  badgeLabel: 'Enabled',
                  badgeColor: MuseColors.secondary,
                ),
                _SettingsRow(
                  icon: Icons.cloud_sync_outlined,
                  title: 'Cloud Sync & Backup',
                  subtitle: syncState.isAuthenticated
                      ? 'Connected · ${syncState.email ?? "Synced account"}'
                      : config.hasSupabaseConfig
                      ? 'Configured — tap to sign in and sync'
                      : 'Back up playlists & favorites across Android & Windows',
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
                  subtitle: 'Save your playlists & likes as a JSON file',
                  badgeLabel: 'Export',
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
                  subtitle: 'Restore playlists & likes from a backup file',
                  badgeLabel: 'Import',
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
            _SettingsGroup(
              title: 'About',
              children: [
                Padding(
                  padding: const EdgeInsets.all(MuseSpacing.md + 2),
                  child: Row(
                    children: [
                      const MuseLogoMark(size: 36, showGlow: false),
                      const SizedBox(width: MuseSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${AppStrings.appName} v${AppStrings.appVersion}',
                              style: textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              AppStrings.appTagline,
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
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
        padding: const EdgeInsets.all(MuseSpacing.md + 2),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: MuseSpacing.borderRadiusSm,
              ),
              child: Icon(icon, color: badgeColor, size: 20),
            ),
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

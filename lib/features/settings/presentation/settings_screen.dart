import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/lyrics.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/muse_logo.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../sync/presentation/sync_controller.dart';
import '../../sync/presentation/sync_dialog.dart';
import 'api_keys_dialog.dart';
import 'settings_controller.dart';

/// Settings screen for appearance themes, API keys, playback preferences,
/// cache controls, cloud sync, and local backups.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final config = ref.watch(museConfigProvider).value ?? const MuseConfig();
    final prefs = ref.watch(settingsPreferencesProvider);
    final prefsNotifier = ref.read(settingsPreferencesProvider.notifier);
    final localCount = ref.watch(localLibraryProvider).value?.length ?? 0;
    final downloadCount = ref.watch(downloadControllerProvider).records.length;
    final syncState = ref.watch(syncControllerProvider);
    final inCooldown =
        config.hasYoutubeKey &&
        YouTubeProvider.isKeyInCooldown(config.youtubeApiKey);
    final isUsingBundledKey = config.youtubeApiKey
        .split(RegExp(r'[\s,;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .every(
          (k) =>
              k == MuseConfig.legacyBundledYoutubeApiKey ||
              k == MuseConfig.secondaryBundledYoutubeApiKey,
        );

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
              title: 'Theme & Appearance',
              children: [
                Padding(
                  padding: const EdgeInsets.all(MuseSpacing.md + 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Accent Palette', style: textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        'Personalize highlights, controls, and glow accents across the app',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.sm,
                        children: [
                          for (final palette in MuseAccentPalette.values)
                            _ThemePaletteChip(
                              palette: palette,
                              selected: prefs.accentPalette == palette,
                              onTap: () =>
                                  prefsNotifier.setAccentPalette(palette),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.xl),
            _SettingsGroup(
              title: 'Music & Audio',
              children: [
                _SettingsRow(
                  icon: Icons.music_note_rounded,
                  title: 'Song Stream API Key',
                  subtitle: inCooldown
                      ? 'Rate limit cooldown — replace key or wait for daily reset'
                      : isUsingBundledKey
                      ? 'Built-in key configured — tap to replace with your own'
                      : 'Custom personal key configured on this device',
                  badgeLabel: inCooldown
                      ? 'Cooldown'
                      : config.hasYoutubeKey
                      ? 'Configured'
                      : 'Add Key',
                  badgeColor: inCooldown
                      ? MuseColors.warning
                      : config.hasYoutubeKey
                      ? MuseColors.success
                      : MuseColors.warning,
                  onTap: () async {
                    await showApiKeysDialog(context, ref);
                    YouTubeProvider.clearCooldown();
                    if (mounted) setState(() {});
                  },
                ),
                if (inCooldown)
                  _SettingsRow(
                    icon: Icons.refresh_rounded,
                    title: 'Retry API Key Now',
                    subtitle: 'Clear the temporary rate-limit cooldown',
                    badgeLabel: 'Retry',
                    badgeColor: colorScheme.primary,
                    onTap: () {
                      YouTubeProvider.clearCooldown(config.youtubeApiKey);
                      setState(() {});
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text('API cooldown cleared.'),
                          ),
                        );
                    },
                  ),
                _SettingsRow(
                  icon: Icons.folder_open_rounded,
                  title: 'Local Music Library',
                  subtitle:
                      'Import MP3, FLAC, M4A & OGG files stored on this device',
                  badgeLabel: '$localCount track(s)',
                  badgeColor: colorScheme.primary,
                  onTap: () => ref
                      .read(localLibraryProvider.notifier)
                      .importAudioFiles(),
                ),
                _SettingsRow(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Offline Downloads',
                  subtitle: 'Saved tracks ready to play without internet',
                  badgeLabel: '$downloadCount saved',
                  badgeColor: MuseColors.secondary,
                ),
                _SettingsRow(
                  icon: Icons.eco_outlined,
                  title: 'Indie & Creative Commons',
                  subtitle: 'Optional Archive ID for independent artists',
                  badgeLabel: config.hasJamendoKey ? 'Configured' : 'Optional',
                  badgeColor: config.hasJamendoKey
                      ? MuseColors.success
                      : MuseColors.textSecondary,
                  onTap: () => showApiKeysDialog(context, ref),
                ),
                Padding(
                  padding: const EdgeInsets.all(MuseSpacing.md + 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.lyrics_outlined,
                            color: colorScheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: MuseSpacing.md),
                          Expanded(
                            child: Text(
                              'Primary Lyrics Provider',
                              style: textTheme.titleSmall,
                            ),
                          ),
                          SourceBadge(
                            label: prefs.primaryLyricsProvider.label,
                            accentColor: MuseColors.secondary,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Automatically falls back across all other providers if a song is missing',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: MuseSpacing.sm),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.xs,
                        children: [
                          for (final provider in MuseLyricsProviderPref.values)
                            ChoiceChip(
                              label: Text(provider.label),
                              selected: prefs.primaryLyricsProvider == provider,
                              onSelected: (_) => prefsNotifier
                                  .setPrimaryLyricsProvider(provider),
                              showCheckmark: false,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MuseSpacing.md + 2,
                    MuseSpacing.sm,
                    MuseSpacing.md + 2,
                    MuseSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.translate_rounded,
                            color: colorScheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: MuseSpacing.md),
                          Expanded(
                            child: Text(
                              'Preferred Music Language',
                              style: textTheme.titleSmall,
                            ),
                          ),
                          SourceBadge(
                            label: prefs.preferredLanguage.label,
                            accentColor: colorScheme.primary,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Shapes your Home feed & playlists. Adapts if you heavily play another language.',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: MuseSpacing.sm),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.xs,
                        children: [
                          for (final lang in MuseMusicLanguagePref.values)
                            ChoiceChip(
                              label: Text(lang.label),
                              selected: prefs.preferredLanguage == lang,
                              onSelected: (_) async {
                                await prefsNotifier.setPreferredLanguage(lang);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Home feed switched to ${lang.label} music.',
                                      ),
                                    ),
                                  );
                              },
                              showCheckmark: false,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.md),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await showApiKeysDialog(context, ref);
                  YouTubeProvider.clearCooldown();
                  if (mounted) setState(() {});
                },
                icon: const Icon(Icons.key_rounded, size: 18),
                label: const Text('Replace or Edit API Keys'),
              ),
            ),
            const SizedBox(height: MuseSpacing.xl),
            _SettingsGroup(
              title: 'Playback & Storage',
              children: [
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: MuseSpacing.md + 2,
                    vertical: 2,
                  ),
                  secondary: Icon(
                    Icons.auto_awesome_rounded,
                    color: colorScheme.primary,
                  ),
                  title: Text(
                    'Auto-Play Similar Songs',
                    style: textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    'Continue adding matching songs when a queue finishes',
                    style: textTheme.bodySmall,
                  ),
                  value: prefs.autoPlaySimilar,
                  onChanged: prefsNotifier.setAutoPlaySimilar,
                ),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: MuseSpacing.md + 2,
                    vertical: 2,
                  ),
                  secondary: Icon(
                    Icons.open_in_full_rounded,
                    color: colorScheme.primary,
                  ),
                  title: Text(
                    'Open Now Playing Automatically',
                    style: textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    'Expand the full screen player when starting a song',
                    style: textTheme.bodySmall,
                  ),
                  value: prefs.openPlayerOnPlay,
                  onChanged: prefsNotifier.setOpenPlayerOnPlay,
                ),
                Padding(
                  padding: const EdgeInsets.all(MuseSpacing.md + 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.bedtime_outlined,
                            color: colorScheme.primary,
                            size: 20,
                          ),
                          const SizedBox(width: MuseSpacing.md),
                          Expanded(
                            child: Text(
                              'Sleep Timer',
                              style: textTheme.titleSmall,
                            ),
                          ),
                          if (prefs.hasSleepTimer)
                            SourceBadge(
                              label: prefs.sleepTimerBadgeLabel,
                              accentColor: colorScheme.primary,
                              compact: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: MuseSpacing.sm),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.xs,
                        children: [
                          ChoiceChip(
                            label: const Text('Off'),
                            selected: !prefs.hasSleepTimer,
                            onSelected: (_) =>
                                prefsNotifier.setSleepTimer(null),
                            showCheckmark: false,
                          ),
                          for (final mins in const [15, 30, 45, 60])
                            ChoiceChip(
                              label: Text('$mins min'),
                              selected:
                                  !prefs.sleepTimerEndOfTrack &&
                                  prefs.sleepTimerMinutes == mins,
                              onSelected: (_) =>
                                  prefsNotifier.setSleepTimer(mins),
                              showCheckmark: false,
                            ),
                          ChoiceChip(
                            label: const Text('End of song'),
                            selected: prefs.sleepTimerEndOfTrack,
                            onSelected: (_) => prefsNotifier.setSleepTimer(
                              null,
                              endOfTrack: true,
                            ),
                            showCheckmark: false,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _SettingsRow(
                  icon: Icons.restart_alt_rounded,
                  title: 'Reset & Restore Clean Feed',
                  subtitle:
                      'Clear current feed mood bias and restore ${prefs.preferredLanguage.label} picks',
                  badgeLabel: 'Reset',
                  badgeColor: colorScheme.primary,
                  onTap: () async {
                    await prefsNotifier.resetDiscoveryFeed();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(
                            'Home feed restored to fresh ${prefs.preferredLanguage.label} releases.',
                          ),
                        ),
                      );
                  },
                ),
                _SettingsRow(
                  icon: Icons.cleaning_services_outlined,
                  title: 'Clear Song & Image Cache',
                  subtitle: 'Free cached home discovery & cover thumbnails',
                  badgeLabel: 'Clear',
                  badgeColor: MuseColors.secondary,
                  onTap: () async {
                    await prefsNotifier.clearCaches();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Discovery and artwork caches cleared.',
                          ),
                        ),
                      );
                  },
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.xl),
            _SettingsGroup(
              title: 'Sync & Library Backup',
              children: [
                _SettingsRow(
                  icon: Icons.cloud_sync_outlined,
                  title: 'Cloud Sync & Backup',
                  subtitle: syncState.isAuthenticated
                      ? 'Signed in · ${syncState.email ?? "Synced account"}'
                      : config.hasSupabaseConfig
                      ? 'Configured — tap to sign in and sync'
                      : 'Back up playlists & favorites across Android & Windows',
                  badgeLabel: syncState.isAuthenticated
                      ? 'Synced'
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

class _ThemePaletteChip extends StatelessWidget {
  const _ThemePaletteChip({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final MuseAccentPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: MuseSpacing.borderRadiusRound,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.md,
          vertical: MuseSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: selected
              ? palette.primary.withValues(alpha: 0.18)
              : MuseColors.surfaceVariant,
          borderRadius: MuseSpacing.borderRadiusRound,
          border: Border.all(
            color: selected ? palette.primary : MuseColors.borderSubtle,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: palette.primary,
                shape: BoxShape.circle,
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 10,
                      color: MuseColors.background,
                    )
                  : null,
            ),
            const SizedBox(width: MuseSpacing.xs + 2),
            Text(
              palette.label,
              style: textTheme.labelMedium?.copyWith(
                color: selected ? palette.primaryLight : MuseColors.textPrimary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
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

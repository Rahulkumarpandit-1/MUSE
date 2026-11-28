import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';

/// Opens a shared local configuration dialog for YouTube Data API v3 (main
/// singer tracks & music videos) and optional Jamendo Indie Client ID.
Future<void> showApiKeysDialog(BuildContext context, WidgetRef ref) async {
  final currentConfig =
      ref.read(museConfigProvider).value ?? const MuseConfig();
  final youtubeCtrl = TextEditingController(
    text: currentConfig.youtubeFromEnv ? '' : currentConfig.youtubeApiKey,
  );
  final jamendoCtrl = TextEditingController(
    text: currentConfig.jamendoFromEnv ? '' : currentConfig.jamendoClientId,
  );

  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => _ApiKeysDialogBody(
      currentConfig: currentConfig,
      youtubeController: youtubeCtrl,
      jamendoController: jamendoCtrl,
    ),
  );

  if (saved == true) {
    await ref
        .read(museConfigProvider.notifier)
        .saveLocalKeys(
          jamendoClientId: jamendoCtrl.text,
          youtubeApiKey: youtubeCtrl.text,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'API configuration saved locally on this device. Refreshing discovery…',
            ),
          ),
        );
    }
  }

  youtubeCtrl.dispose();
  jamendoCtrl.dispose();
}

class _ApiKeysDialogBody extends StatefulWidget {
  const _ApiKeysDialogBody({
    required this.currentConfig,
    required this.youtubeController,
    required this.jamendoController,
  });

  final MuseConfig currentConfig;
  final TextEditingController youtubeController;
  final TextEditingController jamendoController;

  @override
  State<_ApiKeysDialogBody> createState() => _ApiKeysDialogBodyState();
}

class _ApiKeysDialogBodyState extends State<_ApiKeysDialogBody> {
  bool _showYoutubeKey = false;
  bool _showJamendoKey = false;

  Future<void> _openGoogleCloudPath(String path) async {
    final uri = Uri.https('console.cloud.google.com', path);
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      backgroundColor: MuseColors.surfaceElevated,
      title: const Text('Song Stream API Keys'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(MuseSpacing.md),
                decoration: BoxDecoration(
                  color: MuseColors.surfaceVariant,
                  borderRadius: MuseSpacing.borderRadiusMd,
                  border: Border.all(color: MuseColors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud Music API Credentials',
                      style: textTheme.labelLarge?.copyWith(
                        color: MuseColors.primaryLight,
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.xs),
                    Text(
                      'Keys are stored locally on your device only:\n'
                      '1. Open Enable API in Google Cloud and confirm the Data API v3 is Enabled.\n'
                      '2. Tap Get / Create Key → "+ CREATE CREDENTIALS" → "API key".\n'
                      '3. Copy the AIza... key and paste it below.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: MuseSpacing.sm),
                    Wrap(
                      spacing: MuseSpacing.sm,
                      runSpacing: MuseSpacing.xs,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _openGoogleCloudPath(
                            '/apis/library/youtube.googleapis.com',
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 15),
                          label: const Text('1. Enable API'),
                        ),
                        ElevatedButton.icon(
                          onPressed: () =>
                              _openGoogleCloudPath('/apis/credentials'),
                          icon: const Icon(Icons.vpn_key_outlined, size: 15),
                          label: const Text('2. Get / Create Key'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: MuseSpacing.lg),
              TextField(
                controller: widget.youtubeController,
                enabled: !widget.currentConfig.youtubeFromEnv,
                obscureText: !_showYoutubeKey,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Music Data API v3 Key(s)',
                  hintText: widget.currentConfig.youtubeFromEnv
                      ? 'Provided via --dart-define'
                      : 'Paste AIza... key (or comma-separated backup keys)',
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _showYoutubeKey = !_showYoutubeKey),
                    icon: Icon(
                      _showYoutubeKey
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                    ),
                    tooltip: _showYoutubeKey ? 'Hide key' : 'Show key',
                  ),
                ),
              ),
              const SizedBox(height: MuseSpacing.md),
              TextField(
                controller: widget.jamendoController,
                enabled: !widget.currentConfig.jamendoFromEnv,
                obscureText: !_showJamendoKey,
                decoration: InputDecoration(
                  labelText: 'Indie Archive Client ID (Optional)',
                  hintText: widget.currentConfig.jamendoFromEnv
                      ? 'Provided via --dart-define'
                      : 'Optional client_id for /library/indie',
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _showJamendoKey = !_showJamendoKey),
                    icon: Icon(
                      _showJamendoKey
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                    ),
                    tooltip: _showJamendoKey ? 'Hide ID' : 'Show ID',
                  ),
                ),
              ),
              const SizedBox(height: MuseSpacing.sm),
              Text(
                'Stored locally on your device only. Live Radio, Local Music & Lyrics require no key.',
                style: textTheme.bodySmall?.copyWith(
                  color: MuseColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Save Locally'),
        ),
      ],
    );
  }
}

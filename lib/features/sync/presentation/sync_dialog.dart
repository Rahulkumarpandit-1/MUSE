import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../data/supabase_sync_service.dart';
import '../domain/sync_models.dart';
import 'sync_controller.dart';

/// Opens the Cloud Sync configuration and actions dialog.
Future<void> showSyncDialog(BuildContext context, WidgetRef ref) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => const _SyncDialogBody(),
  );
}

class _SyncDialogBody extends ConsumerStatefulWidget {
  const _SyncDialogBody();

  @override
  ConsumerState<_SyncDialogBody> createState() => _SyncDialogBodyState();
}

class _SyncDialogBodyState extends ConsumerState<_SyncDialogBody> {
  late TextEditingController _urlCtrl;
  late TextEditingController _keyCtrl;
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _showKey = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    _urlCtrl = TextEditingController(text: config.supabaseUrl);
    _keyCtrl = TextEditingController(text: config.supabaseAnonKey);

    // Try restoring an existing session.
    Future.microtask(
      () => ref.read(syncControllerProvider.notifier).restoreSession(),
    );
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveConfig() async {
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    await ref
        .read(museConfigProvider.notifier)
        .saveLocalKeys(
          jamendoClientId: config.jamendoClientId,
          youtubeApiKey: config.youtubeApiKey,
          supabaseUrl: _urlCtrl.text,
          supabaseAnonKey: _keyCtrl.text,
        );
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Supabase configuration saved.')),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final syncState = ref.watch(syncControllerProvider);
    final config = ref.watch(museConfigProvider).value ?? const MuseConfig();
    final isConfigured = config.hasSupabaseConfig;
    final isBusy = syncState.status == SyncStatus.syncing;

    return AlertDialog(
      backgroundColor: MuseColors.surfaceElevated,
      title: const Text('Cloud Sync & Backup'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Supabase Project Configuration ──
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
                      'Supabase Project',
                      style: textTheme.labelLarge?.copyWith(
                        color: MuseColors.primaryLight,
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.xs),
                    Text(
                      'Create a free project at supabase.com, enable '
                      'anonymous auth (or email auth), and run the SQL '
                      'setup script in your Supabase SQL Editor.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: MuseSpacing.xs),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          const ClipboardData(
                            text: SupabaseSyncService.setupSql,
                          ),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Supabase SQL schema copied to clipboard.',
                                ),
                              ),
                            );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Copy SQL Schema'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: MuseSpacing.md),
              TextField(
                controller: _urlCtrl,
                enabled: !config.supabaseFromEnv,
                decoration: InputDecoration(
                  labelText: 'Supabase Project URL',
                  hintText: config.supabaseFromEnv
                      ? 'Provided via --dart-define'
                      : 'https://xxxx.supabase.co',
                ),
              ),
              const SizedBox(height: MuseSpacing.md),
              TextField(
                controller: _keyCtrl,
                enabled: !config.supabaseFromEnv,
                obscureText: !_showKey,
                decoration: InputDecoration(
                  labelText: 'Supabase Anon Key',
                  hintText: config.supabaseFromEnv
                      ? 'Provided via --dart-define'
                      : 'eyJhbGciOi...',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _showKey = !_showKey),
                    icon: Icon(
                      _showKey
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: MuseSpacing.sm),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: _saveConfig,
                  child: const Text('Save Config'),
                ),
              ),

              // ── Auth & Sync Actions ──
              if (isConfigured) ...[
                const Divider(height: MuseSpacing.xxl),

                if (!syncState.isAuthenticated) ...[
                  Text('Sign In', style: textTheme.titleSmall),
                  const SizedBox(height: MuseSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => ref
                                .read(syncControllerProvider.notifier)
                                .signInAnonymously(),
                      icon: const Icon(Icons.person_outline_rounded, size: 18),
                      label: const Text('Anonymous Sign In'),
                    ),
                  ),
                  const SizedBox(height: MuseSpacing.md),
                  TextField(
                    controller: _emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Email (optional)',
                      hintText: 'your@email.com',
                    ),
                  ),
                  const SizedBox(height: MuseSpacing.sm),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password',
                      hintText:
                          '\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022',
                    ),
                  ),
                  const SizedBox(height: MuseSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () {
                              final email = _emailCtrl.text.trim();
                              final pass = _passwordCtrl.text;
                              if (email.isEmpty || pass.length < 6) {
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Enter email and password (min 6 chars)',
                                      ),
                                    ),
                                  );
                                return;
                              }
                              ref
                                  .read(syncControllerProvider.notifier)
                                  .signInWithEmail(email, pass);
                            },
                      icon: const Icon(Icons.email_outlined, size: 18),
                      label: const Text('Sign In with Email'),
                    ),
                  ),
                ] else ...[
                  // ── Signed In ──
                  Container(
                    padding: const EdgeInsets.all(MuseSpacing.md),
                    decoration: BoxDecoration(
                      color: MuseColors.success.withValues(alpha: 0.12),
                      borderRadius: MuseSpacing.borderRadiusMd,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.cloud_done_rounded,
                          color: MuseColors.success,
                        ),
                        const SizedBox(width: MuseSpacing.sm),
                        Expanded(
                          child: Text(
                            syncState.email ?? 'Anonymous session',
                            style: textTheme.bodyMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => ref
                              .read(syncControllerProvider.notifier)
                              .signOut(),
                          child: const Text('Sign Out'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: MuseSpacing.lg),

                  // Push / Pull
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => ref
                                    .read(syncControllerProvider.notifier)
                                    .pushToCloud(),
                          icon: const Icon(
                            Icons.cloud_upload_rounded,
                            size: 18,
                          ),
                          label: const Text('Push'),
                        ),
                      ),
                      const SizedBox(width: MuseSpacing.md),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => ref
                                    .read(syncControllerProvider.notifier)
                                    .pullFromCloud(),
                          icon: const Icon(
                            Icons.cloud_download_rounded,
                            size: 18,
                          ),
                          label: const Text('Pull'),
                        ),
                      ),
                    ],
                  ),
                ],

                // ── Status Feedback ──
                if (isBusy) ...[
                  const SizedBox(height: MuseSpacing.md),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (syncState.errorMessage != null) ...[
                  const SizedBox(height: MuseSpacing.md),
                  Text(
                    syncState.errorMessage!,
                    style: textTheme.bodySmall?.copyWith(
                      color: MuseColors.error,
                    ),
                  ),
                ],
                if (syncState.lastSyncAt != null) ...[
                  const SizedBox(height: MuseSpacing.sm),
                  Text(
                    'Last sync: ${_fmtTime(syncState.lastSyncAt!)}',
                    style: textTheme.bodySmall?.copyWith(
                      color: MuseColors.textTertiary,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  String _fmtTime(DateTime dt) {
    final d = dt.toLocal();
    return '${d.day}/${d.month}/${d.year} '
        '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  }
}

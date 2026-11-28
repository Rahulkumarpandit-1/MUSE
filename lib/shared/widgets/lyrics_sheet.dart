import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import '../../core/theme/muse_theme.dart';
import '../../data/models/lyrics.dart';
import '../../features/player/presentation/player_controller.dart';
import '../state/app_providers.dart';
import 'source_badge.dart';

/// Opens a modal sheet displaying lyrics fetched through the multi-provider
/// fallback chain (`Embedded Tag` → `LRCLIB` → `lyrics.ovh`).
Future<void> showMuseLyricsSheet(
  BuildContext context, {
  required String title,
  required String artist,
  String? album,
  Duration? duration,
  String? localFilePath,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: MuseColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MuseSpacing.radiusXl),
      ),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (_, scrollController) => _MuseLyricsSheetBody(
        query: LyricsQuery(
          title: title,
          artist: artist,
          album: album,
          duration: duration,
          localFilePath: localFilePath,
        ),
        scrollController: scrollController,
      ),
    ),
  );
}

class _MuseLyricsSheetBody extends ConsumerStatefulWidget {
  const _MuseLyricsSheetBody({
    required this.query,
    required this.scrollController,
  });

  final LyricsQuery query;
  final ScrollController scrollController;

  @override
  ConsumerState<_MuseLyricsSheetBody> createState() =>
      _MuseLyricsSheetBodyState();
}

class _MuseLyricsSheetBodyState extends ConsumerState<_MuseLyricsSheetBody> {
  bool _showTimestamps = true;

  String _formatTimestamp(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final asyncOutcome = ref.watch(lyricsLookupProvider(widget.query));
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MuseSpacing.xl,
          MuseSpacing.md,
          MuseSpacing.xl,
          MuseSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: const BoxDecoration(
                  color: MuseColors.surfaceHighlight,
                  borderRadius: MuseSpacing.borderRadiusRound,
                ),
              ),
            ),
            const SizedBox(height: MuseSpacing.lg),

            // ── Track Header ─────────────────────────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.query.title,
                        style: textTheme.headlineSmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.query.artist,
                        style: textTheme.bodyMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Close',
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.md),
            const Divider(),
            const SizedBox(height: MuseSpacing.md),

            // ── Body ─────────────────────────────────────
            Expanded(
              child: asyncOutcome.when(
                loading: () => const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: MuseSpacing.md),
                      Text('Searching lyrics providers…'),
                    ],
                  ),
                ),
                error: (error, _) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: MuseColors.error,
                        size: 40,
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      Text(
                        'Unable to load lyrics right now.',
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      ElevatedButton(
                        onPressed: () =>
                            ref.invalidate(lyricsLookupProvider(widget.query)),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
                data: (outcome) => _buildOutcomeBody(context, outcome),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutcomeBody(BuildContext context, LyricsLookupOutcome outcome) {
    final textTheme = Theme.of(context).textTheme;
    final currentPos = ref.watch(playerProvider.select((s) => s.position));
    final currentItem = ref.watch(playerProvider.select((s) => s.currentItem));
    final canSeekActiveTrack =
        currentItem != null &&
        currentItem.title.toLowerCase() == widget.query.title.toLowerCase();

    if (!outcome.found) {
      return ListView(
        controller: widget.scrollController,
        children: [
          const SizedBox(height: MuseSpacing.xxl),
          const Icon(
            Icons.lyrics_outlined,
            size: 48,
            color: MuseColors.textTertiary,
          ),
          const SizedBox(height: MuseSpacing.md),
          Text(
            'Lyrics not found for this song',
            style: textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.xs),
          Text(
            'Checked: ${outcome.attemptedProviders.join(' → ')}',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          if (outcome.providerErrors.isNotEmpty) ...[
            const SizedBox(height: MuseSpacing.md),
            Container(
              padding: const EdgeInsets.all(MuseSpacing.md),
              decoration: const BoxDecoration(
                color: MuseColors.surfaceVariant,
                borderRadius: MuseSpacing.borderRadiusMd,
              ),
              child: Text(
                outcome.providerErrors.join('\n'),
                style: textTheme.bodySmall,
              ),
            ),
          ],
          const SizedBox(height: MuseSpacing.lg),
          Center(
            child: OutlinedButton.icon(
              onPressed: () =>
                  ref.invalidate(lyricsLookupProvider(widget.query)),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Try Again'),
            ),
          ),
        ],
      );
    }

    final result = outcome.result!;
    final fallbackUsed = outcome.attemptedProviders.length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: MuseSpacing.sm,
          runSpacing: MuseSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SourceBadge(
              label: 'Source: ${result.source.displayName}',
              accentColor: MuseColors.secondary,
            ),
            if (fallbackUsed)
              SourceBadge(
                label: 'Fallback (${outcome.attemptedProviders.join(' → ')})',
                accentColor: MuseColors.primary,
                compact: true,
              ),
            if (result.hasSyncedLyrics)
              FilterChip(
                label: const Text('Timestamps'),
                selected: _showTimestamps,
                onSelected: (v) => setState(() => _showTimestamps = v),
              ),
            if (!result.isInstrumental && result.displayPlainText.isNotEmpty)
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: result.displayPlainText),
                  );
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text('Lyrics copied to clipboard.'),
                      ),
                    );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy'),
              ),
          ],
        ),
        const SizedBox(height: MuseSpacing.md),
        Expanded(
          child: result.isInstrumental
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.piano_rounded,
                        size: 48,
                        color: MuseColors.primary,
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      Text('Instrumental Track', style: textTheme.titleMedium),
                      const SizedBox(height: MuseSpacing.xs),
                      Text(
                        'This recording is marked as instrumental (no vocal lyrics).',
                        style: textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              : result.hasSyncedLyrics && _showTimestamps
              ? ListView.separated(
                  controller: widget.scrollController,
                  itemCount: result.syncedLines.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: MuseSpacing.sm),
                  itemBuilder: (_, i) {
                    final line = result.syncedLines[i];
                    final nextTs = i + 1 < result.syncedLines.length
                        ? result.syncedLines[i + 1].timestamp
                        : null;
                    final isCurrentLine =
                        canSeekActiveTrack &&
                        line.timestamp <= currentPos &&
                        (nextTs == null || currentPos < nextTs);
                    return InkWell(
                      borderRadius: MuseSpacing.borderRadiusMd,
                      onTap: canSeekActiveTrack
                          ? () => ref
                                .read(playerProvider.notifier)
                                .seek(line.timestamp)
                          : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: MuseSpacing.sm,
                          vertical: MuseSpacing.xs + 2,
                        ),
                        decoration: isCurrentLine
                            ? BoxDecoration(
                                color: context.musePrimary.withValues(
                                  alpha: 0.14,
                                ),
                                borderRadius: MuseSpacing.borderRadiusMd,
                              )
                            : null,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: MuseSpacing.sm,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isCurrentLine
                                    ? context.musePrimary.withValues(
                                        alpha: 0.24,
                                      )
                                    : MuseColors.surfaceVariant,
                                borderRadius: MuseSpacing.borderRadiusSm,
                              ),
                              child: Text(
                                _formatTimestamp(line.timestamp),
                                style: textTheme.labelSmall?.copyWith(
                                  color: isCurrentLine
                                      ? context.musePrimaryLight
                                      : context.musePrimary,
                                  fontWeight: isCurrentLine
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: MuseSpacing.md),
                            Expanded(
                              child: Text(
                                line.text,
                                style: textTheme.bodyLarge?.copyWith(
                                  height: 1.55,
                                  color: isCurrentLine
                                      ? MuseColors.textPrimary
                                      : MuseColors.textSecondary,
                                  fontWeight: isCurrentLine
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                )
              : SingleChildScrollView(
                  controller: widget.scrollController,
                  child: SelectableText(
                    result.displayPlainText,
                    style: textTheme.bodyLarge?.copyWith(height: 1.7),
                  ),
                ),
        ),
      ],
    );
  }
}

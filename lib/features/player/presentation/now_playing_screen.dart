import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/lyrics.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../../settings/presentation/api_keys_dialog.dart';
import '../domain/playback_models.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';

/// Full-screen Now Playing view supporting direct audio streams/files,
/// official embedded YouTube playback (Android/iOS/macOS) or YouTube external
/// launch fallback (Windows), live synced LRC lyrics, and queue controls.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  bool _showLyrics = false;

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = (totalSeconds ~/ 60).toString();
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final item = state.currentItem;
    final textTheme = Theme.of(context).textTheme;

    if (item == null) {
      return Scaffold(
        backgroundColor: MuseColors.background,
        appBar: AppBar(title: const Text('Now Playing')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(MuseSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.music_off_rounded,
                  size: 56,
                  color: MuseColors.textTertiary,
                ),
                const SizedBox(height: MuseSpacing.lg),
                Text('Nothing playing yet', style: textTheme.headlineSmall),
                const SizedBox(height: MuseSpacing.xs),
                Text(
                  'Pick a track or internet radio station from Home, Search, or Library.',
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final isLiked = state.isLiked(item.id);
    final radioStation = item.toRadioStation();
    final snapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
    final isStationSaved =
        radioStation != null && snapshot.isStationSaved(radioStation.id);
    final canSeek =
        !item.isLiveStream &&
        state.duration > Duration.zero &&
        state.activeBackend == ActivePlayerBackend.directAudio;

    return Scaffold(
      backgroundColor: MuseColors.background,
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              item.accentColor.withValues(alpha: 0.28),
              MuseColors.background,
              MuseColors.background,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide =
                  constraints.maxWidth >= MuseSpacing.mediumBreakpoint;

              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isWide ? MuseSpacing.xxxl : MuseSpacing.xl,
                  vertical: MuseSpacing.md,
                ),
                child: Column(
                  children: [
                    // ── Top Bar ──────────────────────────────────
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          iconSize: 28,
                          tooltip: 'Collapse',
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                'NOW PLAYING',
                                style: textTheme.labelSmall?.copyWith(
                                  letterSpacing: 1.4,
                                  color: MuseColors.textSecondary,
                                ),
                              ),
                              Text(
                                item.providerType.displayName,
                                style: textTheme.labelMedium?.copyWith(
                                  color: item.providerType.accentColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () =>
                              setState(() => _showLyrics = !_showLyrics),
                          icon: Icon(
                            _showLyrics
                                ? Icons.album_rounded
                                : Icons.lyrics_outlined,
                            color: _showLyrics
                                ? MuseColors.primary
                                : MuseColors.textPrimary,
                          ),
                          tooltip: _showLyrics ? 'Show Artwork' : 'Show Lyrics',
                        ),
                        IconButton(
                          onPressed: () => showMuseQueueSheet(context),
                          icon: const Icon(Icons.queue_music_rounded),
                          tooltip: 'Queue',
                        ),
                      ],
                    ),

                    // ── Main Content (Artwork / YouTube / Lyrics) ─
                    Expanded(
                      child: isWide
                          ? Row(
                              children: [
                                Expanded(
                                  child: _MediaDisplayPanel(
                                    item: item,
                                    maxSize: 320,
                                  ),
                                ),
                                const SizedBox(width: MuseSpacing.xxxl),
                                Expanded(
                                  child: _InlineLyricsPanel(
                                    item: item,
                                    position: state.position,
                                  ),
                                ),
                              ],
                            )
                          : _showLyrics
                          ? _InlineLyricsPanel(
                              item: item,
                              position: state.position,
                            )
                          : Center(
                              child: _MediaDisplayPanel(
                                item: item,
                                maxSize: (constraints.maxHeight * 0.36).clamp(
                                  180.0,
                                  300.0,
                                ),
                              ),
                            ),
                    ),

                    if (state.errorMessage != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: MuseSpacing.md,
                          vertical: MuseSpacing.sm,
                        ),
                        margin: const EdgeInsets.only(bottom: MuseSpacing.md),
                        decoration: BoxDecoration(
                          color: MuseColors.warningContainer,
                          borderRadius: MuseSpacing.borderRadiusMd,
                          border: Border.all(
                            color: MuseColors.warning.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              color: MuseColors.warning,
                              size: 18,
                            ),
                            const SizedBox(width: MuseSpacing.sm),
                            Expanded(
                              child: Text(
                                state.errorMessage!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: MuseColors.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: notifier.clearError,
                              icon: const Icon(Icons.close_rounded, size: 16),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                      ),
                    ],

                    // ── Track Info & Source Attribution ──────────
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                style: textTheme.headlineSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  item.artist,
                                  if (item.album != null) item.album!,
                                ].join(' · '),
                                style: textTheme.bodyMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (radioStation != null)
                          IconButton(
                            onPressed: () => ref
                                .read(libraryControllerProvider.notifier)
                                .toggleSaveStation(radioStation),
                            icon: Icon(
                              isStationSaved
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: isStationSaved
                                  ? MuseColors.primary
                                  : MuseColors.textSecondary,
                            ),
                            tooltip: isStationSaved
                                ? 'Saved station'
                                : 'Save station',
                          )
                        else
                          IconButton(
                            onPressed: () =>
                                showAddToPlaylistSheet(context, item.toTrack()),
                            icon: const Icon(
                              Icons.playlist_add_rounded,
                              color: MuseColors.textSecondary,
                            ),
                            tooltip: 'Add to playlist',
                          ),
                        IconButton(
                          onPressed: () => notifier.toggleLikeItem(item),
                          icon: Icon(
                            isLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isLiked
                                ? MuseColors.error
                                : MuseColors.textSecondary,
                          ),
                          tooltip: isLiked ? 'Unlike' : 'Like',
                        ),
                      ],
                    ),
                    const SizedBox(height: MuseSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.xs,
                        children: [
                          SourceBadge(
                            label: item.displaySourceLabel,
                            accentColor: item.providerType.accentColor,
                            compact: true,
                          ),
                          SourceBadge(
                            label: item.supportsBackgroundPlayback
                                ? 'Background Audio Supported'
                                : 'Foreground Only',
                            accentColor: item.supportsBackgroundPlayback
                                ? MuseColors.secondary
                                : MuseColors.textTertiary,
                            compact: true,
                          ),
                          if (item.licenseName != null)
                            SourceBadge(
                              label: item.licenseName!,
                              accentColor: MuseColors.primary,
                              compact: true,
                            ),
                          if (item.isPreviewClip && !item.isYouTube)
                            Builder(
                              builder: (context) {
                                final hasYt =
                                    ref
                                        .watch(museConfigProvider)
                                        .value
                                        ?.hasYoutubeKey ??
                                    false;
                                return InkWell(
                                  borderRadius: MuseSpacing.borderRadiusRound,
                                  onTap: () async {
                                    if (!hasYt) {
                                      await showApiKeysDialog(context, ref);
                                      if (!context.mounted) return;
                                    }
                                    final switched = await notifier
                                        .upgradeCurrentToYoutube();
                                    if (!switched &&
                                        context.mounted &&
                                        (ref
                                                .read(museConfigProvider)
                                                .value
                                                ?.hasYoutubeKey ??
                                            false)) {
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Could not find full YouTube match for "${item.title}".',
                                            ),
                                          ),
                                        );
                                    }
                                  },
                                  child: SourceBadge(
                                    label: hasYt
                                        ? 'Play Full Song (YouTube)'
                                        : 'Unlock Full Song (Add Key)',
                                    accentColor: const Color(0xFFE86B6B),
                                    compact: true,
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.md),

                    // ── Seek Slider / Live Radio Badge ───────────
                    if (item.isLiveStream)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: MuseSpacing.sm,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: MuseColors.secondary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: MuseSpacing.sm),
                            Text(
                              state.isLoadingOrBuffering
                                  ? 'Connecting to live stream…'
                                  : 'LIVE INTERNET RADIO STREAM',
                              style: textTheme.labelMedium?.copyWith(
                                color: MuseColors.secondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Slider(
                        value: state.duration.inMilliseconds > 0
                            ? state.position.inMilliseconds
                                  .clamp(0, state.duration.inMilliseconds)
                                  .toDouble()
                            : 0.0,
                        max: state.duration.inMilliseconds > 0
                            ? state.duration.inMilliseconds.toDouble()
                            : 1.0,
                        onChanged: canSeek
                            ? (val) => notifier.seek(
                                Duration(milliseconds: val.round()),
                              )
                            : null,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDuration(state.position),
                            style: textTheme.labelSmall,
                          ),
                          Text(
                            _formatDuration(state.duration),
                            style: textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: MuseSpacing.sm),

                    // ── Transport Controls ───────────────────────
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          onPressed: notifier.toggleShuffle,
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: state.shuffleEnabled
                                ? MuseColors.primary
                                : MuseColors.textTertiary,
                          ),
                          tooltip: 'Shuffle',
                        ),
                        IconButton(
                          onPressed: state.hasQueue
                              ? notifier.skipToPrevious
                              : null,
                          icon: const Icon(Icons.skip_previous_rounded),
                          iconSize: 34,
                          color: MuseColors.textPrimary,
                          tooltip: 'Previous',
                        ),
                        SizedBox(
                          width: 62,
                          height: 62,
                          child: Material(
                            color: MuseColors.primary,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: notifier.togglePlayPause,
                              child: Center(
                                child: state.isLoadingOrBuffering
                                    ? const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: MuseColors.background,
                                        ),
                                      )
                                    : Icon(
                                        state.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 36,
                                        color: MuseColors.background,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: state.hasNext ? notifier.skipToNext : null,
                          icon: const Icon(Icons.skip_next_rounded),
                          iconSize: 34,
                          color: MuseColors.textPrimary,
                          tooltip: 'Next',
                        ),
                        IconButton(
                          onPressed: notifier.cycleRepeatMode,
                          icon: Icon(
                            state.repeatMode == MuseRepeatMode.one
                                ? Icons.repeat_one_rounded
                                : Icons.repeat_rounded,
                            color: state.repeatMode != MuseRepeatMode.off
                                ? MuseColors.primary
                                : MuseColors.textTertiary,
                          ),
                          tooltip: state.repeatMode.label,
                        ),
                      ],
                    ),
                    const SizedBox(height: MuseSpacing.sm),

                    // ── Volume Control ───────────────────────────
                    Row(
                      children: [
                        Icon(
                          state.volume == 0
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 18,
                          color: MuseColors.textSecondary,
                        ),
                        Expanded(
                          child: Slider(
                            value: state.volume,
                            onChanged: notifier.setVolume,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ── Artwork or Official YouTube Player Panel ───────────────────────────

class _MediaDisplayPanel extends StatelessWidget {
  const _MediaDisplayPanel({required this.item, required this.maxSize});

  final PlayableItem item;
  final double maxSize;

  @override
  Widget build(BuildContext context) {
    if (item.isYouTube) {
      return _OfficialYouTubePlayerPanel(item: item);
    }

    return MuseArtwork(
      size: maxSize,
      accentColor: item.accentColor,
      imageUrl: item.artworkUrl,
      fallbackIcon: item.fallbackIcon,
      borderRadius: MuseSpacing.borderRadiusXl,
    );
  }
}

class _OfficialYouTubePlayerPanel extends StatefulWidget {
  const _OfficialYouTubePlayerPanel({required this.item});

  final PlayableItem item;

  @override
  State<_OfficialYouTubePlayerPanel> createState() =>
      _OfficialYouTubePlayerPanelState();
}

class _OfficialYouTubePlayerPanelState
    extends State<_OfficialYouTubePlayerPanel> {
  YoutubePlayerController? _ytController;

  bool get _supportsEmbeddedWebView =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant _OfficialYouTubePlayerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.youtubeVideoId != widget.item.youtubeVideoId) {
      _ytController?.close();
      _ytController = null;
      _initController();
    }
  }

  void _initController() {
    final videoId = widget.item.youtubeVideoId;
    if (!_supportsEmbeddedWebView || videoId == null || videoId.isEmpty) return;

    _ytController = YoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: true,
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
      ),
    );
  }

  @override
  void dispose() {
    _ytController?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_ytController != null) {
      return Center(
        child: ClipRRect(
          borderRadius: MuseSpacing.borderRadiusLg,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: YoutubePlayer(controller: _ytController!),
          ),
        ),
      );
    }

    // Windows desktop: youtube_player_iframe does not target Windows WebView;
    // link directly to the official YouTube watch URL rather than scraping.
    return Container(
      padding: const EdgeInsets.all(MuseSpacing.xl),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusLg,
        border: Border.all(color: MuseColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.ondemand_video_rounded,
            size: 56,
            color: Color(0xFFE86B6B),
          ),
          const SizedBox(height: MuseSpacing.md),
          Text(
            'Official YouTube Player',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: MuseSpacing.xs),
          Text(
            'Inline YouTube IFrame embedding targets Android/iOS/macOS. On Windows, open in your browser to respect YouTube player & ad terms.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.lg),
          if (widget.item.externalUrl != null)
            ElevatedButton.icon(
              onPressed: () {
                final uri = Uri.tryParse(widget.item.externalUrl!);
                if (uri != null) {
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Watch on YouTube'),
            ),
        ],
      ),
    );
  }
}

// ── Inline Synced Lyrics Panel ─────────────────────────────────────────

class _InlineLyricsPanel extends ConsumerWidget {
  const _InlineLyricsPanel({required this.item, required this.position});

  final PlayableItem item;
  final Duration position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = LyricsQuery(
      title: item.title,
      artist: item.artist,
      album: item.album,
      duration: item.duration,
      localFilePath: item.localFilePath,
    );
    final asyncLyrics = ref.watch(lyricsLookupProvider(query));
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(MuseSpacing.lg),
      decoration: BoxDecoration(
        color: MuseColors.surface.withValues(alpha: 0.75),
        borderRadius: MuseSpacing.borderRadiusLg,
        border: Border.all(color: MuseColors.borderSubtle),
      ),
      child: asyncLyrics.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: Text('Unable to load lyrics.', style: textTheme.bodySmall),
        ),
        data: (outcome) {
          if (!outcome.found) {
            return Center(
              child: Text(
                'No lyrics available (${outcome.attemptedProviders.join(' → ')}).',
                style: textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            );
          }

          final result = outcome.result!;
          if (result.isInstrumental) {
            return Center(
              child: Text('Instrumental Track', style: textTheme.titleMedium),
            );
          }

          if (result.hasSyncedLyrics) {
            var activeIdx = -1;
            for (int i = 0; i < result.syncedLines.length; i++) {
              if (result.syncedLines[i].timestamp <= position) {
                activeIdx = i;
              }
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SourceBadge(
                  label: 'Synced · ${result.source.displayName}',
                  accentColor: MuseColors.secondary,
                  compact: true,
                ),
                const SizedBox(height: MuseSpacing.md),
                Expanded(
                  child: ListView.builder(
                    itemCount: result.syncedLines.length,
                    itemBuilder: (_, i) {
                      final active = i == activeIdx;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: MuseSpacing.xs,
                        ),
                        child: Text(
                          result.syncedLines[i].text,
                          style: textTheme.bodyLarge?.copyWith(
                            color: active
                                ? MuseColors.primaryLight
                                : MuseColors.textSecondary,
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SourceBadge(
                label: 'Lyrics · ${result.source.displayName}',
                accentColor: MuseColors.secondary,
                compact: true,
              ),
              const SizedBox(height: MuseSpacing.md),
              Expanded(
                child: SingleChildScrollView(
                  child: Text(
                    result.displayPlainText,
                    style: textTheme.bodyLarge?.copyWith(height: 1.65),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

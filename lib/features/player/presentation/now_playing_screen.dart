import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart' as yt_iframe;

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/lyrics.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../downloads/presentation/downloads_screen.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../domain/playback_models.dart';
import 'player_controller.dart';
import 'queue_sheet.dart';

/// Obsidian glassmorphic Now Playing view supporting direct audio, offline
/// downloads, local files, live radio, and synced song playback.
///
/// Uses granular Riverpod `.select(...)` observers and `RepaintBoundary` isolation
/// so 500ms progress ticks never force expensive background blur repaints.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  bool _showLyrics = false;

  Future<void> _openFullscreenLyrics(BuildContext context, PlayableItem item) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.black.withValues(alpha: 0.92),
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (routeCtx, _, _) => Material(
          color: MuseColors.background.withValues(alpha: 0.96),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(MuseSpacing.lg),
              child: Consumer(
                builder: (ctx, routeRef, _) {
                  final activeItem =
                      routeRef.watch(
                        playerProvider.select((s) => s.currentItem),
                      ) ??
                      item;
                  final routeText = Theme.of(ctx).textTheme;
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  activeItem.title,
                                  style: routeText.titleLarge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  activeItem.artist,
                                  style: routeText.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(routeCtx).pop(),
                            icon: const Icon(Icons.close_fullscreen_rounded),
                            tooltip: 'Minimize lyrics',
                          ),
                          IconButton(
                            onPressed: () {
                              Navigator.of(routeCtx).pop();
                              if (mounted) setState(() => _showLyrics = false);
                            },
                            icon: const Icon(Icons.close_rounded),
                            tooltip: 'Close lyrics',
                          ),
                        ],
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      Expanded(
                        child: _InlineLyricsPanel(
                          item: activeItem,
                          isFullscreen: true,
                          onToggleFullscreen: () =>
                              Navigator.of(routeCtx).pop(),
                          onClose: () {
                            Navigator.of(routeCtx).pop();
                            if (mounted) setState(() => _showLyrics = false);
                          },
                        ),
                      ),
                      const SizedBox(height: MuseSpacing.md),
                      const _SeekBarSection(),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(playerProvider.select((s) => s.currentItem));
    final textTheme = Theme.of(context).textTheme;

    if (item == null) {
      return Scaffold(
        backgroundColor: MuseColors.background,
        appBar: AppBar(title: const Text('Now Playing')),
        body: MuseAmbientBackdrop(
          child: Center(
            child: GlassContainer(
              padding: const EdgeInsets.all(MuseSpacing.xxl),
              margin: const EdgeInsets.all(MuseSpacing.xxl),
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
                    'Pick any song, radio station, or local track to start listening.',
                    style: textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isEmbeddedYt = ref.watch(
      playerProvider.select(
        (s) =>
            s.activeBackend == ActivePlayerBackend.youtubeEmbedded &&
            (s.currentItem?.isYouTube ?? false),
      ),
    );

    return Scaffold(
      backgroundColor: MuseColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _NowPlayingBackdrop(
            artworkUrl: item.artworkUrl,
            accentColor: item.accentColor,
          ),
          SafeArea(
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
                      // ── Top Glass Header ──────────────────────────
                      Row(
                        children: [
                          GlassContainer(
                            borderRadius: MuseSpacing.borderRadiusRound,
                            enableBlur: false,
                            fillAlpha: 0.52,
                            child: IconButton(
                              onPressed: () => Navigator.of(context).maybePop(),
                              icon: const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 26,
                              ),
                              tooltip: 'Close',
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  'NOW PLAYING',
                                  style: textTheme.labelSmall?.copyWith(
                                    letterSpacing: 1.8,
                                    color: MuseColors.textSecondary,
                                  ),
                                ),
                                if (item.nowPlayingSubtitle.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    item.nowPlayingSubtitle,
                                    style: textTheme.labelMedium?.copyWith(
                                      color: context.musePrimaryLight,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (!isWide)
                            Padding(
                              padding: const EdgeInsets.only(
                                right: MuseSpacing.xs,
                              ),
                              child: GlassContainer(
                                borderRadius: MuseSpacing.borderRadiusRound,
                                enableBlur: false,
                                fillAlpha: 0.52,
                                child: InkWell(
                                  borderRadius: MuseSpacing.borderRadiusRound,
                                  onTap: () => setState(() {
                                    _showLyrics = !_showLyrics;
                                  }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: MuseSpacing.md,
                                      vertical: MuseSpacing.sm,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _showLyrics
                                              ? Icons.album_rounded
                                              : Icons.lyrics_outlined,
                                          size: 16,
                                          color: _showLyrics
                                              ? context.musePrimary
                                              : MuseColors.textPrimary,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _showLyrics ? 'Cover' : 'Lyrics',
                                          style: textTheme.labelMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          GlassContainer(
                            borderRadius: MuseSpacing.borderRadiusRound,
                            enableBlur: false,
                            fillAlpha: 0.52,
                            child: IconButton(
                              onPressed: () => showMuseQueueSheet(context),
                              icon: const Icon(Icons.queue_music_rounded),
                              tooltip: 'Queue',
                            ),
                          ),
                          const SizedBox(width: MuseSpacing.xs),
                          GlassContainer(
                            borderRadius: MuseSpacing.borderRadiusRound,
                            enableBlur: false,
                            fillAlpha: 0.52,
                            child: IconButton(
                              onPressed: () => showTrackActionsSheet(
                                context,
                                ref,
                                track: item.toTrack(),
                              ),
                              icon: const Icon(Icons.more_vert_rounded),
                              tooltip: 'More options',
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: MuseSpacing.lg),

                      // ── Main Content Stage ────────────────────────
                      Expanded(
                        child: isWide
                            ? Row(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 440,
                                        ),
                                        child: _MediaDisplayPanel(
                                          item: item,
                                          isPlaying: isPlaying,
                                          isEmbeddedYoutube: isEmbeddedYt,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: MuseSpacing.xxxl),
                                  Expanded(
                                    flex: 5,
                                    child: _InlineLyricsPanel(
                                      item: item,
                                      isFullscreen: false,
                                      onToggleFullscreen: () =>
                                          _openFullscreenLyrics(context, item),
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                children: [
                                  // Keep _MediaDisplayPanel mounted in a stable slot (never inside
                                  // AnimatedSwitcher) so YoutubePlayer's OverlayPortal never lingers
                                  // deactivated across route transitions or Lyrics toggles.
                                  if (!_showLyrics || isEmbeddedYt)
                                    Expanded(
                                      flex: _showLyrics ? 4 : 10,
                                      child: Center(
                                        child: _MediaDisplayPanel(
                                          item: item,
                                          isPlaying: isPlaying,
                                          isEmbeddedYoutube: isEmbeddedYt,
                                        ),
                                      ),
                                    ),
                                  if (_showLyrics) ...[
                                    if (isEmbeddedYt)
                                      const SizedBox(height: MuseSpacing.sm),
                                    Expanded(
                                      flex: isEmbeddedYt ? 6 : 10,
                                      child: _InlineLyricsPanel(
                                        item: item,
                                        isFullscreen: false,
                                        onToggleFullscreen: () =>
                                            _openFullscreenLyrics(
                                              context,
                                              item,
                                            ),
                                        onClose: () => setState(() {
                                          _showLyrics = false;
                                        }),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                      ),

                      const SizedBox(height: MuseSpacing.md),

                      // ── Obsidian Glass Control Deck ───────────────
                      _ControlDeck(
                        item: item,
                        isWide: isWide,
                        onOpenLyrics: () {
                          if (!isWide) {
                            setState(() => _showLyrics = true);
                          }
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _NowPlayingBackdrop extends StatelessWidget {
  const _NowPlayingBackdrop({
    required this.artworkUrl,
    required this.accentColor,
  });

  final String? artworkUrl;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (artworkUrl != null && artworkUrl!.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: 0.34,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                  child: CachedNetworkImage(
                    imageUrl: artworkUrl!,
                    fit: BoxFit.cover,
                    memCacheWidth: 240,
                    fadeInDuration: Duration.zero,
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    accentColor.withValues(alpha: 0.32),
                    MuseColors.background.withValues(alpha: 0.84),
                    MuseColors.background,
                  ],
                  stops: const [0.0, 0.48, 1.0],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlDeck extends ConsumerWidget {
  const _ControlDeck({
    required this.item,
    required this.isWide,
    this.onOpenLyrics,
  });

  final PlayableItem item;
  final bool isWide;
  final VoidCallback? onOpenLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final notifier = ref.read(playerProvider.notifier);

    final isLiked = ref.watch(playerProvider.select((s) => s.isLiked(item.id)));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isLoading = ref.watch(
      playerProvider.select((s) => s.isLoadingOrBuffering),
    );
    final shuffleEnabled = ref.watch(
      playerProvider.select((s) => s.shuffleEnabled),
    );
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    final hasQueue = ref.watch(playerProvider.select((s) => s.hasQueue));
    final hasNext = ref.watch(playerProvider.select((s) => s.hasNext));
    final volume = ref.watch(playerProvider.select((s) => s.volume));
    final errorMessage = ref.watch(
      playerProvider.select((s) => s.errorMessage),
    );

    final radioStation = item.toRadioStation();
    final snapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
    final isStationSaved =
        radioStation != null && snapshot.isStationSaved(radioStation.id);
    final dlState = ref.watch(downloadControllerProvider);
    final isDownloaded = dlState.isDownloaded(item.id);
    final dlProgress = dlState.progressFor(item.id);

    return GlassContainer(
      borderRadius: MuseSpacing.borderRadiusXl,
      blurSigma: 20,
      fillAlpha: 0.56,
      glowColor: item.accentColor,
      padding: const EdgeInsets.fromLTRB(
        MuseSpacing.lg,
        MuseSpacing.md,
        MuseSpacing.lg,
        MuseSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
                    GestureDetector(
                      onTap: item.isLiveStream
                          ? null
                          : () => showArtistDetailSheet(
                              context,
                              Artist(
                                id: 'np_art_${item.artist.toLowerCase().hashCode}',
                                name: item.artist,
                                providerType: item.providerType,
                                providerArtistId: item.artist,
                                genres: item.genres,
                                artworkUrl: item.artworkUrl,
                              ),
                            ),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              item.artist,
                              style: textTheme.bodyMedium?.copyWith(
                                color: MuseColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!item.isLiveStream) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: MuseColors.textTertiary,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!item.isLiveStream && item.isPlayable)
                IconButton(
                  onPressed: () =>
                      triggerTrackDownload(context, ref, item.toTrack()),
                  icon: dlProgress != null
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            value: dlProgress > 0 ? dlProgress : null,
                            strokeWidth: 2,
                            color: MuseColors.secondary,
                          ),
                        )
                      : Icon(
                          isDownloaded
                              ? Icons.offline_pin_rounded
                              : Icons.download_for_offline_outlined,
                          color: isDownloaded
                              ? MuseColors.secondary
                              : MuseColors.textSecondary,
                          size: 24,
                        ),
                  tooltip: isDownloaded ? 'Downloaded offline' : 'Download',
                ),
              IconButton(
                onPressed: () => notifier.toggleLikeItem(item),
                icon: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked ? MuseColors.error : MuseColors.textSecondary,
                  size: 26,
                ),
                tooltip: isLiked ? 'Unlike' : 'Like',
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
                        ? MuseColors.secondary
                        : MuseColors.textSecondary,
                    size: 24,
                  ),
                  tooltip: isStationSaved ? 'Saved station' : 'Save station',
                )
              else if (item.isPlayable)
                IconButton(
                  onPressed: () =>
                      showAddToPlaylistSheet(context, item.toTrack()),
                  icon: const Icon(
                    Icons.playlist_add_rounded,
                    color: MuseColors.textSecondary,
                    size: 26,
                  ),
                  tooltip: 'Add to playlist',
                ),
              IconButton(
                onPressed: () =>
                    showTrackActionsSheet(context, ref, track: item.toTrack()),
                icon: const Icon(
                  Icons.more_vert_rounded,
                  color: MuseColors.textSecondary,
                  size: 24,
                ),
                tooltip: 'More options',
              ),
            ],
          ),

          const SizedBox(height: MuseSpacing.xs),

          // Clean metadata badges (never shows Preview, Song, or Infinite Queue)
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: MuseSpacing.sm,
              runSpacing: MuseSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (item.showBadge)
                  SourceBadge(
                    label: item.uiBadgeLabel,
                    accentColor: item.accentColor,
                    compact: true,
                  ),
                if (isDownloaded)
                  const SourceBadge(
                    label: 'Offline',
                    accentColor: MuseColors.secondary,
                    compact: true,
                  ),
                if (item.licenseName != null &&
                    item.licenseName != 'Offline' &&
                    !item.licenseName!.toLowerCase().contains('preview'))
                  SourceBadge(
                    label: item.licenseName!,
                    accentColor: MuseColors.secondary,
                    compact: true,
                  ),
              ],
            ),
          ),

          if (errorMessage != null) ...[
            const SizedBox(height: MuseSpacing.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: MuseSpacing.md,
                vertical: MuseSpacing.sm,
              ),
              decoration: const BoxDecoration(
                color: MuseColors.errorContainer,
                borderRadius: MuseSpacing.borderRadiusMd,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      errorMessage,
                      style: textTheme.bodySmall?.copyWith(
                        color: MuseColors.textPrimary,
                      ),
                    ),
                  ),
                  if (hasNext)
                    TextButton(
                      onPressed: notifier.skipToNext,
                      child: const Text('Skip'),
                    ),
                ],
              ),
            ),
          ],

          if (!item.isLiveStream && !isWide) ...[
            _LiveSyncedLyricPreview(item: item, onTap: onOpenLyrics),
          ],

          const SizedBox(height: MuseSpacing.xs),

          // Isolated Seek Bar
          if (item.isLiveStream)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MuseSpacing.md,
                vertical: MuseSpacing.sm,
              ),
              decoration: const BoxDecoration(
                color: MuseColors.secondaryContainer,
                borderRadius: MuseSpacing.borderRadiusRound,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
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
                    'LIVE RADIO',
                    style: textTheme.labelMedium?.copyWith(
                      color: MuseColors.secondaryLight,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
            )
          else
            const _SeekBarSection(),

          const SizedBox(height: MuseSpacing.xs),

          // Transport Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: notifier.toggleShuffle,
                icon: const Icon(Icons.shuffle_rounded),
                color: shuffleEnabled
                    ? context.musePrimary
                    : MuseColors.textSecondary,
                tooltip: 'Shuffle',
              ),
              IconButton(
                onPressed: hasQueue ? notifier.skipToPrevious : null,
                icon: const Icon(Icons.skip_previous_rounded, size: 34),
                color: MuseColors.textPrimary,
                tooltip: 'Previous',
              ),
              GestureDetector(
                onTap: item.isPlayable && !isLoading
                    ? notifier.togglePlayPause
                    : null,
                child: Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    gradient: item.isPlayable
                        ? context.musePrimaryGradient
                        : null,
                    color: item.isPlayable ? null : MuseColors.surfaceHighlight,
                    shape: BoxShape.circle,
                    boxShadow: item.isPlayable
                        ? [
                            BoxShadow(
                              color: context.musePrimary.withValues(
                                alpha: 0.42,
                              ),
                              blurRadius: 20,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: isLoading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: MuseColors.background,
                            ),
                          )
                        : Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 34,
                            color: item.isPlayable
                                ? MuseColors.background
                                : MuseColors.textTertiary,
                          ),
                  ),
                ),
              ),
              IconButton(
                onPressed: hasNext ? notifier.skipToNext : null,
                icon: const Icon(Icons.skip_next_rounded, size: 34),
                color: MuseColors.textPrimary,
                tooltip: 'Next',
              ),
              IconButton(
                onPressed: notifier.cycleRepeatMode,
                icon: Icon(
                  repeatMode == MuseRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                ),
                color: repeatMode != MuseRepeatMode.off
                    ? context.musePrimary
                    : MuseColors.textSecondary,
                tooltip: repeatMode.label,
              ),
            ],
          ),

          const SizedBox(height: 2),
          Row(
            children: [
              Icon(
                volume == 0
                    ? Icons.volume_off_rounded
                    : Icons.volume_down_rounded,
                size: 16,
                color: MuseColors.textSecondary,
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2.5,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 4.5,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 10,
                    ),
                  ),
                  child: Slider(value: volume, onChanged: notifier.setVolume),
                ),
              ),
              const Icon(
                Icons.volume_up_rounded,
                size: 16,
                color: MuseColors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveSyncedLyricPreview extends ConsumerWidget {
  const _LiveSyncedLyricPreview({required this.item, this.onTap});

  final PlayableItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = LyricsQuery(
      title: item.title,
      artist: item.artist,
      album: item.album,
      duration: item.duration,
      localFilePath: item.localFilePath,
    );
    final outcome = ref.watch(lyricsLookupProvider(query)).value;
    final lines = outcome?.result?.syncedLines ?? const <SyncedLyricLine>[];
    if (lines.isEmpty) return const SizedBox.shrink();

    final position = ref.watch(playerProvider.select((s) => s.position));
    String? currentText;
    for (final line in lines) {
      if (line.timestamp <= position) {
        currentText = line.text;
      } else {
        break;
      }
    }
    currentText ??= lines.first.text;
    if (currentText.trim().isEmpty) return const SizedBox.shrink();

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: MuseSpacing.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.sm + 2,
          vertical: 5,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: MuseSpacing.borderRadiusMd,
        ),
        child: Text(
          currentText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.92),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _SeekBarSection extends ConsumerWidget {
  const _SeekBarSection();

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = (totalSeconds ~/ 60).toString();
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final notifier = ref.read(playerProvider.notifier);
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final activeBackend = ref.watch(
      playerProvider.select((s) => s.activeBackend),
    );
    final isLive = ref.watch(
      playerProvider.select((s) => s.currentItem?.isLiveStream ?? false),
    );

    final canSeek =
        !isLive &&
        duration > Duration.zero &&
        (activeBackend == ActivePlayerBackend.directAudio ||
            activeBackend == ActivePlayerBackend.youtubeEmbedded);

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: duration.inMilliseconds > 0
                ? position.inMilliseconds
                      .clamp(0, duration.inMilliseconds)
                      .toDouble()
                : 0.0,
            max: duration.inMilliseconds > 0
                ? duration.inMilliseconds.toDouble()
                : 1.0,
            onChanged: canSeek
                ? (v) => notifier.seek(Duration(milliseconds: v.round()))
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MuseSpacing.xs),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_formatDuration(position), style: textTheme.labelSmall),
              Text(
                duration > position
                    ? '-${_formatDuration(duration - position)}'
                    : _formatDuration(duration),
                style: textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Hero Artwork & Reused Compliant Song Stage ────────────────────────────

class _MediaDisplayPanel extends StatelessWidget {
  const _MediaDisplayPanel({
    required this.item,
    required this.isPlaying,
    required this.isEmbeddedYoutube,
  });

  final PlayableItem item;
  final bool isPlaying;
  final bool isEmbeddedYoutube;

  @override
  Widget build(BuildContext context) {
    if (isEmbeddedYoutube && item.isYouTube) {
      return _YoutubeSongStage(item: item, isPlaying: isPlaying);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = (constraints.biggest.shortestSide - 12).clamp(
          220.0,
          360.0,
        );
        return Center(
          child: GlassContainer(
            borderRadius: MuseSpacing.borderRadiusXl,
            blurSigma: 14,
            fillAlpha: 0.32,
            glowColor: item.accentColor,
            glowBlur: 32,
            padding: const EdgeInsets.all(MuseSpacing.sm + 2),
            child: MuseArtwork(
              size: size,
              accentColor: item.accentColor,
              imageUrl: item.artworkUrl,
              fallbackIcon: item.fallbackIcon,
              borderRadius: MuseSpacing.borderRadiusLg,
            ),
          ),
        );
      },
    );
  }
}

/// Reuses a single warmed YouTube player controller across track changes via
/// `loadVideoById`, recovering automatically from embed blocks or stalled streams.
class _YoutubeSongStage extends ConsumerStatefulWidget {
  const _YoutubeSongStage({required this.item, required this.isPlaying});

  final PlayableItem item;
  final bool isPlaying;

  @override
  ConsumerState<_YoutubeSongStage> createState() => _YoutubeSongStageState();
}

class _YoutubeSongStageState extends ConsumerState<_YoutubeSongStage>
    with WidgetsBindingObserver {
  yt_iframe.YoutubePlayerController? _ytController;
  StreamSubscription<yt_iframe.YoutubePlayerValue>? _stateSub;
  StreamSubscription<yt_iframe.YoutubeVideoState>? _videoStateSub;
  int _lastSeekRevision = 0;
  bool _fetchedDuration = false;
  bool _handledError = false;
  bool _updatingFromIframe = false;
  bool _appInBackground = false;
  String? _activeVideoId;

  bool get _supportsInlineIframe =>
      kIsWeb || Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastSeekRevision = ref.read(playerProvider).externalSeekRevision;
    _initController();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inBg =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive;
    _appInBackground = inBg;
    if (inBg && ref.read(playerProvider).isPlaying) {
      final controller = _ytController;
      if (controller != null) {
        unawaited(controller.playVideo());
      }
    }
  }

  @override
  void didUpdateWidget(covariant _YoutubeSongStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newVid = widget.item.youtubeVideoId;

    if (_activeVideoId != newVid && newVid != null && newVid.isNotEmpty) {
      _activeVideoId = newVid;
      _fetchedDuration = false;
      _handledError = false;
      final controller = _ytController;
      if (controller != null) {
        unawaited(controller.loadVideoById(videoId: newVid));
      } else {
        _initController();
      }
    }
  }

  void _syncIframePlaybackState(PlaybackStatus status) {
    _updatingFromIframe = true;
    try {
      ref.read(playerProvider.notifier).updateExternalPlayback(status: status);
    } finally {
      _updatingFromIframe = false;
    }
  }

  void _handleStreamError(String videoId, yt_iframe.YoutubeError error) {
    if (_handledError || !mounted) return;
    _handledError = true;
    if (error == yt_iframe.YoutubeError.none) return;
    unawaited(
      ref
          .read(playerProvider.notifier)
          .fallbackCurrentYoutubeTrack(failedVideoId: videoId),
    );
  }

  void _initController() {
    final videoId = widget.item.youtubeVideoId;
    if (!_supportsInlineIframe ||
        Platform.environment.containsKey('FLUTTER_TEST') ||
        videoId == null ||
        videoId.isEmpty) {
      return;
    }

    _activeVideoId = videoId;
    final controller = yt_iframe.YoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: true,
      params: const yt_iframe.YoutubePlayerParams(
        showControls: false,
        showFullscreenButton: false,
        enableCaption: false,
        showVideoAnnotations: false,
        playsInline: true,
        strictRelatedVideos: true,
        privacyEnhancedMode: true,
        pointerEvents: yt_iframe.PointerEvents.none,
        videoStateUpdateInterval: 500,
      ),
    );
    _ytController = controller;
    final initialVolume = (ref.read(playerProvider).volume * 100).round().clamp(
      0,
      100,
    );
    unawaited(controller.setVolume(initialVolume));

    _stateSub = controller.stream.listen((value) {
      if (!mounted) return;
      final notifier = ref.read(playerProvider.notifier);

      if (value.hasError) {
        final failedId = widget.item.youtubeVideoId ?? videoId;
        _handleStreamError(failedId, value.error);
        return;
      }

      if (value.metaData.duration > Duration.zero) {
        notifier.updateExternalPlayback(duration: value.metaData.duration);
      }

      switch (value.playerState) {
        case yt_iframe.PlayerState.playing:
          _handledError = false;
          _syncIframePlaybackState(PlaybackStatus.playing);
          unawaited(
            controller.setVolume(
              (ref.read(playerProvider).volume * 100).round().clamp(0, 100),
            ),
          );
          if (!_fetchedDuration) {
            _fetchedDuration = true;
            unawaited(_syncDurationOnce(controller));
          }
        case yt_iframe.PlayerState.paused:
          if (_appInBackground && ref.read(playerProvider).isPlaying) {
            unawaited(controller.playVideo());
          } else {
            _syncIframePlaybackState(PlaybackStatus.paused);
          }
        case yt_iframe.PlayerState.buffering:
          // Never send pauseVideo() back while WebView is buffering.
          _syncIframePlaybackState(PlaybackStatus.buffering);
        case yt_iframe.PlayerState.cued:
          final curStatus = ref.read(playerProvider).status;
          if (curStatus != PlaybackStatus.paused &&
              curStatus != PlaybackStatus.error) {
            unawaited(controller.playVideo());
          }
        case yt_iframe.PlayerState.ended:
          unawaited(notifier.onExternalPlaybackEnded());
        case yt_iframe.PlayerState.unknown:
        case yt_iframe.PlayerState.unStarted:
          break;
      }
    });

    _videoStateSub = controller.videoStateStream.listen((videoState) {
      if (!mounted) return;
      ref
          .read(playerProvider.notifier)
          .updateExternalPlayback(position: videoState.position);
    });
  }

  Future<void> _syncDurationOnce(
    yt_iframe.YoutubePlayerController controller,
  ) async {
    try {
      final durSeconds = await controller.duration;
      if (mounted && durSeconds > 0) {
        ref
            .read(playerProvider.notifier)
            .updateExternalPlayback(
              duration: Duration(milliseconds: (durSeconds * 1000).round()),
            );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _videoStateSub?.cancel();
    _stateSub?.cancel();
    _ytController?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(
      playerProvider.select((s) => s.isLoadingOrBuffering),
    );

    ref.listen<PlayerState>(playerProvider, (prev, next) {
      final controller = _ytController;
      if (controller == null) return;
      if (prev != null && (prev.volume - next.volume).abs() > 0.001) {
        unawaited(
          controller.setVolume((next.volume * 100).round().clamp(0, 100)),
        );
      }
      if (next.externalSeekRevision != _lastSeekRevision) {
        _lastSeekRevision = next.externalSeekRevision;
        final secs = next.position.inMilliseconds / 1000.0;
        unawaited(controller.seekTo(seconds: secs, allowSeekAhead: true));
      } else if (!_updatingFromIframe && prev?.status != next.status) {
        if (next.status == PlaybackStatus.playing) {
          unawaited(controller.playVideo());
        } else if (next.status == PlaybackStatus.paused) {
          unawaited(controller.pauseVideo());
        }
      }
    });

    if (_ytController == null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final size = (constraints.biggest.shortestSide - 24).clamp(
            220.0,
            340.0,
          );
          return Center(
            child: GlassContainer(
              borderRadius: MuseSpacing.borderRadiusXl,
              blurSigma: 14,
              fillAlpha: 0.36,
              glowColor: widget.item.accentColor,
              padding: const EdgeInsets.all(MuseSpacing.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MuseArtwork(
                    size: size,
                    accentColor: widget.item.accentColor,
                    imageUrl: widget.item.artworkUrl,
                    fallbackIcon: Icons.music_note_rounded,
                    borderRadius: MuseSpacing.borderRadiusLg,
                  ),
                  if (!kIsWeb &&
                      Platform.isWindows &&
                      widget.item.externalUrl != null) ...[
                    const SizedBox(height: MuseSpacing.md),
                    ElevatedButton.icon(
                      onPressed: () {
                        final uri = Uri.tryParse(widget.item.externalUrl!);
                        if (uri != null) {
                          launchUrl(uri, mode: LaunchMode.externalApplication);
                        }
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Open Full Song Stream'),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    }

    // Centered, evenly padded 1:1 album artwork card matching screen size —
    // zero YouTube logo, play/pause chrome, or black letterbox bars.
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = (constraints.biggest.shortestSide - 12).clamp(
          220.0,
          360.0,
        );
        return Center(
          child: GlassContainer(
            borderRadius: MuseSpacing.borderRadiusXl,
            blurSigma: 14,
            fillAlpha: 0.32,
            glowColor: widget.item.accentColor,
            glowBlur: 32,
            padding: const EdgeInsets.all(MuseSpacing.sm + 2),
            child: SizedBox(
              width: size,
              height: size,
              child: ClipRRect(
                borderRadius: MuseSpacing.borderRadiusLg,
                child: yt_iframe.YoutubePlayer(
                  key: const ValueKey('muse_yt_stage'),
                  controller: _ytController!,
                  aspectRatio: 1,
                  backgroundColor: MuseColors.surface,
                  thumbnailQuality: yt_iframe.ThumbnailQuality.standard,
                  controlsBuilder: (context, isFullscreen) {
                    return yt_iframe.YoutubeValueBuilder(
                      controller: _ytController!,
                      buildWhen: (o, n) => o.playerState != n.playerState,
                      builder: (context, value) {
                        final bufferingNow =
                            value.playerState ==
                                yt_iframe.PlayerState.buffering ||
                            value.playerState ==
                                yt_iframe.PlayerState.unStarted ||
                            value.playerState ==
                                yt_iframe.PlayerState.unknown ||
                            isLoading;
                        return GestureDetector(
                          onTap: () => ref
                              .read(playerProvider.notifier)
                              .togglePlayPause(),
                          child: ColoredBox(
                            color: MuseColors.surface,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (widget.item.artworkUrl != null &&
                                    widget.item.artworkUrl!.isNotEmpty)
                                  CachedNetworkImage(
                                    imageUrl: widget.item.artworkUrl!,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 720,
                                    placeholder: (_, _) => MuseArtwork(
                                      size: size,
                                      accentColor: widget.item.accentColor,
                                      fallbackIcon: Icons.music_note_rounded,
                                      borderRadius: BorderRadius.zero,
                                    ),
                                    errorWidget: (_, _, _) => MuseArtwork(
                                      size: size,
                                      accentColor: widget.item.accentColor,
                                      fallbackIcon: Icons.music_note_rounded,
                                      borderRadius: BorderRadius.zero,
                                    ),
                                  )
                                else
                                  MuseArtwork(
                                    size: size,
                                    accentColor: widget.item.accentColor,
                                    fallbackIcon: Icons.music_note_rounded,
                                    borderRadius: BorderRadius.zero,
                                  ),
                                if (bufferingNow)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: LinearProgressIndicator(
                                      minHeight: 3,
                                      backgroundColor: Colors.transparent,
                                      color: context.musePrimaryLight,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ── Inline Synced Lyrics Panel ─────────────────────────────────────────

class _InlineLyricsPanel extends ConsumerStatefulWidget {
  const _InlineLyricsPanel({
    required this.item,
    this.isFullscreen = false,
    this.onToggleFullscreen,
    this.onClose,
  });

  final PlayableItem item;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;
  final VoidCallback? onClose;

  @override
  ConsumerState<_InlineLyricsPanel> createState() => _InlineLyricsPanelState();
}

class _InlineLyricsPanelState extends ConsumerState<_InlineLyricsPanel> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastAutoScrolledIdx = -1;
  String? _lastTrackId;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _maybeScrollToLine(int activeIdx) {
    if (activeIdx < 0 || activeIdx == _lastAutoScrolledIdx) return;
    _lastAutoScrolledIdx = activeIdx;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _lineKeys[activeIdx]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.36,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_lastTrackId != widget.item.id) {
      _lastTrackId = widget.item.id;
      _lastAutoScrolledIdx = -1;
      _lineKeys.clear();
    }

    final query = LyricsQuery(
      title: widget.item.title,
      artist: widget.item.artist,
      album: widget.item.album,
      duration: widget.item.duration,
      localFilePath: widget.item.localFilePath,
    );
    final asyncLyrics = ref.watch(lyricsLookupProvider(query));
    final position = ref.watch(playerProvider.select((s) => s.position));
    final textTheme = Theme.of(context).textTheme;

    return GlassContainer(
      borderRadius: MuseSpacing.borderRadiusXl,
      blurSigma: 18,
      fillAlpha: 0.48,
      padding: const EdgeInsets.all(MuseSpacing.lg),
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

          Widget headerRow(String label) => Row(
            children: [
              Flexible(
                child: SourceBadge(
                  label: label,
                  accentColor: context.museSecondary,
                  compact: true,
                ),
              ),
              if (result.hasSyncedLyrics) ...[
                const SizedBox(width: MuseSpacing.sm),
                Expanded(
                  child: Text(
                    'Tap line to jump',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      color: MuseColors.textTertiary,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              if (widget.onToggleFullscreen != null)
                IconButton(
                  onPressed: widget.onToggleFullscreen,
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  icon: Icon(
                    widget.isFullscreen
                        ? Icons.close_fullscreen_rounded
                        : Icons.open_in_full_rounded,
                    color: MuseColors.textSecondary,
                  ),
                  tooltip: widget.isFullscreen
                      ? 'Exit full screen'
                      : 'Full screen lyrics',
                ),
              if (widget.onClose != null && !widget.isFullscreen)
                IconButton(
                  onPressed: widget.onClose,
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: MuseColors.textSecondary,
                  ),
                  tooltip: 'Close lyrics',
                ),
            ],
          );

          if (result.hasSyncedLyrics) {
            var activeIdx = -1;
            for (int i = 0; i < result.syncedLines.length; i++) {
              if (result.syncedLines[i].timestamp <= position) {
                activeIdx = i;
              }
            }
            _maybeScrollToLine(activeIdx);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                headerRow('Synced · ${result.source.displayName}'),
                const SizedBox(height: MuseSpacing.sm),
                Expanded(
                  child: ListView.builder(
                    controller: _scrollController,
                    itemCount: result.syncedLines.length,
                    itemBuilder: (_, i) {
                      final line = result.syncedLines[i];
                      final active = i == activeIdx;
                      final past = activeIdx >= 0 && i < activeIdx;
                      final lineKey = _lineKeys.putIfAbsent(
                        i,
                        () => GlobalKey(),
                      );
                      return InkWell(
                        key: lineKey,
                        borderRadius: MuseSpacing.borderRadiusMd,
                        onTap: () => ref
                            .read(playerProvider.notifier)
                            .seek(line.timestamp),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.symmetric(
                            horizontal: MuseSpacing.sm,
                            vertical: MuseSpacing.xs + 2,
                          ),
                          decoration: active
                              ? BoxDecoration(
                                  color: context.musePrimary.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: MuseSpacing.borderRadiusMd,
                                  border: Border(
                                    left: BorderSide(
                                      color: context.musePrimary,
                                      width: 3,
                                    ),
                                  ),
                                )
                              : null,
                          child: Text(
                            line.text,
                            style:
                                (widget.isFullscreen
                                        ? textTheme.titleMedium
                                        : textTheme.bodyLarge)
                                    ?.copyWith(
                                      fontSize: active
                                          ? (widget.isFullscreen ? 21 : 17.5)
                                          : (widget.isFullscreen ? 17 : 15),
                                      height: 1.45,
                                      color: active
                                          ? Colors.white
                                          : past
                                          ? Colors.white.withValues(alpha: 0.42)
                                          : Colors.white.withValues(alpha: 0.7),
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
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
              headerRow('Lyrics · ${result.source.displayName}'),
              const SizedBox(height: MuseSpacing.sm),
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

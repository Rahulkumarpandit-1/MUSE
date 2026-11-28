import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import '../../data/models/artist.dart';
import '../../data/models/music_source.dart';
import '../../data/models/track.dart';
import '../../features/artists/presentation/artist_detail_sheet.dart';
import '../../features/downloads/presentation/download_controller.dart';
import '../../features/downloads/presentation/downloads_screen.dart';
import '../../features/player/domain/playback_models.dart';
import '../../features/player/presentation/player_controller.dart';
import '../../features/playlists/presentation/playlist_dialogs.dart';
import 'glass_container.dart';
import 'lyrics_sheet.dart';
import 'muse_artwork.dart';

/// Opens a rich obsidian glass triple-dot (`⋮`) action menu for any track.
Future<void> showTrackActionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required Track track,
  List<Track> queueContext = const [],
}) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) => _TrackActionsSheetBody(
      track: track,
      queueContext: queueContext,
      rootRef: ref,
    ),
  );
}

class _TrackActionsSheetBody extends ConsumerWidget {
  const _TrackActionsSheetBody({
    required this.track,
    required this.queueContext,
    required this.rootRef,
  });

  final Track track;
  final List<Track> queueContext;
  final WidgetRef rootRef;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);
    final dlState = ref.watch(downloadControllerProvider);
    final isLiked = playerState.isLiked(track.id);
    final isDownloaded = dlState.isDownloaded(track.id);
    final item = PlayableItem.fromTrack(track);

    return SafeArea(
      child: GlassContainer(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(MuseSpacing.radiusXl),
        ),
        blurSigma: 24,
        fillAlpha: 0.9,
        padding: const EdgeInsets.fromLTRB(
          MuseSpacing.lg,
          MuseSpacing.md,
          MuseSpacing.lg,
          MuseSpacing.xl,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.24),
                  borderRadius: MuseSpacing.borderRadiusRound,
                ),
              ),
              const SizedBox(height: MuseSpacing.lg),
              Row(
                children: [
                  MuseArtwork(
                    size: 56,
                    accentColor:
                        track.primarySource?.providerType.accentColor ??
                        MuseColors.primary,
                    imageUrl: track.artworkUrl,
                    borderRadius: MuseSpacing.borderRadiusMd,
                  ),
                  const SizedBox(width: MuseSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          style: textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            track.artistName,
                            if (track.albumTitle != null &&
                                track.albumTitle!.isNotEmpty)
                              track.albumTitle!,
                          ].join(' · '),
                          style: textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MuseSpacing.md),
              const Divider(height: 1),
              if (track.isPlayable) ...[
                _ActionTile(
                  icon: Icons.play_arrow_rounded,
                  label: 'Play Now',
                  onTap: () {
                    Navigator.of(context).pop();
                    final q = queueContext
                        .where((t) => t.isPlayable)
                        .map(PlayableItem.fromTrack)
                        .toList();
                    playerNotifier.playItem(
                      item,
                      queue: q.isNotEmpty ? q : null,
                    );
                  },
                ),
                _ActionTile(
                  icon: Icons.playlist_play_rounded,
                  label: 'Play Next',
                  onTap: () {
                    playerNotifier.playNext(item);
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text('Playing "${track.title}" next'),
                        ),
                      );
                  },
                ),
                _ActionTile(
                  icon: Icons.queue_music_rounded,
                  label: 'Add to Queue',
                  onTap: () {
                    playerNotifier.addToQueue(item);
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text('Added "${track.title}" to queue'),
                        ),
                      );
                  },
                ),
              ],
              _ActionTile(
                icon: isLiked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                iconColor: isLiked ? MuseColors.error : null,
                label: isLiked ? 'Remove from Liked Songs' : 'Like Song',
                onTap: () {
                  playerNotifier.toggleLikeTrack(track);
                  Navigator.of(context).pop();
                },
              ),
              _ActionTile(
                icon: Icons.playlist_add_rounded,
                label: 'Add to Playlist',
                onTap: () {
                  Navigator.of(context).pop();
                  showAddToPlaylistSheet(context, track);
                },
              ),
              if (!item.isLiveStream)
                _ActionTile(
                  icon: Icons.person_outline_rounded,
                  label: 'Open Artist Profile · ${track.artistName}',
                  onTap: () {
                    Navigator.of(context).pop();
                    showArtistDetailSheet(
                      context,
                      Artist(
                        id:
                            track.artistId ??
                            'art_${track.artistName.toLowerCase().hashCode}',
                        name: track.artistName,
                        providerType:
                            track.primarySource?.providerType ??
                            MusicProviderType.youtube,
                        providerArtistId: track.artistId ?? track.artistName,
                        genres: track.genres,
                        artworkUrl: track.artworkUrl,
                      ),
                    );
                  },
                ),
              _ActionTile(
                icon: Icons.lyrics_outlined,
                label: 'View Lyrics',
                onTap: () {
                  Navigator.of(context).pop();
                  final localSrc = track.sources
                      .where((s) => s.providerType == MusicProviderType.local)
                      .firstOrNull;
                  showMuseLyricsSheet(
                    context,
                    title: track.title,
                    artist: track.artistName,
                    album: track.albumTitle,
                    duration: track.duration,
                    localFilePath: localSrc?.providerTrackId,
                  );
                },
              ),
              if (!item.isLiveStream && track.isPlayable)
                _ActionTile(
                  icon: isDownloaded
                      ? Icons.offline_pin_rounded
                      : Icons.download_for_offline_outlined,
                  iconColor: isDownloaded ? MuseColors.secondary : null,
                  label: isDownloaded
                      ? 'Saved Offline · Tap to Manage'
                      : 'Download for Offline',
                  onTap: () {
                    Navigator.of(context).pop();
                    triggerTrackDownload(context, rootRef, track);
                  },
                ),
              _ActionTile(
                icon: Icons.share_outlined,
                label: 'Copy Song Title & Artist',
                onTap: () async {
                  await Clipboard.setData(
                    ClipboardData(text: '${track.title} — ${track.artistName}'),
                  );
                  if (context.mounted) {
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text('Song info copied to clipboard.'),
                        ),
                      );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: iconColor ?? MuseColors.textSecondary),
      title: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: MuseSpacing.sm),
      shape: const RoundedRectangleBorder(
        borderRadius: MuseSpacing.borderRadiusMd,
      ),
    );
  }
}

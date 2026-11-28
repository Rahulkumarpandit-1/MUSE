import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/album.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../downloads/presentation/downloads_screen.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';

/// Displays complete album details with full ordered album song list, Play/Shuffle,
/// and persistent Save/Unsave Album actions.
Future<void> showAlbumDetailSheet(BuildContext context, Album album) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _AlbumDetailSheet(album: album),
  );
}

class _AlbumDetailSheet extends ConsumerStatefulWidget {
  const _AlbumDetailSheet({required this.album});

  final Album album;

  @override
  ConsumerState<_AlbumDetailSheet> createState() => _AlbumDetailSheetState();
}

class _AlbumDetailSheetState extends ConsumerState<_AlbumDetailSheet> {
  bool _loading = true;
  List<Track> _tracks = const [];

  @override
  void initState() {
    super.initState();
    _loadTracks();
  }

  Future<void> _loadTracks() async {
    final httpClient = ref.read(museHttpClientProvider);
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    final album = widget.album;
    List<Track> loaded = const [];

    if (config.hasYoutubeKey &&
        !YouTubeProvider.isKeyInCooldown(config.youtubeApiKey)) {
      try {
        final out =
            await YouTubeProvider(
              httpClient: httpClient,
              apiKey: config.youtubeApiKey,
            ).search(
              SearchQuery(
                text: '${album.title} ${album.artistName} full songs',
                entityType: SearchEntityType.tracks,
                limitPerProvider: 15,
              ),
            );
        loaded = out.tracks;
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _loading = false;
      _tracks = loaded;
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final snapshot = ref.watch(libraryControllerProvider).value;
    final isSaved = snapshot?.isAlbumSaved(widget.album.id) ?? false;
    final activeTrackId = ref.watch(
      playerProvider.select((s) => s.currentItem?.id ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final likedIds = ref.watch(playerProvider.select((s) => s.likedIds));
    final playerNotifier = ref.read(playerProvider.notifier);
    final dlState = ref.watch(downloadControllerProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollController) {
        return GlassContainer(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MuseSpacing.radiusXl),
          ),
          enableBlur: false,
          fillAlpha: 0.94,
          borderColor: Colors.white.withValues(alpha: 0.14),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: MuseSpacing.sm),
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.24),
                    borderRadius: MuseSpacing.borderRadiusRound,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(MuseSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        MuseArtwork(
                          size: 72,
                          accentColor: widget.album.providerType.accentColor,
                          imageUrl: widget.album.artworkUrl,
                          fallbackIcon: Icons.album_rounded,
                          borderRadius: MuseSpacing.borderRadiusMd,
                        ),
                        const SizedBox(width: MuseSpacing.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.album.title,
                                style: textTheme.headlineSmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  widget.album.artistName,
                                  if (widget.album.releaseYear != null)
                                    '${widget.album.releaseYear}',
                                  if (_tracks.isNotEmpty)
                                    '${_tracks.length} songs'
                                  else if (widget.album.trackCount != null)
                                    '${widget.album.trackCount} tracks',
                                ].join(' · '),
                                style: textTheme.bodyMedium?.copyWith(
                                  color: MuseColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: MuseSpacing.lg),
                    Wrap(
                      spacing: MuseSpacing.sm,
                      runSpacing: MuseSpacing.sm,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _tracks.any((t) => t.isPlayable)
                              ? () {
                                  final queue = _tracks
                                      .where((t) => t.isPlayable)
                                      .map(PlayableItem.fromTrack)
                                      .toList();
                                  playerNotifier.playQueue(queue);
                                }
                              : null,
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Play Album'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _tracks.any((t) => t.isPlayable)
                              ? () {
                                  final queue =
                                      _tracks
                                          .where((t) => t.isPlayable)
                                          .map(PlayableItem.fromTrack)
                                          .toList()
                                        ..shuffle();
                                  playerNotifier.playQueue(queue);
                                }
                              : null,
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: const Text('Shuffle'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final saved = await ref
                                .read(libraryControllerProvider.notifier)
                                .toggleSaveAlbum(widget.album);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      saved
                                          ? 'Saved "${widget.album.title}" to Library.'
                                          : 'Removed "${widget.album.title}".',
                                    ),
                                  ),
                                );
                            }
                          },
                          icon: Icon(
                            isSaved
                                ? Icons.bookmark_added_rounded
                                : Icons.bookmark_add_outlined,
                            size: 18,
                          ),
                          label: Text(isSaved ? 'Saved' : 'Save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _tracks.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(MuseSpacing.xl),
                          child: Text(
                            'No tracks returned for this album.',
                            style: textTheme.bodySmall,
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        padding: const EdgeInsets.all(MuseSpacing.lg),
                        itemCount: _tracks.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: MuseSpacing.sm),
                        itemBuilder: (context, i) {
                          final track = _tracks[i];
                          return MuseTrackTile(
                            title: track.title,
                            subtitle: track.artistName,
                            accentColor: MuseColors.primary,
                            imageUrl:
                                track.artworkUrl ?? widget.album.artworkUrl,
                            sourceLabel: '',
                            sourceColor: MuseColors.primary,
                            isPlayable: track.isPlayable,
                            isActive: activeTrackId == track.id,
                            isPlaying: isPlaying,
                            isLiked: likedIds.contains(track.id),
                            isDownloaded: dlState.isDownloaded(track.id),
                            downloadProgress: dlState.progressFor(track.id),
                            onDownload: () =>
                                triggerTrackDownload(context, ref, track),
                            duration: track.duration,
                            onTap: () {
                              final queue = _tracks
                                  .where((t) => t.isPlayable)
                                  .map(PlayableItem.fromTrack)
                                  .toList();
                              playerNotifier.playItem(
                                PlayableItem.fromTrack(track),
                                queue: queue,
                              );
                            },
                            onToggleLike: () =>
                                playerNotifier.toggleLikeTrack(track),
                            onAddToPlaylist: () =>
                                showAddToPlaylistSheet(context, track),
                            onViewLyrics: () => showMuseLyricsSheet(
                              context,
                              title: track.title,
                              artist: track.artistName,
                              album: track.albumTitle ?? widget.album.title,
                              duration: track.duration,
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

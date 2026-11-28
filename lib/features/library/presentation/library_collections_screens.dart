import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../../radio/presentation/radio_controller.dart';
import '../../search/presentation/search_providers.dart';
import '../domain/library_models.dart';
import 'library_controller.dart';

/// Shared scaffold for persisted Library collection views (Liked Songs,
/// Saved Albums, Followed Artists, Listening History, Saved Stations).
class _CollectionScaffold extends ConsumerWidget {
  const _CollectionScaffold({
    required this.title,
    required this.emptyIcon,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.isEmpty,
    required this.bodyBuilder,
    this.actions = const [],
  });

  final String title;
  final IconData emptyIcon;
  final String emptyTitle;
  final String emptySubtitle;
  final bool Function(LibrarySnapshot snapshot) isEmpty;
  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    LibrarySnapshot snapshot,
  )
  bodyBuilder;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncSnap = ref.watch(libraryControllerProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(title, style: textTheme.headlineSmall),
        actions: actions,
      ),
      body: asyncSnap.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Text(
            'Failed to load $title: $err',
            style: textTheme.bodySmall,
          ),
        ),
        data: (snapshot) {
          if (isEmpty(snapshot)) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(MuseSpacing.xxl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(emptyIcon, size: 52, color: MuseColors.textTertiary),
                    const SizedBox(height: MuseSpacing.md),
                    Text(emptyTitle, style: textTheme.titleMedium),
                    const SizedBox(height: MuseSpacing.xs),
                    Text(
                      emptySubtitle,
                      style: textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }
          return bodyBuilder(context, ref, snapshot);
        },
      ),
    );
  }
}

void _playTrackList(
  BuildContext context,
  WidgetRef ref,
  Track tapped,
  List<Track> allTracks,
) {
  final playable = allTracks
      .where((t) => t.isPlayable)
      .map(PlayableItem.fromTrack)
      .toList();
  if (!tapped.isPlayable || playable.isEmpty) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '"${tapped.title}" has metadata only — no playable source.',
          ),
        ),
      );
    return;
  }
  ref
      .read(playerProvider.notifier)
      .playItem(PlayableItem.fromTrack(tapped), queue: playable);
}

void _openLyricsForTrack(BuildContext context, Track track) {
  final localSource = track.sources
      .where((s) => s.providerType == MusicProviderType.local)
      .firstOrNull;
  showMuseLyricsSheet(
    context,
    title: track.title,
    artist: track.artistName,
    album: track.albumTitle,
    duration: track.duration,
    localFilePath: localSource?.providerTrackId,
  );
}

// ── Liked Songs ────────────────────────────────────────────────────────────

class LikedTracksScreen extends ConsumerWidget {
  const LikedTracksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);

    return _CollectionScaffold(
      title: 'Liked Songs',
      emptyIcon: Icons.favorite_border_rounded,
      emptyTitle: 'No liked songs yet',
      emptySubtitle:
          'Tap the heart on any track in Home, Search, Library, or Now Playing.',
      isEmpty: (s) => s.likedTracks.isEmpty,
      bodyBuilder: (context, ref, snapshot) {
        final tracks = snapshot.likedTracks.map((e) => e.track).toList();
        return ListView.separated(
          padding: const EdgeInsets.all(MuseSpacing.lg),
          itemCount: tracks.length,
          separatorBuilder: (_, _) => const SizedBox(height: MuseSpacing.sm),
          itemBuilder: (_, i) {
            final track = tracks[i];
            final primary = track.primarySource;
            return MuseTrackTile(
              title: track.title,
              subtitle: [
                track.artistName,
                if (track.albumTitle != null) track.albumTitle!,
              ].join(' · '),
              accentColor:
                  primary?.providerType.accentColor ?? MuseColors.primary,
              imageUrl: track.artworkUrl,
              sourceLabel: primary == null || primary.isPreviewClip
                  ? ''
                  : primary.providerType.uiLabel,
              sourceColor:
                  primary?.providerType.accentColor ?? MuseColors.tertiary,
              isPlayable: track.isPlayable,
              isActive: playerState.currentItem?.id == track.id,
              isPlaying: playerState.isPlaying,
              isLiked: true,
              duration: track.duration,
              onTap: () => _playTrackList(context, ref, track, tracks),
              onToggleLike: () => playerNotifier.toggleLikeTrack(track),
              onAddToPlaylist: () => showAddToPlaylistSheet(context, track),
              onViewLyrics: () => _openLyricsForTrack(context, track),
              onMoreActions: () => showTrackActionsSheet(
                context,
                ref,
                track: track,
                queueContext: tracks,
              ),
            );
          },
        );
      },
    );
  }
}

// ── Saved Albums ───────────────────────────────────────────────────────────

class SavedAlbumsScreen extends ConsumerWidget {
  const SavedAlbumsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;

    return _CollectionScaffold(
      title: 'Saved Albums',
      emptyIcon: Icons.album_outlined,
      emptyTitle: 'No saved albums yet',
      emptySubtitle:
          'Open any album in Search and tap "Save Album" to bookmark it here.',
      isEmpty: (s) => s.savedAlbums.isEmpty,
      bodyBuilder: (context, ref, snapshot) {
        return ListView.separated(
          padding: const EdgeInsets.all(MuseSpacing.lg),
          itemCount: snapshot.savedAlbums.length,
          separatorBuilder: (_, _) => const SizedBox(height: MuseSpacing.sm),
          itemBuilder: (_, i) {
            final album = snapshot.savedAlbums[i].album;
            return Material(
              color: MuseColors.surfaceVariant,
              shape: const RoundedRectangleBorder(
                borderRadius: MuseSpacing.borderRadiusMd,
                side: BorderSide(color: MuseColors.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () {
                  ref
                      .read(searchProvider.notifier)
                      .submitSearch('${album.title} ${album.artistName}');
                  context.go(RoutePaths.search);
                },
                leading: MuseArtwork(
                  size: 48,
                  accentColor: album.providerType.accentColor,
                  imageUrl: album.artworkUrl,
                  fallbackIcon: Icons.album_rounded,
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                title: Text(album.title, style: textTheme.titleSmall),
                subtitle: Text(
                  [
                    album.artistName,
                    if (album.releaseYear != null) '${album.releaseYear}',
                  ].join(' · '),
                  style: textTheme.bodySmall,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SourceBadge(
                      label: album.providerType.displayName,
                      accentColor: album.providerType.accentColor,
                      compact: true,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.bookmark_remove_outlined,
                        color: MuseColors.textSecondary,
                      ),
                      tooltip: 'Remove from Saved Albums',
                      onPressed: () => ref
                          .read(libraryControllerProvider.notifier)
                          .toggleSaveAlbum(album),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ── Followed Artists ───────────────────────────────────────────────────────

class FollowedArtistsScreen extends ConsumerWidget {
  const FollowedArtistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;

    return _CollectionScaffold(
      title: 'Followed Artists',
      emptyIcon: Icons.person_outline_rounded,
      emptyTitle: 'No followed artists yet',
      emptySubtitle:
          'Tap any artist card in Search to follow them and jump to their catalog.',
      isEmpty: (s) => s.followedArtists.isEmpty,
      bodyBuilder: (context, ref, snapshot) {
        return ListView.separated(
          padding: const EdgeInsets.all(MuseSpacing.lg),
          itemCount: snapshot.followedArtists.length,
          separatorBuilder: (_, _) => const SizedBox(height: MuseSpacing.sm),
          itemBuilder: (_, i) {
            final artist = snapshot.followedArtists[i].artist;
            return Material(
              color: MuseColors.surfaceVariant,
              shape: const RoundedRectangleBorder(
                borderRadius: MuseSpacing.borderRadiusMd,
                side: BorderSide(color: MuseColors.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => showArtistDetailSheet(context, artist),
                leading: MuseArtwork(
                  size: 46,
                  accentColor: artist.providerType.accentColor,
                  imageUrl: artist.artworkUrl,
                  monogram: artist.initials,
                  isCircular: true,
                ),
                title: Text(artist.name, style: textTheme.titleSmall),
                subtitle: Text(
                  [
                    if (artist.genres.isNotEmpty) artist.genres.first,
                    if (artist.country != null) artist.country!,
                  ].join(' · '),
                  style: textTheme.bodySmall,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SourceBadge(
                      label: artist.providerType.displayName,
                      accentColor: artist.providerType.accentColor,
                      compact: true,
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.radio_rounded,
                        color: MuseColors.primary,
                      ),
                      tooltip: 'Start Artist Radio',
                      onPressed: () {
                        ref
                            .read(radioControllerProvider.notifier)
                            .startArtistRadio(
                              artist.name,
                              genres: artist.genres,
                              country: artist.country,
                            );
                        context.go(RoutePaths.radio);
                      },
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.person_remove_outlined,
                        color: MuseColors.textSecondary,
                      ),
                      tooltip: 'Unfollow',
                      onPressed: () => ref
                          .read(libraryControllerProvider.notifier)
                          .toggleFollowArtist(artist),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ── Saved Radio Stations ───────────────────────────────────────────────────

class SavedStationsScreen extends ConsumerWidget {
  const SavedStationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;

    return _CollectionScaffold(
      title: 'Saved Radio Stations',
      emptyIcon: Icons.radio_outlined,
      emptyTitle: 'No saved stations yet',
      emptySubtitle:
          'Save internet radio stations from Search or Now Playing for quick access.',
      isEmpty: (s) => s.savedStations.isEmpty,
      bodyBuilder: (context, ref, snapshot) {
        final stations = snapshot.savedStations.map((e) => e.station).toList();
        return ListView.separated(
          padding: const EdgeInsets.all(MuseSpacing.lg),
          itemCount: stations.length,
          separatorBuilder: (_, _) => const SizedBox(height: MuseSpacing.sm),
          itemBuilder: (_, i) {
            final station = stations[i];
            return Material(
              color: MuseColors.surfaceVariant,
              shape: const RoundedRectangleBorder(
                borderRadius: MuseSpacing.borderRadiusMd,
                side: BorderSide(color: MuseColors.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () {
                  final playable = stations
                      .where((s) => s.isPlayable)
                      .map(PlayableItem.fromStation)
                      .toList();
                  ref
                      .read(playerProvider.notifier)
                      .playItem(
                        PlayableItem.fromStation(station),
                        queue: playable,
                      );
                },
                leading: MuseArtwork(
                  size: 46,
                  accentColor: MusicProviderType.radioBrowser.accentColor,
                  imageUrl: station.artworkUrl,
                  fallbackIcon: Icons.radio_rounded,
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                title: Text(station.name, style: textTheme.titleSmall),
                subtitle: Text(
                  [
                    if (station.country != null) station.country!,
                    if (station.language != null) station.language!,
                    if (station.codec != null && station.bitrateKbps != null)
                      '${station.codec} ${station.bitrateKbps} kbps',
                  ].join(' · '),
                  style: textTheme.bodySmall,
                ),
                trailing: IconButton(
                  icon: const Icon(
                    Icons.bookmark_remove_outlined,
                    color: MuseColors.textSecondary,
                  ),
                  tooltip: 'Remove saved station',
                  onPressed: () => ref
                      .read(libraryControllerProvider.notifier)
                      .toggleSaveStation(station),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ── Listening History ──────────────────────────────────────────────────────

class ListeningHistoryScreen extends ConsumerWidget {
  const ListeningHistoryScreen({super.key});

  String _formatPlayedAt(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final history =
        ref.watch(libraryControllerProvider).value?.history ?? const [];

    return _CollectionScaffold(
      title: 'Listening History',
      emptyIcon: Icons.history_rounded,
      emptyTitle: 'No listening history yet',
      emptySubtitle:
          'Played tracks and radio stations are logged automatically in SQLite.',
      isEmpty: (s) => s.history.isEmpty,
      actions: [
        if (history.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear history',
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: MuseColors.surface,
                  title: const Text('Clear Listening History'),
                  content: const Text(
                    'Remove all listening history entries from local SQLite storage?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: MuseColors.error,
                      ),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                await ref
                    .read(libraryControllerProvider.notifier)
                    .clearListeningHistory();
              }
            },
          ),
      ],
      bodyBuilder: (context, ref, snapshot) {
        final tracks = snapshot.history.map((e) => e.track).toList();
        return ListView.separated(
          padding: const EdgeInsets.all(MuseSpacing.lg),
          itemCount: snapshot.history.length,
          separatorBuilder: (_, _) => const SizedBox(height: MuseSpacing.sm),
          itemBuilder: (_, i) {
            final entry = snapshot.history[i];
            final track = entry.track;
            return Material(
              color: MuseColors.surfaceVariant,
              shape: const RoundedRectangleBorder(
                borderRadius: MuseSpacing.borderRadiusMd,
                side: BorderSide(color: MuseColors.borderSubtle),
              ),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                onTap: () => _playTrackList(context, ref, track, tracks),
                leading: MuseArtwork(
                  size: 44,
                  accentColor: entry.sourceProvider.accentColor,
                  imageUrl: track.artworkUrl,
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                title: Text(
                  track.title,
                  style: textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    track.artistName,
                    _formatPlayedAt(entry.playedAt),
                    if (entry.completed) 'Completed',
                    if (entry.skipped) 'Skipped',
                  ].join(' · '),
                  style: textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (entry.sourceProvider != MusicProviderType.youtube)
                      SourceBadge(
                        label: entry.sourceProvider.uiLabel,
                        accentColor: entry.sourceProvider.accentColor,
                        compact: true,
                      ),
                    IconButton(
                      icon: const Icon(
                        Icons.playlist_add_rounded,
                        size: 18,
                        color: MuseColors.textSecondary,
                      ),
                      tooltip: 'Add to playlist',
                      onPressed: () => showAddToPlaylistSheet(context, track),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: MuseColors.textTertiary,
                      ),
                      tooltip: 'Delete entry',
                      onPressed: () => ref
                          .read(libraryControllerProvider.notifier)
                          .deleteHistoryEntry(entry.id),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

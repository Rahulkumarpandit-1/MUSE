import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/storage/local_library_store.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../domain/library_models.dart';
import 'library_controller.dart';

/// Library screen — personal music collection backed by SQLite across
/// Liked Songs, Saved Albums, Followed Artists, Listening History, Saved Radio
/// Stations, Custom Playlists, and Local Music.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  Future<void> _importFiles(BuildContext context, WidgetRef ref) async {
    final added = await ref
        .read(localLibraryProvider.notifier)
        .importAudioFiles();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            added > 0
                ? 'Imported $added local track(s).'
                : 'No new local audio files imported.',
          ),
        ),
      );
  }

  Future<void> _scanFolder(BuildContext context, WidgetRef ref) async {
    final result = await ref.read(localLibraryProvider.notifier).scanFolder();
    if (!context.mounted || result == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            result == -1
                ? 'Direct folder path unavailable via Android picker; use "Import Files" to select tracks.'
                : result > 0
                ? 'Scanned folder and added $result track(s).'
                : 'No new supported audio files found in folder.',
          ),
        ),
      );
  }

  void _playLocalTrack(
    WidgetRef ref,
    LocalTrackRecord record,
    List<LocalTrackRecord> allRecords,
  ) {
    final queue = allRecords.map(PlayableItem.fromLocalRecord).toList();
    ref
        .read(playerProvider.notifier)
        .playItem(PlayableItem.fromLocalRecord(record), queue: queue);
  }

  Future<void> _createPlaylistAndOpen(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final created = await showCreatePlaylistDialog(context, ref);
    if (created != null && context.mounted) {
      context.push(RoutePaths.libraryPlaylist(created.id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final localTracksAsync = ref.watch(localLibraryProvider);
    final localTracks = localTracksAsync.value ?? const <LocalTrackRecord>[];
    final snapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
    final downloadState = ref.watch(downloadControllerProvider);
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);

    final likedCount = snapshot.likedTracks.isNotEmpty
        ? snapshot.likedTracks.length
        : playerState.likedIds.length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            toolbarHeight: MuseSpacing.appBarHeight,
            title: Text('Your Library', style: textTheme.headlineMedium),
            actions: [
              IconButton(
                icon: const Icon(Icons.playlist_add_rounded),
                tooltip: 'New playlist',
                onPressed: () => _createPlaylistAndOpen(context, ref),
              ),
              IconButton(
                icon: const Icon(Icons.audio_file_outlined),
                tooltip: 'Import local audio files',
                onPressed: () => _importFiles(context, ref),
              ),
              const SizedBox(width: MuseSpacing.sm),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: MuseSpacing.lg),
            sliver: SliverList.list(
              children: [
                const SizedBox(height: MuseSpacing.sm),
                _LibrarySection(
                  icon: Icons.favorite_rounded,
                  label: 'Liked Songs',
                  count: likedCount,
                  color: MuseColors.error,
                  subtitle: likedCount == 0
                      ? 'Tap the heart on any track to save it'
                      : '$likedCount saved track(s) · SQLite persisted',
                  onTap: () => context.push(RoutePaths.libraryLiked),
                ),
                _LibrarySection(
                  icon: Icons.album_rounded,
                  label: 'Saved Albums',
                  count: snapshot.savedAlbums.length,
                  color: MuseColors.secondary,
                  subtitle: snapshot.savedAlbums.isEmpty
                      ? 'Bookmark albums from Search'
                      : '${snapshot.savedAlbums.length} album(s) saved',
                  onTap: () => context.push(RoutePaths.libraryAlbums),
                ),
                _LibrarySection(
                  icon: Icons.person_rounded,
                  label: 'Followed Artists',
                  count: snapshot.followedArtists.length,
                  color: MuseColors.tertiary,
                  subtitle: snapshot.followedArtists.isEmpty
                      ? 'Follow artists from Search or Home'
                      : '${snapshot.followedArtists.length} artist(s) followed',
                  onTap: () => context.push(RoutePaths.libraryArtists),
                ),
                _LibrarySection(
                  icon: Icons.history_rounded,
                  label: 'Listening History',
                  count: snapshot.history.length,
                  color: MuseColors.primary,
                  subtitle: snapshot.history.isEmpty
                      ? 'Played tracks & stations appear here'
                      : '${snapshot.history.length} recent play(s)',
                  onTap: () => context.push(RoutePaths.libraryHistory),
                ),
                _LibrarySection(
                  icon: Icons.radio_rounded,
                  label: 'Saved Radio Stations',
                  count: snapshot.savedStations.length,
                  color: const Color(0xFF6B9AE8),
                  subtitle: snapshot.savedStations.isEmpty
                      ? 'Bookmark stations for 1-tap tuning'
                      : '${snapshot.savedStations.length} station(s) saved',
                  onTap: () => context.push(RoutePaths.libraryStations),
                ),
                _LibrarySection(
                  icon: Icons.download_for_offline_rounded,
                  label: 'Offline Downloads',
                  count: downloadState.records.length,
                  color: MuseColors.secondary,
                  subtitle: downloadState.records.isEmpty
                      ? 'Save direct tracks or import audio for offline play'
                      : '${downloadState.records.length} offline song(s) ready',
                  onTap: () => context.push(RoutePaths.libraryDownloads),
                ),
                _LibrarySection(
                  icon: Icons.folder_rounded,
                  label: 'Local Music',
                  count: localTracks.length,
                  color: MuseColors.secondaryDark,
                  subtitle: 'Imported audio files & folders',
                  onTap: () => _importFiles(context, ref),
                ),
                _LibrarySection(
                  icon: Icons.eco_outlined,
                  label: 'Indie & Creative Commons',
                  count: 0,
                  color: MuseColors.secondary,
                  subtitle: 'Dedicated Jamendo Creative Commons section',
                  onTap: () => context.push(RoutePaths.libraryIndie),
                ),
                const SizedBox(height: MuseSpacing.xl),

                // ── Playlists Section ─────────────────────────────
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: MuseSpacing.sm,
                  runSpacing: MuseSpacing.xs,
                  children: [
                    Text(
                      'Playlists (${snapshot.playlists.length})',
                      style: textTheme.titleLarge,
                    ),
                    TextButton.icon(
                      onPressed: () => _createPlaylistAndOpen(context, ref),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('New Playlist'),
                    ),
                  ],
                ),
                const SizedBox(height: MuseSpacing.sm),
                if (snapshot.playlists.isEmpty)
                  _EmptyPlaylistsHint(
                    onCreate: () => _createPlaylistAndOpen(context, ref),
                  )
                else
                  for (final playlist in snapshot.playlists) ...[
                    _PlaylistRowCard(
                      playlist: playlist,
                      onTap: () =>
                          context.push(RoutePaths.libraryPlaylist(playlist.id)),
                      onRename: () =>
                          showEditPlaylistDialog(context, ref, playlist),
                      onDelete: () => ref
                          .read(libraryControllerProvider.notifier)
                          .deletePlaylist(playlist.id),
                    ),
                    const SizedBox(height: MuseSpacing.sm),
                  ],
                const SizedBox(height: MuseSpacing.xl),

                // ── Local Music Library Section ───────────
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: MuseSpacing.sm,
                  runSpacing: MuseSpacing.xs,
                  children: [
                    Text(
                      'Local Music (${localTracks.length})',
                      style: textTheme.titleLarge,
                    ),
                    TextButton.icon(
                      onPressed: () => _importFiles(context, ref),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Import Files'),
                    ),
                    TextButton.icon(
                      onPressed: () => _scanFolder(context, ref),
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 18,
                      ),
                      label: const Text('Scan Folder'),
                    ),
                  ],
                ),
                const SizedBox(height: MuseSpacing.sm),
                if (localTracks.isEmpty)
                  _EmptyLocalHint(onImport: () => _importFiles(context, ref))
                else
                  for (final record in localTracks) ...[
                    MuseTrackTile(
                      title: record.title,
                      subtitle: [
                        record.artist,
                        if (record.album != null) record.album!,
                        if (record.bitrateKbps != null)
                          '${record.bitrateKbps} kbps',
                      ].join(' · '),
                      accentColor: MuseColors.primary,
                      sourceLabel: 'Local',
                      sourceColor: MuseColors.primary,
                      isPlayable: true,
                      isActive:
                          playerState.currentItem?.id == record.toTrack().id,
                      isPlaying: playerState.isPlaying,
                      isLiked: playerState.isLiked(record.toTrack().id),
                      duration: record.durationMs != null
                          ? Duration(milliseconds: record.durationMs!)
                          : null,
                      onTap: () => _playLocalTrack(ref, record, localTracks),
                      onToggleLike: () =>
                          playerNotifier.toggleLikeTrack(record.toTrack()),
                      onAddToPlaylist: () =>
                          showAddToPlaylistSheet(context, record.toTrack()),
                      onViewLyrics: () => showMuseLyricsSheet(
                        context,
                        title: record.title,
                        artist: record.artist,
                        album: record.album,
                        duration: record.durationMs != null
                            ? Duration(milliseconds: record.durationMs!)
                            : null,
                        localFilePath: record.filePath,
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.sm),
                  ],
                const SizedBox(height: MuseSpacing.huge),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LibrarySection extends StatefulWidget {
  const _LibrarySection({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  State<_LibrarySection> createState() => _LibrarySectionState();
}

class _LibrarySectionState extends State<_LibrarySection> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.only(bottom: MuseSpacing.sm),
          padding: const EdgeInsets.all(MuseSpacing.lg),
          decoration: BoxDecoration(
            color: _hovered
                ? MuseColors.surfaceHighlight
                : MuseColors.surfaceVariant,
            borderRadius: MuseSpacing.borderRadiusMd,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.15),
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                child: Icon(widget.icon, color: widget.color, size: 22),
              ),
              const SizedBox(width: MuseSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.label,
                      style: Theme.of(context).textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.subtitle != null)
                      Text(
                        widget.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              Text(
                '${widget.count}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(width: MuseSpacing.sm),
              const Icon(
                Icons.chevron_right_rounded,
                color: MuseColors.textTertiary,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistRowCard extends StatelessWidget {
  const _PlaylistRowCard({
    required this.playlist,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final MusePlaylist playlist;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: MuseColors.surfaceVariant,
      shape: const RoundedRectangleBorder(
        borderRadius: MuseSpacing.borderRadiusMd,
        side: BorderSide(color: MuseColors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: MuseArtwork(
          size: 46,
          accentColor: MuseColors.primary,
          imageUrl: playlist.coverArtworkUrl,
          fallbackIcon: Icons.queue_music_rounded,
          borderRadius: MuseSpacing.borderRadiusSm,
        ),
        title: Text(
          playlist.name,
          style: textTheme.titleSmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          playlist.description.isNotEmpty
              ? '${playlist.trackCount} track(s) · ${playlist.description}'
              : '${playlist.trackCount} track(s)',
          style: textTheme.bodySmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: PopupMenuButton<String>(
          icon: const Icon(
            Icons.more_vert_rounded,
            color: MuseColors.textSecondary,
          ),
          onSelected: (value) {
            if (value == 'rename') onRename();
            if (value == 'delete') onDelete();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'rename', child: Text('Edit details')),
            PopupMenuItem(value: 'delete', child: Text('Delete playlist')),
          ],
        ),
      ),
    );
  }
}

class _EmptyLocalHint extends StatelessWidget {
  const _EmptyLocalHint({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MuseSpacing.lg),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusMd,
        border: Border.all(color: MuseColors.borderSubtle),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.library_music_outlined,
            color: MuseColors.primary,
            size: 28,
          ),
          const SizedBox(width: MuseSpacing.md),
          Expanded(
            child: Text(
              'Import MP3, FLAC, M4A, OGG, WAV, or Opus files from your device to search and view embedded tags & lyrics.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: MuseSpacing.md),
          OutlinedButton(onPressed: onImport, child: const Text('Import')),
        ],
      ),
    );
  }
}

class _EmptyPlaylistsHint extends StatelessWidget {
  const _EmptyPlaylistsHint({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MuseSpacing.xxl),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusLg,
        border: Border.all(color: MuseColors.borderSubtle, width: 1),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.queue_music_rounded,
            color: MuseColors.textTertiary,
            size: 48,
          ),
          const SizedBox(height: MuseSpacing.md),
          Text(
            'No playlists yet',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(color: MuseColors.textSecondary),
          ),
          const SizedBox(height: MuseSpacing.xs),
          Text(
            'Create custom playlists to organize your favorite songs, radio stations, and local tracks.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.md),
          OutlinedButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Create Playlist'),
          ),
        ],
      ),
    );
  }
}

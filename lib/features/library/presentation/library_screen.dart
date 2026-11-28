import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/storage/local_library_store.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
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
    final activeTrackId = ref.watch(
      playerProvider.select((s) => s.currentItem?.id ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final likedIds = ref.watch(playerProvider.select((s) => s.likedIds));
    final playerNotifier = ref.read(playerProvider.notifier);

    final likedCount = snapshot.likedTracks.isNotEmpty
        ? snapshot.likedTracks.length
        : likedIds.length;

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
                _LibraryDashboardGrid(
                  cards: [
                    _LibraryCardData(
                      icon: Icons.favorite_rounded,
                      label: 'Liked Songs',
                      count: likedCount,
                      color: MuseColors.error,
                      subtitle: likedCount == 0
                          ? 'Save favorites'
                          : '$likedCount saved track(s)',
                      onTap: () => context.push(RoutePaths.libraryLiked),
                    ),
                    _LibraryCardData(
                      icon: Icons.album_rounded,
                      label: 'Saved Albums',
                      count: snapshot.savedAlbums.length,
                      color: MuseColors.secondary,
                      subtitle: snapshot.savedAlbums.isEmpty
                          ? 'Bookmark albums'
                          : '${snapshot.savedAlbums.length} album(s)',
                      onTap: () => context.push(RoutePaths.libraryAlbums),
                    ),
                    _LibraryCardData(
                      icon: Icons.person_rounded,
                      label: 'Followed Artists',
                      count: snapshot.followedArtists.length,
                      color: MuseColors.tertiary,
                      subtitle: snapshot.followedArtists.isEmpty
                          ? 'Follow singers'
                          : '${snapshot.followedArtists.length} artist(s)',
                      onTap: () => context.push(RoutePaths.libraryArtists),
                    ),
                    _LibraryCardData(
                      icon: Icons.history_rounded,
                      label: 'Listening History',
                      count: snapshot.history.length,
                      color: MuseColors.primary,
                      subtitle: snapshot.history.isEmpty
                          ? 'Recent plays'
                          : '${snapshot.history.length} recent play(s)',
                      onTap: () => context.push(RoutePaths.libraryHistory),
                    ),
                    _LibraryCardData(
                      icon: Icons.radio_rounded,
                      label: 'Saved Radio Stations',
                      count: snapshot.savedStations.length,
                      color: const Color(0xFF6B9AE8),
                      subtitle: snapshot.savedStations.isEmpty
                          ? '1-tap stations'
                          : '${snapshot.savedStations.length} station(s)',
                      onTap: () => context.push(RoutePaths.libraryStations),
                    ),
                    _LibraryCardData(
                      icon: Icons.download_for_offline_rounded,
                      label: 'Offline Downloads',
                      count: downloadState.records.length,
                      color: MuseColors.secondary,
                      subtitle: downloadState.records.isEmpty
                          ? 'Save offline tracks'
                          : '${downloadState.records.length} offline song(s)',
                      onTap: () => context.push(RoutePaths.libraryDownloads),
                    ),
                    _LibraryCardData(
                      icon: Icons.folder_rounded,
                      label: 'Local Music',
                      count: localTracks.length,
                      color: MuseColors.secondaryDark,
                      subtitle: localTracks.isEmpty
                          ? 'Import audio files'
                          : '${localTracks.length} local file(s)',
                      onTap: () => _importFiles(context, ref),
                    ),
                    _LibraryCardData(
                      icon: Icons.eco_outlined,
                      label: 'Indie & Creative Commons',
                      count: 0,
                      color: const Color(0xFF7B5CFF),
                      subtitle: 'Free indie catalog',
                      onTap: () => context.push(RoutePaths.libraryIndie),
                    ),
                  ],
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
                      isActive: activeTrackId == record.toTrack().id,
                      isPlaying: isPlaying,
                      isLiked: likedIds.contains(record.toTrack().id),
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
                      onMoreActions: () => showTrackActionsSheet(
                        context,
                        ref,
                        track: record.toTrack(),
                        queueContext: [
                          for (final r in localTracks) r.toTrack(),
                        ],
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

class _LibraryCardData {
  const _LibraryCardData({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final String subtitle;
  final VoidCallback onTap;
}

class _LibraryDashboardGrid extends StatelessWidget {
  const _LibraryDashboardGrid({required this.cards});

  final List<_LibraryCardData> cards;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 880 ? 4 : (width >= 560 ? 3 : 2);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: MuseSpacing.md,
            crossAxisSpacing: MuseSpacing.md,
            childAspectRatio: columns == 2 ? 1.38 : 1.45,
          ),
          itemCount: cards.length,
          itemBuilder: (_, i) => _LibraryGlassCard(data: cards[i]),
        );
      },
    );
  }
}

class _LibraryGlassCard extends StatefulWidget {
  const _LibraryGlassCard({required this.data});

  final _LibraryCardData data;

  @override
  State<_LibraryGlassCard> createState() => _LibraryGlassCardState();
}

class _LibraryGlassCardState extends State<_LibraryGlassCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final data = widget.data;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: data.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(MuseSpacing.md),
          decoration: museGlassCardDecoration(
            hovered: _hovered,
            accentColor: data.color,
            borderRadius: MuseSpacing.borderRadiusLg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: data.color.withValues(alpha: 0.16),
                      borderRadius: MuseSpacing.borderRadiusMd,
                      border: Border.all(
                        color: data.color.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(data.icon, color: data.color, size: 20),
                  ),
                  const Spacer(),
                  if (data.count > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: data.color.withValues(alpha: 0.15),
                        borderRadius: MuseSpacing.borderRadiusRound,
                      ),
                      child: Text(
                        '${data.count}',
                        style: textTheme.labelMedium?.copyWith(
                          color: data.color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  else
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: MuseColors.textTertiary,
                      size: 18,
                    ),
                ],
              ),
              const Spacer(),
              Text(
                data.label,
                style: textTheme.titleSmall?.copyWith(
                  color: MuseColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                data.subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: MuseColors.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
    return Container(
      decoration: museGlassCardDecoration(
        accentColor: MuseColors.primary,
        borderRadius: MuseSpacing.borderRadiusLg,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          onTap: onTap,
          leading: MuseArtwork(
            size: 48,
            accentColor: MuseColors.primary,
            imageUrl: playlist.coverArtworkUrl,
            fallbackIcon: Icons.queue_music_rounded,
            borderRadius: MuseSpacing.borderRadiusMd,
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
      decoration: museGlassCardDecoration(
        accentColor: MuseColors.primary,
        borderRadius: MuseSpacing.borderRadiusLg,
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
      decoration: museGlassCardDecoration(
        accentColor: MuseColors.secondary,
        borderRadius: MuseSpacing.borderRadiusLg,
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

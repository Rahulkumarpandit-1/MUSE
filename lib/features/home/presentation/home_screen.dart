import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/media_card.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../albums/presentation/album_detail_sheet.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../../radio/domain/radio_models.dart';
import '../../radio/presentation/radio_controller.dart';
import '../../settings/presentation/api_keys_dialog.dart';
import '../data/mock_home_data.dart';
import 'home_controller.dart';
import 'home_providers.dart';

/// Home screen — personalized discovery landing page.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final selectedFilter = ref.watch(homeFilterProvider);
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);
    final libSnapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
    final recentRealTracks = libSnapshot.recentUniqueTracks;
    final homeDiscovery = ref.watch(homeDiscoveryProvider);
    final config = ref.watch(museConfigProvider).value ?? const MuseConfig();
    final liveTracks = homeDiscovery.liveTracks;
    final liveArtists = homeDiscovery.liveArtists;
    final liveAlbums = homeDiscovery.liveAlbums;
    final playableLiveTracks = liveTracks.where((t) => t.isPlayable).toList();
    final isLiveHome = ref.read(homeAutoLoadProvider);

    final filteredTracks = selectedFilter == 'All'
        ? MockHomeCatalog.recommendedTracks
        : MockHomeCatalog.recommendedTracks
              .where((t) => t.genre == selectedFilter)
              .toList();

    final filteredMixes = selectedFilter == 'All'
        ? MockHomeCatalog.personalizedMixes
        : MockHomeCatalog.personalizedMixes
              .where((m) => m.genre == selectedFilter)
              .toList();

    void playRealTrack(Track track) {
      final queue = playableLiveTracks.map(PlayableItem.fromTrack).toList();
      final item = PlayableItem.fromTrack(track);
      if (!queue.any((q) => q.id == item.id)) {
        queue.insert(0, item);
      }
      playerNotifier.playItem(item, queue: queue);
    }

    Future<void> playMockLive(MockTrack track) async {
      if (!track.source.isPlayable) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '"${track.title}" has metadata only — no playable source attached.',
              ),
            ),
          );
        return;
      }

      if (!isLiveHome) {
        final queue = filteredTracks.map(PlayableItem.fromMockTrack).toList();
        await playerNotifier.playItem(
          PlayableItem.fromMockTrack(track),
          queue: queue,
        );
        return;
      }

      final resolved = await ref
          .read(homeDiscoveryProvider.notifier)
          .resolveMockTrack(track);
      if (!context.mounted) return;

      if (resolved.station != null) {
        await playerNotifier.playItem(
          PlayableItem.fromStation(resolved.station!),
        );
        return;
      }
      if (resolved.track != null) {
        playRealTrack(resolved.track!);
        return;
      }

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Unable to load stream for "${track.title}". Check internet or import Local Music.',
            ),
          ),
        );
    }

    void handleTrackTap(MockTrack track) {
      playMockLive(track);
    }

    void handleCollectionTap(MockCollectionItem item) {
      if (isLiveHome &&
          playableLiveTracks.isNotEmpty &&
          item.badgeText == 'MIX') {
        final genreMatches = playableLiveTracks
            .where(
              (t) => t.genres.any(
                (g) => g.toLowerCase().contains(item.genre.toLowerCase()),
              ),
            )
            .toList();
        if (genreMatches.isNotEmpty) {
          playRealTrack(genreMatches.first);
          return;
        }
      }

      final linkedTrack = MockHomeCatalog.findTrackById(item.linkedTrackId);
      if (linkedTrack != null) {
        playMockLive(linkedTrack);
        return;
      }
      if (playableLiveTracks.isNotEmpty) {
        playRealTrack(playableLiveTracks.first);
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Selected "${item.title}"')));
    }

    String? artworkForGenre(String genre, int fallbackIndex) {
      for (final track in liveTracks) {
        if (track.artworkUrl != null &&
            track.artworkUrl!.isNotEmpty &&
            track.genres.any(
              (g) => g.toLowerCase().contains(genre.toLowerCase()),
            )) {
          return track.artworkUrl;
        }
      }
      if (fallbackIndex < liveAlbums.length &&
          liveAlbums[fallbackIndex].artworkUrl != null) {
        return liveAlbums[fallbackIndex].artworkUrl;
      }
      final tracksWithArt = liveTracks
          .where((t) => (t.artworkUrl ?? '').isNotEmpty)
          .toList();
      if (tracksWithArt.isNotEmpty) {
        return tracksWithArt[fallbackIndex % tracksWithArt.length].artworkUrl;
      }
      return null;
    }

    final quickPickEntries = playableLiveTracks.isNotEmpty
        ? playableLiveTracks
              .take(6)
              .map(
                (t) => _QuickPickEntry(
                  id: t.id,
                  title: t.title,
                  subtitle: t.artistName,
                  accentColor:
                      t.primarySource?.providerType.accentColor ??
                      MuseColors.primary,
                  imageUrl: t.artworkUrl,
                  fallbackIcon:
                      t.primarySource?.providerType == MusicProviderType.youtube
                      ? Icons.ondemand_video_rounded
                      : Icons.music_note_rounded,
                  onTap: () => playRealTrack(t),
                ),
              )
              .toList()
        : MockHomeCatalog.quickPicks
              .map(
                (item) => _QuickPickEntry(
                  id: item.linkedTrackId ?? item.id,
                  title: item.title,
                  subtitle: item.subtitle,
                  accentColor: item.coverColor,
                  imageUrl: artworkForGenre(
                    item.genre,
                    MockHomeCatalog.quickPicks.indexOf(item),
                  ),
                  fallbackIcon: item.coverIcon,
                  onTap: () => handleCollectionTap(item),
                ),
              )
              .toList();

    return Scaffold(
      backgroundColor: MuseColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWide = width >= MuseSpacing.mediumBreakpoint;
          final horizontalPadding = isWide ? MuseSpacing.xxl : MuseSpacing.lg;
          final cardWidth = isWide ? 172.0 : 154.0;

          return CustomScrollView(
            slivers: [
              // ── Greeting App Bar ─────────────────────────
              SliverAppBar(
                floating: true,
                snap: true,
                backgroundColor: MuseColors.background,
                toolbarHeight: 68,
                titleSpacing: horizontalPadding,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_greeting(), style: textTheme.headlineMedium),
                    Text(
                      AppStrings.appTagline,
                      style: textTheme.bodySmall?.copyWith(
                        color: MuseColors.textTertiary,
                      ),
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.history_rounded),
                    tooltip: 'Listening history',
                    onPressed: () => context.push(RoutePaths.libraryHistory),
                  ),
                  IconButton(
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: 'Settings',
                    onPressed: () => context.go(RoutePaths.settings),
                  ),
                  SizedBox(width: horizontalPadding - MuseSpacing.sm),
                ],
              ),

              // ── Body Sections ────────────────────────────
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                sliver: SliverList.list(
                  children: [
                    const SizedBox(height: MuseSpacing.sm),

                    // ── Discovery Filter Chips ─────────────
                    _FilterChipBar(
                      selectedFilter: selectedFilter,
                      onSelect: (filter) {
                        ref.read(homeFilterProvider.notifier).select(filter);
                        if (ref.read(homeAutoLoadProvider)) {
                          final next = ref.read(homeFilterProvider);
                          ref
                              .read(homeDiscoveryProvider.notifier)
                              .loadForFilter(next);
                        }
                      },
                    ),
                    const SizedBox(height: MuseSpacing.lg),

                    if (!config.hasYoutubeKey &&
                        !ref.watch(homeBannerDismissedProvider)) ...[
                      _YouTubeKeyBanner(
                        onConfigure: () => showApiKeysDialog(context, ref),
                        onDismiss: () => ref
                            .read(homeBannerDismissedProvider.notifier)
                            .dismiss(),
                      ),
                      const SizedBox(height: MuseSpacing.lg),
                    ] else if (homeDiscovery.youtubeWarning != null) ...[
                      _YouTubeWarningBanner(
                        message: homeDiscovery.youtubeWarning!,
                        onFix: () => showApiKeysDialog(context, ref),
                      ),
                      const SizedBox(height: MuseSpacing.lg),
                    ],

                    // ── Quick Picks Grid ───────────────────
                    _QuickPicksGrid(
                      entries: quickPickEntries,
                      availableWidth: width - (horizontalPadding * 2),
                      activeTrackId: playerState.currentItem?.id ?? '',
                    ),
                    const SizedBox(height: MuseSpacing.xxl),

                    // ── Recently Played ────────────────────
                    MuseSectionHeader(
                      title: 'Recently Played',
                      subtitle: recentRealTracks.isNotEmpty
                          ? 'Saved listening history across sessions'
                          : 'Jump back into recent sessions',
                      actionLabel: recentRealTracks.isNotEmpty
                          ? 'History'
                          : 'Library',
                      onAction: () => context.go(
                        recentRealTracks.isNotEmpty
                            ? RoutePaths.libraryHistory
                            : RoutePaths.library_,
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.md),
                    if (recentRealTracks.isNotEmpty)
                      _HorizontalMediaStrip(
                        height: cardWidth + 88,
                        itemCount: recentRealTracks.length,
                        itemBuilder: (i) {
                          final track = recentRealTracks[i];
                          final primary = track.primarySource;
                          return MuseMediaCard(
                            width: cardWidth,
                            title: track.title,
                            subtitle: track.artistName,
                            accentColor:
                                primary?.providerType.accentColor ??
                                MuseColors.primary,
                            imageUrl: track.artworkUrl,
                            sourceLabel:
                                primary?.providerType.displayName ?? 'History',
                            sourceColor:
                                primary?.providerType.accentColor ??
                                MuseColors.primary,
                            onTap: () {
                              final queue = recentRealTracks
                                  .where((t) => t.isPlayable)
                                  .map(PlayableItem.fromTrack)
                                  .toList();
                              playerNotifier.playItem(
                                PlayableItem.fromTrack(track),
                                queue: queue,
                              );
                            },
                          );
                        },
                      )
                    else
                      _HorizontalMediaStrip(
                        height: cardWidth + 88,
                        itemCount: MockHomeCatalog.recentlyPlayed.length,
                        itemBuilder: (i) {
                          final item = MockHomeCatalog.recentlyPlayed[i];
                          return MuseMediaCard(
                            width: cardWidth,
                            title: item.title,
                            subtitle: item.subtitle,
                            accentColor: item.coverColor,
                            imageUrl: artworkForGenre(item.genre, i),
                            fallbackIcon: item.coverIcon,
                            sourceLabel: item.source.label,
                            sourceColor: item.source.accentColor,
                            onTap: () => handleCollectionTap(item),
                          );
                        },
                      ),
                    const SizedBox(height: MuseSpacing.xxl),

                    // ── Personalized Mixes ─────────────────
                    MuseSectionHeader(
                      title: 'Personalized Mixes',
                      subtitle: selectedFilter == 'All'
                          ? 'Curated for your listening mood'
                          : 'Filtered by $selectedFilter',
                      actionLabel: selectedFilter == 'All' ? null : 'Reset',
                      onAction: selectedFilter == 'All'
                          ? null
                          : () => ref.read(homeFilterProvider.notifier).reset(),
                    ),
                    const SizedBox(height: MuseSpacing.md),
                    if (filteredMixes.isEmpty)
                      _EmptyFilterNotice(
                        filter: selectedFilter,
                        onReset: () =>
                            ref.read(homeFilterProvider.notifier).reset(),
                      )
                    else
                      _HorizontalMediaStrip(
                        height: cardWidth + 88,
                        itemCount: filteredMixes.length,
                        itemBuilder: (i) {
                          final mix = filteredMixes[i];
                          return MuseMediaCard(
                            width: cardWidth,
                            title: mix.title,
                            subtitle: mix.subtitle,
                            accentColor: mix.coverColor,
                            imageUrl: artworkForGenre(mix.genre, i + 2),
                            fallbackIcon: mix.coverIcon,
                            badgeLabel: mix.badgeText,
                            sourceLabel: mix.source.label,
                            sourceColor: mix.source.accentColor,
                            onTap: () => handleCollectionTap(mix),
                          );
                        },
                      ),
                    const SizedBox(height: MuseSpacing.xxl),

                    // ── Recommended Tracks ─────────────────
                    MuseSectionHeader(
                      title: 'Recommended Tracks',
                      subtitle: liveTracks.isNotEmpty
                          ? 'Global English Pop & R&B singers · ${config.hasYoutubeKey ? "Full YouTube + 30s Previews" : "Apple iTunes Charts & 30s Previews"}'
                          : 'Global English Pop & R&B highlights',
                      actionLabel: selectedFilter == 'All'
                          ? 'Search'
                          : 'Show all',
                      onAction: selectedFilter == 'All'
                          ? () => context.go(RoutePaths.search)
                          : () => ref.read(homeFilterProvider.notifier).reset(),
                    ),
                    const SizedBox(height: MuseSpacing.md),
                    if (liveTracks.isNotEmpty)
                      _LiveTracksSection(
                        tracks: liveTracks.take(8).toList(),
                        isWide: isWide,
                        playerState: playerState,
                        onTap: (track) {
                          final queue = liveTracks
                              .where((t) => t.isPlayable)
                              .map(PlayableItem.fromTrack)
                              .toList();
                          playerNotifier.playItem(
                            PlayableItem.fromTrack(track),
                            queue: queue,
                          );
                        },
                        onToggleLike: playerNotifier.toggleLikeTrack,
                        onAddToPlaylist: (track) =>
                            showAddToPlaylistSheet(context, track),
                        onViewLyrics: (track) => showMuseLyricsSheet(
                          context,
                          title: track.title,
                          artist: track.artistName,
                          album: track.albumTitle,
                          duration: track.duration,
                        ),
                      )
                    else
                      _RecommendedTracksSection(
                        tracks: filteredTracks,
                        isWide: isWide,
                        playerState: playerState,
                        onTap: handleTrackTap,
                        onToggleLike: (track) => playerNotifier.toggleLikeTrack(
                          PlayableItem.fromMockTrack(track).toTrack(),
                        ),
                        onAddToPlaylist: (track) => showAddToPlaylistSheet(
                          context,
                          PlayableItem.fromMockTrack(track).toTrack(),
                        ),
                        onViewLyrics: (track) => showMuseLyricsSheet(
                          context,
                          title: track.title,
                          artist: track.artist,
                          album: track.album,
                          duration: track.duration,
                          localFilePath: track.localFilePath,
                        ),
                      ),
                    const SizedBox(height: MuseSpacing.xxl),

                    // ── Popular Artists ────────────────────
                    MuseSectionHeader(
                      title: 'Popular Artists',
                      subtitle: 'Global English Pop & R&B singers',
                      actionLabel: 'Radio',
                      onAction: () => context.go(RoutePaths.radio),
                    ),
                    const SizedBox(height: MuseSpacing.md),
                    if (liveArtists.isNotEmpty)
                      _HorizontalMediaStrip(
                        height: cardWidth + 64,
                        itemCount: liveArtists.length,
                        itemBuilder: (i) {
                          final artist = liveArtists[i];
                          return MuseMediaCard(
                            width: cardWidth,
                            title: artist.name,
                            subtitle: artist.providerType.displayName,
                            accentColor: artist.providerType.accentColor,
                            imageUrl: artist.artworkUrl,
                            monogram: artist.initials,
                            isCircular: true,
                            onTap: () => showArtistDetailSheet(context, artist),
                          );
                        },
                      )
                    else
                      _HorizontalMediaStrip(
                        height: cardWidth + 64,
                        itemCount: MockHomeCatalog.popularArtists.length,
                        itemBuilder: (i) {
                          final artist = MockHomeCatalog.popularArtists[i];
                          return MuseMediaCard(
                            width: cardWidth,
                            title: artist.name,
                            subtitle: '${artist.genre} · ${artist.country}',
                            accentColor: artist.accentColor,
                            monogram: artist.initials,
                            isCircular: true,
                            onTap: () => showArtistDetailSheet(
                              context,
                              Artist(
                                id: artist.id,
                                name: artist.name,
                                providerType: MusicProviderType.deezer,
                                providerArtistId: artist.id,
                                genres: [artist.genre],
                                country: artist.country,
                              ),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: MuseSpacing.xxl),

                    // ── New Discoveries ────────────────────
                    MuseSectionHeader(
                      title: 'New Discoveries',
                      subtitle: liveAlbums.isNotEmpty
                          ? 'Trending global English albums & releases'
                          : 'Fresh releases across global charts',
                    ),
                    const SizedBox(height: MuseSpacing.md),
                    if (liveAlbums.isNotEmpty)
                      _HorizontalMediaStrip(
                        height: cardWidth + 88,
                        itemCount: liveAlbums.length,
                        itemBuilder: (i) {
                          final album = liveAlbums[i];
                          return MuseMediaCard(
                            width: cardWidth,
                            title: album.title,
                            subtitle: album.artistName,
                            accentColor: album.providerType.accentColor,
                            imageUrl: album.artworkUrl,
                            fallbackIcon: Icons.album_rounded,
                            badgeLabel: 'ALBUM',
                            sourceLabel: album.providerType.displayName,
                            sourceColor: album.providerType.accentColor,
                            onTap: () => showAlbumDetailSheet(context, album),
                          );
                        },
                      )
                    else
                      _HorizontalMediaStrip(
                        height: cardWidth + 88,
                        itemCount: MockHomeCatalog.newDiscoveries.length,
                        itemBuilder: (i) {
                          final release = MockHomeCatalog.newDiscoveries[i];
                          return MuseMediaCard(
                            width: cardWidth,
                            title: release.title,
                            subtitle: release.subtitle,
                            accentColor: release.coverColor,
                            imageUrl: artworkForGenre(release.genre, i + 4),
                            fallbackIcon: release.coverIcon,
                            badgeLabel: release.badgeText,
                            sourceLabel: release.source.label,
                            sourceColor: release.source.accentColor,
                            onTap: () => handleCollectionTap(release),
                          );
                        },
                      ),
                    const SizedBox(height: MuseSpacing.xxl),

                    // ── Genre Collections ──────────────────
                    const MuseSectionHeader(
                      title: 'Genre Collections',
                      subtitle: 'Tap a genre to filter Home recommendations',
                    ),
                    const SizedBox(height: MuseSpacing.md),
                    _GenreCollectionsGrid(
                      availableWidth: width - (horizontalPadding * 2),
                      selectedFilter: selectedFilter,
                      onSelectGenre: (genreName) {
                        if (MockHomeCatalog.discoveryFilters.contains(
                          genreName,
                        )) {
                          ref
                              .read(homeFilterProvider.notifier)
                              .select(genreName);
                        } else {
                          ref
                              .read(radioControllerProvider.notifier)
                              .loadFacetMix(
                                mode: RadioMode.genre,
                                facet: genreName,
                              );
                          context.go(RoutePaths.radio);
                        }
                      },
                    ),
                    const SizedBox(height: MuseSpacing.lg),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => context.push(RoutePaths.libraryIndie),
                        icon: const Icon(Icons.eco_outlined, size: 18),
                        label: const Text(
                          'Browse Creative Commons & Indie (Jamendo)',
                        ),
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.xxxl),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }
}

// ── Filter Chip Bar ────────────────────────────────────────────────────

class _FilterChipBar extends StatelessWidget {
  const _FilterChipBar({required this.selectedFilter, required this.onSelect});

  final String selectedFilter;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: MockHomeCatalog.discoveryFilters.length,
        separatorBuilder: (_, _) => const SizedBox(width: MuseSpacing.sm),
        itemBuilder: (context, index) {
          final filter = MockHomeCatalog.discoveryFilters[index];
          final selected = filter == selectedFilter;

          return ChoiceChip(
            label: Text(filter),
            selected: selected,
            onSelected: (_) => onSelect(filter),
            selectedColor: MuseColors.primaryContainer,
            backgroundColor: MuseColors.surfaceVariant,
            side: BorderSide(
              color: selected ? MuseColors.primary : MuseColors.borderSubtle,
            ),
            labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected
                  ? MuseColors.primaryLight
                  : MuseColors.textSecondary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
            showCheckmark: false,
            shape: const RoundedRectangleBorder(
              borderRadius: MuseSpacing.borderRadiusRound,
            ),
          );
        },
      ),
    );
  }
}

// ── Quick Picks Compact Grid ───────────────────────────────────────────

@immutable
class _QuickPickEntry {
  const _QuickPickEntry({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.fallbackIcon,
    required this.onTap,
    this.imageUrl,
  });

  final String id;
  final String title;
  final String subtitle;
  final Color accentColor;
  final String? imageUrl;
  final IconData fallbackIcon;
  final VoidCallback onTap;
}

class _QuickPicksGrid extends StatelessWidget {
  const _QuickPicksGrid({
    required this.entries,
    required this.availableWidth,
    required this.activeTrackId,
  });

  final List<_QuickPickEntry> entries;
  final double availableWidth;
  final String activeTrackId;

  @override
  Widget build(BuildContext context) {
    final crossAxisCount = availableWidth >= 900
        ? 3
        : availableWidth >= 420
        ? 2
        : 1;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: MuseSpacing.sm,
        crossAxisSpacing: MuseSpacing.sm,
        mainAxisExtent: 62,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return _QuickPickTile(
          entry: entry,
          isActive: entry.id == activeTrackId,
        );
      },
    );
  }
}

class _QuickPickTile extends StatefulWidget {
  const _QuickPickTile({required this.entry, required this.isActive});

  final _QuickPickEntry entry;
  final bool isActive;

  @override
  State<_QuickPickTile> createState() => _QuickPickTileState();
}

class _QuickPickTileState extends State<_QuickPickTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.entry.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: widget.isActive
                ? MuseColors.primaryContainer.withValues(alpha: 0.5)
                : _hovered
                ? MuseColors.surfaceElevated
                : MuseColors.surfaceVariant,
            borderRadius: MuseSpacing.borderRadiusMd,
            border: Border.all(
              color: widget.isActive
                  ? MuseColors.primary.withValues(alpha: 0.5)
                  : MuseColors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              MuseArtwork(
                size: 60,
                accentColor: widget.entry.accentColor,
                imageUrl: widget.entry.imageUrl,
                fallbackIcon: widget.entry.fallbackIcon,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(MuseSpacing.radiusMd),
                  bottomLeft: Radius.circular(MuseSpacing.radiusMd),
                ),
              ),
              const SizedBox(width: MuseSpacing.md),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.entry.title,
                      style: textTheme.titleSmall?.copyWith(
                        color: widget.isActive
                            ? MuseColors.primaryLight
                            : MuseColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      widget.entry.subtitle,
                      style: textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (_hovered || widget.isActive)
                Padding(
                  padding: const EdgeInsets.only(right: MuseSpacing.md),
                  child: Icon(
                    Icons.play_circle_filled_rounded,
                    color: widget.isActive
                        ? MuseColors.primary
                        : MuseColors.textSecondary,
                    size: 24,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Horizontal Strip Wrapper ───────────────────────────────────────────

class _HorizontalMediaStrip extends StatelessWidget {
  const _HorizontalMediaStrip({
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double height;
  final int itemCount;
  final Widget Function(int index) itemBuilder;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(width: MuseSpacing.md),
        itemBuilder: (_, i) => itemBuilder(i),
      ),
    );
  }
}

// ── Recommended Tracks Section ─────────────────────────────────────────

class _ResponsiveTrackLayout extends StatelessWidget {
  const _ResponsiveTrackLayout({
    required this.isWide,
    required this.itemCount,
    required this.itemBuilder,
  });

  final bool isWide;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    if (isWide) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: MuseSpacing.sm,
          crossAxisSpacing: MuseSpacing.md,
          mainAxisExtent: 72,
        ),
        itemCount: itemCount,
        itemBuilder: itemBuilder,
      );
    }

    return Column(
      children: [
        for (int i = 0; i < itemCount; i++) ...[
          itemBuilder(context, i),
          if (i < itemCount - 1) const SizedBox(height: MuseSpacing.sm),
        ],
      ],
    );
  }
}

class _LiveTracksSection extends StatelessWidget {
  const _LiveTracksSection({
    required this.tracks,
    required this.isWide,
    required this.playerState,
    required this.onTap,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
  });

  final List<Track> tracks;
  final bool isWide;
  final PlayerState playerState;
  final ValueChanged<Track> onTap;
  final ValueChanged<Track> onToggleLike;
  final ValueChanged<Track> onAddToPlaylist;
  final ValueChanged<Track> onViewLyrics;

  @override
  Widget build(BuildContext context) {
    return _ResponsiveTrackLayout(
      isWide: isWide,
      itemCount: tracks.length,
      itemBuilder: (context, index) {
        final track = tracks[index];
        final primary = track.primarySource;
        final accentColor =
            primary?.providerType.accentColor ?? MuseColors.primary;
        final sourceLabel = primary == null
            ? 'Audio'
            : primary.isPreviewClip
            ? '30s Preview'
            : primary.providerType.displayName;
        final genreSuffix = track.genres.isNotEmpty
            ? ' · ${track.genres.first}'
            : '';

        return MuseTrackTile(
          title: track.title,
          subtitle: '${track.artistName}$genreSuffix',
          accentColor: accentColor,
          imageUrl: track.artworkUrl,
          sourceLabel: sourceLabel,
          sourceColor: accentColor,
          isPlayable: track.isPlayable,
          isActive: playerState.currentItem?.id == track.id,
          isPlaying: playerState.isPlaying,
          isLiked: playerState.isLiked(track.id),
          duration: track.duration,
          onTap: () => onTap(track),
          onToggleLike: () => onToggleLike(track),
          onAddToPlaylist: () => onAddToPlaylist(track),
          onViewLyrics: () => onViewLyrics(track),
        );
      },
    );
  }
}

class _RecommendedTracksSection extends StatelessWidget {
  const _RecommendedTracksSection({
    required this.tracks,
    required this.isWide,
    required this.playerState,
    required this.onTap,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
  });

  final List<MockTrack> tracks;
  final bool isWide;
  final PlayerState playerState;
  final ValueChanged<MockTrack> onTap;
  final ValueChanged<MockTrack> onToggleLike;
  final ValueChanged<MockTrack> onAddToPlaylist;
  final ValueChanged<MockTrack> onViewLyrics;

  @override
  Widget build(BuildContext context) {
    return _ResponsiveTrackLayout(
      isWide: isWide,
      itemCount: tracks.length,
      itemBuilder: (context, index) => _buildTile(context, tracks[index]),
    );
  }

  Widget _buildTile(BuildContext context, MockTrack track) {
    return MuseTrackTile(
      title: track.title,
      subtitle: '${track.artist} · ${track.genre} · ${track.language}',
      accentColor: track.coverColor,
      fallbackIcon: track.coverIcon,
      sourceLabel: track.source.label,
      sourceColor: track.source.accentColor,
      isPlayable: track.source.isPlayable,
      isActive: playerState.currentItem?.id == track.id,
      isPlaying: playerState.isPlaying,
      isLiked: playerState.isLiked(track.id),
      duration: track.duration,
      onTap: () => onTap(track),
      onToggleLike: () => onToggleLike(track),
      onAddToPlaylist: () => onAddToPlaylist(track),
      onViewLyrics: () => onViewLyrics(track),
    );
  }
}

// ── Genre Collections Grid ─────────────────────────────────────────────

class _GenreCollectionsGrid extends StatelessWidget {
  const _GenreCollectionsGrid({
    required this.availableWidth,
    required this.selectedFilter,
    required this.onSelectGenre,
  });

  final double availableWidth;
  final String selectedFilter;
  final ValueChanged<String> onSelectGenre;

  @override
  Widget build(BuildContext context) {
    final crossAxisCount = availableWidth >= 820
        ? 3
        : availableWidth >= 420
        ? 2
        : 1;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: MuseSpacing.md,
        crossAxisSpacing: MuseSpacing.md,
        mainAxisExtent: 82,
      ),
      itemCount: MockHomeCatalog.genres.length,
      itemBuilder: (context, index) {
        final genre = MockHomeCatalog.genres[index];
        return _GenreCollectionCard(
          genre: genre,
          selected: selectedFilter == genre.name,
          onTap: () => onSelectGenre(genre.name),
        );
      },
    );
  }
}

class _GenreCollectionCard extends StatefulWidget {
  const _GenreCollectionCard({
    required this.genre,
    required this.selected,
    required this.onTap,
  });

  final MockGenre genre;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_GenreCollectionCard> createState() => _GenreCollectionCardState();
}

class _GenreCollectionCardState extends State<_GenreCollectionCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.lg,
            vertical: MuseSpacing.md,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                widget.genre.accentColor.withValues(
                  alpha: _hovered || widget.selected ? 0.55 : 0.35,
                ),
                MuseColors.surfaceVariant,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: MuseSpacing.borderRadiusMd,
            border: Border.all(
              color: widget.selected
                  ? MuseColors.primary
                  : _hovered
                  ? MuseColors.border
                  : MuseColors.borderSubtle,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: widget.genre.accentColor.withValues(alpha: 0.45),
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                child: Icon(widget.genre.icon, color: Colors.white, size: 20),
              ),
              const SizedBox(width: MuseSpacing.md),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.genre.name,
                      style: textTheme.titleSmall?.copyWith(
                        color: MuseColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.genre.subtitle,
                      style: textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFilterNotice extends StatelessWidget {
  const _EmptyFilterNotice({required this.filter, required this.onReset});

  final String filter;
  final VoidCallback onReset;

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
          Expanded(
            child: Text(
              'No mixes match "$filter" in this preview.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TextButton(onPressed: onReset, child: const Text('Show all')),
        ],
      ),
    );
  }
}

class _YouTubeKeyBanner extends StatelessWidget {
  const _YouTubeKeyBanner({required this.onConfigure, required this.onDismiss});

  final VoidCallback onConfigure;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final ytColor = MusicProviderType.youtube.accentColor;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        MuseSpacing.md,
        MuseSpacing.sm + 2,
        MuseSpacing.xs,
        MuseSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusMd,
        border: Border.all(color: ytColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: ytColor.withValues(alpha: 0.16),
              borderRadius: MuseSpacing.borderRadiusSm,
            ),
            child: Icon(Icons.ondemand_video_rounded, size: 20, color: ytColor),
          ),
          const SizedBox(width: MuseSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Optional: Unlock full YouTube songs',
                  style: textTheme.labelLarge,
                ),
                Text(
                  'Keyless singers & 30s previews run now. Paste a YouTube key only if you want full music videos.',
                  style: textTheme.bodySmall?.copyWith(
                    color: MuseColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MuseSpacing.xs),
          TextButton(onPressed: onConfigure, child: const Text('Add Key')),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _YouTubeWarningBanner extends StatelessWidget {
  const _YouTubeWarningBanner({required this.message, required this.onFix});

  final String message;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MuseSpacing.md,
        vertical: MuseSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: MuseColors.warningContainer,
        borderRadius: MuseSpacing.borderRadiusMd,
        border: Border.all(color: MuseColors.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 20,
            color: MuseColors.warning,
          ),
          const SizedBox(width: MuseSpacing.sm),
          Expanded(
            child: Text(
              'YouTube API key issue ($message). Check Credentials restrictions in Google Cloud or tap Fix Key.',
              style: textTheme.bodySmall?.copyWith(
                color: MuseColors.textPrimary,
              ),
            ),
          ),
          TextButton(onPressed: onFix, child: const Text('Fix Key')),
        ],
      ),
    );
  }
}

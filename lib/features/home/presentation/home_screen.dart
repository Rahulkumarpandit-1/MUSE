import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/media_card.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../data/mock_home_data.dart';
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

    void handleTrackTap(MockTrack track) {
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
      final queue = filteredTracks.map(PlayableItem.fromMockTrack).toList();
      playerNotifier.playItem(PlayableItem.fromMockTrack(track), queue: queue);
    }

    void handleCollectionTap(MockCollectionItem item) {
      final linkedTrack = MockHomeCatalog.findTrackById(item.linkedTrackId);
      if (linkedTrack != null) {
        handleTrackTap(linkedTrack);
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Selected "${item.title}" (mock preview)')),
        );
    }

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
                      onSelect: (filter) =>
                          ref.read(homeFilterProvider.notifier).select(filter),
                    ),
                    const SizedBox(height: MuseSpacing.xl),

                    // ── Quick Picks Grid ───────────────────
                    _QuickPicksGrid(
                      items: MockHomeCatalog.quickPicks,
                      availableWidth: width - (horizontalPadding * 2),
                      activeTrackId: playerState.currentItem?.id ?? '',
                      onTap: handleCollectionTap,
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
                      subtitle: 'Transparent source & availability preview',
                      actionLabel: selectedFilter == 'All'
                          ? 'Search'
                          : 'Show all',
                      onAction: selectedFilter == 'All'
                          ? () => context.go(RoutePaths.search)
                          : () => ref.read(homeFilterProvider.notifier).reset(),
                    ),
                    const SizedBox(height: MuseSpacing.md),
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
                      subtitle: 'Independent & global creators',
                      actionLabel: 'Radio',
                      onAction: () => context.go(RoutePaths.radio),
                    ),
                    const SizedBox(height: MuseSpacing.md),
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
                              providerType: MusicProviderType.jamendo,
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
                    const MuseSectionHeader(
                      title: 'New Discoveries',
                      subtitle: 'Fresh releases across regions and languages',
                    ),
                    const SizedBox(height: MuseSpacing.md),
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
                          context.go(RoutePaths.radio);
                        }
                      },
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

class _QuickPicksGrid extends StatelessWidget {
  const _QuickPicksGrid({
    required this.items,
    required this.availableWidth,
    required this.activeTrackId,
    required this.onTap,
  });

  final List<MockCollectionItem> items;
  final double availableWidth;
  final String activeTrackId;
  final ValueChanged<MockCollectionItem> onTap;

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
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final isActive = item.linkedTrackId == activeTrackId;

        return _QuickPickTile(
          item: item,
          isActive: isActive,
          onTap: () => onTap(item),
        );
      },
    );
  }
}

class _QuickPickTile extends StatefulWidget {
  const _QuickPickTile({
    required this.item,
    required this.isActive,
    required this.onTap,
  });

  final MockCollectionItem item;
  final bool isActive;
  final VoidCallback onTap;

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
        onTap: widget.onTap,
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
                accentColor: widget.item.coverColor,
                fallbackIcon: widget.item.coverIcon,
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
                      widget.item.title,
                      style: textTheme.titleSmall?.copyWith(
                        color: widget.isActive
                            ? MuseColors.primaryLight
                            : MuseColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      widget.item.subtitle,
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
        itemCount: tracks.length,
        itemBuilder: (_, i) => _buildTile(context, tracks[i]),
      );
    }

    return Column(
      children: [
        for (int i = 0; i < tracks.length; i++) ...[
          _buildTile(context, tracks[i]),
          if (i < tracks.length - 1) const SizedBox(height: MuseSpacing.sm),
        ],
      ],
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
              'No mixes match "$filter" in this mock preview.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TextButton(onPressed: onReset, child: const Text('Show all')),
        ],
      ),
    );
  }
}

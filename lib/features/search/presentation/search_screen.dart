import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/media_card.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../albums/presentation/album_detail_sheet.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import 'search_providers.dart';

/// Unified search screen across configured MUSE providers.
///
/// Phase 3 connects the Search UI to [UnifiedSearchRepository], persisted
/// search history, source/category filters, and error/loading/empty states
/// backed by local sample preview adapters (before Phase 4 live integrations).
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _runQuickQuery(String query, {SearchEntityType? entity}) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    final notifier = ref.read(searchProvider.notifier);
    if (entity != null) {
      notifier.setEntityFilter(entity);
    }
    notifier.submitSearch(query);
  }

  void _handleTrackTap(Track track, List<Track> allTracks) {
    final source = track.primarySource;
    if (source == null || !source.isPlayable) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '"${track.title}" is metadata-only (${source?.providerType.displayName ?? "No source"}) — no playable audio source.',
            ),
          ),
        );
      return;
    }

    final playableQueue = allTracks
        .where((t) => t.isPlayable)
        .map(PlayableItem.fromTrack)
        .toList();
    ref
        .read(playerProvider.notifier)
        .playItem(PlayableItem.fromTrack(track), queue: playableQueue);

    if (source.availability == PlaybackAvailability.embeddedPlayer) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '"${track.title}" uses the official YouTube player (no background audio).',
            ),
          ),
        );
    }
  }

  void _handleStationTap(RadioStation station, List<RadioStation> allStations) {
    if (!station.isPlayable) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('"${station.name}" stream is currently unavailable.'),
          ),
        );
      return;
    }

    final playableQueue = allStations
        .where((s) => s.isPlayable)
        .map(PlayableItem.fromStation)
        .toList();
    ref
        .read(playerProvider.notifier)
        .playItem(PlayableItem.fromStation(station), queue: playableQueue);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(searchProvider);
    final notifier = ref.read(searchProvider.notifier);
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);
    final libSnapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();

    ref.listen<String>(searchProvider.select((s) => s.queryText), (_, next) {
      if (_controller.text != next) {
        _controller.text = next;
        _controller.selection = TextSelection.collapsed(offset: next.length);
      }
    });

    return Scaffold(
      backgroundColor: MuseColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= MuseSpacing.mediumBreakpoint;
          final horizontalPadding = isWide ? MuseSpacing.xxl : MuseSpacing.lg;

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                backgroundColor: MuseColors.background,
                toolbarHeight: 64,
                titleSpacing: horizontalPadding,
                title: Text('Search', style: textTheme.headlineMedium),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                sliver: SliverList.list(
                  children: [
                    // ── Search input ────────────────────────
                    TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      textInputAction: TextInputAction.search,
                      onChanged: notifier.onQueryChanged,
                      onSubmitted: notifier.submitSearch,
                      decoration: InputDecoration(
                        hintText: 'Songs, artists, albums, stations, genres…',
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: MuseColors.textTertiary,
                        ),
                        suffixIcon: state.hasQuery
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded),
                                tooltip: 'Clear search',
                                onPressed: () {
                                  _controller.clear();
                                  notifier.clearSearch();
                                },
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: MuseSpacing.md),

                    // ── Entity & Provider filters ───────────
                    _SearchFilterSection(
                      entityFilter: state.entityFilter,
                      providerFilter: state.providerFilter,
                      onSelectEntity: notifier.setEntityFilter,
                      onSelectProvider: notifier.setProviderFilter,
                    ),
                    const SizedBox(height: MuseSpacing.lg),

                    // ── Main Content State ──────────────────
                    if (!state.hasQuery)
                      _IdleSearchBody(
                        history: state.history,
                        onSelectQuery: (q) => _runQuickQuery(q),
                        onRemoveHistory: notifier.removeHistoryEntry,
                        onClearHistory: notifier.clearHistory,
                        onSelectCategory: (entity, suggestedQuery) {
                          notifier.setEntityFilter(entity);
                          if (suggestedQuery != null) {
                            _runQuickQuery(suggestedQuery, entity: entity);
                          } else {
                            _focusNode.requestFocus();
                          }
                        },
                      )
                    else if (state.isLoading)
                      const _SearchLoadingSkeleton()
                    else if (state.errorMessage != null)
                      _SearchErrorBanner(
                        message: state.errorMessage!,
                        onRetry: () => notifier.submitSearch(state.queryText),
                      )
                    else if (state.results != null)
                      _SearchResultsBody(
                        results: state.results!,
                        isWide: isWide,
                        activeTrackId: playerState.currentItem?.id ?? '',
                        isPlaying: playerState.isPlaying,
                        isLiked: playerState.isLiked,
                        isStationSaved: libSnapshot.isStationSaved,
                        onTrackTap: (track) =>
                            _handleTrackTap(track, state.results!.tracks),
                        onToggleLike: playerNotifier.toggleLikeTrack,
                        onAddToPlaylist: (track) =>
                            showAddToPlaylistSheet(context, track),
                        onViewLyrics: (track) {
                          final localSource = track.sources
                              .where(
                                (s) =>
                                    s.providerType == MusicProviderType.local,
                              )
                              .firstOrNull;
                          showMuseLyricsSheet(
                            context,
                            title: track.title,
                            artist: track.artistName,
                            album: track.albumTitle,
                            duration: track.duration,
                            localFilePath: localSource?.providerTrackId,
                          );
                        },
                        onStationTap: (station) =>
                            _handleStationTap(station, state.results!.stations),
                        onToggleSaveStation: (station) => ref
                            .read(libraryControllerProvider.notifier)
                            .toggleSaveStation(station),
                        onResetFilters: notifier.resetFilters,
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
}

// ── Entity & Source Filter Bars ────────────────────────────────────────

class _SearchFilterSection extends StatelessWidget {
  const _SearchFilterSection({
    required this.entityFilter,
    required this.providerFilter,
    required this.onSelectEntity,
    required this.onSelectProvider,
  });

  final SearchEntityType entityFilter;
  final MusicProviderType? providerFilter;
  final ValueChanged<SearchEntityType> onSelectEntity;
  final ValueChanged<MusicProviderType?> onSelectProvider;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: SearchEntityType.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: MuseSpacing.sm),
            itemBuilder: (context, i) {
              final type = SearchEntityType.values[i];
              final selected = type == entityFilter;
              return ChoiceChip(
                label: Text(type.label),
                selected: selected,
                onSelected: (_) => onSelectEntity(type),
                selectedColor: MuseColors.primaryContainer,
                backgroundColor: MuseColors.surfaceVariant,
                side: BorderSide(
                  color: selected
                      ? MuseColors.primary
                      : MuseColors.borderSubtle,
                ),
                labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected
                      ? MuseColors.primaryLight
                      : MuseColors.textSecondary,
                ),
                showCheckmark: false,
                shape: const RoundedRectangleBorder(
                  borderRadius: MuseSpacing.borderRadiusRound,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: MuseSpacing.sm),
        SizedBox(
          height: 32,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _ProviderChip(
                label: 'All Sources',
                accentColor: MuseColors.textSecondary,
                selected: providerFilter == null,
                onTap: () => onSelectProvider(null),
              ),
              for (final provider in MusicProviderType.values.where(
                (p) =>
                    p != MusicProviderType.jamendo &&
                    p != MusicProviderType.audius,
              )) ...[
                const SizedBox(width: MuseSpacing.sm),
                _ProviderChip(
                  label: provider.displayName,
                  accentColor: provider.accentColor,
                  selected: providerFilter == provider,
                  onTap: () => onSelectProvider(provider),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ProviderChip extends StatelessWidget {
  const _ProviderChip({
    required this.label,
    required this.accentColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color accentColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.md,
          vertical: 5,
        ),
        decoration: BoxDecoration(
          color: selected
              ? accentColor.withValues(alpha: 0.2)
              : MuseColors.surfaceVariant,
          borderRadius: MuseSpacing.borderRadiusRound,
          border: Border.all(
            color: selected ? accentColor : MuseColors.borderSubtle,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: accentColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: selected
                    ? MuseColors.textPrimary
                    : MuseColors.textSecondary,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Idle State: History & Quick Discovery ──────────────────────────────

class _IdleSearchBody extends StatelessWidget {
  const _IdleSearchBody({
    required this.history,
    required this.onSelectQuery,
    required this.onRemoveHistory,
    required this.onClearHistory,
    required this.onSelectCategory,
  });

  final List<String> history;
  final ValueChanged<String> onSelectQuery;
  final ValueChanged<String> onRemoveHistory;
  final VoidCallback onClearHistory;
  final void Function(SearchEntityType entity, String? suggestedQuery)
  onSelectCategory;

  static const _quickTags = [
    'The Weeknd',
    'Dua Lipa',
    'SZA',
    'Billie Eilish',
    'Pop',
    'R&B',
    'Jazz',
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Consumer(
      builder: (context, ref, _) {
        final config =
            ref.watch(museConfigProvider).value ?? const MuseConfig();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (history.isNotEmpty) ...[
              MuseSectionHeader(
                title: 'Recent Searches',
                actionLabel: 'Clear all',
                onAction: onClearHistory,
              ),
              const SizedBox(height: MuseSpacing.md),
              Wrap(
                spacing: MuseSpacing.sm,
                runSpacing: MuseSpacing.sm,
                children: history.map((term) {
                  return InputChip(
                    label: Text(term),
                    avatar: const Icon(
                      Icons.history_rounded,
                      size: 16,
                      color: MuseColors.textTertiary,
                    ),
                    onPressed: () => onSelectQuery(term),
                    onDeleted: () => onRemoveHistory(term),
                    deleteIconColor: MuseColors.textTertiary,
                    backgroundColor: MuseColors.surfaceVariant,
                    side: const BorderSide(color: MuseColors.borderSubtle),
                    labelStyle: textTheme.bodySmall?.copyWith(
                      color: MuseColors.textPrimary,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: MuseSpacing.xxl),
            ],
            Text('Quick Discovery', style: textTheme.titleLarge),
            const SizedBox(height: MuseSpacing.sm),
            Text(
              'Search mainstream singers (Apple iTunes & Deezer), Radio Browser, MusicBrainz artwork, Local music, and press Enter for full YouTube songs${config.hasYoutubeKey ? "" : " (configure key in Settings)"}.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: MuseSpacing.md),
            Wrap(
              spacing: MuseSpacing.sm,
              runSpacing: MuseSpacing.sm,
              children: _quickTags.map((tag) {
                return ActionChip(
                  label: Text(tag),
                  onPressed: () => onSelectQuery(tag),
                  backgroundColor: MuseColors.surfaceVariant,
                  side: const BorderSide(color: MuseColors.borderSubtle),
                  labelStyle: textTheme.labelMedium,
                );
              }).toList(),
            ),
            const SizedBox(height: MuseSpacing.xxl),
            Text('Browse by Category', style: textTheme.titleLarge),
            const SizedBox(height: MuseSpacing.lg),
            _CategoryGrid(onSelectCategory: onSelectCategory),
            const SizedBox(height: MuseSpacing.xl),
            OutlinedButton.icon(
              onPressed: () => context.push(RoutePaths.libraryIndie),
              icon: const Icon(Icons.eco_outlined, size: 18),
              label: const Text(
                'Browse Dedicated Indie & Creative Commons (Jamendo)',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.onSelectCategory});

  final void Function(SearchEntityType entity, String? suggestedQuery)
  onSelectCategory;

  static const _categories = [
    (
      'Tracks',
      Icons.audiotrack_rounded,
      Color(0xFFC06C00),
      SearchEntityType.tracks,
      'Midnight',
    ),
    (
      'Artists',
      Icons.person_rounded,
      Color(0xFF7B4FC9),
      SearchEntityType.artists,
      'Kaito',
    ),
    (
      'Albums',
      Icons.album_rounded,
      Color(0xFF2E7D56),
      SearchEntityType.albums,
      'Nordic',
    ),
    (
      'Stations',
      Icons.radio_rounded,
      Color(0xFF1A5FB4),
      SearchEntityType.stations,
      'Jazz',
    ),
    (
      'Ambient',
      Icons.waves_rounded,
      Color(0xFF2C5364),
      SearchEntityType.all,
      'Ambient',
    ),
    (
      'World Music',
      Icons.public_rounded,
      Color(0xFF6B2D39),
      SearchEntityType.all,
      'Arabic',
    ),
    (
      'Japanese',
      Icons.translate_rounded,
      Color(0xFFB04070),
      SearchEntityType.all,
      'Japanese',
    ),
    (
      'Metadata Archive',
      Icons.info_outline_rounded,
      Color(0xFF475066),
      SearchEntityType.all,
      'Glass',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth > 720
            ? 4
            : constraints.maxWidth > 420
            ? 2
            : 1;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: MuseSpacing.md,
            crossAxisSpacing: MuseSpacing.md,
            mainAxisExtent: 74,
          ),
          itemCount: _categories.length,
          itemBuilder: (context, i) {
            final (label, icon, color, entity, query) = _categories[i];
            return _CategoryCard(
              label: label,
              icon: icon,
              color: color,
              onTap: () => onSelectCategory(entity, query),
            );
          },
        );
      },
    );
  }
}

class _CategoryCard extends StatefulWidget {
  const _CategoryCard({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<_CategoryCard> {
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
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: _hovered
                ? widget.color
                : widget.color.withValues(alpha: 0.72),
            borderRadius: MuseSpacing.borderRadiusMd,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.lg,
            vertical: MuseSpacing.md,
          ),
          child: Row(
            children: [
              Icon(widget.icon, color: Colors.white, size: 26),
              const SizedBox(width: MuseSpacing.md),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Results Body ───────────────────────────────────────────────────────

class _SearchResultsBody extends StatelessWidget {
  const _SearchResultsBody({
    required this.results,
    required this.isWide,
    required this.activeTrackId,
    required this.isPlaying,
    required this.isLiked,
    required this.isStationSaved,
    required this.onTrackTap,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
    required this.onStationTap,
    required this.onToggleSaveStation,
    required this.onResetFilters,
  });

  final UnifiedSearchResults results;
  final bool isWide;
  final String activeTrackId;
  final bool isPlaying;
  final bool Function(String trackId) isLiked;
  final bool Function(String stationId) isStationSaved;
  final ValueChanged<Track> onTrackTap;
  final ValueChanged<Track> onToggleLike;
  final ValueChanged<Track> onAddToPlaylist;
  final ValueChanged<Track> onViewLyrics;
  final ValueChanged<RadioStation> onStationTap;
  final ValueChanged<RadioStation> onToggleSaveStation;
  final VoidCallback onResetFilters;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (results.containsPreviewData) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: MuseSpacing.md,
              vertical: MuseSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: MuseColors.surfaceVariant,
              borderRadius: MuseSpacing.borderRadiusSm,
              border: Border.all(color: MuseColors.borderSubtle),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.science_outlined,
                  size: 16,
                  color: MuseColors.primary,
                ),
                const SizedBox(width: MuseSpacing.sm),
                Expanded(
                  child: Text(
                    'Preview mode: querying local sample adapters (${results.queriedProviders.length} providers). Live APIs connect in Phase 4.',
                    style: textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MuseSpacing.md),
        ],

        // Non-blocking partial failure banner
        if (results.hasFailures) ...[
          Container(
            padding: const EdgeInsets.all(MuseSpacing.md),
            decoration: BoxDecoration(
              color: MuseColors.warningContainer,
              borderRadius: MuseSpacing.borderRadiusMd,
              border: Border.all(
                color: MuseColors.warning.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: MuseColors.warning,
                  size: 20,
                ),
                const SizedBox(width: MuseSpacing.md),
                Expanded(
                  child: Text(
                    'Some sources could not respond: ${results.providerFailures.map((f) => f.providerType.displayName).join(', ')}',
                    style: textTheme.bodySmall?.copyWith(
                      color: MuseColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: MuseSpacing.lg),
        ],

        if (results.isEmpty)
          _EmptySearchState(
            queryText: results.query.text,
            onResetFilters: onResetFilters,
          )
        else ...[
          // ── Tracks ────────────────────────────────────────
          if (results.tracks.isNotEmpty) ...[
            MuseSectionHeader(
              title: 'Tracks',
              subtitle: '${results.tracks.length} matching track(s)',
            ),
            const SizedBox(height: MuseSpacing.md),
            for (int i = 0; i < results.tracks.length; i++) ...[
              _buildTrackRow(context, results.tracks[i]),
              if (i < results.tracks.length - 1)
                const SizedBox(height: MuseSpacing.sm),
            ],
            const SizedBox(height: MuseSpacing.xxl),
          ],

          // ── Stations ──────────────────────────────────────
          if (results.stations.isNotEmpty) ...[
            MuseSectionHeader(
              title: 'Radio Stations',
              subtitle: '${results.stations.length} station(s)',
            ),
            const SizedBox(height: MuseSpacing.md),
            for (int i = 0; i < results.stations.length; i++) ...[
              _StationResultTile(
                station: results.stations[i],
                isSaved: isStationSaved(results.stations[i].id),
                onTap: () => onStationTap(results.stations[i]),
                onToggleSave: () => onToggleSaveStation(results.stations[i]),
              ),
              if (i < results.stations.length - 1)
                const SizedBox(height: MuseSpacing.sm),
            ],
            const SizedBox(height: MuseSpacing.xxl),
          ],

          // ── Artists ───────────────────────────────────────
          if (results.artists.isNotEmpty) ...[
            MuseSectionHeader(
              title: 'Artists',
              subtitle: '${results.artists.length} creator(s)',
            ),
            const SizedBox(height: MuseSpacing.md),
            SizedBox(
              height: isWide ? 264 : 246,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: results.artists.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MuseSpacing.md),
                itemBuilder: (_, i) => _buildArtistCard(
                  context,
                  results.artists[i],
                  isWide ? 170 : 152,
                ),
              ),
            ),
            const SizedBox(height: MuseSpacing.xxl),
          ],

          // ── Albums ────────────────────────────────────────
          if (results.albums.isNotEmpty) ...[
            MuseSectionHeader(
              title: 'Albums & Releases',
              subtitle: '${results.albums.length} release(s)',
            ),
            const SizedBox(height: MuseSpacing.md),
            SizedBox(
              height: isWide ? 264 : 246,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: results.albums.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MuseSpacing.md),
                itemBuilder: (_, i) => _buildAlbumCard(
                  context,
                  results.albums[i],
                  isWide ? 170 : 152,
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildTrackRow(BuildContext context, Track track) {
    final primary = track.primarySource;
    final extraSourceCount = track.sources.length - 1;
    final baseLabel = primary == null
        ? 'Unknown'
        : primary.isPreviewClip
        ? '30s Preview'
        : primary.providerType.displayName;
    final sourceLabel = extraSourceCount > 0
        ? '$baseLabel +$extraSourceCount'
        : baseLabel;

    final subtitleParts = [
      track.artistName,
      if (track.albumTitle != null) track.albumTitle!,
      if (track.language != null) track.language!,
    ];

    return MuseTrackTile(
      title: track.title,
      subtitle: subtitleParts.join(' · '),
      accentColor: primary?.providerType.accentColor ?? MuseColors.tertiary,
      sourceLabel: sourceLabel,
      sourceColor: primary?.providerType.accentColor ?? MuseColors.tertiary,
      isPlayable: track.isPlayable,
      isActive: activeTrackId == track.id,
      isPlaying: isPlaying,
      isLiked: isLiked(track.id),
      duration: track.duration,
      imageUrl: track.artworkUrl,
      fallbackIcon: primary?.providerType == MusicProviderType.youtube
          ? Icons.ondemand_video_rounded
          : primary?.isPlayable == false
          ? Icons.info_outline_rounded
          : Icons.music_note_rounded,
      onTap: () => onTrackTap(track),
      onToggleLike: () => onToggleLike(track),
      onAddToPlaylist: () => onAddToPlaylist(track),
      onViewLyrics: () => onViewLyrics(track),
    );
  }

  Widget _buildArtistCard(BuildContext context, Artist artist, double width) {
    return MuseMediaCard(
      width: width,
      title: artist.name,
      subtitle: [
        if (artist.genres.isNotEmpty) artist.genres.first,
        if (artist.country != null) artist.country!,
      ].join(' · '),
      accentColor: artist.providerType.accentColor,
      imageUrl: artist.artworkUrl,
      monogram: artist.initials,
      isCircular: true,
      sourceLabel: artist.providerType.displayName,
      sourceColor: artist.providerType.accentColor,
      onTap: () => showArtistDetailSheet(context, artist),
    );
  }

  Widget _buildAlbumCard(BuildContext context, Album album, double width) {
    return MuseMediaCard(
      width: width,
      title: album.title,
      subtitle: [
        album.artistName,
        if (album.releaseYear != null) '${album.releaseYear}',
      ].join(' · '),
      accentColor: album.providerType.accentColor,
      imageUrl: album.artworkUrl,
      fallbackIcon: Icons.album_rounded,
      badgeLabel: album.availability == PlaybackAvailability.metadataOnly
          ? 'METADATA'
          : null,
      sourceLabel: album.providerType.displayName,
      sourceColor: album.providerType.accentColor,
      onTap: () => showAlbumDetailSheet(context, album),
    );
  }
}

class _StationResultTile extends StatelessWidget {
  const _StationResultTile({
    required this.station,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSave,
  });

  final RadioStation station;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSave;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final radioColor = MusicProviderType.radioBrowser.accentColor;

    return InkWell(
      onTap: onTap,
      borderRadius: MuseSpacing.borderRadiusMd,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.md,
          vertical: MuseSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: MuseColors.surfaceVariant,
          borderRadius: MuseSpacing.borderRadiusMd,
          border: Border.all(color: MuseColors.borderSubtle),
        ),
        child: Row(
          children: [
            MuseArtwork(
              size: 46,
              accentColor: radioColor,
              imageUrl: station.artworkUrl,
              fallbackIcon: Icons.radio_rounded,
              borderRadius: MuseSpacing.borderRadiusSm,
            ),
            const SizedBox(width: MuseSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    station.name,
                    style: textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (station.country != null) station.country!,
                      if (station.language != null) station.language!,
                      if (station.codec != null && station.bitrateKbps != null)
                        '${station.codec} ${station.bitrateKbps} kbps',
                    ].join(' · '),
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: MuseSpacing.sm),
            SourceBadge(
              label: station.isPlayable ? 'Radio' : 'Offline',
              accentColor: station.isPlayable ? radioColor : MuseColors.error,
              compact: true,
            ),
            IconButton(
              onPressed: onToggleSave,
              icon: Icon(
                isSaved
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                size: 19,
                color: isSaved ? MuseColors.primary : MuseColors.textSecondary,
              ),
              tooltip: isSaved ? 'Saved station' : 'Save station',
            ),
          ],
        ),
      ),
    );
  }
}

// ── Loading, Empty, and Error States ───────────────────────────────────

class _SearchLoadingSkeleton extends StatelessWidget {
  const _SearchLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: MuseColors.shimmerBase,
      highlightColor: MuseColors.shimmerHighlight,
      child: Column(
        children: List.generate(4, (i) {
          return Padding(
            padding: const EdgeInsets.only(bottom: MuseSpacing.sm),
            child: Container(
              height: 62,
              decoration: const BoxDecoration(
                color: MuseColors.surfaceVariant,
                borderRadius: MuseSpacing.borderRadiusMd,
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _EmptySearchState extends StatelessWidget {
  const _EmptySearchState({
    required this.queryText,
    required this.onResetFilters,
  });

  final String queryText;
  final VoidCallback onResetFilters;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(MuseSpacing.xxl),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusLg,
        border: Border.all(color: MuseColors.borderSubtle),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 48,
            color: MuseColors.textTertiary,
          ),
          const SizedBox(height: MuseSpacing.md),
          Text(
            'No matches for "$queryText"',
            style: textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.xs),
          Text(
            'Try another track, artist, country, language, or clear active source filters.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.lg),
          ElevatedButton(
            onPressed: onResetFilters,
            child: const Text('Reset Filters'),
          ),
        ],
      ),
    );
  }
}

class _SearchErrorBanner extends StatelessWidget {
  const _SearchErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(MuseSpacing.lg),
      decoration: BoxDecoration(
        color: MuseColors.errorContainer,
        borderRadius: MuseSpacing.borderRadiusMd,
        border: Border.all(color: MuseColors.error.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: MuseColors.error),
          const SizedBox(width: MuseSpacing.md),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

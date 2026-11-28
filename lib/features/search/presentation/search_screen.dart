import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/media_card.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../albums/presentation/album_detail_sheet.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../downloads/presentation/downloads_screen.dart';
import '../../home/presentation/home_controller.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import 'search_providers.dart';

/// Clean unified Search screen for songs, artist profiles, full albums,
/// Artist Song Stations, and Global Top Songs.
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

  Future<void> _handleTrackTap(Track track, List<Track> allTracks) async {
    final source = track.primarySource;
    if (source == null || !source.isPlayable) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '"${track.title}" has metadata only (${source?.providerType.displayName ?? "No source"}) — no playable audio source.',
            ),
          ),
        );
      return;
    }

    final playableQueue = allTracks
        .where((t) => t.isPlayable)
        .map(PlayableItem.fromTrack)
        .toList();
    final notifier = ref.read(playerProvider.notifier);
    await notifier.playItem(
      PlayableItem.fromTrack(track),
      queue: playableQueue,
    );
    if (playableQueue.length == 1 && !playableQueue.first.isLiveStream) {
      unawaited(notifier.loadMoreQueueTracks(force: true));
    }
  }

  Future<void> _startArtistSongStation(String artistQuery) async {
    final playerNotifier = ref.read(playerProvider.notifier);
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Starting $artistQuery Song Mix…')),
      );

    if (config.hasYoutubeKey) {
      try {
        final yt = YouTubeProvider(
          httpClient: ref.read(museHttpClientProvider),
          apiKey: config.youtubeApiKey,
        );
        final out = await yt.search(
          SearchQuery(
            text: '$artistQuery mix songs',
            entityType: SearchEntityType.tracks,
            limitPerProvider: 12,
          ),
        );
        final q = out.tracks
            .where((t) => t.isPlayable)
            .map(PlayableItem.fromTrack)
            .toList();
        if (q.isNotEmpty) {
          await playerNotifier.playQueue(q);
          return;
        }
      } catch (_) {}
    }

    _runQuickQuery(artistQuery);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(searchProvider);
    final notifier = ref.read(searchProvider.notifier);
    final activeTrackId = ref.watch(
      playerProvider.select((s) => s.currentItem?.id ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final likedIds = ref.watch(playerProvider.select((s) => s.likedIds));
    final playerNotifier = ref.read(playerProvider.notifier);
    final dlState = ref.watch(downloadControllerProvider);

    ref.listen<String>(searchProvider.select((s) => s.queryText), (_, next) {
      if (_controller.text != next) {
        _controller.text = next;
        _controller.selection = TextSelection.collapsed(offset: next.length);
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= MuseSpacing.mediumBreakpoint;
          final horizontalPadding = isWide ? MuseSpacing.xxl : MuseSpacing.lg;

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                toolbarHeight: 64,
                titleSpacing: horizontalPadding,
                title: Text('Search', style: textTheme.headlineMedium),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                sliver: SliverList.list(
                  children: [
                    // ── Frosted Glass Search Input ───────────
                    GlassContainer(
                      borderRadius: MuseSpacing.borderRadiusRound,
                      blurSigma: 18,
                      fillAlpha: 0.56,
                      borderColor: Colors.white.withValues(alpha: 0.14),
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        textInputAction: TextInputAction.search,
                        onChanged: notifier.onQueryChanged,
                        onSubmitted: notifier.submitSearch,
                        decoration: InputDecoration(
                          filled: false,
                          hintText: 'Songs, artists, albums, genres…',
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: context.musePrimaryLight,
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
                    ),
                    const SizedBox(height: MuseSpacing.md),

                    // ── Clean Entity Filter Row (No Stations clutter) ──
                    _EntityFilterBar(
                      entityFilter: state.entityFilter,
                      onSelectEntity: notifier.setEntityFilter,
                    ),
                    const SizedBox(height: MuseSpacing.lg),

                    // ── Main Content State ──────────────────
                    if (!state.hasQuery)
                      _IdleSearchBody(
                        availableWidth:
                            constraints.maxWidth - (horizontalPadding * 2),
                        history: state.history,
                        activeTrackId: activeTrackId,
                        isPlaying: isPlaying,
                        isLiked: likedIds.contains,
                        downloadedIds: {
                          for (final r in dlState.records) r.trackId,
                        },
                        progressByTrackId: dlState.progressByTrackId,
                        onSelectQuery: (q) => _runQuickQuery(q),
                        onRemoveHistory: notifier.removeHistoryEntry,
                        onClearHistory: notifier.clearHistory,
                        onStartArtistStation: _startArtistSongStation,
                        onTrackTap: _handleTrackTap,
                        onToggleLike: playerNotifier.toggleLikeTrack,
                        onDownload: (t) =>
                            triggerTrackDownload(context, ref, t),
                        onAddToPlaylist: (t) =>
                            showAddToPlaylistSheet(context, t),
                        onMoreActions: (t, queue) => showTrackActionsSheet(
                          context,
                          ref,
                          track: t,
                          queueContext: queue,
                        ),
                        onViewLyrics: (t) => showMuseLyricsSheet(
                          context,
                          title: t.title,
                          artist: t.artistName,
                          album: t.albumTitle,
                          duration: t.duration,
                        ),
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
                        activeTrackId: activeTrackId,
                        isPlaying: isPlaying,
                        isLiked: likedIds.contains,
                        downloadedIds: {
                          for (final r in dlState.records) r.trackId,
                        },
                        progressByTrackId: dlState.progressByTrackId,
                        onDownload: (t) =>
                            triggerTrackDownload(context, ref, t),
                        onTrackTap: (track) => _handleTrackTap(track, [track]),
                        onToggleLike: playerNotifier.toggleLikeTrack,
                        onAddToPlaylist: (track) =>
                            showAddToPlaylistSheet(context, track),
                        onMoreActions: (track, queue) => showTrackActionsSheet(
                          context,
                          ref,
                          track: track,
                          queueContext: queue,
                        ),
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

// ── Single Clean Entity Filter Row ─────────────────────────────────────

class _EntityFilterBar extends StatelessWidget {
  const _EntityFilterBar({
    required this.entityFilter,
    required this.onSelectEntity,
  });

  final SearchEntityType entityFilter;
  final ValueChanged<SearchEntityType> onSelectEntity;

  @override
  Widget build(BuildContext context) {
    const filters = SearchEntityType.searchUiFilters;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: MuseSpacing.sm),
        itemBuilder: (context, i) {
          final type = filters[i];
          final selected = type == entityFilter;
          return ChoiceChip(
            label: Text(type.label),
            selected: selected,
            onSelected: (_) => onSelectEntity(type),
            selectedColor: context.musePrimaryContainer,
            backgroundColor: MuseColors.surfaceVariant,
            side: BorderSide(
              color: selected ? context.musePrimary : MuseColors.borderSubtle,
            ),
            labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected
                  ? context.musePrimaryLight
                  : MuseColors.textSecondary,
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

// ── Idle State: Global Top Songs, Artist Stations, History & Categories ─

class _IdleSearchBody extends ConsumerWidget {
  const _IdleSearchBody({
    required this.availableWidth,
    required this.history,
    required this.activeTrackId,
    required this.isPlaying,
    required this.isLiked,
    required this.downloadedIds,
    required this.progressByTrackId,
    required this.onSelectQuery,
    required this.onRemoveHistory,
    required this.onClearHistory,
    required this.onStartArtistStation,
    required this.onTrackTap,
    required this.onToggleLike,
    required this.onDownload,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
    required this.onMoreActions,
    required this.onSelectCategory,
  });

  final double availableWidth;
  final List<String> history;
  final String activeTrackId;
  final bool isPlaying;
  final bool Function(String trackId) isLiked;
  final Set<String> downloadedIds;
  final Map<String, double> progressByTrackId;
  final ValueChanged<String> onSelectQuery;
  final ValueChanged<String> onRemoveHistory;
  final VoidCallback onClearHistory;
  final ValueChanged<String> onStartArtistStation;
  final void Function(Track track, List<Track> allTracks) onTrackTap;
  final ValueChanged<Track> onToggleLike;
  final ValueChanged<Track> onDownload;
  final ValueChanged<Track> onAddToPlaylist;
  final ValueChanged<Track> onViewLyrics;
  final void Function(Track track, List<Track> queue) onMoreActions;
  final void Function(SearchEntityType entity, String? suggestedQuery)
  onSelectCategory;

  static const _quickTags = [
    'Bollywood',
    'Punjabi',
    'English',
    'Arijit Singh',
    'Diljit Dosanjh',
    'The Weeknd',
    'Electro',
    'SZA',
    'Pop',
    'R&B',
  ];

  static const _artistStations = [
    (
      'The Weeknd Station',
      'After Hours & synth pop',
      Color(0xFF7D2E38),
      'The Weeknd',
    ),
    (
      'Arijit Singh Station',
      'Bollywood hits & soulful voices',
      Color(0xFF8C3B2B),
      'Arijit Singh',
    ),
    (
      'Diljit Dosanjh Mix',
      'Punjabi anthems & vibes',
      Color(0xFF7D561E),
      'Diljit Dosanjh',
    ),
    (
      'Electro & Dance',
      'Electronic beats & EDM',
      Color(0xFF43326B),
      'Electronic dance',
    ),
    (
      'Dua Lipa Station',
      'Upbeat dance-pop hits',
      Color(0xFF5D2D6E),
      'Dua Lipa',
    ),
    ('SZA Station', 'R&B & neo-soul vibes', Color(0xFF1E4C63), 'SZA'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final globalCharts = ref.watch(globalTopSongsProvider).value;
    final topSongs = globalCharts?.topSongs ?? const <Track>[];
    final followed =
        ref.watch(libraryControllerProvider).value?.followedArtists ?? const [];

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

        // ── Artist Song Stations ──────────────────────────────────
        const MuseSectionHeader(
          title: 'Artist Song Stations',
          subtitle: 'Non-stop song mixes seeded around your favorite singers',
        ),
        const SizedBox(height: MuseSpacing.md),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: availableWidth >= 820 ? 3 : 2,
            mainAxisSpacing: MuseSpacing.sm,
            crossAxisSpacing: MuseSpacing.sm,
            mainAxisExtent: 68,
          ),
          itemCount: followed.isNotEmpty
              ? (followed.length + _artistStations.length).clamp(0, 6)
              : _artistStations.length,
          itemBuilder: (context, i) {
            if (i < followed.length) {
              final artist = followed[i].artist;
              return _StationLaunchTile(
                title: '${artist.name} Mix',
                subtitle: 'Personal artist station',
                color: artist.providerType.accentColor,
                icon: Icons.graphic_eq_rounded,
                onTap: () => onStartArtistStation(artist.name),
              );
            }
            final idx = i - followed.length;
            final (title, sub, color, query) = _artistStations[idx];
            return _StationLaunchTile(
              title: title,
              subtitle: sub,
              color: color,
              icon: Icons.graphic_eq_rounded,
              onTap: () => onStartArtistStation(query),
            );
          },
        ),
        const SizedBox(height: MuseSpacing.xxl),

        // ── Global Top Songs ──────────────────────────────────────
        if (topSongs.isNotEmpty) ...[
          MuseSectionHeader(
            title: 'Global Top Songs',
            subtitle: 'Live global chart hits ready to play',
            actionLabel: 'Play Top',
            onAction: () {
              final q = topSongs
                  .where((t) => t.isPlayable)
                  .map(PlayableItem.fromTrack)
                  .toList();
              if (q.isNotEmpty) {
                ref.read(playerProvider.notifier).playQueue(q);
              }
            },
          ),
          const SizedBox(height: MuseSpacing.md),
          for (int i = 0; i < topSongs.take(8).length; i++) ...[
            Builder(
              builder: (context) {
                final track = topSongs[i];
                return MuseTrackTile(
                  title: '${i + 1}. ${track.title}',
                  subtitle: [
                    track.artistName,
                    if (track.albumTitle != null) track.albumTitle!,
                  ].join(' · '),
                  accentColor: MuseColors.primary,
                  imageUrl: track.artworkUrl,
                  sourceLabel: '',
                  sourceColor: MuseColors.primary,
                  isPlayable: track.isPlayable,
                  isActive: activeTrackId == track.id,
                  isPlaying: isPlaying,
                  isLiked: isLiked(track.id),
                  isDownloaded: downloadedIds.contains(track.id),
                  downloadProgress: progressByTrackId[track.id],
                  onDownload: () => onDownload(track),
                  duration: track.duration,
                  onTap: () => onTrackTap(track, topSongs),
                  onToggleLike: () => onToggleLike(track),
                  onAddToPlaylist: () => onAddToPlaylist(track),
                  onViewLyrics: () => onViewLyrics(track),
                  onMoreActions: () => onMoreActions(track, topSongs),
                );
              },
            ),
            if (i < 7 && i < topSongs.length - 1)
              const SizedBox(height: MuseSpacing.sm),
          ],
          const SizedBox(height: MuseSpacing.xxl),
        ],

        // ── Quick Discovery Tags ──────────────────────────────────
        Text('Quick Discovery', style: textTheme.titleLarge),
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

        // ── Browse by Category (Clean 2-Col Compact Grid) ─────────
        Text('Browse by Category', style: textTheme.titleLarge),
        const SizedBox(height: MuseSpacing.md),
        _CategoryGrid(
          availableWidth: availableWidth,
          onSelectCategory: onSelectCategory,
        ),
        const SizedBox(height: MuseSpacing.xl),
        OutlinedButton.icon(
          onPressed: () => context.push(RoutePaths.libraryIndie),
          icon: const Icon(Icons.eco_outlined, size: 18),
          label: const Text('Browse Creative Commons & Indie'),
        ),
      ],
    );
  }
}

class _StationLaunchTile extends StatelessWidget {
  const _StationLaunchTile({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MuseSpacing.md,
          vertical: MuseSpacing.sm,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              color.withValues(alpha: 0.36),
              MuseColors.surfaceVariant.withValues(alpha: 0.85),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: MuseSpacing.borderRadiusMd,
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 18, color: Colors.white),
            ),
            const SizedBox(width: MuseSpacing.sm + 2),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.labelLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    subtitle,
                    style: textTheme.bodySmall?.copyWith(fontSize: 10.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({
    required this.availableWidth,
    required this.onSelectCategory,
  });

  final double availableWidth;
  final void Function(SearchEntityType entity, String? suggestedQuery)
  onSelectCategory;

  static const _categories = [
    (
      'Bollywood Hits',
      Icons.movie_filter_rounded,
      Color(0xFF8C3B2B),
      SearchEntityType.tracks,
      'Bollywood Hindi hits',
    ),
    (
      'Punjabi Vibes',
      Icons.local_fire_department_rounded,
      Color(0xFF7D561E),
      SearchEntityType.tracks,
      'Punjabi hit songs',
    ),
    (
      'English Pop & R&B',
      Icons.language_rounded,
      Color(0xFF213C4E),
      SearchEntityType.tracks,
      'English Pop hits',
    ),
    (
      'Global Top Hits',
      Icons.public_rounded,
      Color(0xFF6B2D39),
      SearchEntityType.tracks,
      'Global Top Hits',
    ),
    (
      'Electro & Synth',
      Icons.bolt_rounded,
      Color(0xFF43326B),
      SearchEntityType.tracks,
      'Electro dance music',
    ),
    (
      'Artists',
      Icons.person_rounded,
      Color(0xFF7B4FC9),
      SearchEntityType.artists,
      'The Weeknd',
    ),
    (
      'Albums',
      Icons.album_rounded,
      Color(0xFF2E7D56),
      SearchEntityType.albums,
      'After Hours',
    ),
    (
      'Hip-Hop',
      Icons.mic_rounded,
      Color(0xFF3E2D5E),
      SearchEntityType.tracks,
      'Hip-Hop hits',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final crossAxisCount = availableWidth >= 720 ? 4 : 2;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: MuseSpacing.sm,
        crossAxisSpacing: MuseSpacing.sm,
        mainAxisExtent: 56,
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
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                widget.color.withValues(alpha: _hovered ? 0.65 : 0.44),
                MuseColors.surfaceVariant,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: MuseSpacing.borderRadiusMd,
            border: Border.all(
              color: _hovered
                  ? widget.color
                  : Colors.white.withValues(alpha: 0.1),
            ),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: MuseSpacing.md,
            vertical: MuseSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(widget.icon, color: Colors.white, size: 20),
              const SizedBox(width: MuseSpacing.sm + 2),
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
    required this.downloadedIds,
    required this.progressByTrackId,
    required this.onDownload,
    required this.onTrackTap,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
    required this.onMoreActions,
    required this.onResetFilters,
  });

  final UnifiedSearchResults results;
  final bool isWide;
  final String activeTrackId;
  final bool isPlaying;
  final bool Function(String trackId) isLiked;
  final Set<String> downloadedIds;
  final Map<String, double> progressByTrackId;
  final ValueChanged<Track> onDownload;
  final ValueChanged<Track> onTrackTap;
  final ValueChanged<Track> onToggleLike;
  final ValueChanged<Track> onAddToPlaylist;
  final ValueChanged<Track> onViewLyrics;
  final void Function(Track track, List<Track> queue) onMoreActions;
  final VoidCallback onResetFilters;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasMainResults =
        results.tracks.isNotEmpty ||
        results.artists.isNotEmpty ||
        results.albums.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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

        if (!hasMainResults)
          _EmptySearchState(
            queryText: results.query.text,
            onResetFilters: onResetFilters,
          )
        else ...[
          // ── Artists First for Easy Profile Access ──────────
          if (results.artists.isNotEmpty) ...[
            const MuseSectionHeader(
              title: 'Artists',
              subtitle: 'Tap to open full Artist Profile, albums & songs',
            ),
            const SizedBox(height: MuseSpacing.md),
            SizedBox(
              height: isWide ? 220 : 206,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: results.artists.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MuseSpacing.md),
                itemBuilder: (_, i) => _buildArtistCard(
                  context,
                  results.artists[i],
                  isWide ? 150 : 134,
                ),
              ),
            ),
            const SizedBox(height: MuseSpacing.xxl),
          ],

          // ── Tracks ────────────────────────────────────────
          if (results.tracks.isNotEmpty) ...[
            MuseSectionHeader(
              title: 'Tracks',
              subtitle: '${results.tracks.length} matching song(s)',
            ),
            const SizedBox(height: MuseSpacing.md),
            for (int i = 0; i < results.tracks.length; i++) ...[
              _buildTrackRow(context, results.tracks[i]),
              if (i < results.tracks.length - 1)
                const SizedBox(height: MuseSpacing.sm),
            ],
            const SizedBox(height: MuseSpacing.xxl),
          ],

          // ── Albums ────────────────────────────────────────
          if (results.albums.isNotEmpty) ...[
            const MuseSectionHeader(
              title: 'Albums & Releases',
              subtitle: 'Tap to inspect & play full album tracklist',
            ),
            const SizedBox(height: MuseSpacing.md),
            SizedBox(
              height: isWide ? 244 : 230,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: results.albums.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MuseSpacing.md),
                itemBuilder: (_, i) => _buildAlbumCard(
                  context,
                  results.albums[i],
                  isWide ? 160 : 144,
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
    final baseLabel = primary == null || primary.isPreviewClip
        ? ''
        : primary.providerType.uiLabel;
    final sourceLabel = extraSourceCount > 0 && baseLabel.isNotEmpty
        ? '$baseLabel +$extraSourceCount'
        : baseLabel;

    final subtitleParts = [
      track.artistName,
      if (track.albumTitle != null) track.albumTitle!,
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
      isDownloaded: downloadedIds.contains(track.id),
      downloadProgress: progressByTrackId[track.id],
      onDownload: () => onDownload(track),
      duration: track.duration,
      imageUrl: track.artworkUrl,
      fallbackIcon: primary?.isPlayable == false
          ? Icons.info_outline_rounded
          : Icons.music_note_rounded,
      onTap: () => onTrackTap(track),
      onToggleLike: () => onToggleLike(track),
      onAddToPlaylist: () => onAddToPlaylist(track),
      onViewLyrics: () => onViewLyrics(track),
      onMoreActions: () => onMoreActions(track, results.tracks),
    );
  }

  Widget _buildArtistCard(BuildContext context, Artist artist, double width) {
    return MuseMediaCard(
      width: width,
      title: artist.name,
      subtitle: [
        if (artist.genres.isNotEmpty) artist.genres.first,
        if (artist.country != null) artist.country!,
        if (artist.genres.isEmpty && artist.country == null) 'Artist Profile',
      ].join(' · '),
      accentColor: artist.providerType.accentColor,
      imageUrl: artist.artworkUrl,
      monogram: artist.initials,
      isCircular: true,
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
      onTap: () => showAlbumDetailSheet(context, album),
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
            'Try another song, artist, album, or reset active filters.',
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

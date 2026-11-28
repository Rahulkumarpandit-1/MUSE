import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/youtube_stream_resolver.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/media_card.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../albums/presentation/album_detail_sheet.dart';
import '../../artists/presentation/artist_detail_sheet.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../downloads/presentation/downloads_screen.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../../recommendations/recommendations.dart';
import '../../settings/presentation/api_keys_dialog.dart';
import '../../settings/presentation/settings_controller.dart';
import '../data/mock_home_data.dart';
import 'home_controller.dart';
import 'home_providers.dart';

/// Home screen — clean grid-structured personalized discovery landing page.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final selectedFilter = ref.watch(homeFilterProvider);
    final activeTrackId = ref.watch(
      playerProvider.select((s) => s.currentItem?.id ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final likedIds = ref.watch(playerProvider.select((s) => s.likedIds));
    final playerNotifier = ref.read(playerProvider.notifier);
    final libSnapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();
    final dlState = ref.watch(downloadControllerProvider);
    final recentRealTracks = libSnapshot.recentUniqueTracks;
    final homeDiscovery = ref.watch(homeDiscoveryProvider);
    final recommendations = ref.watch(recommendationsProvider);
    final globalChartsAsync = ref.watch(globalTopSongsProvider);
    final electroFeed = ref.watch(electroFeedProvider).value ?? const <Track>[];
    final config = ref.watch(museConfigProvider).value ?? const MuseConfig();
    final liveTracks = homeDiscovery.liveTracks;
    final liveArtists = homeDiscovery.liveArtists;
    final liveAlbums = homeDiscovery.liveAlbums;
    final playableLiveTracks = liveTracks.where((t) => t.isPlayable).toList();
    final chartTopSongs = globalChartsAsync.value?.topSongs ?? const <Track>[];
    final chartElectroSongs = electroFeed.isNotEmpty
        ? electroFeed
        : (globalChartsAsync.value?.electroSongs ?? const <Track>[]);
    final isLiveHome = ref.read(homeAutoLoadProvider);

    final filteredTracks =
        (selectedFilter == 'All' || selectedFilter == 'Global Top')
        ? MockHomeCatalog.recommendedTracks
        : MockHomeCatalog.recommendedTracks
              .where((t) => t.genre == selectedFilter)
              .toList();

    final filteredMixes =
        (selectedFilter == 'All' || selectedFilter == 'Global Top')
        ? MockHomeCatalog.personalizedMixes
        : MockHomeCatalog.personalizedMixes
              .where((m) => m.genre == selectedFilter)
              .toList();

    final isTestEnv =
        !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

    String? artworkForGenre(String genre, int fallbackIndex) {
      final lowerGenre = genre.toLowerCase();
      final candidatePool = <Track>[
        ...liveTracks,
        ...recommendations.rankedTracks.map((r) => r.track),
        ...chartTopSongs,
        ...chartElectroSongs,
        ...recentRealTracks,
      ];
      final matches = candidatePool.where((t) {
        if ((t.artworkUrl ?? '').isEmpty) return false;
        if (t.genres.any((g) => g.toLowerCase().contains(lowerGenre))) {
          return true;
        }
        final meta = '${t.title} ${t.artistName}'.toLowerCase();
        if (lowerGenre.contains('bollywood') || lowerGenre.contains('hindi')) {
          return const [
            'arijit',
            'pritam',
            'shreya',
            'atif',
            'vishal',
            'hindi',
            'bollywood',
          ].any(meta.contains);
        }
        if (lowerGenre.contains('punjabi')) {
          return const [
            'diljit',
            'karan aujla',
            'ap dhillon',
            'shubh',
            'sidhu',
            'guru randhawa',
            'punjabi',
          ].any(meta.contains);
        }
        if (lowerGenre.contains('electro')) {
          return const [
            'alan walker',
            'martin garrix',
            'calvin harris',
            'swedish house',
            'marshmello',
            'electro',
            'synth',
            'edm',
          ].any(meta.contains);
        }
        if (lowerGenre.contains('global') ||
            lowerGenre == 'pop' ||
            lowerGenre == 'english' ||
            lowerGenre == 'r&b') {
          return t.genres.isEmpty ||
              t.genres.any(
                (g) =>
                    g.toLowerCase().contains('pop') ||
                    g.toLowerCase().contains('r&b') ||
                    g.toLowerCase().contains('english') ||
                    g.toLowerCase().contains('global'),
              );
        }
        return false;
      }).toList();

      if (matches.isNotEmpty) {
        return matches[fallbackIndex % matches.length].artworkUrl;
      }
      if (lowerGenre.contains('global') &&
          fallbackIndex < liveAlbums.length &&
          liveAlbums[fallbackIndex].artworkUrl != null) {
        return liveAlbums[fallbackIndex].artworkUrl;
      }
      final anyArtwork = candidatePool
          .where((t) => (t.artworkUrl ?? '').isNotEmpty)
          .toList();
      if (anyArtwork.isNotEmpty) {
        return anyArtwork[fallbackIndex % anyArtwork.length].artworkUrl;
      }
      return null;
    }

    Future<void> playRealTrack(Track track, {List<Track>? customQueue}) async {
      final pool = customQueue ?? playableLiveTracks;
      final queue = pool
          .where((t) => t.isPlayable)
          .map(PlayableItem.fromTrack)
          .toList();
      final item = PlayableItem.fromTrack(track);
      if (!queue.any((q) => q.id == item.id)) {
        queue.insert(0, item);
      }
      await playerNotifier.playItem(item, queue: queue);
      final openOnPlay = ref.read(settingsPreferencesProvider).openPlayerOnPlay;
      final isEmbeddedYt =
          ref.read(playerProvider).activeBackend ==
          ActivePlayerBackend.youtubeEmbedded;
      if (context.mounted && !isTestEnv && (isEmbeddedYt || openOnPlay)) {
        context.push(RoutePaths.nowPlaying);
      }
    }

    Future<void> openCuratedPlaylist(MockCollectionItem playlist) async {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (sheetCtx) => _CuratedPlaylistSheet(
          playlist: playlist,
          artworkUrl: artworkForGenre(playlist.genre, 0),
          onPlayTracks: (track, all) => playRealTrack(track, customQueue: all),
        ),
      );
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

    Future<void> playSomething() async {
      final pool = <Track>[
        ...recommendations.rankedTracks.map((r) => r.track),
        ...playableLiveTracks,
        ...chartTopSongs,
        ...chartElectroSongs,
        ...libSnapshot.likedTracks.map((e) => e.track),
      ];
      final started = await playerNotifier.playSomething(pool);
      if (started) return;

      if (MockHomeCatalog.recommendedTracks.isNotEmpty) {
        await playMockLive(MockHomeCatalog.recommendedTracks.first);
      }
    }

    Future<void> playElectroMix() async {
      if (chartElectroSongs.isNotEmpty) {
        final queue = chartElectroSongs
            .where((t) => t.isPlayable)
            .map(PlayableItem.fromTrack)
            .toList();
        if (queue.isNotEmpty) {
          await playerNotifier.playQueue(queue);
          return;
        }
      }
      final electroMix = recommendations.mixes
          .where((m) => m.id == 'rec_electro')
          .firstOrNull;
      if (electroMix != null && electroMix.tracks.isNotEmpty) {
        final queue = electroMix.tracks
            .where((t) => t.isPlayable)
            .map(PlayableItem.fromTrack)
            .toList();
        if (queue.isNotEmpty) {
          await playerNotifier.playQueue(queue);
          return;
        }
      }
      ref.read(homeFilterProvider.notifier).select('Electronic');
      if (isLiveHome) {
        await ref
            .read(homeDiscoveryProvider.notifier)
            .loadForFilter('Electronic', forceRefresh: true);
        final updated = ref.read(homeDiscoveryProvider).liveTracks;
        final playable = updated
            .where((t) => t.isPlayable)
            .map(PlayableItem.fromTrack)
            .toList();
        if (playable.isNotEmpty) {
          await playerNotifier.playQueue(playable);
          return;
        }
      }
      await playSomething();
    }

    Future<void> exploreInterest(String interest) async {
      final lower = interest.toLowerCase();
      if (lower == 'electro') {
        await playElectroMix();
        return;
      }
      if (lower == 'for your vibe') {
        await playSomething();
        return;
      }
      final pool = <Track>[
        ...recommendations.rankedTracks.map((r) => r.track),
        ...playableLiveTracks,
        ...chartTopSongs,
        ...chartElectroSongs,
      ];
      final matching = pool.where((t) {
        if (lower == 'english') {
          return (t.language ?? '').toLowerCase() == 'english' ||
              t.genres.any(
                (g) =>
                    g.toLowerCase().contains('pop') ||
                    g.toLowerCase().contains('english'),
              );
        }
        return t.artistName.toLowerCase().contains(lower) ||
            t.genres.any((g) => g.toLowerCase().contains(lower)) ||
            t.title.toLowerCase().contains(lower);
      }).toList();
      if (matching.length >= 3) {
        final ok = await playerNotifier.playSomething(matching);
        if (ok) return;
      }
      ref.read(homeFilterProvider.notifier).select(interest);
      if (isLiveHome) {
        await ref
            .read(homeDiscoveryProvider.notifier)
            .loadForFilter(interest, forceRefresh: true);
        final loaded = ref.read(homeDiscoveryProvider).liveTracks;
        final ok = await playerNotifier.playSomething(loaded);
        if (ok) return;
      }
      await playSomething();
    }

    Future<void> saveMixPlaylist(RecommendationMix mix) async {
      if (mix.tracks.isEmpty) return;
      final lib = ref.read(libraryControllerProvider.notifier);
      final existing = libSnapshot.playlists
          .where((p) => p.name.toLowerCase() == mix.title.toLowerCase())
          .firstOrNull;
      final playlist =
          existing ??
          await lib.createPlaylist(name: mix.title, description: mix.subtitle);
      var added = 0;
      for (final track in mix.tracks) {
        if (await lib.addTrackToPlaylist(
          playlistId: playlist.id,
          track: track,
        )) {
          added++;
        }
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              added > 0
                  ? 'Saved "$added" new track(s) to "${playlist.name}"'
                  : '"${playlist.name}" is already up to date',
            ),
          ),
        );
    }

    final dynamicInterests = <String>{
      'Electro',
      'English',
      ...recommendations.profile.topArtists.take(2),
      ...recommendations.profile.topGenres
          .where(
            (g) =>
                g.toLowerCase() != 'electronic' &&
                g.toLowerCase() != 'electro' &&
                g.toLowerCase() != 'english',
          )
          .take(2),
    }.toList();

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

    final topPickPool = <Track>[];
    final seenPickKeys = <String>{};
    final seenPickArtists = <String>{};
    final allCandidatePicks = <Track>[
      ...playableLiveTracks,
      ...homeDiscovery.interestArtistTracks,
      ...recommendations.rankedTracks.map((r) => r.track),
      ...chartTopSongs,
      ...chartElectroSongs,
      ...recentRealTracks,
      ...libSnapshot.likedTracks.map((e) => e.track),
    ];
    // Pass 1: strictly 1 track per singer so Quick Picks stays diverse and
    // rotates immediately whenever Home live tracks refresh.
    for (final t in allCandidatePicks) {
      if (!t.isPlayable) continue;
      if (YouTubeStreamResolver.isNonSongOrClipSpam(
        t.title,
        t.artistName,
        duration: t.duration,
      )) {
        continue;
      }
      final artistKey = t.artistName.trim().toLowerCase();
      if (seenPickArtists.contains(artistKey)) continue;
      if (seenPickKeys.add(t.canonicalKey)) {
        seenPickArtists.add(artistKey);
        topPickPool.add(t);
        if (topPickPool.length >= 12) break;
      }
    }
    // Pass 2: top up to 10 only if fewer than 6 unique singers were available.
    if (topPickPool.length < 6) {
      for (final t in allCandidatePicks) {
        if (!t.isPlayable ||
            YouTubeStreamResolver.isNonSongOrClipSpam(
              t.title,
              t.artistName,
              duration: t.duration,
            )) {
          continue;
        }
        if (seenPickKeys.add(t.canonicalKey)) {
          topPickPool.add(t);
          if (topPickPool.length >= 10) break;
        }
      }
    }

    final quickPickEntries = topPickPool.isNotEmpty
        ? topPickPool
              .map(
                (t) => _QuickPickEntry(
                  id: t.id,
                  title: t.title,
                  subtitle: t.artistName,
                  accentColor: MuseColors.primary,
                  imageUrl: t.artworkUrl,
                  fallbackIcon: Icons.music_note_rounded,
                  onTap: () => playRealTrack(t, customQueue: topPickPool),
                ),
              )
              .toList()
        : [
            for (final item in MockHomeCatalog.quickPicks)
              _QuickPickEntry(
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
            for (final track in filteredTracks.where(
              (t) => !MockHomeCatalog.quickPicks.any(
                (q) => q.linkedTrackId == t.id,
              ),
            ))
              _QuickPickEntry(
                id: track.id,
                title: track.title,
                subtitle: track.artist,
                accentColor: track.coverColor,
                imageUrl: artworkForGenre(track.genre, 1),
                fallbackIcon: Icons.music_note_rounded,
                onTap: () => handleTrackTap(track),
              ),
          ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isWide = width >= MuseSpacing.mediumBreakpoint;
          final horizontalPadding = isWide ? MuseSpacing.xxl : MuseSpacing.lg;

          return RefreshIndicator(
            color: context.musePrimaryLight,
            backgroundColor: MuseColors.surfaceElevated,
            onRefresh: () async {
              ref.invalidate(globalTopSongsProvider);
              ref.invalidate(electroFeedProvider);
              ref.invalidate(topArtistDiscoveryProvider);
              await ref
                  .read(homeDiscoveryProvider.notifier)
                  .loadForFilter(selectedFilter, forceRefresh: true);
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                // ── Greeting App Bar ─────────────────────────
                SliverAppBar(
                  floating: true,
                  snap: true,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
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
                    if (config.hasYoutubeKey)
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded),
                        tooltip: 'Refresh discovery',
                        onPressed: () {
                          ref.invalidate(globalTopSongsProvider);
                          ref.invalidate(electroFeedProvider);
                          ref
                              .read(homeDiscoveryProvider.notifier)
                              .loadForFilter(
                                selectedFilter,
                                forceRefresh: true,
                              );
                        },
                      ),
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

                // ── Lazy-Built Discovery Sections ────────────
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                  sliver: SliverList.builder(
                    itemCount: 11,
                    itemBuilder: (context, sectionIndex) {
                      return RepaintBoundary(
                        child: switch (sectionIndex) {
                          0 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: MuseSpacing.sm),
                              _FilterChipBar(
                                selectedFilter: selectedFilter,
                                onSelect: (filter) {
                                  ref
                                      .read(homeFilterProvider.notifier)
                                      .select(filter);
                                  if (ref.read(homeAutoLoadProvider)) {
                                    final next = ref.read(homeFilterProvider);
                                    ref
                                        .read(homeDiscoveryProvider.notifier)
                                        .loadForFilter(next);
                                  }
                                },
                              ),
                              if (homeDiscovery.isLoading)
                                const Padding(
                                  padding: EdgeInsets.only(top: MuseSpacing.sm),
                                  child: LinearProgressIndicator(
                                    minHeight: 2.5,
                                    color: MuseColors.primaryLight,
                                    backgroundColor: Colors.transparent,
                                  ),
                                ),
                              const SizedBox(height: MuseSpacing.lg),
                              if (!config.hasYoutubeKey &&
                                  !ref.watch(homeBannerDismissedProvider)) ...[
                                _YouTubeKeyBanner(
                                  onConfigure: () =>
                                      showApiKeysDialog(context, ref),
                                  onDismiss: () => ref
                                      .read(
                                        homeBannerDismissedProvider.notifier,
                                      )
                                      .dismiss(),
                                ),
                                const SizedBox(height: MuseSpacing.lg),
                              ],
                              _PlaySomethingCard(
                                interests: dynamicInterests,
                                onPlaySomething: playSomething,
                                onSelectInterest: exploreInterest,
                              ),
                              const SizedBox(height: MuseSpacing.lg),
                            ],
                          ),
                          1 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _QuickPicksGrid(
                                entries: quickPickEntries,
                                availableWidth: width - (horizontalPadding * 2),
                                activeTrackId: activeTrackId,
                              ),
                              if (homeDiscovery
                                  .interestArtistTracks
                                  .isNotEmpty) ...[
                                const SizedBox(height: MuseSpacing.xxl),
                                MuseSectionHeader(
                                  title:
                                      'For Your Vibe · ${homeDiscovery.activeInterestArtist ?? "Featured"}',
                                  subtitle:
                                      'Artist & interest spotlight · Pull down to rotate',
                                  actionLabel: 'Play Mix',
                                  onAction: () {
                                    final q = homeDiscovery.interestArtistTracks
                                        .where((t) => t.isPlayable)
                                        .map(PlayableItem.fromTrack)
                                        .toList();
                                    if (q.isNotEmpty) {
                                      playerNotifier.playQueue(q);
                                    }
                                  },
                                ),
                                const SizedBox(height: MuseSpacing.md),
                                SizedBox(
                                  height: 196,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: homeDiscovery
                                        .interestArtistTracks
                                        .take(10)
                                        .length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: MuseSpacing.md),
                                    itemBuilder: (_, i) {
                                      final track =
                                          homeDiscovery.interestArtistTracks[i];
                                      return MuseMediaCard(
                                        width: 146,
                                        title: track.title,
                                        subtitle: track.artistName,
                                        accentColor: context.musePrimary,
                                        imageUrl: track.artworkUrl,
                                        fallbackIcon: Icons.music_note_rounded,
                                        onTap: () => playRealTrack(
                                          track,
                                          customQueue: homeDiscovery
                                              .interestArtistTracks,
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          2 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MuseSectionHeader(
                                title: 'Curated Playlists',
                                subtitle:
                                    'Global hits, Bollywood, Punjabi, English & Electro sets',
                                actionLabel: selectedFilter == 'All'
                                    ? null
                                    : 'All',
                                onAction: selectedFilter == 'All'
                                    ? null
                                    : () => ref
                                          .read(homeFilterProvider.notifier)
                                          .reset(),
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              _StructuredCardGrid(
                                availableWidth: width - (horizontalPadding * 2),
                                itemCount:
                                    MockHomeCatalog.curatedPlaylists.length,
                                itemBuilder: (i) {
                                  final playlist =
                                      MockHomeCatalog.curatedPlaylists[i];
                                  return _SquareGridCard(
                                    title: playlist.title,
                                    subtitle: playlist.subtitle,
                                    accentColor: playlist.coverColor,
                                    imageUrl: artworkForGenre(
                                      playlist.genre,
                                      i,
                                    ),
                                    fallbackIcon: playlist.coverIcon,
                                    badgeLabel: playlist.badgeText,
                                    onTap: () => openCuratedPlaylist(playlist),
                                  );
                                },
                              ),
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          3 =>
                            chartElectroSongs.isEmpty
                                ? const SizedBox.shrink()
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      MuseSectionHeader(
                                        title: 'Electro & Synth Pulse',
                                        subtitle:
                                            'Electronic anthems, melodic synth & dance energy',
                                        actionLabel: 'Play Electro',
                                        onAction: playElectroMix,
                                      ),
                                      const SizedBox(height: MuseSpacing.md),
                                      SizedBox(
                                        height: 196,
                                        child: ListView.separated(
                                          scrollDirection: Axis.horizontal,
                                          itemCount: chartElectroSongs
                                              .take(10)
                                              .length,
                                          separatorBuilder: (_, _) =>
                                              const SizedBox(
                                                width: MuseSpacing.md,
                                              ),
                                          itemBuilder: (_, i) {
                                            final track = chartElectroSongs[i];
                                            return MuseMediaCard(
                                              width: 146,
                                              title: track.title,
                                              subtitle: track.artistName,
                                              accentColor: const Color(
                                                0xFF7B5CFF,
                                              ),
                                              imageUrl: track.artworkUrl,
                                              fallbackIcon: Icons.bolt_rounded,
                                              onTap: () => playRealTrack(
                                                track,
                                                customQueue: chartElectroSongs,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      const SizedBox(height: MuseSpacing.xxl),
                                    ],
                                  ),
                          4 =>
                            chartTopSongs.isEmpty
                                ? const SizedBox.shrink()
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      MuseSectionHeader(
                                        title: 'Global Top Songs',
                                        subtitle:
                                            'Most played songs across global charts',
                                        actionLabel: 'Play All',
                                        onAction: () {
                                          final q = chartTopSongs
                                              .where((t) => t.isPlayable)
                                              .map(PlayableItem.fromTrack)
                                              .toList();
                                          if (q.isNotEmpty) {
                                            playerNotifier.playQueue(q);
                                          }
                                        },
                                      ),
                                      const SizedBox(height: MuseSpacing.md),
                                      _LiveTracksSection(
                                        tracks: chartTopSongs.take(6).toList(),
                                        isWide: isWide,
                                        activeTrackId: activeTrackId,
                                        isPlaying: isPlaying,
                                        likedIds: likedIds,
                                        downloadedIds: {
                                          for (final r in dlState.records)
                                            r.trackId,
                                        },
                                        progressByTrackId:
                                            dlState.progressByTrackId,
                                        onDownload: (track) =>
                                            triggerTrackDownload(
                                              context,
                                              ref,
                                              track,
                                            ),
                                        onTap: (track) => playRealTrack(
                                          track,
                                          customQueue: chartTopSongs,
                                        ),
                                        onToggleLike:
                                            playerNotifier.toggleLikeTrack,
                                        onAddToPlaylist: (track) =>
                                            showAddToPlaylistSheet(
                                              context,
                                              track,
                                            ),
                                        onViewLyrics: (track) =>
                                            showMuseLyricsSheet(
                                              context,
                                              title: track.title,
                                              artist: track.artistName,
                                              album: track.albumTitle,
                                              duration: track.duration,
                                            ),
                                        onMoreActions: (track) =>
                                            showTrackActionsSheet(
                                              context,
                                              ref,
                                              track: track,
                                              queueContext: chartTopSongs,
                                            ),
                                      ),
                                      const SizedBox(height: MuseSpacing.xxl),
                                    ],
                                  ),
                          5 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MuseSectionHeader(
                                title: 'Recently Played',
                                subtitle: recentRealTracks.isNotEmpty
                                    ? 'Jump right back into your last sessions'
                                    : 'Popular picks ready to explore',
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
                                _StructuredCardGrid(
                                  availableWidth:
                                      width - (horizontalPadding * 2),
                                  itemCount: recentRealTracks.take(4).length,
                                  itemBuilder: (i) {
                                    final track = recentRealTracks[i];
                                    return _SquareGridCard(
                                      title: track.title,
                                      subtitle: track.artistName,
                                      accentColor:
                                          track
                                              .primarySource
                                              ?.providerType
                                              .accentColor ??
                                          MuseColors.primary,
                                      imageUrl: track.artworkUrl,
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
                                _StructuredCardGrid(
                                  availableWidth:
                                      width - (horizontalPadding * 2),
                                  itemCount: MockHomeCatalog.recentlyPlayed
                                      .take(4)
                                      .length,
                                  itemBuilder: (i) {
                                    final item =
                                        MockHomeCatalog.recentlyPlayed[i];
                                    return _SquareGridCard(
                                      title: item.title,
                                      subtitle: item.subtitle,
                                      accentColor: item.coverColor,
                                      imageUrl: artworkForGenre(item.genre, i),
                                      fallbackIcon: item.coverIcon,
                                      onTap: () => handleCollectionTap(item),
                                    );
                                  },
                                ),
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          6 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MuseSectionHeader(
                                title: 'Personalized Mixes',
                                subtitle: recommendations.profile.hasSignals
                                    ? 'Electro mixes & daily sets tuned from your listening habits'
                                    : (selectedFilter == 'All'
                                          ? 'For You, Electro & New Discoveries'
                                          : 'Filtered by $selectedFilter'),
                                actionLabel: selectedFilter == 'All'
                                    ? null
                                    : 'Reset',
                                onAction: selectedFilter == 'All'
                                    ? null
                                    : () => ref
                                          .read(homeFilterProvider.notifier)
                                          .reset(),
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              if (recommendations.mixes.isNotEmpty)
                                _StructuredCardGrid(
                                  availableWidth:
                                      width - (horizontalPadding * 2),
                                  itemCount: recommendations.mixes.length,
                                  itemBuilder: (i) {
                                    final mix = recommendations.mixes[i];
                                    return _SquareGridCard(
                                      title: mix.title,
                                      subtitle: mix.subtitle,
                                      accentColor: mix.accentColor,
                                      imageUrl: mix.artworkUrl,
                                      fallbackIcon: mix.icon,
                                      badgeLabel: mix.badgeLabel,
                                      onSave: () => saveMixPlaylist(mix),
                                      onTap: () {
                                        if (mix.tracks.isEmpty) return;
                                        final queue = mix.tracks
                                            .where((t) => t.isPlayable)
                                            .map(PlayableItem.fromTrack)
                                            .toList();
                                        playerNotifier.playItem(
                                          PlayableItem.fromTrack(
                                            mix.tracks.first,
                                          ),
                                          queue: queue,
                                        );
                                      },
                                    );
                                  },
                                )
                              else if (filteredMixes.isEmpty)
                                _EmptyFilterNotice(
                                  filter: selectedFilter,
                                  onReset: () => ref
                                      .read(homeFilterProvider.notifier)
                                      .reset(),
                                )
                              else
                                _StructuredCardGrid(
                                  availableWidth:
                                      width - (horizontalPadding * 2),
                                  itemCount: filteredMixes.length,
                                  itemBuilder: (i) {
                                    final mix = filteredMixes[i];
                                    return _SquareGridCard(
                                      title: mix.title,
                                      subtitle: mix.subtitle,
                                      accentColor: mix.coverColor,
                                      imageUrl: artworkForGenre(
                                        mix.genre,
                                        i + 2,
                                      ),
                                      fallbackIcon: mix.coverIcon,
                                      badgeLabel: mix.badgeText,
                                      onTap: () => handleCollectionTap(mix),
                                    );
                                  },
                                ),
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          7 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MuseSectionHeader(
                                title: 'Recommended Tracks',
                                subtitle:
                                    recommendations.rankedTracks.isNotEmpty
                                    ? (recommendations.profile.hasSignals
                                          ? 'Tuned to ${recommendations.profile.topGenres.isNotEmpty ? recommendations.profile.topGenres.join(", ") : "your library"}'
                                          : 'Popular picks, Electro & fresh discoveries')
                                    : 'Global Pop, Bollywood, Punjabi & Electro highlights',
                                actionLabel: selectedFilter == 'All'
                                    ? 'Search'
                                    : 'Show all',
                                onAction: selectedFilter == 'All'
                                    ? () => context.go(RoutePaths.search)
                                    : () => ref
                                          .read(homeFilterProvider.notifier)
                                          .reset(),
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              if (recommendations.rankedTracks.isNotEmpty)
                                _LiveTracksSection(
                                  tracks: recommendations.rankedTracks
                                      .take(8)
                                      .map((r) => r.track)
                                      .toList(),
                                  reasonsByTrackId: {
                                    for (final r
                                        in recommendations.rankedTracks)
                                      r.track.id: r.primaryReason,
                                  },
                                  isWide: isWide,
                                  activeTrackId: activeTrackId,
                                  isPlaying: isPlaying,
                                  likedIds: likedIds,
                                  downloadedIds: {
                                    for (final r in dlState.records) r.trackId,
                                  },
                                  progressByTrackId: dlState.progressByTrackId,
                                  onDownload: (track) =>
                                      triggerTrackDownload(context, ref, track),
                                  onTap: (track) => playRealTrack(
                                    track,
                                    customQueue: recommendations.rankedTracks
                                        .map((r) => r.track)
                                        .toList(),
                                  ),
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
                                  onMoreActions: (track) =>
                                      showTrackActionsSheet(
                                        context,
                                        ref,
                                        track: track,
                                        queueContext: recommendations
                                            .rankedTracks
                                            .map((r) => r.track)
                                            .toList(),
                                      ),
                                )
                              else
                                _RecommendedTracksSection(
                                  tracks: filteredTracks,
                                  isWide: isWide,
                                  activeTrackId: activeTrackId,
                                  isPlaying: isPlaying,
                                  likedIds: likedIds,
                                  onTap: handleTrackTap,
                                  onToggleLike: (track) =>
                                      playerNotifier.toggleLikeTrack(
                                        PlayableItem.fromMockTrack(
                                          track,
                                        ).toTrack(),
                                      ),
                                  onAddToPlaylist: (track) =>
                                      showAddToPlaylistSheet(
                                        context,
                                        PlayableItem.fromMockTrack(
                                          track,
                                        ).toTrack(),
                                      ),
                                  onViewLyrics: (track) => showMuseLyricsSheet(
                                    context,
                                    title: track.title,
                                    artist: track.artist,
                                    album: track.album,
                                    duration: track.duration,
                                    localFilePath: track.localFilePath,
                                  ),
                                  onMoreActions: (track) =>
                                      showTrackActionsSheet(
                                        context,
                                        ref,
                                        track: PlayableItem.fromMockTrack(
                                          track,
                                        ).toTrack(),
                                        queueContext: [
                                          for (final t in filteredTracks)
                                            PlayableItem.fromMockTrack(
                                              t,
                                            ).toTrack(),
                                        ],
                                      ),
                                ),
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          8 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MuseSectionHeader(
                                title: 'Popular Artists',
                                subtitle:
                                    'Open full Artist Profiles, albums & songs',
                                actionLabel: 'Radio',
                                onAction: () => context.go(RoutePaths.radio),
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              if (liveArtists.isNotEmpty)
                                SizedBox(
                                  height: 196,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: liveArtists.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: MuseSpacing.md),
                                    itemBuilder: (_, i) {
                                      final artist = liveArtists[i];
                                      return MuseMediaCard(
                                        width: 126,
                                        title: artist.name,
                                        subtitle: 'Artist',
                                        accentColor:
                                            artist.providerType.accentColor,
                                        imageUrl: artist.artworkUrl,
                                        monogram: artist.initials,
                                        isCircular: true,
                                        onTap: () => showArtistDetailSheet(
                                          context,
                                          artist,
                                        ),
                                      );
                                    },
                                  ),
                                )
                              else
                                SizedBox(
                                  height: 196,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount:
                                        MockHomeCatalog.popularArtists.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: MuseSpacing.md),
                                    itemBuilder: (_, i) {
                                      final artist =
                                          MockHomeCatalog.popularArtists[i];
                                      return MuseMediaCard(
                                        width: 126,
                                        title: artist.name,
                                        subtitle: artist.genre,
                                        accentColor: artist.accentColor,
                                        monogram: artist.initials,
                                        isCircular: true,
                                        onTap: () => showArtistDetailSheet(
                                          context,
                                          Artist(
                                            id: artist.id,
                                            name: artist.name,
                                            providerType:
                                                MusicProviderType.youtube,
                                            providerArtistId: artist.id,
                                            genres: [artist.genre],
                                            country: artist.country,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          9 => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MuseSectionHeader(
                                title: 'New Discoveries',
                                subtitle: liveAlbums.isNotEmpty
                                    ? 'Fresh singles & trending releases'
                                    : 'Global charts & Electro energy',
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              if (liveAlbums.isNotEmpty)
                                _StructuredCardGrid(
                                  availableWidth:
                                      width - (horizontalPadding * 2),
                                  itemCount: liveAlbums.take(4).length,
                                  itemBuilder: (i) {
                                    final album = liveAlbums[i];
                                    return _SquareGridCard(
                                      title: album.title,
                                      subtitle: album.artistName,
                                      accentColor:
                                          album.providerType.accentColor,
                                      imageUrl: album.artworkUrl,
                                      fallbackIcon: Icons.album_rounded,
                                      badgeLabel: 'NEW',
                                      onTap: () =>
                                          showAlbumDetailSheet(context, album),
                                    );
                                  },
                                )
                              else
                                _StructuredCardGrid(
                                  availableWidth:
                                      width - (horizontalPadding * 2),
                                  itemCount:
                                      MockHomeCatalog.newDiscoveries.length,
                                  itemBuilder: (i) {
                                    final release =
                                        MockHomeCatalog.newDiscoveries[i];
                                    return _SquareGridCard(
                                      title: release.title,
                                      subtitle: release.subtitle,
                                      accentColor: release.coverColor,
                                      imageUrl: artworkForGenre(
                                        release.genre,
                                        i + 4,
                                      ),
                                      fallbackIcon: release.coverIcon,
                                      badgeLabel: release.badgeText,
                                      onTap: () => handleCollectionTap(release),
                                    );
                                  },
                                ),
                              const SizedBox(height: MuseSpacing.xxl),
                            ],
                          ),
                          _ => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const MuseSectionHeader(
                                title: 'Browse Categories',
                                subtitle:
                                    'Bollywood, Punjabi, English, Electro & Global charts',
                              ),
                              const SizedBox(height: MuseSpacing.md),
                              _GenreCollectionsGrid(
                                availableWidth: width - (horizontalPadding * 2),
                                selectedFilter: selectedFilter,
                                onSelectGenre: (genreName) {
                                  ref
                                      .read(homeFilterProvider.notifier)
                                      .select(genreName);
                                  if (isLiveHome) {
                                    ref
                                        .read(homeDiscoveryProvider.notifier)
                                        .loadForFilter(genreName);
                                  }
                                },
                              ),
                              const SizedBox(height: MuseSpacing.lg),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () =>
                                      context.push(RoutePaths.libraryIndie),
                                  icon: const Icon(
                                    Icons.eco_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Browse Creative Commons & Indie',
                                  ),
                                ),
                              ),
                              const SizedBox(height: MuseSpacing.xxxl),
                            ],
                          ),
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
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

// ── Play Something Discovery Card ───────────────────────────────────────

class _PlaySomethingCard extends StatelessWidget {
  const _PlaySomethingCard({
    required this.interests,
    required this.onPlaySomething,
    required this.onSelectInterest,
  });

  final List<String> interests;
  final VoidCallback onPlaySomething;
  final ValueChanged<String> onSelectInterest;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final primary = context.musePrimary;
    final primaryLight = context.musePrimaryLight;
    return GlassContainer(
      borderRadius: MuseSpacing.borderRadiusLg,
      enableBlur: false,
      fillAlpha: 0.88,
      tintColor: const Color(0xFF13141D),
      borderColor: Colors.white.withValues(alpha: 0.14),
      glowColor: primary,
      glowBlur: 16,
      padding: const EdgeInsets.symmetric(
        horizontal: MuseSpacing.md,
        vertical: MuseSpacing.md - 2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  gradient: context.musePrimaryGradient,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: MuseColors.background,
                  size: 15,
                ),
              ),
              const SizedBox(width: MuseSpacing.sm),
              Expanded(
                child: Text(
                  'Quick Start · Your Interests',
                  style: textTheme.labelLarge?.copyWith(
                    color: MuseColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: MuseSpacing.sm),
              ElevatedButton.icon(
                onPressed: onPlaySomething,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: MuseColors.background,
                  padding: const EdgeInsets.symmetric(
                    horizontal: MuseSpacing.md,
                    vertical: 6,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 17),
                label: const Text('Play Something'),
              ),
            ],
          ),
          if (interests.isNotEmpty) ...[
            const SizedBox(height: MuseSpacing.sm + 2),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: interests.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: MuseSpacing.xs + 2),
                itemBuilder: (_, i) {
                  final interest = interests[i];
                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    backgroundColor: const Color(0xFF1E202C),
                    side: BorderSide(color: primary.withValues(alpha: 0.30)),
                    shape: const RoundedRectangleBorder(
                      borderRadius: MuseSpacing.borderRadiusRound,
                    ),
                    avatar: Icon(
                      interest.toLowerCase() == 'electro'
                          ? Icons.bolt_rounded
                          : Icons.explore_outlined,
                      size: 14,
                      color: primaryLight,
                    ),
                    label: Text(
                      interest,
                      style: textTheme.labelSmall?.copyWith(
                        color: MuseColors.textPrimary,
                      ),
                    ),
                    onPressed: () => onSelectInterest(interest),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Responsive 2-Column Square Grid Cards ───────────────────────────────

class _StructuredCardGrid extends StatelessWidget {
  const _StructuredCardGrid({
    required this.availableWidth,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double availableWidth;
  final int itemCount;
  final Widget Function(int index) itemBuilder;

  @override
  Widget build(BuildContext context) {
    final crossAxisCount = availableWidth >= 900
        ? 4
        : availableWidth >= 600
        ? 3
        : 2;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: MuseSpacing.md,
        crossAxisSpacing: MuseSpacing.md,
        childAspectRatio: 0.78,
      ),
      itemCount: itemCount,
      itemBuilder: (_, i) => itemBuilder(i),
    );
  }
}

class _SquareGridCard extends StatefulWidget {
  const _SquareGridCard({
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.onTap,
    this.imageUrl,
    this.fallbackIcon = Icons.music_note_rounded,
    this.badgeLabel,
    this.onSave,
  });

  final String title;
  final String subtitle;
  final Color accentColor;
  final VoidCallback onTap;
  final String? imageUrl;
  final IconData fallbackIcon;
  final String? badgeLabel;
  final VoidCallback? onSave;

  @override
  State<_SquareGridCard> createState() => _SquareGridCardState();
}

class _SquareGridCardState extends State<_SquareGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: museGlassCardDecoration(
              hovered: _hovered,
              accentColor: widget.accentColor,
              borderRadius: MuseSpacing.borderRadiusLg,
            ),
            child: Padding(
              padding: const EdgeInsets.all(MuseSpacing.sm + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final size = constraints.biggest.shortestSide;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Center(
                              child: MuseArtwork(
                                size: size,
                                accentColor: widget.accentColor,
                                imageUrl: widget.imageUrl,
                                fallbackIcon: widget.fallbackIcon,
                                borderRadius: MuseSpacing.borderRadiusMd,
                              ),
                            ),
                            if (widget.badgeLabel != null)
                              Positioned(
                                top: 6,
                                left: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: MuseColors.background.withValues(
                                      alpha: 0.82,
                                    ),
                                    borderRadius: MuseSpacing.borderRadiusSm,
                                  ),
                                  child: Text(
                                    widget.badgeLabel!,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: MuseColors.primaryLight,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 9.5,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.onSave != null)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: InkWell(
                                  onTap: widget.onSave,
                                  borderRadius: MuseSpacing.borderRadiusRound,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: MuseColors.background.withValues(
                                        alpha: 0.82,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.playlist_add_rounded,
                                      color: MuseColors.textPrimary,
                                      size: 16,
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              right: 6,
                              bottom: 6,
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: MuseColors.background.withValues(
                                    alpha: 0.78,
                                  ),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: MuseColors.primaryLight,
                                  size: 18,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: MuseSpacing.sm),
                  Text(
                    widget.title,
                    style: textTheme.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    widget.subtitle,
                    style: textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
            selectedColor: context.musePrimaryContainer,
            backgroundColor: MuseColors.surfaceVariant,
            side: BorderSide(
              color: selected ? context.musePrimary : MuseColors.borderSubtle,
            ),
            labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected
                  ? context.musePrimaryLight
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

// ── Quick Picks Compact 2-Column Grid ──────────────────────────────────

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
    // Horizontal sliding 3-row quick-pick grid so 15+ songs can be swiped smoothly.
    final cardWidth = availableWidth >= 900
        ? 300.0
        : (availableWidth * 0.74).clamp(236.0, 310.0);

    return SizedBox(
      height: 194,
      child: GridView.builder(
        scrollDirection: Axis.horizontal,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: MuseSpacing.sm,
          crossAxisSpacing: MuseSpacing.sm,
          mainAxisExtent: cardWidth,
        ),
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          return _QuickPickTile(
            entry: entry,
            isActive: entry.id == activeTrackId,
          );
        },
      ),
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

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.entry.onTap,
          child: DecoratedBox(
            decoration: museGlassCardDecoration(
              highlighted: widget.isActive,
              hovered: _hovered,
              accentColor: widget.entry.accentColor,
              borderRadius: MuseSpacing.borderRadiusMd,
            ),
            child: Row(
              children: [
                MuseArtwork(
                  size: 56,
                  accentColor: widget.entry.accentColor,
                  imageUrl: widget.entry.imageUrl,
                  fallbackIcon: widget.entry.fallbackIcon,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(MuseSpacing.radiusMd),
                    bottomLeft: Radius.circular(MuseSpacing.radiusMd),
                  ),
                ),
                const SizedBox(width: MuseSpacing.sm + 2),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: MuseSpacing.sm),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.entry.title,
                          style: textTheme.labelLarge?.copyWith(
                            color: widget.isActive
                                ? context.musePrimaryLight
                                : MuseColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          widget.entry.subtitle,
                          style: textTheme.bodySmall?.copyWith(fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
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
    required this.activeTrackId,
    required this.isPlaying,
    required this.likedIds,
    required this.onTap,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
    required this.onDownload,
    required this.onMoreActions,
    this.downloadedIds = const {},
    this.progressByTrackId = const {},
    this.reasonsByTrackId = const {},
  });

  final List<Track> tracks;
  final bool isWide;
  final String activeTrackId;
  final bool isPlaying;
  final Set<String> likedIds;
  final ValueChanged<Track> onTap;
  final ValueChanged<Track> onToggleLike;
  final ValueChanged<Track> onAddToPlaylist;
  final ValueChanged<Track> onViewLyrics;
  final ValueChanged<Track> onDownload;
  final ValueChanged<Track> onMoreActions;
  final Set<String> downloadedIds;
  final Map<String, double> progressByTrackId;
  final Map<String, String> reasonsByTrackId;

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
        final sourceLabel = primary == null || primary.isPreviewClip
            ? ''
            : primary.providerType.uiLabel;
        final reason = reasonsByTrackId[track.id];
        final extraSuffix = reason != null && reason.isNotEmpty
            ? ' · $reason'
            : (track.genres.isNotEmpty ? ' · ${track.genres.first}' : '');

        return MuseTrackTile(
          title: track.title,
          subtitle: '${track.artistName}$extraSuffix',
          accentColor: accentColor,
          imageUrl: track.artworkUrl,
          sourceLabel: sourceLabel,
          sourceColor: accentColor,
          isPlayable: track.isPlayable,
          isActive: activeTrackId == track.id,
          isPlaying: isPlaying,
          isLiked: likedIds.contains(track.id),
          isDownloaded: downloadedIds.contains(track.id),
          downloadProgress: progressByTrackId[track.id],
          onDownload: () => onDownload(track),
          duration: track.duration,
          onTap: () => onTap(track),
          onToggleLike: () => onToggleLike(track),
          onAddToPlaylist: () => onAddToPlaylist(track),
          onViewLyrics: () => onViewLyrics(track),
          onMoreActions: () => onMoreActions(track),
        );
      },
    );
  }
}

class _RecommendedTracksSection extends StatelessWidget {
  const _RecommendedTracksSection({
    required this.tracks,
    required this.isWide,
    required this.activeTrackId,
    required this.isPlaying,
    required this.likedIds,
    required this.onTap,
    required this.onToggleLike,
    required this.onAddToPlaylist,
    required this.onViewLyrics,
    required this.onMoreActions,
  });

  final List<MockTrack> tracks;
  final bool isWide;
  final String activeTrackId;
  final bool isPlaying;
  final Set<String> likedIds;
  final ValueChanged<MockTrack> onTap;
  final ValueChanged<MockTrack> onToggleLike;
  final ValueChanged<MockTrack> onAddToPlaylist;
  final ValueChanged<MockTrack> onViewLyrics;
  final ValueChanged<MockTrack> onMoreActions;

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
      subtitle: '${track.artist} · ${track.genre}',
      accentColor: track.coverColor,
      fallbackIcon: track.coverIcon,
      sourceLabel: '',
      sourceColor: track.source.accentColor,
      isPlayable: track.source.isPlayable,
      isActive: activeTrackId == track.id,
      isPlaying: isPlaying,
      isLiked: likedIds.contains(track.id),
      duration: track.duration,
      onTap: () => onTap(track),
      onToggleLike: () => onToggleLike(track),
      onAddToPlaylist: () => onAddToPlaylist(track),
      onViewLyrics: () => onViewLyrics(track),
      onMoreActions: () => onMoreActions(track),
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
    final crossAxisCount = availableWidth >= 820 ? 3 : 2;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: MuseSpacing.sm,
        crossAxisSpacing: MuseSpacing.sm,
        mainAxisExtent: 74,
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

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(
              horizontal: MuseSpacing.md,
              vertical: MuseSpacing.sm,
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
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: widget.genre.accentColor.withValues(alpha: 0.45),
                    borderRadius: MuseSpacing.borderRadiusSm,
                  ),
                  child: Icon(widget.genre.icon, color: Colors.white, size: 18),
                ),
                const SizedBox(width: MuseSpacing.sm + 2),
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
                      Text(
                        widget.genre.subtitle,
                        style: textTheme.bodySmall?.copyWith(fontSize: 11),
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
              'No mixes match "$filter" yet.',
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
    return GlassContainer(
      padding: const EdgeInsets.fromLTRB(
        MuseSpacing.md,
        MuseSpacing.sm + 2,
        MuseSpacing.xs,
        MuseSpacing.sm + 2,
      ),
      borderRadius: MuseSpacing.borderRadiusLg,
      enableBlur: false,
      fillAlpha: 0.85,
      borderColor: MuseColors.primary.withValues(alpha: 0.35),
      glowColor: MuseColors.primary,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: const BoxDecoration(
              gradient: MuseColors.primaryGradient,
              borderRadius: MuseSpacing.borderRadiusSm,
            ),
            child: const Icon(
              Icons.music_note_rounded,
              size: 20,
              color: MuseColors.background,
            ),
          ),
          const SizedBox(width: MuseSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Connect Song Search API Key',
                  style: textTheme.labelLarge,
                ),
                Text(
                  'Paste your Music API key in Settings to discover and stream full-length songs.',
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

// ── Curated Playlist Sheet ─────────────────────────────────────────────

class _CuratedPlaylistSheet extends ConsumerStatefulWidget {
  const _CuratedPlaylistSheet({
    required this.playlist,
    required this.artworkUrl,
    required this.onPlayTracks,
  });

  final MockCollectionItem playlist;
  final String? artworkUrl;
  final Future<void> Function(Track track, List<Track> allTracks) onPlayTracks;

  @override
  ConsumerState<_CuratedPlaylistSheet> createState() =>
      _CuratedPlaylistSheetState();
}

class _CuratedPlaylistSheetState extends ConsumerState<_CuratedPlaylistSheet> {
  late final Future<List<Track>> _tracksFuture;

  @override
  void initState() {
    super.initState();
    _tracksFuture = ref
        .read(homeDiscoveryProvider.notifier)
        .loadPlaylistTracks(
          query: widget.playlist.searchQuery ?? widget.playlist.title,
          genre: widget.playlist.genre,
        );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final activeTrackId = ref.watch(
      playerProvider.select((s) => s.currentItem?.id ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final likedIds = ref.watch(playerProvider.select((s) => s.likedIds));
    final playerNotifier = ref.read(playerProvider.notifier);
    final dlState = ref.watch(downloadControllerProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollController) {
        return GlassContainer(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(MuseSpacing.radiusXl),
          ),
          enableBlur: false,
          fillAlpha: 0.95,
          padding: const EdgeInsets.fromLTRB(
            MuseSpacing.lg,
            MuseSpacing.md,
            MuseSpacing.lg,
            MuseSpacing.lg,
          ),
          child: FutureBuilder<List<Track>>(
            future: _tracksFuture,
            builder: (context, snapshot) {
              final tracks = snapshot.data ?? const <Track>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.24),
                        borderRadius: MuseSpacing.borderRadiusRound,
                      ),
                    ),
                  ),
                  const SizedBox(height: MuseSpacing.lg),
                  Row(
                    children: [
                      MuseArtwork(
                        size: 74,
                        accentColor: widget.playlist.coverColor,
                        imageUrl: widget.artworkUrl,
                        fallbackIcon: widget.playlist.coverIcon,
                        borderRadius: MuseSpacing.borderRadiusMd,
                      ),
                      const SizedBox(width: MuseSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.playlist.title,
                              style: textTheme.headlineSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.playlist.subtitle,
                              style: textTheme.bodySmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (tracks.isNotEmpty) ...[
                              const SizedBox(height: MuseSpacing.sm),
                              ElevatedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  widget.onPlayTracks(tracks.first, tracks);
                                },
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: Text('Play All (${tracks.length})'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: MuseSpacing.lg),
                  const Divider(height: 1),
                  const SizedBox(height: MuseSpacing.sm),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (tracks.isEmpty)
                    Expanded(
                      child: Center(
                        child: Text(
                          'No playable tracks available right now.',
                          style: textTheme.bodyMedium,
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.separated(
                        controller: scrollController,
                        itemCount: tracks.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: MuseSpacing.sm),
                        itemBuilder: (_, i) {
                          final track = tracks[i];
                          return MuseTrackTile(
                            title: track.title,
                            subtitle: track.artistName,
                            accentColor: widget.playlist.coverColor,
                            sourceLabel: '',
                            sourceColor: widget.playlist.coverColor,
                            imageUrl: track.artworkUrl,
                            duration: track.duration,
                            isPlayable: track.isPlayable,
                            isActive: activeTrackId == track.id,
                            isPlaying: isPlaying,
                            isLiked: likedIds.contains(track.id),
                            isDownloaded: dlState.isDownloaded(track.id),
                            downloadProgress: dlState.progressFor(track.id),
                            onDownload: () =>
                                triggerTrackDownload(context, ref, track),
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onPlayTracks(track, tracks);
                            },
                            onToggleLike: () =>
                                playerNotifier.toggleLikeTrack(track),
                            onAddToPlaylist: () =>
                                showAddToPlaylistSheet(context, track),
                            onViewLyrics: () => showMuseLyricsSheet(
                              context,
                              title: track.title,
                              artist: track.artistName,
                              album: track.albumTitle,
                              duration: track.duration,
                            ),
                            onMoreActions: () => showTrackActionsSheet(
                              context,
                              ref,
                              track: track,
                              queueContext: tracks,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

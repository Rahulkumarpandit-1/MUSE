import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shimmer/shimmer.dart';

import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/source_badge.dart';
import '../../../shared/widgets/track_actions_sheet.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../library/domain/library_models.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';
import '../domain/radio_models.dart';
import 'radio_controller.dart';

/// Radio & Discovery screen — live Radio Browser stations by genre, language,
/// and country, plus continuous Artist Radio generation.
class RadioScreen extends ConsumerStatefulWidget {
  const RadioScreen({super.key});

  @override
  ConsumerState<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends ConsumerState<RadioScreen> {
  late final TextEditingController _inputController;

  @override
  void initState() {
    super.initState();
    _inputController = TextEditingController();
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  void _submitInput(RadioMode mode) {
    final text = _inputController.text.trim();
    final notifier = ref.read(radioControllerProvider.notifier);
    if (mode == RadioMode.artist) {
      notifier.startArtistRadio(text, autoPlay: true);
    } else if (text.isEmpty && mode == RadioMode.stations) {
      notifier.loadPopularStations();
    } else if (text.isNotEmpty) {
      notifier.loadFacetMix(mode: mode, facet: text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(radioControllerProvider);
    final notifier = ref.read(radioControllerProvider.notifier);
    final activeTrackId = ref.watch(
      playerProvider.select((s) => s.currentItem?.id ?? ''),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final likedIds = ref.watch(playerProvider.select((s) => s.likedIds));
    final playerNotifier = ref.read(playerProvider.notifier);
    final libSnapshot =
        ref.watch(libraryControllerProvider).value ?? const LibrarySnapshot();

    ref.listen<String>(radioControllerProvider.select((s) => s.activeFacet), (
      _,
      next,
    ) {
      if (_inputController.text != next) {
        _inputController.text = next;
        _inputController.selection = TextSelection.collapsed(
          offset: next.length,
        );
      }
    });

    final followedArtistSeeds = libSnapshot.followedArtists
        .map((e) => e.artist.name)
        .toList();
    final artistSeeds = {
      ...followedArtistSeeds,
      ...RadioDiscoveryPresets.sampleArtists,
    }.toList();

    final facetChips = switch (state.mode) {
      RadioMode.genre => RadioDiscoveryPresets.genres,
      RadioMode.language => RadioDiscoveryPresets.languages,
      RadioMode.country => RadioDiscoveryPresets.countries,
      RadioMode.extendedMixes => RadioDiscoveryPresets.extendedMixCategories,
      RadioMode.artist => artistSeeds,
      RadioMode.stations => const <String>[],
    };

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
                toolbarHeight: MuseSpacing.appBarHeight,
                titleSpacing: horizontalPadding,
                title: Text('Singer Stations', style: textTheme.headlineMedium),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Refresh stations',
                    onPressed: () {
                      if (state.mode == RadioMode.artist) {
                        notifier.startArtistRadio(
                          state.activeFacet.isNotEmpty
                              ? state.activeFacet
                              : RadioDiscoveryPresets.sampleArtists.first,
                          autoPlay: false,
                        );
                      } else if (state.activeFacet.isNotEmpty) {
                        notifier.loadFacetMix(
                          mode: state.mode,
                          facet: state.activeFacet,
                        );
                      } else {
                        notifier.loadPopularStations();
                      }
                    },
                  ),
                  SizedBox(width: horizontalPadding - MuseSpacing.sm),
                ],
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                sliver: SliverList.list(
                  children: [
                    // ── Hero Banner ─────────────────────────────
                    _FeaturedRadioBanner(
                      mode: state.mode,
                      mix: state.mix,
                      onPlayMix:
                          state.mix != null && state.mix!.hasPlayableItems
                          ? () => notifier.playMix(state.mix!)
                          : null,
                    ),
                    const SizedBox(height: MuseSpacing.xl),

                    // ── Radio Modes Selector ────────────────────
                    Wrap(
                      spacing: MuseSpacing.sm,
                      runSpacing: MuseSpacing.sm,
                      children: [
                        for (final mode in RadioMode.values)
                          ChoiceChip(
                            avatar: Icon(
                              mode.icon,
                              size: 16,
                              color: mode == state.mode
                                  ? context.musePrimaryLight
                                  : MuseColors.textSecondary,
                            ),
                            label: Text(mode.label),
                            selected: mode == state.mode,
                            onSelected: (_) => notifier.setMode(mode),
                            selectedColor: context.musePrimaryContainer,
                            backgroundColor: MuseColors.surfaceVariant,
                            side: BorderSide(
                              color: mode == state.mode
                                  ? context.musePrimary
                                  : MuseColors.borderSubtle,
                            ),
                            labelStyle: textTheme.labelMedium?.copyWith(
                              color: mode == state.mode
                                  ? context.musePrimaryLight
                                  : MuseColors.textSecondary,
                            ),
                            showCheckmark: false,
                            shape: const RoundedRectangleBorder(
                              borderRadius: MuseSpacing.borderRadiusRound,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: MuseSpacing.md),

                    // ── Seed / Filter Input ─────────────────────
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => _submitInput(state.mode),
                            decoration: InputDecoration(
                              hintText: switch (state.mode) {
                                RadioMode.stations =>
                                  'Filter Radio Browser by tag or station name…',
                                RadioMode.artist =>
                                  'Enter artist name for Artist Radio…',
                                RadioMode.genre =>
                                  'Enter any genre/tag (e.g. synthwave, celtic)…',
                                RadioMode.language =>
                                  'Enter language (e.g. Hindi, French, Japanese)…',
                                RadioMode.country =>
                                  'Enter country (e.g. India, Brazil, Japan)…',
                                RadioMode.extendedMixes =>
                                  'Enter mix mood or category (e.g. Electro, Bollywood, Chill)…',
                              },
                              prefixIcon: Icon(
                                state.mode.icon,
                                color: MuseColors.textTertiary,
                              ),
                              suffixIcon: _inputController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close_rounded),
                                      tooltip: 'Clear filter',
                                      onPressed: () {
                                        _inputController.clear();
                                        if (state.mode == RadioMode.stations) {
                                          notifier.loadPopularStations();
                                        }
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: MuseSpacing.sm),
                        ElevatedButton(
                          onPressed: () => _submitInput(state.mode),
                          child: Text(
                            state.mode == RadioMode.artist
                                ? 'Start'
                                : 'Explore',
                          ),
                        ),
                      ],
                    ),

                    // ── Quick Presets ───────────────────────────
                    if (facetChips.isNotEmpty) ...[
                      const SizedBox(height: MuseSpacing.md),
                      Wrap(
                        spacing: MuseSpacing.sm,
                        runSpacing: MuseSpacing.sm,
                        children: facetChips.map((facet) {
                          final selected =
                              state.activeFacet.toLowerCase() ==
                              facet.toLowerCase();
                          return ChoiceChip(
                            label: Text(facet),
                            selected: selected,
                            onSelected: (_) {
                              if (state.mode == RadioMode.artist) {
                                notifier.startArtistRadio(facet);
                              } else {
                                notifier.loadFacetMix(
                                  mode: state.mode,
                                  facet: facet,
                                );
                              }
                            },
                            selectedColor: context.musePrimaryContainer,
                            backgroundColor: MuseColors.surfaceVariant,
                            side: BorderSide(
                              color: selected
                                  ? context.musePrimary
                                  : MuseColors.borderSubtle,
                            ),
                            showCheckmark: false,
                            shape: const RoundedRectangleBorder(
                              borderRadius: MuseSpacing.borderRadiusRound,
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: MuseSpacing.xl),

                    // ── Content State ───────────────────────────
                    if (state.isLoading)
                      const _RadioLoadingSkeleton()
                    else if (state.errorMessage != null)
                      _RadioErrorCard(
                        message: state.errorMessage!,
                        onRetry: () {
                          if (state.activeFacet.isNotEmpty) {
                            notifier.loadFacetMix(
                              mode: state.mode,
                              facet: state.activeFacet,
                            );
                          } else {
                            notifier.loadPopularStations();
                          }
                        },
                      )
                    else if (state.mix == null)
                      _RadioIdleCard(
                        onLoadPopular: notifier.loadPopularStations,
                      )
                    else ...[
                      _RadioMixContent(
                        ref: ref,
                        mix: state.mix!,
                        activeTrackId: activeTrackId,
                        isPlaying: isPlaying,
                        isLiked: likedIds.contains,
                        isStationSaved: libSnapshot.isStationSaved,
                        onPlayMixItem: (index) =>
                            notifier.playMix(state.mix!, startIndex: index),
                        onToggleLikeTrack: playerNotifier.toggleLikeItem,
                        onStationTap: (station) async {
                          final started = await notifier.playStation(
                            station,
                            state.mix!.stations,
                          );
                          if (!started && context.mounted) {
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '"${station.name}" stream is currently offline or invalid.',
                                  ),
                                ),
                              );
                          }
                        },
                        onToggleSaveStation: (station) => ref
                            .read(libraryControllerProvider.notifier)
                            .toggleSaveStation(station),
                      ),
                    ],
                    const SizedBox(height: MuseSpacing.huge),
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

class _FeaturedRadioBanner extends StatelessWidget {
  const _FeaturedRadioBanner({
    required this.mode,
    required this.mix,
    required this.onPlayMix,
  });

  final RadioMode mode;
  final GeneratedRadioMix? mix;
  final VoidCallback? onPlayMix;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 148),
      decoration: const BoxDecoration(
        borderRadius: MuseSpacing.borderRadiusLg,
        gradient: LinearGradient(
          colors: [Color(0xFF1A3A5C), Color(0xFF0D1B2A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.all(MuseSpacing.xl),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Singer Stations & Mixes',
                  style: textTheme.headlineMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: MuseSpacing.xs),
                Text(
                  mix?.subtitle ?? mode.subtitle,
                  style: textTheme.bodyMedium?.copyWith(
                    color: MuseColors.textSecondary,
                  ),
                ),
                if (onPlayMix != null) ...[
                  const SizedBox(height: MuseSpacing.md),
                  ElevatedButton.icon(
                    onPressed: onPlayMix,
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text('Play Mix (${mix!.playableItems.length})'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: MuseSpacing.md),
          Icon(mode.icon, size: 54, color: MuseColors.primary),
        ],
      ),
    );
  }
}

class _RadioMixContent extends StatelessWidget {
  const _RadioMixContent({
    required this.ref,
    required this.mix,
    required this.activeTrackId,
    required this.isPlaying,
    required this.isLiked,
    required this.isStationSaved,
    required this.onPlayMixItem,
    required this.onToggleLikeTrack,
    required this.onStationTap,
    required this.onToggleSaveStation,
  });

  final WidgetRef ref;
  final GeneratedRadioMix mix;
  final String activeTrackId;
  final bool isPlaying;
  final bool Function(String id) isLiked;
  final bool Function(String stationId) isStationSaved;
  final ValueChanged<int> onPlayMixItem;
  final ValueChanged<PlayableItem> onToggleLikeTrack;
  final ValueChanged<RadioStation> onStationTap;
  final ValueChanged<RadioStation> onToggleSaveStation;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final mixTracks = mix.playableItems.where((e) => !e.isLiveStream).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (mix.warnings.isNotEmpty) ...[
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
                  Icons.info_outline_rounded,
                  color: MuseColors.warning,
                  size: 18,
                ),
                const SizedBox(width: MuseSpacing.sm),
                Expanded(
                  child: Text(
                    mix.warnings.join(' · '),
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

        if (mixTracks.isNotEmpty) ...[
          MuseSectionHeader(
            title: '${mix.title} · Tracks',
            subtitle: '${mixTracks.length} playable track(s)',
          ),
          const SizedBox(height: MuseSpacing.md),
          for (int i = 0; i < mix.playableItems.length; i++)
            if (!mix.playableItems[i].isLiveStream) ...[
              Builder(
                builder: (context) {
                  final item = mix.playableItems[i];
                  return MuseTrackTile(
                    title: item.title,
                    subtitle: [
                      item.artist,
                      if (item.genres.isNotEmpty) item.genres.first,
                    ].join(' · '),
                    accentColor: item.accentColor,
                    imageUrl: item.artworkUrl,
                    sourceLabel: item.displaySourceLabel,
                    sourceColor: item.accentColor,
                    isPlayable: item.isPlayable,
                    isActive: activeTrackId == item.id,
                    isPlaying: isPlaying,
                    isLiked: isLiked(item.id),
                    duration: item.duration,
                    fallbackIcon: item.fallbackIcon,
                    onTap: () => onPlayMixItem(i),
                    onToggleLike: () => onToggleLikeTrack(item),
                    onAddToPlaylist: () =>
                        showAddToPlaylistSheet(context, item.toTrack()),
                    onViewLyrics: () => showMuseLyricsSheet(
                      context,
                      title: item.title,
                      artist: item.artist,
                      album: item.album,
                      duration: item.duration,
                      localFilePath: item.localFilePath,
                    ),
                    onMoreActions: () => showTrackActionsSheet(
                      context,
                      ref,
                      track: item.toTrack(),
                      queueContext: [for (final t in mixTracks) t.toTrack()],
                    ),
                  );
                },
              ),
              const SizedBox(height: MuseSpacing.sm),
            ],
          const SizedBox(height: MuseSpacing.xl),
        ],

        if (mix.mode != RadioMode.artist || mixTracks.isEmpty) ...[
          MuseSectionHeader(
            title: mix.mode == RadioMode.stations
                ? mix.title
                : 'Matching Stations',
            subtitle: mix.stations.isEmpty
                ? 'No matching live stations returned'
                : '${mix.stations.length} station(s)'
                      '${mix.offlineStationCount > 0 ? ' · ${mix.offlineStationCount} offline' : ''}',
          ),
          const SizedBox(height: MuseSpacing.md),

          if (mix.stations.isEmpty && mixTracks.isEmpty)
            Container(
              padding: const EdgeInsets.all(MuseSpacing.xl),
              decoration: BoxDecoration(
                color: MuseColors.surfaceVariant,
                borderRadius: MuseSpacing.borderRadiusLg,
                border: Border.all(color: MuseColors.borderSubtle),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.radio_outlined,
                    size: 44,
                    color: MuseColors.textTertiary,
                  ),
                  const SizedBox(height: MuseSpacing.sm),
                  Text(
                    'No playable streams matched "${mix.title}".',
                    style: textTheme.titleSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: MuseSpacing.xs),
                  Text(
                    'Try searching another singer, language, or category.',
                    style: textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            for (final station in mix.stations) ...[
              _RadioStationCard(
                station: station,
                isActive: activeTrackId == station.id,
                isPlaying: isPlaying,
                isSaved: isStationSaved(station.id),
                onTap: () => onStationTap(station),
                onToggleSave: () => onToggleSaveStation(station),
              ),
              const SizedBox(height: MuseSpacing.sm),
            ],
        ],

        if (mix.metadataTracks.isNotEmpty) ...[
          const SizedBox(height: MuseSpacing.xl),
          const MuseSectionHeader(
            title: 'Metadata Releases (Not Directly Streamable)',
            subtitle:
                'From MusicBrainz — metadata only without audio stream URLs',
          ),
          const SizedBox(height: MuseSpacing.sm),
          for (final track in mix.metadataTracks.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: MuseSpacing.xs),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: MuseSpacing.md,
                ),
                tileColor: MuseColors.surfaceVariant,
                shape: const RoundedRectangleBorder(
                  borderRadius: MuseSpacing.borderRadiusMd,
                ),
                leading: MuseArtwork(
                  size: 42,
                  accentColor:
                      track.primarySource?.providerType.accentColor ??
                      MuseColors.tertiary,
                  imageUrl: track.artworkUrl,
                  borderRadius: MuseSpacing.borderRadiusSm,
                ),
                title: Text(track.title, style: textTheme.titleSmall),
                subtitle: Text(track.artistName, style: textTheme.bodySmall),
                trailing: const SourceBadge(
                  label: 'Metadata Only',
                  accentColor: MuseColors.tertiary,
                  compact: true,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _RadioStationCard extends StatelessWidget {
  const _RadioStationCard({
    required this.station,
    required this.isActive,
    required this.isPlaying,
    required this.isSaved,
    required this.onTap,
    required this.onToggleSave,
  });

  final RadioStation station;
  final bool isActive;
  final bool isPlaying;
  final bool isSaved;
  final VoidCallback onTap;
  final VoidCallback onToggleSave;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final radioColor = MusicProviderType.radioBrowser.accentColor;

    return Material(
      color: isActive
          ? MuseColors.primaryContainer.withValues(alpha: 0.45)
          : MuseColors.surfaceVariant,
      shape: RoundedRectangleBorder(
        borderRadius: MuseSpacing.borderRadiusMd,
        side: BorderSide(
          color: isActive
              ? MuseColors.primary.withValues(alpha: 0.5)
              : MuseColors.borderSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: MuseArtwork(
          size: 46,
          accentColor: radioColor,
          imageUrl: station.artworkUrl,
          fallbackIcon: Icons.radio_rounded,
          borderRadius: MuseSpacing.borderRadiusSm,
        ),
        title: Text(
          station.name,
          style: textTheme.titleSmall?.copyWith(
            color: isActive ? MuseColors.primaryLight : MuseColors.textPrimary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            if (station.country != null) station.country!,
            if (station.language != null) station.language!,
            if (station.codec != null && station.bitrateKbps != null)
              '${station.codec} ${station.bitrateKbps} kbps',
            if (station.tags.isNotEmpty) station.tags.take(2).join(', '),
          ].join(' · '),
          style: textTheme.bodySmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SourceBadge(
              label: !station.isPlayable
                  ? 'Offline'
                  : (isActive && isPlaying)
                  ? 'Playing'
                  : 'Live',
              accentColor: !station.isPlayable
                  ? MuseColors.error
                  : (isActive && isPlaying)
                  ? MuseColors.primary
                  : radioColor,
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

class _RadioLoadingSkeleton extends StatelessWidget {
  const _RadioLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: MuseColors.shimmerBase,
      highlightColor: MuseColors.shimmerHighlight,
      child: Column(
        children: List.generate(
          5,
          (_) => Padding(
            padding: const EdgeInsets.only(bottom: MuseSpacing.sm),
            child: Container(
              height: 68,
              decoration: const BoxDecoration(
                color: MuseColors.surfaceVariant,
                borderRadius: MuseSpacing.borderRadiusMd,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RadioErrorCard extends StatelessWidget {
  const _RadioErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(MuseSpacing.xl),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusLg,
        border: Border.all(color: MuseColors.borderSubtle),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.wifi_off_rounded,
            size: 42,
            color: MuseColors.warning,
          ),
          const SizedBox(height: MuseSpacing.sm),
          Text(
            message,
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.md),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Try Again'),
          ),
        ],
      ),
    );
  }
}

class _RadioIdleCard extends StatelessWidget {
  const _RadioIdleCard({required this.onLoadPopular});

  final VoidCallback onLoadPopular;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(MuseSpacing.xl),
      decoration: BoxDecoration(
        color: MuseColors.surfaceVariant,
        borderRadius: MuseSpacing.borderRadiusLg,
        border: Border.all(color: MuseColors.borderSubtle),
      ),
      child: Column(
        children: [
          const Icon(Icons.radio_rounded, size: 42, color: MuseColors.primary),
          const SizedBox(height: MuseSpacing.sm),
          Text('Ready to tune in', style: textTheme.titleSmall),
          const SizedBox(height: MuseSpacing.xs),
          Text(
            'Pick a radio mode above or load top-voted global stations from Radio Browser.',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: MuseSpacing.md),
          OutlinedButton.icon(
            onPressed: onLoadPopular,
            icon: const Icon(Icons.explore_rounded, size: 18),
            label: const Text('Load Popular Stations'),
          ),
        ],
      ),
    );
  }
}

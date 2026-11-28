import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../core/theme/muse_theme.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/deezer_provider.dart';
import '../../../data/providers/itunes_provider.dart';
import '../../../data/providers/youtube_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/glass_container.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/media_card.dart';
import '../../../shared/widgets/muse_artwork.dart';
import '../../../shared/widgets/section_header.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../downloads/presentation/downloads_screen.dart';
import '../../library/presentation/library_controller.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';

/// Complete Spotify/Apple Music-style Artist Profile screen showing artist bio,
/// Artist Song Station, all albums, and all songs playable in-app.
class ArtistProfileScreen extends ConsumerStatefulWidget {
  const ArtistProfileScreen({required this.artist, super.key});

  final Artist artist;

  @override
  ConsumerState<ArtistProfileScreen> createState() =>
      _ArtistProfileScreenState();
}

class _ArtistProfileScreenState extends ConsumerState<ArtistProfileScreen> {
  bool _loading = true;
  bool _loadingAlbumTracks = false;
  Artist? _enrichedArtist;
  List<Album> _albums = const [];
  List<Track> _topSongs = const [];
  List<Track> _activeAlbumSongs = const [];
  Album? _selectedAlbum;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDiscography();
  }

  String _cleanPrimaryArtistName(String raw) {
    var clean = raw.trim();
    clean = clean
        .split(
          RegExp(
            r'\s+(?:ft\.?|feat\.?|featuring|with|vs\.?)\s+',
            caseSensitive: false,
          ),
        )
        .first
        .split(',')
        .first
        .split(' & ')
        .first
        .trim();
    return clean.isNotEmpty ? clean : raw.trim();
  }

  Future<void> _loadDiscography() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final httpClient = ref.read(museHttpClientProvider);
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    final itunes = ITunesProvider(httpClient: httpClient);
    final deezer = DeezerProvider(httpClient: httpClient);
    final lookupArtist = _cleanPrimaryArtistName(widget.artist.name);

    try {
      final itunesFuture = itunes.fetchArtistDiscography(
        lookupArtist,
        providerArtistId: widget.artist.providerType == MusicProviderType.itunes
            ? widget.artist.providerArtistId
            : null,
      );

      final deezerFuture =
          widget.artist.providerType == MusicProviderType.deezer
          ? deezer.fetchArtistDiscography(widget.artist.providerArtistId)
          : Future.value((tracks: const <Track>[], albums: const <Album>[]));

      final ytFuture =
          config.hasYoutubeKey &&
              !YouTubeProvider.isKeyInCooldown(config.youtubeApiKey)
          ? YouTubeProvider(
              httpClient: httpClient,
              apiKey: config.youtubeApiKey,
            ).search(
              SearchQuery(
                text: '$lookupArtist songs',
                entityType: SearchEntityType.tracks,
                limitPerProvider: 12,
              ),
            )
          : Future<ProviderSearchOutcome?>.value(null);

      final results = await Future.wait([
        itunesFuture.catchError(
          (_) =>
              (artist: null, albums: const <Album>[], songs: const <Track>[]),
        ),
        deezerFuture.catchError(
          (_) => (tracks: const <Track>[], albums: const <Album>[]),
        ),
        ytFuture.catchError((_) => null),
      ]);

      final itRes =
          results[0]
              as ({Artist? artist, List<Album> albums, List<Track> songs});
      final dzRes = results[1] as ({List<Track> tracks, List<Album> albums});
      final ytOutcome = results[2] as ProviderSearchOutcome?;

      // If strict artist lookup returned nothing, fall back to track search
      // for original singles by that artist.
      var itunesSongs = itRes.songs;
      if (itunesSongs.isEmpty) {
        itunesSongs = await itunes
            .searchTracks(lookupArtist, limit: 15)
            .catchError((_) => const <Track>[]);
      }

      // Merge songs cleanly keeping playable/YouTube sources preferred.
      final mergedSongs = <String, Track>{};
      void mergeList(Iterable<Track> items) {
        for (final t in items) {
          final key = t.canonicalKey;
          final existing = mergedSongs[key];
          mergedSongs[key] = existing == null ? t : existing.mergeWith(t);
        }
      }

      if (ytOutcome != null) mergeList(ytOutcome.tracks);
      mergeList(dzRes.tracks);
      mergeList(itunesSongs);

      final mergedAlbums = <String, Album>{};
      for (final a in [...itRes.albums, ...dzRes.albums]) {
        final key = a.title.trim().toLowerCase();
        mergedAlbums.putIfAbsent(key, () => a);
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        _enrichedArtist = itRes.artist;
        _albums = mergedAlbums.values.toList();
        _topSongs = mergedSongs.values.toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load artist catalog right now.';
      });
    }
  }

  Future<void> _selectAlbum(Album? album) async {
    if (album == null || album.id == _selectedAlbum?.id) {
      setState(() {
        _selectedAlbum = null;
        _activeAlbumSongs = const [];
      });
      return;
    }

    setState(() {
      _selectedAlbum = album;
      _loadingAlbumTracks = true;
      _activeAlbumSongs = const [];
    });

    final httpClient = ref.read(museHttpClientProvider);
    List<Track> fetched = const [];
    try {
      if (album.providerType == MusicProviderType.deezer) {
        fetched = await DeezerProvider(httpClient: httpClient).fetchAlbumTracks(
          album.providerAlbumId,
          albumTitle: album.title,
          artworkUrl: album.artworkUrl,
        );
      } else {
        fetched = await ITunesProvider(
          httpClient: httpClient,
        ).fetchAlbumTracks(album.providerAlbumId);
      }
      if (fetched.isEmpty) {
        fetched = await ITunesProvider(
          httpClient: httpClient,
        ).searchTracks('${album.title} ${album.artistName}', limit: 15);
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _loadingAlbumTracks = false;
      _activeAlbumSongs = fetched;
    });
  }

  Future<void> _startArtistSongStation() async {
    final notifier = ref.read(playerProvider.notifier);
    final songs = _topSongs.where((t) => t.isPlayable).toList();
    if (songs.isNotEmpty) {
      final shuffled = List<Track>.from(songs)..shuffle();
      final queue = shuffled.map(PlayableItem.fromTrack).toList();
      await notifier.playQueue(queue);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Playing ${widget.artist.name} Song Station'),
            ),
          );
      }
      return;
    }

    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (config.hasYoutubeKey) {
      final yt = YouTubeProvider(
        httpClient: ref.read(museHttpClientProvider),
        apiKey: config.youtubeApiKey,
      );
      final outcome = await yt.search(
        SearchQuery(
          text: '${widget.artist.name} mix songs',
          entityType: SearchEntityType.tracks,
          limitPerProvider: 12,
        ),
      );
      final queue = outcome.tracks
          .where((t) => t.isPlayable)
          .map(PlayableItem.fromTrack)
          .toList();
      if (queue.isNotEmpty) {
        await notifier.playQueue(queue);
        return;
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'No playable songs loaded for ${widget.artist.name} yet.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final snapshot = ref.watch(libraryControllerProvider).value;
    final isFollowed = snapshot?.isArtistFollowed(widget.artist.id) ?? false;
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);
    final dlState = ref.watch(downloadControllerProvider);

    final heroArt =
        _enrichedArtist?.artworkUrl ??
        widget.artist.artworkUrl ??
        (_albums.isNotEmpty ? _albums.first.artworkUrl : null) ??
        (_topSongs.isNotEmpty ? _topSongs.first.artworkUrl : null);
    final genres = {
      ...widget.artist.genres,
      ...?_enrichedArtist?.genres,
    }.toList();

    final displayedSongs = _selectedAlbum != null
        ? _activeAlbumSongs
        : _topSongs;

    return Scaffold(
      backgroundColor: MuseColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (heroArt != null && heroArt.isNotEmpty)
            Positioned.fill(
              child: RepaintBoundary(
                child: Opacity(
                  opacity: 0.25,
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 38, sigmaY: 38),
                    child: CachedNetworkImage(
                      imageUrl: heroArt,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          MuseAmbientBackdrop(
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  floating: true,
                  snap: true,
                  backgroundColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  title: Text(widget.artist.name, style: textTheme.titleLarge),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MuseSpacing.lg,
                    vertical: MuseSpacing.sm,
                  ),
                  sliver: SliverList.list(
                    children: [
                      // ── Artist Hero Banner ───────────────────────────
                      GlassContainer(
                        padding: const EdgeInsets.all(MuseSpacing.xl),
                        blurSigma: 18,
                        fillAlpha: 0.52,
                        glowColor: widget.artist.providerType.accentColor,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                MuseArtwork(
                                  size: 84,
                                  accentColor:
                                      widget.artist.providerType.accentColor,
                                  imageUrl: heroArt,
                                  monogram: widget.artist.initials,
                                  isCircular: true,
                                ),
                                const SizedBox(width: MuseSpacing.lg),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.artist.name,
                                        style: textTheme.headlineMedium,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (genres.isNotEmpty ||
                                          widget.artist.country != null) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          [
                                            ...genres.take(3),
                                            if (widget.artist.country != null)
                                              widget.artist.country!,
                                          ].join(' · '),
                                          style: textTheme.bodyMedium?.copyWith(
                                            color: MuseColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        '${_albums.length} Album(s) · ${_topSongs.length} Song(s)',
                                        style: textTheme.labelSmall?.copyWith(
                                          color: context.musePrimaryLight,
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
                                  onPressed: _topSongs.any((t) => t.isPlayable)
                                      ? () {
                                          final q = _topSongs
                                              .where((t) => t.isPlayable)
                                              .map(PlayableItem.fromTrack)
                                              .toList();
                                          playerNotifier.playQueue(q);
                                        }
                                      : null,
                                  icon: const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 20,
                                  ),
                                  label: const Text('Play All'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _startArtistSongStation,
                                  icon: const Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Song Station'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => ref
                                      .read(libraryControllerProvider.notifier)
                                      .toggleFollowArtist(widget.artist),
                                  icon: Icon(
                                    isFollowed
                                        ? Icons.check_rounded
                                        : Icons.person_add_alt_1_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    isFollowed ? 'Following' : 'Follow',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: MuseSpacing.xl),

                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(MuseSpacing.xxl),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null && _topSongs.isEmpty)
                        GlassContainer(
                          padding: const EdgeInsets.all(MuseSpacing.lg),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: textTheme.bodySmall,
                                ),
                              ),
                              TextButton(
                                onPressed: _loadDiscography,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        // ── Albums Discography ──────────────────────────
                        if (_albums.isNotEmpty) ...[
                          MuseSectionHeader(
                            title: 'Albums & EPs',
                            subtitle:
                                'Tap an album to view all songs on that release',
                            actionLabel: _selectedAlbum != null
                                ? 'Show All Songs'
                                : null,
                            onAction: _selectedAlbum != null
                                ? () => _selectAlbum(null)
                                : null,
                          ),
                          const SizedBox(height: MuseSpacing.md),
                          SizedBox(
                            height: 226,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _albums.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: MuseSpacing.md),
                              itemBuilder: (context, i) {
                                final album = _albums[i];
                                final selected = _selectedAlbum?.id == album.id;
                                return MuseMediaCard(
                                  width: 146,
                                  title: album.title,
                                  subtitle: [
                                    if (album.releaseYear != null)
                                      '${album.releaseYear}',
                                    if (album.trackCount != null)
                                      '${album.trackCount} tracks',
                                  ].join(' · '),
                                  accentColor: selected
                                      ? MuseColors.primary
                                      : album.providerType.accentColor,
                                  imageUrl: album.artworkUrl,
                                  fallbackIcon: Icons.album_rounded,
                                  badgeLabel: selected ? 'OPEN' : null,
                                  onTap: () => _selectAlbum(album),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: MuseSpacing.xxl),
                        ],

                        // ── Album Tracks or Popular Songs ──────────────
                        MuseSectionHeader(
                          title: _selectedAlbum != null
                              ? '${_selectedAlbum!.title} · Songs'
                              : 'All Songs',
                          subtitle: _selectedAlbum != null
                              ? '${_activeAlbumSongs.length} song(s) in this album'
                              : '${_topSongs.length} song(s) by ${widget.artist.name}',
                          actionLabel: _selectedAlbum != null
                              ? 'Back to All'
                              : null,
                          onAction: _selectedAlbum != null
                              ? () => _selectAlbum(null)
                              : null,
                        ),
                        const SizedBox(height: MuseSpacing.md),
                        if (_loadingAlbumTracks)
                          const Padding(
                            padding: EdgeInsets.all(MuseSpacing.xl),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (displayedSongs.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: MuseSpacing.lg,
                            ),
                            child: Text(
                              'No songs available for this selection.',
                              style: textTheme.bodySmall,
                            ),
                          )
                        else
                          for (int i = 0; i < displayedSongs.length; i++) ...[
                            Builder(
                              builder: (context) {
                                final track = displayedSongs[i];
                                final primary = track.primarySource;
                                return MuseTrackTile(
                                  title: track.title,
                                  subtitle: [
                                    track.artistName,
                                    if (track.albumTitle != null)
                                      track.albumTitle!,
                                  ].join(' · '),
                                  accentColor:
                                      primary?.providerType.accentColor ??
                                      MuseColors.primary,
                                  imageUrl:
                                      track.artworkUrl ??
                                      _selectedAlbum?.artworkUrl ??
                                      heroArt,
                                  sourceLabel: primary == null
                                      ? 'Metadata'
                                      : primary.providerType ==
                                                MusicProviderType.youtube ||
                                            primary.isPreviewClip
                                      ? ''
                                      : primary.providerType.uiLabel,
                                  sourceColor:
                                      primary?.providerType.accentColor ??
                                      MuseColors.primary,
                                  isPlayable: track.isPlayable,
                                  isActive:
                                      playerState.currentItem?.id == track.id,
                                  isPlaying: playerState.isPlaying,
                                  isLiked: playerState.isLiked(track.id),
                                  isDownloaded: dlState.isDownloaded(track.id),
                                  downloadProgress: dlState.progressFor(
                                    track.id,
                                  ),
                                  onDownload: () =>
                                      triggerTrackDownload(context, ref, track),
                                  duration: track.duration,
                                  onTap: () {
                                    final queue = displayedSongs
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
                                    album: track.albumTitle,
                                    duration: track.duration,
                                  ),
                                );
                              },
                            ),
                            if (i < displayedSongs.length - 1)
                              const SizedBox(height: MuseSpacing.sm),
                          ],
                      ],
                      const SizedBox(height: MuseSpacing.huge),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/muse_colors.dart';
import '../../../core/theme/muse_spacing.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/jamendo_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../../shared/widgets/lyrics_sheet.dart';
import '../../../shared/widgets/track_list_tile.dart';
import '../../downloads/presentation/download_controller.dart';
import '../../downloads/presentation/downloads_screen.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../playlists/presentation/playlist_dialogs.dart';

/// Dedicated "Indie & Creative Commons" view housing Jamendo tracks so
/// mainstream singer Home & default Search stay uncluttered while Creative
/// Commons discovery remains accessible whenever needed.
class IndieCcScreen extends ConsumerStatefulWidget {
  const IndieCcScreen({super.key});

  @override
  ConsumerState<IndieCcScreen> createState() => _IndieCcScreenState();
}

class _IndieCcScreenState extends ConsumerState<IndieCcScreen> {
  final TextEditingController _queryController = TextEditingController(
    text: 'ambient',
  );
  bool _loading = false;
  String? _error;
  List<Track> _tracks = const [];

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _searchJamendo(String query) async {
    final config = ref.read(museConfigProvider).value ?? const MuseConfig();
    if (!config.hasJamendoKey) return;
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final provider = JamendoProvider(
        httpClient: ref.read(museHttpClientProvider),
        clientId: config.jamendoClientId,
      );
      final outcome = await provider.search(
        SearchQuery(
          text: trimmed,
          entityType: SearchEntityType.tracks,
          limitPerProvider: 20,
        ),
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _tracks = outcome.tracks;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to load Jamendo catalog: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final config = ref.watch(museConfigProvider).value ?? const MuseConfig();
    final playerState = ref.watch(playerProvider);
    final playerNotifier = ref.read(playerProvider.notifier);

    return Scaffold(
      backgroundColor: MuseColors.background,
      appBar: AppBar(
        backgroundColor: MuseColors.background,
        title: Text('Indie & Creative Commons', style: textTheme.headlineSmall),
      ),
      body: ListView(
        padding: const EdgeInsets.all(MuseSpacing.lg),
        children: [
          Container(
            padding: const EdgeInsets.all(MuseSpacing.lg),
            decoration: BoxDecoration(
              color: MuseColors.surfaceVariant,
              borderRadius: MuseSpacing.borderRadiusLg,
              border: Border.all(color: MuseColors.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Jamendo Creative Commons Directory',
                  style: textTheme.titleMedium,
                ),
                const SizedBox(height: MuseSpacing.xs),
                Text(
                  'Independent & instrumental CC-licensed tracks separated from main singer charts. Preserves artist attribution and license metadata.',
                  style: textTheme.bodySmall,
                ),
                if (!config.hasJamendoKey) ...[
                  const SizedBox(height: MuseSpacing.md),
                  ElevatedButton.icon(
                    onPressed: () => context.go(RoutePaths.settings),
                    icon: const Icon(Icons.key_rounded, size: 18),
                    label: const Text('Add Free Jamendo Client ID in Settings'),
                  ),
                ],
              ],
            ),
          ),
          if (config.hasJamendoKey) ...[
            const SizedBox(height: MuseSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _searchJamendo,
                    decoration: const InputDecoration(
                      hintText: 'Search CC ambient, instrumental, acoustic…',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: MuseSpacing.sm),
                ElevatedButton(
                  onPressed: () => _searchJamendo(_queryController.text),
                  child: const Text('Explore'),
                ),
              ],
            ),
            const SizedBox(height: MuseSpacing.lg),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_error != null)
              Text(_error!, style: textTheme.bodySmall)
            else if (_tracks.isEmpty)
              Text(
                'Search any mood, instrument, or tag above to browse Jamendo CC tracks.',
                style: textTheme.bodySmall,
              )
            else
              for (final track in _tracks) ...[
                MuseTrackTile(
                  title: track.title,
                  subtitle: track.artistName,
                  accentColor: MusicProviderType.jamendo.accentColor,
                  imageUrl: track.artworkUrl,
                  sourceLabel: track.primarySource?.licenseName ?? 'Jamendo CC',
                  sourceColor: MusicProviderType.jamendo.accentColor,
                  isPlayable: track.isPlayable,
                  isActive: playerState.currentItem?.id == track.id,
                  isPlaying: playerState.isPlaying,
                  isLiked: playerState.isLiked(track.id),
                  isDownloaded: ref
                      .watch(downloadControllerProvider)
                      .isDownloaded(track.id),
                  downloadProgress: ref
                      .watch(downloadControllerProvider)
                      .progressFor(track.id),
                  onDownload: () => triggerTrackDownload(context, ref, track),
                  duration: track.duration,
                  onTap: () {
                    final queue = _tracks
                        .where((t) => t.isPlayable)
                        .map(PlayableItem.fromTrack)
                        .toList();
                    playerNotifier.playItem(
                      PlayableItem.fromTrack(track),
                      queue: queue,
                    );
                  },
                  onToggleLike: () => playerNotifier.toggleLikeTrack(track),
                  onAddToPlaylist: () => showAddToPlaylistSheet(context, track),
                  onViewLyrics: () => showMuseLyricsSheet(
                    context,
                    title: track.title,
                    artist: track.artistName,
                    album: track.albumTitle,
                    duration: track.duration,
                  ),
                ),
                const SizedBox(height: MuseSpacing.sm),
              ],
          ],
        ],
      ),
    );
  }
}

import '../../core/storage/local_library_store.dart';
import '../models/album.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/search_models.dart';
import '../models/track.dart';
import 'music_provider.dart';

/// Live local-library search provider backed by [LocalLibraryStore].
///
/// Searches user-imported and scanned audio files across Android and Windows.
class LocalMusicProvider implements SearchableMusicProvider {
  const LocalMusicProvider({required this.store});

  final LocalLibraryStore store;

  @override
  MusicProviderType get providerType => MusicProviderType.local;

  @override
  String get displayName => 'Local';

  @override
  bool get isLiveIntegration => true;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    if (query.isEmpty) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final records = await store.loadTracks();
    final text = query.normalizedText;
    final limit = query.limitPerProvider;
    final entity = query.entityType;

    bool matches(Iterable<String?> fields) {
      for (final f in fields) {
        if (f != null && f.toLowerCase().contains(text)) return true;
      }
      return false;
    }

    final tracks =
        (entity == SearchEntityType.all || entity == SearchEntityType.tracks)
        ? records
              .where((r) => matches([r.title, r.artist, r.album, ...r.genres]))
              .take(limit)
              .map((r) => r.toTrack())
              .toList()
        : const <Track>[];

    final artists =
        (entity == SearchEntityType.all || entity == SearchEntityType.artists)
        ? {
            for (final r in records)
              if (matches([r.artist, ...r.genres]))
                r.artist.toLowerCase(): Artist(
                  id: 'loc_art_${r.artist.hashCode.toUnsigned(32)}',
                  name: r.artist,
                  providerType: providerType,
                  providerArtistId: r.artist,
                  genres: r.genres,
                ),
          }.values.take(limit).toList()
        : const <Artist>[];

    final albums =
        (entity == SearchEntityType.all || entity == SearchEntityType.albums)
        ? {
            for (final r in records)
              if (r.album != null && matches([r.album, r.artist]))
                '${r.artist.toLowerCase()}::${r.album!.toLowerCase()}': Album(
                  id: 'loc_alb_${r.album.hashCode.toUnsigned(32)}',
                  title: r.album!,
                  artistName: r.artist,
                  providerType: providerType,
                  providerAlbumId: r.album!,
                  releaseYear: r.releaseYear,
                  genres: r.genres,
                  availability: PlaybackAvailability.directAudio,
                ),
          }.values.take(limit).toList()
        : const <Album>[];

    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: tracks,
      artists: artists,
      albums: albums,
    );
  }
}

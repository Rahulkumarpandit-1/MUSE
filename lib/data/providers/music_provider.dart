import '../models/album.dart';
import '../models/artist.dart';
import '../models/music_source.dart';
import '../models/radio_station.dart';
import '../models/search_models.dart';

/// Base contract implemented by every music or metadata source in MUSE.
abstract interface class MusicProvider {
  MusicProviderType get providerType;

  String get displayName;

  /// False for Phase 3 sample preview adapters; true for Phase 4+ real APIs
  /// and local scanners.
  bool get isLiveIntegration;
}

/// Capability interface for providers that can answer unified search queries.
abstract interface class SearchableMusicProvider implements MusicProvider {
  Future<ProviderSearchOutcome> search(SearchQuery query);
}

/// Capability interface for rich metadata lookup (e.g. MusicBrainz).
abstract interface class MetadataProvider implements MusicProvider {
  Future<Artist?> fetchArtistDetails(String providerArtistId);

  Future<Album?> fetchAlbumDetails(String providerAlbumId);
}

/// Capability interface for live internet radio discovery (e.g. Radio Browser).
abstract interface class RadioDirectoryProvider implements MusicProvider {
  Future<List<RadioStation>> discoverStations({
    String? country,
    String? language,
    String? tag,
    int limit = 20,
  });
}

import 'package:muse/data/models/album.dart';
import 'package:muse/data/models/artist.dart';
import 'package:muse/data/models/music_source.dart';
import 'package:muse/data/models/radio_station.dart';
import 'package:muse/data/models/search_models.dart';
import 'package:muse/data/models/track.dart';
import 'package:muse/data/providers/music_provider.dart';

/// Shared in-memory filter implementation for Phase 3 preview providers.
///
/// Phase 4 will plug real HTTP and local filesystem implementations behind the
/// exact same [SearchableMusicProvider] interface without modifying search UI
/// or repository aggregation code.
class InMemoryPreviewSearchProvider implements SearchableMusicProvider {
  const InMemoryPreviewSearchProvider({
    required this.providerType,
    required this.displayName,
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
    this.stations = const [],
  });

  @override
  final MusicProviderType providerType;

  @override
  final String displayName;

  @override
  bool get isLiveIntegration => false;

  final List<Track> tracks;
  final List<Artist> artists;
  final List<Album> albums;
  final List<RadioStation> stations;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    final text = query.normalizedText;
    final limit = query.limitPerProvider;
    final entity = query.entityType;

    bool matches(Iterable<String?> fields) {
      if (text.isEmpty) return true;
      for (final value in fields) {
        if (value != null && value.toLowerCase().contains(text)) {
          return true;
        }
      }
      return false;
    }

    bool matchesOptionalFilters({
      List<String> genres = const [],
      String? country,
      String? language,
    }) {
      if (query.genre != null &&
          !genres.any(
            (g) => g.toLowerCase().contains(query.genre!.toLowerCase()),
          )) {
        return false;
      }
      if (query.country != null &&
          (country == null ||
              !country.toLowerCase().contains(query.country!.toLowerCase()))) {
        return false;
      }
      if (query.language != null &&
          (language == null ||
              !language.toLowerCase().contains(
                query.language!.toLowerCase(),
              ))) {
        return false;
      }
      return true;
    }

    final matchedTracks =
        (entity == SearchEntityType.all || entity == SearchEntityType.tracks)
        ? tracks
              .where(
                (t) =>
                    matches([
                      t.title,
                      t.artistName,
                      t.albumTitle,
                      t.country,
                      t.language,
                      ...t.genres,
                    ]) &&
                    matchesOptionalFilters(
                      genres: t.genres,
                      country: t.country,
                      language: t.language,
                    ),
              )
              .take(limit)
              .toList()
        : const <Track>[];

    final matchedArtists =
        (entity == SearchEntityType.all || entity == SearchEntityType.artists)
        ? artists
              .where(
                (a) =>
                    matches([a.name, a.country, a.language, ...a.genres]) &&
                    matchesOptionalFilters(
                      genres: a.genres,
                      country: a.country,
                      language: a.language,
                    ),
              )
              .take(limit)
              .toList()
        : const <Artist>[];

    final matchedAlbums =
        (entity == SearchEntityType.all || entity == SearchEntityType.albums)
        ? albums
              .where(
                (a) =>
                    matches([a.title, a.artistName, a.country, ...a.genres]) &&
                    matchesOptionalFilters(
                      genres: a.genres,
                      country: a.country,
                    ),
              )
              .take(limit)
              .toList()
        : const <Album>[];

    final matchedStations =
        (entity == SearchEntityType.all || entity == SearchEntityType.stations)
        ? stations
              .where(
                (s) =>
                    matches([s.name, s.country, s.language, ...s.tags]) &&
                    matchesOptionalFilters(
                      genres: s.tags,
                      country: s.country,
                      language: s.language,
                    ),
              )
              .take(limit)
              .toList()
        : const <RadioStation>[];

    return ProviderSearchOutcome(
      providerType: providerType,
      tracks: matchedTracks,
      artists: matchedArtists,
      albums: matchedAlbums,
      stations: matchedStations,
    );
  }
}

/// Phase 3 sample provider registry used while live Phase 4 adapters are built.
List<SearchableMusicProvider> createPreviewSearchProviders() {
  return [
    // ── Jamendo (Creative Commons licensed audio) ─────────────
    const InMemoryPreviewSearchProvider(
      providerType: MusicProviderType.jamendo,
      displayName: 'Jamendo',
      tracks: [
        Track(
          id: 'jam_101',
          title: 'Midnight Horizon',
          artistName: 'Kaito Mori',
          albumTitle: 'Kyoto Nocturnes',
          duration: Duration(minutes: 4, seconds: 12),
          genres: ['Ambient', 'Neo-Classical'],
          language: 'Japanese',
          country: 'Japan',
          releaseYear: 2025,
          sources: [
            TrackSource(
              providerType: MusicProviderType.jamendo,
              providerTrackId: '101',
              availability: PlaybackAvailability.directAudio,
              licenseName: 'CC BY-NC-SA 4.0',
              attributionText: 'Kaito Mori via Jamendo',
              bitrateKbps: 192,
              supportsBackgroundPlayback: true,
            ),
          ],
        ),
        Track(
          id: 'jam_102',
          title: 'Velvet Brass',
          artistName: 'Clara Vance Quartet',
          albumTitle: 'Blue Note Sessions',
          duration: Duration(minutes: 5, seconds: 04),
          genres: ['Jazz', 'Instrumental'],
          language: 'English',
          country: 'United Kingdom',
          releaseYear: 2025,
          sources: [
            TrackSource(
              providerType: MusicProviderType.jamendo,
              providerTrackId: '102',
              availability: PlaybackAvailability.directAudio,
              licenseName: 'CC BY 4.0',
              attributionText: 'Clara Vance Quartet via Jamendo',
              bitrateKbps: 192,
              supportsBackgroundPlayback: true,
            ),
          ],
        ),
        Track(
          id: 'jam_103',
          title: 'Saffron Strings',
          artistName: 'Aarav & Mira',
          albumTitle: 'Monsoon Acoustic',
          duration: Duration(minutes: 4, seconds: 35),
          genres: ['Acoustic', 'World', 'Folk'],
          language: 'Hindi',
          country: 'India',
          releaseYear: 2025,
          sources: [
            TrackSource(
              providerType: MusicProviderType.jamendo,
              providerTrackId: '103',
              availability: PlaybackAvailability.directAudio,
              licenseName: 'CC BY-SA 4.0',
              attributionText: 'Aarav & Mira via Jamendo',
              bitrateKbps: 192,
              supportsBackgroundPlayback: true,
            ),
          ],
        ),
      ],
      artists: [
        Artist(
          id: 'jam_art_1',
          name: 'Kaito Mori',
          providerType: MusicProviderType.jamendo,
          providerArtistId: 'art_1',
          genres: ['Ambient', 'Neo-Classical'],
          country: 'Japan',
          language: 'Japanese',
        ),
        Artist(
          id: 'jam_art_2',
          name: 'Clara Vance Quartet',
          providerType: MusicProviderType.jamendo,
          providerArtistId: 'art_2',
          genres: ['Jazz'],
          country: 'United Kingdom',
          language: 'English',
        ),
      ],
      albums: [
        Album(
          id: 'jam_alb_1',
          title: 'Kyoto Nocturnes',
          artistName: 'Kaito Mori',
          providerType: MusicProviderType.jamendo,
          providerAlbumId: 'alb_1',
          releaseYear: 2025,
          trackCount: 8,
          genres: ['Ambient', 'Neo-Classical'],
          country: 'Japan',
          availability: PlaybackAvailability.directAudio,
        ),
      ],
    ),

    // ── Radio Browser (Internet radio stations) ─────────────────
    const InMemoryPreviewSearchProvider(
      providerType: MusicProviderType.radioBrowser,
      displayName: 'Radio Browser',
      stations: [
        RadioStation(
          id: 'rb_fip_jazz',
          stationUuid: 'fip-jazz-preview-001',
          name: 'FIP Jazz',
          streamUrl: 'https://stream.radiofrance.fr/fipjazz/fipjazz_hifi.m3u8',
          country: 'France',
          countryCode: 'FR',
          language: 'French',
          tags: ['jazz', 'soul', 'eclectic'],
          codec: 'AAC',
          bitrateKbps: 192,
          votes: 4210,
        ),
        RadioStation(
          id: 'rb_soma_groove',
          stationUuid: 'soma-groove-preview-002',
          name: 'SomaFM Groove Salad',
          streamUrl: 'https://ice2.somafm.com/groovesalad-128-mp3',
          country: 'United States',
          countryCode: 'US',
          language: 'English',
          tags: ['ambient', 'downtempo', 'electronic'],
          codec: 'MP3',
          bitrateKbps: 128,
          votes: 5890,
        ),
        RadioStation(
          id: 'rb_tokyo_lofi',
          stationUuid: 'tokyo-lofi-preview-003',
          name: 'Shibuya Chill FM',
          streamUrl: 'https://example.invalid/offline-station',
          country: 'Japan',
          countryCode: 'JP',
          language: 'Japanese',
          tags: ['lofi', 'ambient', 'chill'],
          codec: 'MP3',
          bitrateKbps: 128,
          votes: 1320,
          isPlayable: false,
        ),
      ],
    ),

    // ── Local Library ───────────────────────────────────────────
    const InMemoryPreviewSearchProvider(
      providerType: MusicProviderType.local,
      displayName: 'Local',
      tracks: [
        Track(
          id: 'loc_201',
          title: 'Solar Drift',
          artistName: 'Lukas Lindqvist',
          albumTitle: 'Nordic Pulse',
          duration: Duration(minutes: 3, seconds: 48),
          genres: ['Electronic', 'Downtempo'],
          language: 'Instrumental',
          country: 'Sweden',
          releaseYear: 2026,
          sources: [
            TrackSource(
              providerType: MusicProviderType.local,
              providerTrackId: 'C:/Music/NordicPulse/01_solar_drift.flac',
              availability: PlaybackAvailability.directAudio,
              bitrateKbps: 960,
              supportsBackgroundPlayback: true,
            ),
          ],
        ),
      ],
      albums: [
        Album(
          id: 'loc_alb_1',
          title: 'Nordic Pulse',
          artistName: 'Lukas Lindqvist',
          providerType: MusicProviderType.local,
          providerAlbumId: 'nordic_pulse',
          releaseYear: 2026,
          trackCount: 10,
          genres: ['Electronic', 'Downtempo'],
          country: 'Sweden',
          availability: PlaybackAvailability.directAudio,
        ),
      ],
    ),

    // ── YouTube (Official embedded player only) ─────────────────
    const InMemoryPreviewSearchProvider(
      providerType: MusicProviderType.youtube,
      displayName: 'YouTube',
      tracks: [
        Track(
          id: 'yt_301',
          title: 'Sahara Echoes',
          artistName: 'Tarik Benali',
          albumTitle: 'Desert Roads',
          duration: Duration(minutes: 3, seconds: 56),
          genres: ['World', 'Acoustic'],
          language: 'Arabic',
          country: 'Morocco',
          releaseYear: 2026,
          sources: [
            TrackSource(
              providerType: MusicProviderType.youtube,
              providerTrackId: 'preview_yt_sahara_01',
              availability: PlaybackAvailability.embeddedPlayer,
              externalUrl: 'https://www.youtube.com/watch?v=preview',
              supportsBackgroundPlayback: false,
            ),
          ],
        ),
      ],
      artists: [
        Artist(
          id: 'yt_art_1',
          name: 'Tarik Benali',
          providerType: MusicProviderType.youtube,
          providerArtistId: 'yt_tarik',
          genres: ['World', 'Acoustic'],
          country: 'Morocco',
          language: 'Arabic',
        ),
      ],
    ),

    // ── MusicBrainz (Metadata catalog — intentionally non-streaming) ─
    const InMemoryPreviewSearchProvider(
      providerType: MusicProviderType.musicBrainz,
      displayName: 'MusicBrainz',
      tracks: [
        // Deliberately overlaps with Jamendo's "Midnight Horizon" to verify
        // cross-provider track deduplication & source merging.
        Track(
          id: 'mb_401',
          title: 'Midnight Horizon',
          artistName: 'Kaito Mori',
          albumTitle: 'Kyoto Nocturnes',
          genres: ['Ambient'],
          country: 'Japan',
          releaseYear: 2025,
          sources: [
            TrackSource(
              providerType: MusicProviderType.musicBrainz,
              providerTrackId: 'mbid-track-midnight-horizon',
              availability: PlaybackAvailability.metadataOnly,
              supportsBackgroundPlayback: false,
            ),
          ],
        ),
        Track(
          id: 'mb_402',
          title: 'Glass Rain (Archival)',
          artistName: 'Nora Lind',
          albumTitle: 'Winter Etudes',
          duration: Duration(minutes: 4, seconds: 50),
          genres: ['Ambient', 'Classical'],
          language: 'Instrumental',
          country: 'Norway',
          releaseYear: 2024,
          sources: [
            TrackSource(
              providerType: MusicProviderType.musicBrainz,
              providerTrackId: 'mbid-track-glass-rain',
              availability: PlaybackAvailability.metadataOnly,
              supportsBackgroundPlayback: false,
            ),
          ],
        ),
      ],
      artists: [
        Artist(
          id: 'mb_art_1',
          name: 'Nora Lind',
          providerType: MusicProviderType.musicBrainz,
          providerArtistId: 'mbid-nora-lind',
          genres: ['Ambient', 'Classical'],
          country: 'Norway',
          disambiguation: 'Norwegian ambient composer',
        ),
      ],
      albums: [
        Album(
          id: 'mb_alb_1',
          title: 'Winter Etudes',
          artistName: 'Nora Lind',
          providerType: MusicProviderType.musicBrainz,
          providerAlbumId: 'mbid-winter-etudes',
          releaseYear: 2024,
          trackCount: 6,
          genres: ['Ambient', 'Classical'],
          country: 'Norway',
          availability: PlaybackAvailability.metadataOnly,
        ),
      ],
    ),
  ];
}

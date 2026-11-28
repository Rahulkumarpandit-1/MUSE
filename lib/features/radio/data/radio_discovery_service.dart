import '../../../core/errors/app_failure.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/search_models.dart';
import '../../../data/models/track.dart';
import '../../../data/providers/music_provider.dart';
import '../../../data/repositories/unified_search_repository.dart';
import '../../player/domain/playback_models.dart';
import '../domain/radio_models.dart';

/// Generates artist radio, genre/language/country radio, and browsable live
/// station directories from MUSE's configured providers while keeping
/// metadata-only and broken stations cleanly separated from playable queues.
class RadioDiscoveryService {
  const RadioDiscoveryService({
    required this.radioProvider,
    required this.searchRepository,
  });

  final RadioDirectoryProvider radioProvider;
  final UnifiedSearchRepository searchRepository;

  /// Fetches popular live internet radio stations across Radio Browser.
  Future<GeneratedRadioMix> loadPopularStations({int limit = 24}) async {
    final stations = await radioProvider.discoverStations(limit: limit);
    return _assembleMix(
      title: 'Popular Radio Stations',
      subtitle: 'Top-voted community stations from Radio Browser',
      mode: RadioMode.stations,
      stations: stations,
    );
  }

  /// Generates a radio mix filtered by [mode] (genre/tag, language, country, or
  /// free-text station discovery) combined with matching playable tracks.
  Future<GeneratedRadioMix> generateFacetRadio({
    required RadioMode mode,
    required String facet,
    int limit = 25,
  }) async {
    final cleanFacet = facet.trim();
    if (cleanFacet.isEmpty) {
      return loadPopularStations(limit: limit);
    }

    String? country;
    String? language;
    String? tag;
    switch (mode) {
      case RadioMode.country:
        country = cleanFacet;
      case RadioMode.language:
        language = cleanFacet;
      case RadioMode.genre:
        tag = cleanFacet.toLowerCase();
      case RadioMode.extendedMixes:
        tag = cleanFacet.toLowerCase();
      case RadioMode.stations:
        tag = cleanFacet.toLowerCase();
      case RadioMode.artist:
        return buildArtistRadio(artistName: cleanFacet, limit: limit);
    }

    final warnings = <String>[];
    var stations = const <RadioStation>[];
    var searchResults = UnifiedSearchResults(
      query: SearchQuery(text: cleanFacet),
    );

    await Future.wait([
      () async {
        try {
          stations = await radioProvider.discoverStations(
            country: country,
            language: language,
            tag: tag,
            limit: limit,
          );
          // Fallback to station name search if tag filter returned zero rows
          // in general station browsing mode.
          if (stations.isEmpty && mode == RadioMode.stations) {
            final byName = await searchRepository.search(
              SearchQuery(
                text: cleanFacet,
                entityType: SearchEntityType.stations,
                enabledProviders: const {MusicProviderType.radioBrowser},
                limitPerProvider: limit,
              ),
            );
            stations = byName.stations;
          }
        } on AppFailure catch (e) {
          warnings.add(e.message);
        } catch (e) {
          warnings.add('Radio Browser could not respond: $e');
        }
      }(),
      () async {
        if (mode == RadioMode.stations) return;
        try {
          searchResults = await searchRepository.search(
            SearchQuery(
              text: mode == RadioMode.extendedMixes
                  ? '$cleanFacet nonstop mix playlist'
                  : cleanFacet,
              entityType: SearchEntityType.tracks,
              country: country,
              language: language,
              genre: mode == RadioMode.genre || mode == RadioMode.extendedMixes
                  ? cleanFacet
                  : null,
              limitPerProvider: 20,
              allowLongMixes: mode == RadioMode.extendedMixes,
            ),
          );
        } on AppFailure catch (e) {
          warnings.add(e.message);
        } catch (_) {}
      }(),
    ]);

    for (final failure in searchResults.providerFailures) {
      warnings.add(failure.failure.message);
    }

    final titleSuffix = switch (mode) {
      RadioMode.country => '$cleanFacet Radio',
      RadioMode.language => '$cleanFacet Language Radio',
      RadioMode.genre => '$cleanFacet Mix',
      RadioMode.extendedMixes => '$cleanFacet Extended Mixes',
      RadioMode.stations => 'Stations · "$cleanFacet"',
      RadioMode.artist => '$cleanFacet Radio',
    };

    return _assembleMix(
      title: titleSuffix,
      subtitle: switch (mode) {
        RadioMode.stations => 'Live broadcasts matching "$cleanFacet"',
        RadioMode.extendedMixes =>
          'Long-form DJ sets & curated playlists for $cleanFacet',
        _ => 'Continuous playable tracks & live broadcasts for $cleanFacet',
      },
      mode: mode,
      tracks: searchResults.tracks,
      stations: stations,
      warnings: warnings,
    );
  }

  /// Generates Artist Radio by finding playable tracks for [artistName] across
  /// active providers and appending compatible genre/country radio stations so
  /// playback stays continuous.
  Future<GeneratedRadioMix> buildArtistRadio({
    required String artistName,
    List<String> seedGenres = const [],
    String? country,
    int limit = 25,
  }) async {
    final cleanArtist = artistName.trim();
    final warnings = <String>[];

    final searchResults = await searchRepository.search(
      SearchQuery(
        text: cleanArtist,
        entityType: SearchEntityType.tracks,
        limitPerProvider: limit,
      ),
    );

    for (final f in searchResults.providerFailures) {
      warnings.add(f.failure.message);
    }

    // Collect inferred genres from artist results to seed Radio Browser.
    final inferredTag = _pickTag(seedGenres, searchResults.tracks);
    final inferredCountry =
        country ??
        searchResults.tracks
            .map((t) => t.country)
            .whereType<String>()
            .firstOrNull;

    var stations = const <RadioStation>[];
    try {
      stations = await radioProvider.discoverStations(
        tag: inferredTag,
        country: inferredTag == null ? inferredCountry : null,
        limit: 12,
      );
      if (stations.isEmpty && inferredTag != null) {
        stations = await radioProvider.discoverStations(limit: 10);
      }
    } on AppFailure catch (e) {
      warnings.add(e.message);
    } catch (e) {
      warnings.add('Radio Browser mirror unavailable: $e');
    }

    final genreNote = inferredTag != null ? ' · $inferredTag' : '';
    return _assembleMix(
      title: '$cleanArtist Radio',
      subtitle: 'Artist tracks paired with compatible radio$genreNote',
      mode: RadioMode.artist,
      tracks: searchResults.tracks,
      stations: stations,
      warnings: warnings,
    );
  }

  String? _pickTag(List<String> seedGenres, List<Track> tracks) {
    for (final g in seedGenres) {
      final clean = g.trim().toLowerCase();
      if (clean.isNotEmpty) return clean;
    }
    for (final t in tracks) {
      for (final g in t.genres) {
        final clean = g.trim().toLowerCase();
        if (clean.isNotEmpty) return clean;
      }
    }
    return null;
  }

  GeneratedRadioMix _assembleMix({
    required String title,
    required String subtitle,
    required RadioMode mode,
    List<Track> tracks = const [],
    List<RadioStation> stations = const [],
    List<String> warnings = const [],
  }) {
    final seenIds = <String>{};
    final playableItems = <PlayableItem>[];
    final metadataTracks = <Track>[];

    for (final track in tracks) {
      if (track.isPlayable) {
        if (seenIds.add(track.id)) {
          playableItems.add(PlayableItem.fromTrack(track));
        }
      } else {
        metadataTracks.add(track);
      }
    }

    for (final station in stations) {
      if (station.isPlayable && seenIds.add(station.id)) {
        playableItems.add(PlayableItem.fromStation(station));
      }
    }

    final dedupedWarnings = warnings.toSet().toList();
    if (stations.isNotEmpty && stations.every((s) => !s.isPlayable)) {
      dedupedWarnings.add(
        'Discovered stations had invalid or offline stream URLs and were skipped.',
      );
    }

    return GeneratedRadioMix(
      title: title,
      subtitle: subtitle,
      mode: mode,
      playableItems: playableItems,
      metadataTracks: metadataTracks,
      stations: stations,
      warnings: dedupedWarnings,
    );
  }
}

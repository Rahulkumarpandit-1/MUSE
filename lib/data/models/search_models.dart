import 'package:flutter/foundation.dart';

import '../../core/errors/app_failure.dart';
import 'album.dart';
import 'artist.dart';
import 'music_source.dart';
import 'radio_station.dart';
import 'track.dart';

/// Target entity category for unified search queries.
enum SearchEntityType {
  all('All'),
  tracks('Tracks'),
  artists('Artists'),
  albums('Albums'),
  stations('Stations');

  const SearchEntityType(this.label);

  final String label;

  /// Filter chips surfaced in the main Search UI (live Radio stations live on
  /// their own dedicated Radio tab).
  static const List<SearchEntityType> searchUiFilters = [
    all,
    tracks,
    artists,
    albums,
  ];
}

/// Parameters passed to [SearchableMusicProvider]s and [UnifiedSearchRepository].
@immutable
class SearchQuery {
  const SearchQuery({
    required this.text,
    this.entityType = SearchEntityType.all,
    this.enabledProviders,
    this.limitPerProvider = 10,
    this.country,
    this.language,
    this.genre,
    this.allowLongMixes = false,
  });

  final String text;
  final SearchEntityType entityType;
  final Set<MusicProviderType>? enabledProviders;
  final int limitPerProvider;
  final String? country;
  final String? language;
  final String? genre;
  final bool allowLongMixes;

  String get normalizedText => text.trim().toLowerCase();

  bool get isEmpty => normalizedText.isEmpty;

  bool allowsProvider(MusicProviderType type) =>
      enabledProviders == null || enabledProviders!.contains(type);

  SearchQuery copyWith({
    String? text,
    SearchEntityType? entityType,
    Set<MusicProviderType>? enabledProviders,
    int? limitPerProvider,
    String? country,
    String? language,
    String? genre,
    bool? allowLongMixes,
  }) {
    return SearchQuery(
      text: text ?? this.text,
      entityType: entityType ?? this.entityType,
      enabledProviders: enabledProviders ?? this.enabledProviders,
      limitPerProvider: limitPerProvider ?? this.limitPerProvider,
      country: country ?? this.country,
      language: language ?? this.language,
      genre: genre ?? this.genre,
      allowLongMixes: allowLongMixes ?? this.allowLongMixes,
    );
  }
}

/// Search slice returned by a single music provider.
@immutable
class ProviderSearchOutcome {
  const ProviderSearchOutcome({
    required this.providerType,
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
    this.stations = const [],
    this.latency = Duration.zero,
  });

  final MusicProviderType providerType;
  final List<Track> tracks;
  final List<Artist> artists;
  final List<Album> albums;
  final List<RadioStation> stations;
  final Duration latency;

  bool get isEmpty =>
      tracks.isEmpty && artists.isEmpty && albums.isEmpty && stations.isEmpty;
}

/// Non-fatal failure from a single provider during a unified search.
@immutable
class ProviderSearchFailure {
  const ProviderSearchFailure({
    required this.providerType,
    required this.failure,
  });

  final MusicProviderType providerType;
  final AppFailure failure;
}

/// Aggregated results across all queried music providers.
@immutable
class UnifiedSearchResults {
  const UnifiedSearchResults({
    required this.query,
    this.tracks = const [],
    this.artists = const [],
    this.albums = const [],
    this.stations = const [],
    this.providerFailures = const [],
    this.queriedProviders = const [],
    this.containsPreviewData = false,
  });

  final SearchQuery query;
  final List<Track> tracks;
  final List<Artist> artists;
  final List<Album> albums;
  final List<RadioStation> stations;
  final List<ProviderSearchFailure> providerFailures;
  final List<MusicProviderType> queriedProviders;

  /// True when any queried provider is a local preview/sample adapter rather
  /// than a live Phase 4 integration.
  final bool containsPreviewData;

  bool get isEmpty =>
      tracks.isEmpty && artists.isEmpty && albums.isEmpty && stations.isEmpty;

  int get totalResultCount =>
      tracks.length + artists.length + albums.length + stations.length;

  bool get hasFailures => providerFailures.isNotEmpty;
}

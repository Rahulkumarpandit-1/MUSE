import 'package:flutter/foundation.dart';

import 'music_source.dart';

/// Canonical album or release entity.
@immutable
class Album {
  const Album({
    required this.id,
    required this.title,
    required this.artistName,
    required this.providerType,
    required this.providerAlbumId,
    this.artistId,
    this.releaseYear,
    this.trackCount,
    this.genres = const [],
    this.country,
    this.artworkUrl,
    this.availability = PlaybackAvailability.metadataOnly,
  });

  final String id;
  final String title;
  final String artistName;
  final MusicProviderType providerType;
  final String providerAlbumId;
  final String? artistId;
  final int? releaseYear;
  final int? trackCount;
  final List<String> genres;
  final String? country;
  final String? artworkUrl;
  final PlaybackAvailability availability;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Album &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          artistName == other.artistName &&
          providerType == other.providerType &&
          providerAlbumId == other.providerAlbumId &&
          artistId == other.artistId &&
          releaseYear == other.releaseYear &&
          trackCount == other.trackCount &&
          listEquals(genres, other.genres) &&
          country == other.country &&
          artworkUrl == other.artworkUrl &&
          availability == other.availability;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artistName,
    providerType,
    providerAlbumId,
    artistId,
    releaseYear,
    trackCount,
    Object.hashAll(genres),
    country,
    artworkUrl,
    availability,
  );
}

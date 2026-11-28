import 'package:flutter/foundation.dart';

import 'music_source.dart';

/// Canonical track model independent of any single music provider.
///
/// Metadata stays separate from playback [sources] so one logical track can
/// aggregate multiple [TrackSource] entries without duplicate track entries.
@immutable
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artistName,
    this.artistId,
    this.albumTitle,
    this.albumId,
    this.duration,
    this.genres = const [],
    this.language,
    this.country,
    this.artworkUrl,
    this.releaseYear,
    this.sources = const [],
  });

  final String id;
  final String title;
  final String artistName;
  final String? artistId;
  final String? albumTitle;
  final String? albumId;
  final Duration? duration;
  final List<String> genres;
  final String? language;
  final String? country;
  final String? artworkUrl;
  final int? releaseYear;
  final List<TrackSource> sources;

  /// Normalized key used for deduplicating matching tracks across providers.
  String get canonicalKey =>
      '${title.trim().toLowerCase()}::${artistName.trim().toLowerCase()}';

  /// Best available source: prefers full-length direct audio over official
  /// full-length embedded players (YouTube), then 30s previews (Deezer), then
  /// metadata-only records.
  TrackSource? get primarySource {
    if (sources.isEmpty) return null;
    for (final source in sources) {
      if (source.availability == PlaybackAvailability.directAudio &&
          !source.isPreviewClip) {
        return source;
      }
    }
    for (final source in sources) {
      if (source.availability == PlaybackAvailability.embeddedPlayer) {
        return source;
      }
    }
    for (final source in sources) {
      if (source.availability == PlaybackAvailability.directAudio) {
        return source;
      }
    }
    for (final source in sources) {
      if (source.availability == PlaybackAvailability.metadataOnly) {
        return source;
      }
    }
    return sources.first;
  }

  bool get isPlayable => sources.any((s) => s.isPlayable);

  /// Merges another representation of the same track while deduplicating
  /// [sources] by `sourceKey` and enriching missing metadata fields.
  Track mergeWith(Track other) {
    final mergedSources = <String, TrackSource>{
      for (final source in sources) source.sourceKey: source,
    };
    for (final source in other.sources) {
      mergedSources.putIfAbsent(source.sourceKey, () => source);
    }

    final mergedGenres = <String>{...genres, ...other.genres}.toList();

    return Track(
      id: id,
      title: title,
      artistName: artistName,
      artistId: artistId ?? other.artistId,
      albumTitle: albumTitle ?? other.albumTitle,
      albumId: albumId ?? other.albumId,
      duration: duration ?? other.duration,
      genres: mergedGenres,
      language: language ?? other.language,
      country: country ?? other.country,
      artworkUrl: artworkUrl ?? other.artworkUrl,
      releaseYear: releaseYear ?? other.releaseYear,
      sources: mergedSources.values.toList(),
    );
  }

  Track copyWith({
    String? id,
    String? title,
    String? artistName,
    String? artistId,
    String? albumTitle,
    String? albumId,
    Duration? duration,
    List<String>? genres,
    String? language,
    String? country,
    String? artworkUrl,
    int? releaseYear,
    List<TrackSource>? sources,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artistName: artistName ?? this.artistName,
      artistId: artistId ?? this.artistId,
      albumTitle: albumTitle ?? this.albumTitle,
      albumId: albumId ?? this.albumId,
      duration: duration ?? this.duration,
      genres: genres ?? this.genres,
      language: language ?? this.language,
      country: country ?? this.country,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      releaseYear: releaseYear ?? this.releaseYear,
      sources: sources ?? this.sources,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          artistName == other.artistName &&
          artistId == other.artistId &&
          albumTitle == other.albumTitle &&
          albumId == other.albumId &&
          duration == other.duration &&
          listEquals(genres, other.genres) &&
          language == other.language &&
          country == other.country &&
          artworkUrl == other.artworkUrl &&
          releaseYear == other.releaseYear &&
          listEquals(sources, other.sources);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artistName,
    artistId,
    albumTitle,
    albumId,
    duration,
    Object.hashAll(genres),
    language,
    country,
    artworkUrl,
    releaseYear,
    Object.hashAll(sources),
  );
}

import 'package:flutter/foundation.dart';

import 'music_source.dart';

/// Canonical artist entity returned by metadata or streaming providers.
@immutable
class Artist {
  const Artist({
    required this.id,
    required this.name,
    required this.providerType,
    required this.providerArtistId,
    this.genres = const [],
    this.country,
    this.language,
    this.artworkUrl,
    this.disambiguation,
  });

  final String id;
  final String name;
  final MusicProviderType providerType;
  final String providerArtistId;
  final List<String> genres;
  final String? country;
  final String? language;
  final String? artworkUrl;
  final String? disambiguation;

  String get initials {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Artist &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          providerType == other.providerType &&
          providerArtistId == other.providerArtistId &&
          listEquals(genres, other.genres) &&
          country == other.country &&
          language == other.language &&
          artworkUrl == other.artworkUrl &&
          disambiguation == other.disambiguation;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    providerType,
    providerArtistId,
    Object.hashAll(genres),
    country,
    language,
    artworkUrl,
    disambiguation,
  );
}

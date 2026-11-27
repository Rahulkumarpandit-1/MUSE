import 'package:flutter/foundation.dart';

/// Internet radio station entity (e.g. from Radio Browser).
@immutable
class RadioStation {
  const RadioStation({
    required this.id,
    required this.stationUuid,
    required this.name,
    required this.streamUrl,
    this.country,
    this.countryCode,
    this.language,
    this.tags = const [],
    this.codec,
    this.bitrateKbps,
    this.homepageUrl,
    this.artworkUrl,
    this.votes = 0,
    this.isPlayable = true,
  });

  final String id;
  final String stationUuid;
  final String name;
  final String streamUrl;
  final String? country;
  final String? countryCode;
  final String? language;
  final List<String> tags;
  final String? codec;
  final int? bitrateKbps;
  final String? homepageUrl;
  final String? artworkUrl;
  final int votes;
  final bool isPlayable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RadioStation &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          stationUuid == other.stationUuid &&
          name == other.name &&
          streamUrl == other.streamUrl &&
          country == other.country &&
          countryCode == other.countryCode &&
          language == other.language &&
          listEquals(tags, other.tags) &&
          codec == other.codec &&
          bitrateKbps == other.bitrateKbps &&
          homepageUrl == other.homepageUrl &&
          artworkUrl == other.artworkUrl &&
          votes == other.votes &&
          isPlayable == other.isPlayable;

  @override
  int get hashCode => Object.hash(
    id,
    stationUuid,
    name,
    streamUrl,
    country,
    countryCode,
    language,
    Object.hashAll(tags),
    codec,
    bitrateKbps,
    homepageUrl,
    artworkUrl,
    votes,
    isPlayable,
  );
}

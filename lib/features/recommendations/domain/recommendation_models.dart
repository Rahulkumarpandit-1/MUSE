import 'package:flutter/material.dart';

import '../../../data/models/track.dart';

/// Aggregated content-based taste vector computed purely locally from SQLite
/// library signals (likes, followed artists, saved albums/stations, listening
/// history completions/skips) and local search history.
@immutable
class UserTasteProfile {
  const UserTasteProfile({
    this.artistWeights = const {},
    this.genreWeights = const {},
    this.languageWeights = const {},
    this.countryWeights = const {},
    this.recentSearchTerms = const [],
    this.likedTrackIds = const {},
    this.skippedTrackIds = const {},
    this.recentTrackPlayAgesHours = const {},
    this.totalSignals = 0,
  });

  final Map<String, double> artistWeights;
  final Map<String, double> genreWeights;
  final Map<String, double> languageWeights;
  final Map<String, double> countryWeights;
  final List<String> recentSearchTerms;
  final Set<String> likedTrackIds;
  final Set<String> skippedTrackIds;

  /// Maps recently played track canonical/IDs to hours since most recent play.
  final Map<String, double> recentTrackPlayAgesHours;
  final int totalSignals;

  bool get hasSignals => totalSignals > 0;

  List<String> get topGenres => _topKeys(genreWeights, limit: 3);

  List<String> get topArtists => _topKeys(artistWeights, limit: 3);

  static List<String> _topKeys(Map<String, double> map, {int limit = 3}) {
    final entries = map.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(limit).map((e) => e.key).toList();
  }
}

/// Canonical track paired with its local content-based affinity score and
/// human-readable explanation reasons.
@immutable
class RecommendedTrack {
  const RecommendedTrack({
    required this.track,
    required this.score,
    required this.primaryReason,
    this.reasons = const [],
  });

  final Track track;
  final double score;
  final String primaryReason;
  final List<String> reasons;
}

/// Locally curated mix built from a user's listening taste and available tracks.
@immutable
class RecommendationMix {
  const RecommendationMix({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.accentColor,
    required this.icon,
    required this.tracks,
    this.artworkUrl,
  });

  final String id;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final Color accentColor;
  final IconData icon;
  final List<Track> tracks;
  final String? artworkUrl;
}

/// Full local recommendation output consumed by Home UI and discovery strips.
@immutable
class RecommendationResult {
  const RecommendationResult({
    this.profile = const UserTasteProfile(),
    this.rankedTracks = const [],
    this.mixes = const [],
  });

  final UserTasteProfile profile;
  final List<RecommendedTrack> rankedTracks;
  final List<RecommendationMix> mixes;
}

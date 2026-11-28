import 'package:flutter/material.dart';

import '../../../data/models/radio_station.dart';
import '../../../data/models/track.dart';
import '../../player/domain/playback_models.dart';

/// Supported Radio & Discovery modes on [RadioScreen].
enum RadioMode {
  stations(
    label: 'Stations',
    title: 'Internet Radio',
    subtitle: 'Browse live Radio Browser stations worldwide',
    icon: Icons.radio_rounded,
  ),
  artist(
    label: 'Artist Radio',
    title: 'Artist Radio',
    subtitle: 'Generate a continuous mix seeded by an artist',
    icon: Icons.person_rounded,
  ),
  genre(
    label: 'Genre Radio',
    title: 'Genre Radio',
    subtitle: 'Explore curated stations & playable tracks by genre',
    icon: Icons.category_rounded,
  ),
  language(
    label: 'Language Radio',
    title: 'Language Radio',
    subtitle: 'Discover broadcasts & songs in any language',
    icon: Icons.translate_rounded,
  ),
  country(
    label: 'Country Radio',
    title: 'Country Radio',
    subtitle: 'Tune into top-voted stations from across the globe',
    icon: Icons.public_rounded,
  );

  const RadioMode({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final String label;
  final String title;
  final String subtitle;
  final IconData icon;
}

/// Curated quick discovery facets for zero-key Radio Browser + unified queries.
abstract final class RadioDiscoveryPresets {
  static const List<String> genres = [
    'Jazz',
    'Ambient',
    'Electronic',
    'Classical',
    'Lo-fi',
    'Indie',
    'Rock',
    'Chillout',
    'Folk',
    'World',
  ];

  static const List<String> languages = [
    'English',
    'Hindi',
    'Spanish',
    'French',
    'Japanese',
    'Arabic',
    'German',
    'Korean',
    'Portuguese',
  ];

  static const List<String> countries = [
    'India',
    'United States',
    'United Kingdom',
    'France',
    'Japan',
    'Germany',
    'Brazil',
    'Canada',
    'Nigeria',
  ];

  static const List<String> sampleArtists = [
    'Clara Vance Quartet',
    'Kaito Takahashi',
    'Nora Lind',
    'Tarik Benali',
    'Hanna Solberg',
  ];
}

/// Generated continuous radio queue + transparent metadata/status summary.
@immutable
class GeneratedRadioMix {
  const GeneratedRadioMix({
    required this.title,
    required this.subtitle,
    required this.mode,
    this.playableItems = const [],
    this.metadataTracks = const [],
    this.stations = const [],
    this.warnings = const [],
  });

  final String title;
  final String subtitle;
  final RadioMode mode;
  final List<PlayableItem> playableItems;
  final List<Track> metadataTracks;
  final List<RadioStation> stations;
  final List<String> warnings;

  bool get hasPlayableItems => playableItems.isNotEmpty;
  int get offlineStationCount => stations.where((s) => !s.isPlayable).length;
}

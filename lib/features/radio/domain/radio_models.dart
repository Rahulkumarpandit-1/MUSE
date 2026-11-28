import 'package:flutter/material.dart';

import '../../../data/models/radio_station.dart';
import '../../../data/models/track.dart';
import '../../player/domain/playback_models.dart';

/// Supported mix & radio discovery modes on [RadioScreen].
enum RadioMode {
  artist(
    label: 'Singer Radio',
    title: 'Singer Song Station',
    subtitle: 'Play continuous songs from your favorite singers',
    icon: Icons.person_rounded,
  ),
  genre(
    label: 'Genre Mix',
    title: 'Genre Mix',
    subtitle: 'Explore songs & live mixes by genre',
    icon: Icons.category_rounded,
  ),
  language(
    label: 'Language',
    title: 'Language Mix',
    subtitle: 'Hindi, Punjabi, English, Spanish & world songs',
    icon: Icons.translate_rounded,
  ),
  country(
    label: 'Country',
    title: 'Country Charts',
    subtitle: 'Top music & stations from around the globe',
    icon: Icons.public_rounded,
  ),
  extendedMixes(
    label: 'Extended Mixes',
    title: 'Extended Mixes & Sets',
    subtitle: 'Longer DJ sets, playlists & non-stop genre mixes',
    icon: Icons.queue_music_rounded,
  ),
  stations(
    label: 'Live Radio',
    title: 'Live Broadcast Radio',
    subtitle: 'Optional live FM & internet stations worldwide',
    icon: Icons.radio_rounded,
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

/// Curated quick discovery facets focusing on popular singers and languages.
abstract final class RadioDiscoveryPresets {
  static const List<String> genres = [
    'Bollywood',
    'Punjabi',
    'Pop',
    'Electro',
    'Hip-Hop',
    'R&B',
    'Indie',
    'Jazz',
  ];

  static const List<String> languages = [
    'Hindi',
    'Punjabi',
    'English',
    'Spanish',
    'Korean',
    'French',
    'Japanese',
    'Arabic',
  ];

  static const List<String> countries = [
    'India',
    'United States',
    'United Kingdom',
    'Canada',
    'Japan',
    'France',
    'Germany',
    'Brazil',
  ];

  static const List<String> sampleArtists = [
    'The Weeknd',
    'Arijit Singh',
    'Diljit Dosanjh',
    'Taylor Swift',
    'SZA',
    'Dua Lipa',
    'Billie Eilish',
    'AP Dhillon',
    'Bruno Mars',
  ];

  static const List<String> extendedMixCategories = [
    'Electro',
    'English Pop',
    'Bollywood',
    'Punjabi',
    'Chill Synth',
    'Workout Beats',
  ];
}

/// Generated continuous mix + transparent metadata/status summary.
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

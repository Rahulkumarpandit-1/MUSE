import 'package:flutter/material.dart';

/// Offline / test-safe preview source tags for Home when live feeds haven't
/// loaded yet. Notice Jamendo is intentionally omitted from main Home UI.
enum MockSource {
  deezer('30s Preview', Color(0xFF4CA8E0)),
  audius('Audius', Color(0xFFAF6CF5)),
  jamendo('Jamendo', Color(0xFF5BC5A7)),
  radioBrowser('Radio', Color(0xFF6B9AE8)),
  local('Local', Color(0xFFE8A948)),
  youtube('YouTube', Color(0xFFE86B6B)),
  metadataOnly('Metadata Only', Color(0xFF8C8C9E));

  const MockSource(this.label, this.accentColor);

  final String label;
  final Color accentColor;

  bool get isPlayable => this != MockSource.metadataOnly;
}

/// Lightweight fallback track model for Home before live charts load.
@immutable
class MockTrack {
  const MockTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.genre,
    required this.language,
    required this.duration,
    required this.source,
    required this.coverColor,
    required this.coverIcon,
    this.localFilePath,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String genre;
  final String language;
  final Duration duration;
  final MockSource source;
  final Color coverColor;
  final IconData coverIcon;
  final String? localFilePath;
}

/// Lightweight fallback collection/mix item for Home.
@immutable
class MockCollectionItem {
  const MockCollectionItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.genre,
    required this.source,
    required this.coverColor,
    required this.coverIcon,
    this.badgeText,
    this.linkedTrackId,
  });

  final String id;
  final String title;
  final String subtitle;
  final String genre;
  final MockSource source;
  final Color coverColor;
  final IconData coverIcon;
  final String? badgeText;
  final String? linkedTrackId;
}

/// Singer card fallback used on Home before live charts populate.
@immutable
class MockArtist {
  const MockArtist({
    required this.id,
    required this.name,
    required this.genre,
    required this.country,
    required this.accentColor,
    required this.initials,
  });

  final String id;
  final String name;
  final String genre;
  final String country;
  final Color accentColor;
  final String initials;
}

/// Home genre tile metadata.
@immutable
class MockGenre {
  const MockGenre({
    required this.name,
    required this.subtitle,
    required this.accentColor,
    required this.icon,
  });

  final String name;
  final String subtitle;
  final Color accentColor;
  final IconData icon;
}

/// Global English Pop & R&B offline/test fallback catalog for Home UI.
///
/// Mainstream Jamendo placeholders have been removed cleanly in favor of real
/// Global English Pop & R&B singer discovery (paired live via [HomeController]).
abstract final class MockHomeCatalog {
  static const List<String> discoveryFilters = [
    'All',
    'Pop',
    'R&B',
    'Electronic',
    'Hip-Hop',
    'Soul',
  ];

  static const List<MockTrack> recommendedTracks = [
    MockTrack(
      id: 'home_pop_1',
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      album: 'After Hours',
      genre: 'Pop',
      language: 'English',
      duration: Duration(minutes: 3, seconds: 20),
      source: MockSource.deezer,
      coverColor: Color(0xFF7D2E38),
      coverIcon: Icons.nights_stay_rounded,
    ),
    MockTrack(
      id: 'home_pop_2',
      title: 'Levitating',
      artist: 'Dua Lipa',
      album: 'Future Nostalgia',
      genre: 'Pop',
      language: 'English',
      duration: Duration(minutes: 3, seconds: 23),
      source: MockSource.deezer,
      coverColor: Color(0xFF42306E),
      coverIcon: Icons.auto_awesome_rounded,
    ),
    MockTrack(
      id: 'home_rnb_1',
      title: 'Snooze',
      artist: 'SZA',
      album: 'SOS',
      genre: 'R&B',
      language: 'English',
      duration: Duration(minutes: 3, seconds: 21),
      source: MockSource.deezer,
      coverColor: Color(0xFF1E4C63),
      coverIcon: Icons.water_drop_rounded,
    ),
    MockTrack(
      id: 'home_rnb_2',
      title: 'Leave The Door Open',
      artist: 'Bruno Mars & Anderson .Paak',
      album: 'An Evening with Silk Sonic',
      genre: 'R&B',
      language: 'English',
      duration: Duration(minutes: 4, seconds: 02),
      source: MockSource.youtube,
      coverColor: Color(0xFF6B4423),
      coverIcon: Icons.music_note_rounded,
    ),
    MockTrack(
      id: 'home_el_1',
      title: 'Midnight Rain',
      artist: 'Taylor Swift',
      album: 'Midnights',
      genre: 'Electronic',
      language: 'English',
      duration: Duration(minutes: 2, seconds: 54),
      source: MockSource.deezer,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.nights_stay_rounded,
    ),
    MockTrack(
      id: 'home_radio_1',
      title: 'Pop Hits FM Live',
      artist: 'Live Radio Stream',
      album: 'Internet Radio',
      genre: 'Pop',
      language: 'English',
      duration: Duration.zero,
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF1F3E63),
      coverIcon: Icons.radio_rounded,
    ),
    MockTrack(
      id: 'home_soul_1',
      title: 'Birds of a Feather',
      artist: 'Billie Eilish',
      album: 'Hit Me Hard and Soft',
      genre: 'Soul',
      language: 'English',
      duration: Duration(minutes: 3, seconds: 30),
      source: MockSource.youtube,
      coverColor: Color(0xFF234D41),
      coverIcon: Icons.headphones_rounded,
    ),
  ];

  static const List<MockCollectionItem> quickPicks = [
    MockCollectionItem(
      id: 'home_qp_1',
      title: 'Global Pop Hits',
      subtitle: 'The Weeknd, Dua Lipa & more',
      genre: 'Pop',
      source: MockSource.deezer,
      coverColor: Color(0xFF5E2B3B),
      coverIcon: Icons.star_rounded,
      linkedTrackId: 'home_pop_1',
    ),
    MockCollectionItem(
      id: 'home_qp_2',
      title: 'Late Night R&B',
      subtitle: 'SZA, Bruno Mars & Soul',
      genre: 'R&B',
      source: MockSource.deezer,
      coverColor: Color(0xFF1E4C63),
      coverIcon: Icons.headphones_rounded,
      linkedTrackId: 'home_rnb_1',
    ),
    MockCollectionItem(
      id: 'home_qp_3',
      title: 'Pop Hits FM Live',
      subtitle: 'Global English Radio',
      genre: 'Pop',
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF1F3E63),
      coverIcon: Icons.radio_rounded,
      linkedTrackId: 'home_radio_1',
    ),
    MockCollectionItem(
      id: 'home_qp_4',
      title: 'Synth Pop & Chill',
      subtitle: 'Taylor Swift, The Weeknd & more',
      genre: 'Electronic',
      source: MockSource.deezer,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.nights_stay_rounded,
      linkedTrackId: 'home_el_1',
    ),
    MockCollectionItem(
      id: 'home_qp_5',
      title: 'Silk Sonic Essentials',
      subtitle: 'Official YouTube Music mix',
      genre: 'R&B',
      source: MockSource.youtube,
      coverColor: Color(0xFF6B4423),
      coverIcon: Icons.ondemand_video_rounded,
      linkedTrackId: 'home_rnb_2',
    ),
    MockCollectionItem(
      id: 'home_qp_6',
      title: 'Smooth Soul Mix',
      subtitle: 'Modern vocal highlights',
      genre: 'Soul',
      source: MockSource.youtube,
      coverColor: Color(0xFF234D41),
      coverIcon: Icons.album_rounded,
      linkedTrackId: 'home_soul_1',
    ),
  ];

  static const List<MockCollectionItem> recentlyPlayed = [
    MockCollectionItem(
      id: 'home_rec_1',
      title: 'After Hours',
      subtitle: 'The Weeknd · Pop',
      genre: 'Pop',
      source: MockSource.deezer,
      coverColor: Color(0xFF7D2E38),
      coverIcon: Icons.nights_stay_rounded,
      linkedTrackId: 'home_pop_1',
    ),
    MockCollectionItem(
      id: 'home_rec_2',
      title: 'Future Nostalgia',
      subtitle: 'Dua Lipa · Pop',
      genre: 'Pop',
      source: MockSource.deezer,
      coverColor: Color(0xFF42306E),
      coverIcon: Icons.auto_awesome_rounded,
      linkedTrackId: 'home_pop_2',
    ),
    MockCollectionItem(
      id: 'home_rec_3',
      title: 'SOS',
      subtitle: 'SZA · R&B',
      genre: 'R&B',
      source: MockSource.deezer,
      coverColor: Color(0xFF1E4C63),
      coverIcon: Icons.water_drop_rounded,
      linkedTrackId: 'home_rnb_1',
    ),
    MockCollectionItem(
      id: 'home_rec_4',
      title: 'Pop Hits FM Radio',
      subtitle: 'Live English Radio',
      genre: 'Pop',
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF1F3E63),
      coverIcon: Icons.radio_rounded,
      linkedTrackId: 'home_radio_1',
    ),
  ];

  static const List<MockCollectionItem> personalizedMixes = [
    MockCollectionItem(
      id: 'home_mix_1',
      title: 'English Pop Mix',
      subtitle: 'The Weeknd, Dua Lipa, Billie Eilish',
      genre: 'Pop',
      source: MockSource.deezer,
      coverColor: Color(0xFF213C4E),
      coverIcon: Icons.star_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'home_pop_1',
    ),
    MockCollectionItem(
      id: 'home_mix_2',
      title: 'R&B Velvet Nights',
      subtitle: 'SZA, Bruno Mars & Soul favorites',
      genre: 'R&B',
      source: MockSource.deezer,
      coverColor: Color(0xFF3E2D5E),
      coverIcon: Icons.nightlight_round,
      badgeText: 'MIX',
      linkedTrackId: 'home_rnb_1',
    ),
    MockCollectionItem(
      id: 'home_mix_3',
      title: 'Pop Charts & Vibes',
      subtitle: 'Billie Eilish, Sabrina Carpenter & more',
      genre: 'Electronic',
      source: MockSource.deezer,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.graphic_eq_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'home_el_1',
    ),
  ];

  static const List<MockArtist> popularArtists = [
    MockArtist(
      id: 'home_art_1',
      name: 'The Weeknd',
      genre: 'Pop',
      country: 'Canada',
      accentColor: Color(0xFF7D2E38),
      initials: 'TW',
    ),
    MockArtist(
      id: 'home_art_2',
      name: 'Dua Lipa',
      genre: 'Pop',
      country: 'UK',
      accentColor: Color(0xFF42306E),
      initials: 'DL',
    ),
    MockArtist(
      id: 'home_art_3',
      name: 'SZA',
      genre: 'R&B',
      country: 'USA',
      accentColor: Color(0xFF1E4C63),
      initials: 'SZ',
    ),
    MockArtist(
      id: 'home_art_4',
      name: 'Bruno Mars',
      genre: 'R&B',
      country: 'USA',
      accentColor: Color(0xFF6B4423),
      initials: 'BM',
    ),
    MockArtist(
      id: 'home_art_5',
      name: 'Billie Eilish',
      genre: 'Pop',
      country: 'USA',
      accentColor: Color(0xFF234D41),
      initials: 'BE',
    ),
    MockArtist(
      id: 'home_art_6',
      name: 'Ed Sheeran',
      genre: 'Pop',
      country: 'UK',
      accentColor: Color(0xFF345678),
      initials: 'ES',
    ),
  ];

  static const List<MockCollectionItem> newDiscoveries = [
    MockCollectionItem(
      id: 'home_new_1',
      title: 'Global Top 50 Pop',
      subtitle: 'Updated from charts',
      genre: 'Pop',
      source: MockSource.deezer,
      coverColor: Color(0xFF2D4A5E),
      coverIcon: Icons.trending_up_rounded,
      badgeText: 'CHART',
      linkedTrackId: 'home_pop_2',
    ),
    MockCollectionItem(
      id: 'home_new_2',
      title: 'Midnight R&B Showcase',
      subtitle: 'Smooth vocals & grooves',
      genre: 'R&B',
      source: MockSource.youtube,
      coverColor: Color(0xFF6B2D39),
      coverIcon: Icons.ondemand_video_rounded,
      badgeText: 'NEW',
      linkedTrackId: 'home_rnb_2',
    ),
    MockCollectionItem(
      id: 'home_new_3',
      title: 'Global English Synth Pop',
      subtitle: 'Trending hits & videos',
      genre: 'Electronic',
      source: MockSource.deezer,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.bolt_rounded,
      badgeText: 'CHART',
      linkedTrackId: 'home_el_1',
    ),
  ];

  static const List<MockGenre> genres = [
    MockGenre(
      name: 'Pop',
      subtitle: 'Global charts & English vocal hits',
      accentColor: Color(0xFF7D2E38),
      icon: Icons.star_rounded,
    ),
    MockGenre(
      name: 'R&B',
      subtitle: 'Modern R&B, soul & smooth grooves',
      accentColor: Color(0xFF1E4C63),
      icon: Icons.headphones_rounded,
    ),
    MockGenre(
      name: 'Electronic',
      subtitle: 'Dance, synth-pop & remixes',
      accentColor: Color(0xFF43326B),
      icon: Icons.graphic_eq_rounded,
    ),
    MockGenre(
      name: 'Hip-Hop',
      subtitle: 'Beats, rap & urban radio',
      accentColor: Color(0xFF6B4423),
      icon: Icons.mic_rounded,
    ),
    MockGenre(
      name: 'Soul',
      subtitle: 'Classic & neo-soul voices',
      accentColor: Color(0xFF1E5B46),
      icon: Icons.music_note_rounded,
    ),
    MockGenre(
      name: 'Indie',
      subtitle: 'Alternative singers & live radio',
      accentColor: Color(0xFF3D4568),
      icon: Icons.explore_rounded,
    ),
  ];

  static MockTrack? findTrackById(String? id) {
    if (id == null) return null;
    for (final track in recommendedTracks) {
      if (track.id == id) return track;
    }
    return null;
  }
}

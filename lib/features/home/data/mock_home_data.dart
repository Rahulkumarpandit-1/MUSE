import 'package:flutter/material.dart';

/// Offline / test-safe source tags for Home when live feeds haven't loaded yet.
enum MockSource {
  deezer('Song', Color(0xFFE8A948)),
  audius('Audius', Color(0xFFAF6CF5)),
  jamendo('Jamendo', Color(0xFF5BC5A7)),
  radioBrowser('Radio', Color(0xFF6B9AE8)),
  local('Local', Color(0xFFE8A948)),
  youtube('Song', Color(0xFFE8A948)),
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

/// Lightweight curated collection / playlist item for Home.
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
    this.searchQuery,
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
  final String? searchQuery;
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

/// Home genre/category tile metadata.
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

/// Global English, Bollywood, Punjabi, Pop & Electro offline/test catalog.
abstract final class MockHomeCatalog {
  static const List<String> discoveryFilters = [
    'All',
    'Bollywood',
    'Punjabi',
    'English',
    'Pop',
    'R&B',
    'Electro',
    'Hip-Hop',
    'Global Top',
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
      id: 'home_bolly_1',
      title: 'Kesariya',
      artist: 'Arijit Singh',
      album: 'Brahmastra',
      genre: 'Bollywood',
      language: 'Hindi',
      duration: Duration(minutes: 4, seconds: 28),
      source: MockSource.youtube,
      coverColor: Color(0xFF8C3B2B),
      coverIcon: Icons.music_note_rounded,
    ),
    MockTrack(
      id: 'home_punjabi_1',
      title: 'Born to Shine',
      artist: 'Diljit Dosanjh',
      album: 'G.O.A.T.',
      genre: 'Punjabi',
      language: 'Punjabi',
      duration: Duration(minutes: 3, seconds: 34),
      source: MockSource.youtube,
      coverColor: Color(0xFF7D561E),
      coverIcon: Icons.local_fire_department_rounded,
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
      title: 'Midnight City',
      artist: 'M83',
      album: 'Hurry Up, We\'re Dreaming',
      genre: 'Electro',
      language: 'English',
      duration: Duration(minutes: 4, seconds: 03),
      source: MockSource.youtube,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.bolt_rounded,
    ),
    MockTrack(
      id: 'home_hiphop_1',
      title: 'Timeless',
      artist: 'The Weeknd & Playboi Carti',
      album: 'Hurry Up Tomorrow',
      genre: 'Hip-Hop',
      language: 'English',
      duration: Duration(minutes: 4, seconds: 16),
      source: MockSource.youtube,
      coverColor: Color(0xFF3E2D5E),
      coverIcon: Icons.mic_rounded,
    ),
    MockTrack(
      id: 'home_en_1',
      title: 'Birds of a Feather',
      artist: 'Billie Eilish',
      album: 'Hit Me Hard and Soft',
      genre: 'English',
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
      title: 'Bollywood Hits',
      subtitle: 'Arijit Singh, Pritam & Hindi hits',
      genre: 'Bollywood',
      source: MockSource.youtube,
      coverColor: Color(0xFF8C3B2B),
      coverIcon: Icons.music_note_rounded,
      linkedTrackId: 'home_bolly_1',
    ),
    MockCollectionItem(
      id: 'home_qp_3',
      title: 'Punjabi Anthems',
      subtitle: 'Diljit Dosanjh, AP Dhillon & more',
      genre: 'Punjabi',
      source: MockSource.youtube,
      coverColor: Color(0xFF7D561E),
      coverIcon: Icons.local_fire_department_rounded,
      linkedTrackId: 'home_punjabi_1',
    ),
    MockCollectionItem(
      id: 'home_qp_4',
      title: 'Late Night R&B',
      subtitle: 'SZA, Bruno Mars & Soul',
      genre: 'R&B',
      source: MockSource.deezer,
      coverColor: Color(0xFF1E4C63),
      coverIcon: Icons.headphones_rounded,
      linkedTrackId: 'home_rnb_1',
    ),
    MockCollectionItem(
      id: 'home_qp_5',
      title: 'Electro & Synth',
      subtitle: 'Calvin Harris, M83 & EDM',
      genre: 'Electro',
      source: MockSource.youtube,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.bolt_rounded,
      linkedTrackId: 'home_el_1',
    ),
    MockCollectionItem(
      id: 'home_qp_6',
      title: 'English Essentials',
      subtitle: 'Billie Eilish, Taylor Swift & more',
      genre: 'English',
      source: MockSource.youtube,
      coverColor: Color(0xFF234D41),
      coverIcon: Icons.album_rounded,
      linkedTrackId: 'home_en_1',
    ),
  ];

  static const List<MockCollectionItem> curatedPlaylists = [
    MockCollectionItem(
      id: 'pl_global_top',
      title: 'Global Top 50',
      subtitle: 'Most streamed singer hits worldwide',
      genre: 'Global Top',
      source: MockSource.youtube,
      coverColor: Color(0xFF6B2D39),
      coverIcon: Icons.public_rounded,
      badgeText: 'PLAYLIST',
      searchQuery: 'Top Global Pop R&B hit songs official audio',
      linkedTrackId: 'home_pop_1',
    ),
    MockCollectionItem(
      id: 'pl_bollywood',
      title: 'Bollywood Hits',
      subtitle: 'Arijit Singh, Pritam, Shreya Ghoshal',
      genre: 'Bollywood',
      source: MockSource.youtube,
      coverColor: Color(0xFF8C3B2B),
      coverIcon: Icons.movie_filter_rounded,
      badgeText: 'HINDI',
      searchQuery:
          'Latest Bollywood Hindi hit songs Arijit Singh official audio',
      linkedTrackId: 'home_bolly_1',
    ),
    MockCollectionItem(
      id: 'pl_punjabi',
      title: 'Punjabi Anthems',
      subtitle: 'Diljit Dosanjh, AP Dhillon, Karan Aujla',
      genre: 'Punjabi',
      source: MockSource.youtube,
      coverColor: Color(0xFF7D561E),
      coverIcon: Icons.local_fire_department_rounded,
      badgeText: 'PUNJABI',
      searchQuery:
          'Top Punjabi hit songs Diljit Dosanjh AP Dhillon official audio',
      linkedTrackId: 'home_punjabi_1',
    ),
    MockCollectionItem(
      id: 'pl_english_pop',
      title: 'English Pop & R&B',
      subtitle: 'The Weeknd, SZA, Dua Lipa, Billie Eilish',
      genre: 'English',
      source: MockSource.youtube,
      coverColor: Color(0xFF213C4E),
      coverIcon: Icons.star_rounded,
      badgeText: 'ENGLISH',
      searchQuery: 'Top English Pop R&B hits official audio',
      linkedTrackId: 'home_en_1',
    ),
    MockCollectionItem(
      id: 'pl_electro',
      title: 'Electro & Synth Drive',
      subtitle: 'Calvin Harris, Daft Punk, Fred again..',
      genre: 'Electro',
      source: MockSource.youtube,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.bolt_rounded,
      badgeText: 'ELECTRO',
      searchQuery: 'Best Electro EDM synthwave hits official audio',
      linkedTrackId: 'home_el_1',
    ),
    MockCollectionItem(
      id: 'pl_hiphop',
      title: 'Urban & Hip-Hop',
      subtitle: 'Kendrick Lamar, Travis Scott, Drake',
      genre: 'Hip-Hop',
      source: MockSource.youtube,
      coverColor: Color(0xFF3E2D5E),
      coverIcon: Icons.mic_rounded,
      badgeText: 'HIP-HOP',
      searchQuery: 'Top Hip-Hop rap songs official audio',
      linkedTrackId: 'home_hiphop_1',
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
      title: 'Brahmastra',
      subtitle: 'Arijit Singh · Bollywood',
      genre: 'Bollywood',
      source: MockSource.youtube,
      coverColor: Color(0xFF8C3B2B),
      coverIcon: Icons.music_note_rounded,
      linkedTrackId: 'home_bolly_1',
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
      title: 'G.O.A.T.',
      subtitle: 'Diljit Dosanjh · Punjabi',
      genre: 'Punjabi',
      source: MockSource.youtube,
      coverColor: Color(0xFF7D561E),
      coverIcon: Icons.local_fire_department_rounded,
      linkedTrackId: 'home_punjabi_1',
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
      title: 'Bollywood Romantic Mix',
      subtitle: 'Arijit Singh, Pritam & Atif Aslam',
      genre: 'Bollywood',
      source: MockSource.youtube,
      coverColor: Color(0xFF8C3B2B),
      coverIcon: Icons.favorite_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'home_bolly_1',
    ),
    MockCollectionItem(
      id: 'home_mix_4',
      title: 'Punjabi Drive Mix',
      subtitle: 'Diljit Dosanjh, AP Dhillon & Shubh',
      genre: 'Punjabi',
      source: MockSource.youtube,
      coverColor: Color(0xFF7D561E),
      coverIcon: Icons.directions_car_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'home_punjabi_1',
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
      id: 'home_art_bolly',
      name: 'Arijit Singh',
      genre: 'Bollywood',
      country: 'India',
      accentColor: Color(0xFF8C3B2B),
      initials: 'AS',
    ),
    MockArtist(
      id: 'home_art_punjabi',
      name: 'Diljit Dosanjh',
      genre: 'Punjabi',
      country: 'India',
      accentColor: Color(0xFF7D561E),
      initials: 'DD',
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
      id: 'home_art_5',
      name: 'Billie Eilish',
      genre: 'English',
      country: 'USA',
      accentColor: Color(0xFF234D41),
      initials: 'BE',
    ),
  ];

  static const List<MockCollectionItem> newDiscoveries = [
    MockCollectionItem(
      id: 'home_new_1',
      title: 'Global Top 50',
      subtitle: 'Updated from charts',
      genre: 'Global Top',
      source: MockSource.deezer,
      coverColor: Color(0xFF2D4A5E),
      coverIcon: Icons.trending_up_rounded,
      badgeText: 'CHART',
      linkedTrackId: 'home_pop_2',
    ),
    MockCollectionItem(
      id: 'home_new_2',
      title: 'Bollywood Rising',
      subtitle: 'Top Hindi chartbusters',
      genre: 'Bollywood',
      source: MockSource.youtube,
      coverColor: Color(0xFF8C3B2B),
      coverIcon: Icons.music_note_rounded,
      badgeText: 'HINDI',
      linkedTrackId: 'home_bolly_1',
    ),
    MockCollectionItem(
      id: 'home_new_3',
      title: 'Punjabi Pop Wave',
      subtitle: 'Trending hits & anthems',
      genre: 'Punjabi',
      source: MockSource.youtube,
      coverColor: Color(0xFF7D561E),
      coverIcon: Icons.local_fire_department_rounded,
      badgeText: 'PUNJABI',
      linkedTrackId: 'home_punjabi_1',
    ),
    MockCollectionItem(
      id: 'home_new_4',
      title: 'Electro Synth Pulse',
      subtitle: 'Dance & electronic vibes',
      genre: 'Electro',
      source: MockSource.youtube,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.bolt_rounded,
      badgeText: 'ELECTRO',
      linkedTrackId: 'home_el_1',
    ),
  ];

  static const List<MockGenre> genres = [
    MockGenre(
      name: 'Bollywood',
      subtitle: 'Hindi film hits & soulful voices',
      accentColor: Color(0xFF8C3B2B),
      icon: Icons.movie_filter_rounded,
    ),
    MockGenre(
      name: 'Punjabi',
      subtitle: 'Bhangra, pop & urban Punjabi',
      accentColor: Color(0xFF7D561E),
      icon: Icons.local_fire_department_rounded,
    ),
    MockGenre(
      name: 'English',
      subtitle: 'Global English Pop & R&B',
      accentColor: Color(0xFF213C4E),
      icon: Icons.language_rounded,
    ),
    MockGenre(
      name: 'Electro',
      subtitle: 'Dance, synth-pop & EDM',
      accentColor: Color(0xFF43326B),
      icon: Icons.bolt_rounded,
    ),
    MockGenre(
      name: 'Pop',
      subtitle: 'Global charts & vocal hits',
      accentColor: Color(0xFF7D2E38),
      icon: Icons.star_rounded,
    ),
    MockGenre(
      name: 'Hip-Hop',
      subtitle: 'Beats, rap & rhythmic hits',
      accentColor: Color(0xFF3E2D5E),
      icon: Icons.mic_rounded,
    ),
    MockGenre(
      name: 'R&B',
      subtitle: 'Smooth vocals & soul grooves',
      accentColor: Color(0xFF1E4C63),
      icon: Icons.headphones_rounded,
    ),
    MockGenre(
      name: 'Global Top',
      subtitle: 'Top songs across the world',
      accentColor: Color(0xFF2E5C4F),
      icon: Icons.public_rounded,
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

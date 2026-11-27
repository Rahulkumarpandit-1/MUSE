import 'package:flutter/material.dart';

/// Phase 2 UI-only mock source tags.
///
/// Clearly separated from real provider adapters (which will be introduced in
/// Phases 3 and 4 under `lib/data/providers/`).
enum MockSource {
  jamendo('Jamendo', Color(0xFF5BC5A7)),
  radioBrowser('Radio', Color(0xFF6B9AE8)),
  local('Local', Color(0xFFE8A948)),
  youtube('YouTube', Color(0xFFE86B6B)),
  metadataOnly('Metadata Only', Color(0xFF8C8C9E));

  const MockSource(this.label, this.accentColor);

  final String label;
  final Color accentColor;

  /// Whether this item represents a playable source in Phase 2 mock previews.
  bool get isPlayable => this != MockSource.metadataOnly;
}

/// Lightweight Phase 2 mock track used exclusively for Home and player UI preview.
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

/// Lightweight Phase 2 mock collection/album/mix item.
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

/// Lightweight Phase 2 mock artist item.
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

/// Lightweight Phase 2 mock genre item.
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

/// Static Phase 2 mock catalog for Home UI development.
///
/// Kept isolated from `lib/data/` so real models and provider repositories
/// in Phases 3–4 remain completely clean.
abstract final class MockHomeCatalog {
  static const List<String> discoveryFilters = [
    'All',
    'Ambient',
    'Electronic',
    'Jazz',
    'Acoustic',
    'World',
  ];

  static const List<MockTrack> recommendedTracks = [
    MockTrack(
      id: 'mock_trk_1',
      title: 'Midnight Horizon',
      artist: 'Kaito Mori',
      album: 'Kyoto Nocturnes',
      genre: 'Ambient',
      language: 'Japanese / Instrumental',
      duration: Duration(minutes: 4, seconds: 12),
      source: MockSource.jamendo,
      coverColor: Color(0xFF28415C),
      coverIcon: Icons.nights_stay_rounded,
    ),
    MockTrack(
      id: 'mock_trk_2',
      title: 'Velvet Brass',
      artist: 'Clara Vance Quartet',
      album: 'Blue Note Sessions',
      genre: 'Jazz',
      language: 'English',
      duration: Duration(minutes: 5, seconds: 04),
      source: MockSource.jamendo,
      coverColor: Color(0xFF234D41),
      coverIcon: Icons.music_note_rounded,
    ),
    MockTrack(
      id: 'mock_trk_3',
      title: 'Solar Drift',
      artist: 'Lukas Lindqvist',
      album: 'Nordic Pulse',
      genre: 'Electronic',
      language: 'Instrumental',
      duration: Duration(minutes: 3, seconds: 48),
      source: MockSource.local,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.graphic_eq_rounded,
    ),
    MockTrack(
      id: 'mock_trk_4',
      title: 'Saffron Strings',
      artist: 'Aarav & Mira',
      album: 'Monsoon Acoustic',
      genre: 'Acoustic',
      language: 'Hindi / Instrumental',
      duration: Duration(minutes: 4, seconds: 35),
      source: MockSource.jamendo,
      coverColor: Color(0xFF6B4423),
      coverIcon: Icons.queue_music_rounded,
    ),
    MockTrack(
      id: 'mock_trk_5',
      title: 'FIP Jazz Live',
      artist: 'Radio France',
      album: 'Live Internet Stream',
      genre: 'Jazz',
      language: 'French',
      duration: Duration.zero,
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF1F3E63),
      coverIcon: Icons.radio_rounded,
    ),
    MockTrack(
      id: 'mock_trk_6',
      title: 'Sahara Echoes',
      artist: 'Tarik Benali',
      album: 'Desert Roads',
      genre: 'World',
      language: 'Arabic',
      duration: Duration(minutes: 3, seconds: 56),
      source: MockSource.youtube,
      coverColor: Color(0xFF6B2D39),
      coverIcon: Icons.public_rounded,
    ),
    MockTrack(
      id: 'mock_trk_7',
      title: 'Glass Rain (Archival)',
      artist: 'Nora Lind',
      album: 'Winter Etudes',
      genre: 'Ambient',
      language: 'Instrumental',
      duration: Duration(minutes: 4, seconds: 50),
      source: MockSource.metadataOnly,
      coverColor: Color(0xFF3A3D4D),
      coverIcon: Icons.album_rounded,
    ),
  ];

  static const List<MockCollectionItem> quickPicks = [
    MockCollectionItem(
      id: 'mock_qp_1',
      title: 'Liked Songs',
      subtitle: 'Personal collection',
      genre: 'All',
      source: MockSource.local,
      coverColor: Color(0xFF5E2B3B),
      coverIcon: Icons.favorite_rounded,
      linkedTrackId: 'mock_trk_3',
    ),
    MockCollectionItem(
      id: 'mock_qp_2',
      title: 'Late Night Focus',
      subtitle: 'Ambient & Neo-Classical',
      genre: 'Ambient',
      source: MockSource.jamendo,
      coverColor: Color(0xFF28415C),
      coverIcon: Icons.headphones_rounded,
      linkedTrackId: 'mock_trk_1',
    ),
    MockCollectionItem(
      id: 'mock_qp_3',
      title: 'FIP Jazz Live',
      subtitle: 'Internet Radio · France',
      genre: 'Jazz',
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF1F3E63),
      coverIcon: Icons.radio_rounded,
      linkedTrackId: 'mock_trk_5',
    ),
    MockCollectionItem(
      id: 'mock_qp_4',
      title: 'Acoustic Mornings',
      subtitle: 'Global Indie & Folk',
      genre: 'Acoustic',
      source: MockSource.jamendo,
      coverColor: Color(0xFF6B4423),
      coverIcon: Icons.wb_sunny_outlined,
      linkedTrackId: 'mock_trk_4',
    ),
    MockCollectionItem(
      id: 'mock_qp_5',
      title: 'Nordic Pulse',
      subtitle: 'Downtempo Electronic',
      genre: 'Electronic',
      source: MockSource.local,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.waves_rounded,
      linkedTrackId: 'mock_trk_3',
    ),
    MockCollectionItem(
      id: 'mock_qp_6',
      title: 'World Roots',
      subtitle: 'Cross-cultural discovery',
      genre: 'World',
      source: MockSource.youtube,
      coverColor: Color(0xFF234D41),
      coverIcon: Icons.language_rounded,
      linkedTrackId: 'mock_trk_6',
    ),
  ];

  static const List<MockCollectionItem> recentlyPlayed = [
    MockCollectionItem(
      id: 'mock_rec_1',
      title: 'Kyoto Nocturnes',
      subtitle: 'Kaito Mori · 2025',
      genre: 'Ambient',
      source: MockSource.jamendo,
      coverColor: Color(0xFF28415C),
      coverIcon: Icons.nights_stay_rounded,
      linkedTrackId: 'mock_trk_1',
    ),
    MockCollectionItem(
      id: 'mock_rec_2',
      title: 'Blue Note Sessions',
      subtitle: 'Clara Vance Quartet',
      genre: 'Jazz',
      source: MockSource.jamendo,
      coverColor: Color(0xFF234D41),
      coverIcon: Icons.piano_rounded,
      linkedTrackId: 'mock_trk_2',
    ),
    MockCollectionItem(
      id: 'mock_rec_3',
      title: 'Nordic Pulse',
      subtitle: 'Lukas Lindqvist · Local',
      genre: 'Electronic',
      source: MockSource.local,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.graphic_eq_rounded,
      linkedTrackId: 'mock_trk_3',
    ),
    MockCollectionItem(
      id: 'mock_rec_4',
      title: 'FIP Jazz Radio',
      subtitle: 'Paris · 192 kbps',
      genre: 'Jazz',
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF1F3E63),
      coverIcon: Icons.radio_rounded,
      linkedTrackId: 'mock_trk_5',
    ),
    MockCollectionItem(
      id: 'mock_rec_5',
      title: 'Monsoon Acoustic',
      subtitle: 'Aarav & Mira',
      genre: 'Acoustic',
      source: MockSource.jamendo,
      coverColor: Color(0xFF6B4423),
      coverIcon: Icons.queue_music_rounded,
      linkedTrackId: 'mock_trk_4',
    ),
  ];

  static const List<MockCollectionItem> personalizedMixes = [
    MockCollectionItem(
      id: 'mock_mix_1',
      title: 'Deep Focus Mix',
      subtitle: 'Ambient, Lo-Fi & Piano · 24 tracks',
      genre: 'Ambient',
      source: MockSource.jamendo,
      coverColor: Color(0xFF213C4E),
      coverIcon: Icons.self_improvement_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'mock_trk_1',
    ),
    MockCollectionItem(
      id: 'mock_mix_2',
      title: 'Borderless Radio',
      subtitle: 'Japanese, French & Arabic picks',
      genre: 'World',
      source: MockSource.radioBrowser,
      coverColor: Color(0xFF3E2D5E),
      coverIcon: Icons.explore_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'mock_trk_6',
    ),
    MockCollectionItem(
      id: 'mock_mix_3',
      title: 'Warm Vinyl Jazz',
      subtitle: 'Inspired by Clara Vance Quartet',
      genre: 'Jazz',
      source: MockSource.jamendo,
      coverColor: Color(0xFF563922),
      coverIcon: Icons.album_rounded,
      badgeText: 'MIX',
      linkedTrackId: 'mock_trk_2',
    ),
    MockCollectionItem(
      id: 'mock_mix_4',
      title: 'Local Library Shuffle',
      subtitle: 'Your imported FLAC & MP3 files',
      genre: 'Electronic',
      source: MockSource.local,
      coverColor: Color(0xFF254D3E),
      coverIcon: Icons.folder_rounded,
      badgeText: 'LOCAL',
      linkedTrackId: 'mock_trk_3',
    ),
  ];

  static const List<MockArtist> popularArtists = [
    MockArtist(
      id: 'mock_art_1',
      name: 'Kaito Mori',
      genre: 'Ambient',
      country: 'Japan',
      accentColor: Color(0xFF345678),
      initials: 'KM',
    ),
    MockArtist(
      id: 'mock_art_2',
      name: 'Clara Vance',
      genre: 'Jazz',
      country: 'UK',
      accentColor: Color(0xFF2B6151),
      initials: 'CV',
    ),
    MockArtist(
      id: 'mock_art_3',
      name: 'Lukas Lindqvist',
      genre: 'Electronic',
      country: 'Sweden',
      accentColor: Color(0xFF5A407D),
      initials: 'LL',
    ),
    MockArtist(
      id: 'mock_art_4',
      name: 'Aarav & Mira',
      genre: 'Acoustic',
      country: 'India',
      accentColor: Color(0xFF82522A),
      initials: 'AM',
    ),
    MockArtist(
      id: 'mock_art_5',
      name: 'Tarik Benali',
      genre: 'World',
      country: 'Morocco',
      accentColor: Color(0xFF7D3544),
      initials: 'TB',
    ),
    MockArtist(
      id: 'mock_art_6',
      name: 'Nora Lind',
      genre: 'Ambient',
      country: 'Norway',
      accentColor: Color(0xFF475066),
      initials: 'NL',
    ),
  ];

  static const List<MockCollectionItem> newDiscoveries = [
    MockCollectionItem(
      id: 'mock_new_1',
      title: 'Paper Lanterns EP',
      subtitle: 'Kaito Mori · Japan · 2026',
      genre: 'Ambient',
      source: MockSource.jamendo,
      coverColor: Color(0xFF2D4A5E),
      coverIcon: Icons.auto_awesome_rounded,
      badgeText: 'NEW',
      linkedTrackId: 'mock_trk_1',
    ),
    MockCollectionItem(
      id: 'mock_new_2',
      title: 'Desert Roads',
      subtitle: 'Tarik Benali · Morocco · 2026',
      genre: 'World',
      source: MockSource.youtube,
      coverColor: Color(0xFF6B2D39),
      coverIcon: Icons.public_rounded,
      badgeText: 'NEW',
      linkedTrackId: 'mock_trk_6',
    ),
    MockCollectionItem(
      id: 'mock_new_3',
      title: 'Acoustic Courtyard',
      subtitle: 'Aarav & Mira · India · 2025',
      genre: 'Acoustic',
      source: MockSource.jamendo,
      coverColor: Color(0xFF6B4423),
      coverIcon: Icons.music_video_rounded,
      linkedTrackId: 'mock_trk_4',
    ),
    MockCollectionItem(
      id: 'mock_new_4',
      title: 'Winter Etudes',
      subtitle: 'Nora Lind · Metadata Only',
      genre: 'Ambient',
      source: MockSource.metadataOnly,
      coverColor: Color(0xFF3A3D4D),
      coverIcon: Icons.info_outline_rounded,
      linkedTrackId: 'mock_trk_7',
    ),
    MockCollectionItem(
      id: 'mock_new_5',
      title: 'Berlin Synth Sessions',
      subtitle: 'Lukas Lindqvist · 2026',
      genre: 'Electronic',
      source: MockSource.local,
      coverColor: Color(0xFF4A3566),
      coverIcon: Icons.bolt_rounded,
      linkedTrackId: 'mock_trk_3',
    ),
  ];

  static const List<MockGenre> genres = [
    MockGenre(
      name: 'Ambient',
      subtitle: 'Focus, drone & calm soundscapes',
      accentColor: Color(0xFF2C5364),
      icon: Icons.waves_rounded,
    ),
    MockGenre(
      name: 'Jazz',
      subtitle: 'Modern quartets & live stations',
      accentColor: Color(0xFF1E5B46),
      icon: Icons.piano_rounded,
    ),
    MockGenre(
      name: 'Electronic',
      subtitle: 'Downtempo, synth & IDM',
      accentColor: Color(0xFF43326B),
      icon: Icons.graphic_eq_rounded,
    ),
    MockGenre(
      name: 'Acoustic',
      subtitle: 'Indie folk & unplugged sessions',
      accentColor: Color(0xFF6B4423),
      icon: Icons.audiotrack_rounded,
    ),
    MockGenre(
      name: 'World',
      subtitle: 'Global artists & regional radio',
      accentColor: Color(0xFF6B2D39),
      icon: Icons.public_rounded,
    ),
    MockGenre(
      name: 'Classical',
      subtitle: 'Contemporary & chamber pieces',
      accentColor: Color(0xFF3D4568),
      icon: Icons.music_note_rounded,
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

import 'package:flutter/foundation.dart';

import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/track.dart';

/// Custom user playlist metadata stored in SQLite `playlists`.
@immutable
class MusePlaylist {
  const MusePlaylist({
    required this.id,
    required this.name,
    this.description = '',
    this.trackCount = 0,
    required this.createdAt,
    required this.updatedAt,
    this.coverArtworkUrl,
  });

  final String id;
  final String name;
  final String description;
  final int trackCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? coverArtworkUrl;
}

/// Ordered track entry inside a [MusePlaylistDetail].
@immutable
class PlaylistTrackEntry {
  const PlaylistTrackEntry({
    required this.track,
    required this.position,
    required this.addedAt,
  });

  final Track track;
  final int position;
  final DateTime addedAt;
}

/// Full playlist view including ordered tracks.
@immutable
class MusePlaylistDetail {
  const MusePlaylistDetail({required this.playlist, required this.entries});

  final MusePlaylist playlist;
  final List<PlaylistTrackEntry> entries;

  List<Track> get tracks => entries.map((e) => e.track).toList();
}

/// Liked track row joined with its canonical [Track] + [TrackSource]s.
@immutable
class LikedTrackEntry {
  const LikedTrackEntry({required this.track, required this.likedAt});

  final Track track;
  final DateTime likedAt;
}

/// Listening event recorded in `listening_history`.
@immutable
class ListeningHistoryEntry {
  const ListeningHistoryEntry({
    required this.id,
    required this.track,
    required this.playedAt,
    this.durationListenedMs = 0,
    this.completed = false,
    this.skipped = false,
    required this.sourceProvider,
  });

  final int id;
  final Track track;
  final DateTime playedAt;
  final int durationListenedMs;
  final bool completed;
  final bool skipped;
  final MusicProviderType sourceProvider;
}

/// Saved album entry stored in `albums`.
@immutable
class SavedAlbumEntry {
  const SavedAlbumEntry({required this.album, required this.savedAt});

  final Album album;
  final DateTime savedAt;
}

/// Followed artist entry stored in `artists`.
@immutable
class FollowedArtistEntry {
  const FollowedArtistEntry({required this.artist, required this.followedAt});

  final Artist artist;
  final DateTime followedAt;
}

/// Saved internet radio station stored in `saved_radio_stations`.
@immutable
class SavedRadioStationEntry {
  const SavedRadioStationEntry({required this.station, required this.savedAt});

  final RadioStation station;
  final DateTime savedAt;
}

/// Consolidated library state exposed reactively via Riverpod.
@immutable
class LibrarySnapshot {
  const LibrarySnapshot({
    this.likedTracks = const [],
    this.savedAlbums = const [],
    this.followedArtists = const [],
    this.savedStations = const [],
    this.playlists = const [],
    this.history = const [],
  });

  final List<LikedTrackEntry> likedTracks;
  final List<SavedAlbumEntry> savedAlbums;
  final List<FollowedArtistEntry> followedArtists;
  final List<SavedRadioStationEntry> savedStations;
  final List<MusePlaylist> playlists;
  final List<ListeningHistoryEntry> history;

  Set<String> get likedTrackIds => {for (final e in likedTracks) e.track.id};

  Set<String> get savedAlbumIds => {for (final e in savedAlbums) e.album.id};

  Set<String> get followedArtistIds => {
    for (final e in followedArtists) e.artist.id,
  };

  Set<String> get savedStationIds => {
    for (final e in savedStations) e.station.id,
  };

  bool isTrackLiked(String trackId) =>
      likedTracks.any((e) => e.track.id == trackId);

  bool isAlbumSaved(String albumId) =>
      savedAlbums.any((e) => e.album.id == albumId);

  bool isArtistFollowed(String artistId) =>
      followedArtists.any((e) => e.artist.id == artistId);

  bool isStationSaved(String stationId) => savedStations.any(
    (e) => e.station.id == stationId || e.station.stationUuid == stationId,
  );

  /// Deduplicated most-recent unique tracks for Home "Recently Played".
  List<Track> get recentUniqueTracks {
    final seen = <String>{};
    final result = <Track>[];
    for (final entry in history) {
      if (seen.add(entry.track.id)) {
        result.add(entry.track);
      }
    }
    return result;
  }
}

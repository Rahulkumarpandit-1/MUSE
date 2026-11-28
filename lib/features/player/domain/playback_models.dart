import 'package:flutter/material.dart';

import '../../../core/storage/local_library_store.dart';
import '../../../data/models/music_source.dart';
import '../../../data/models/radio_station.dart';
import '../../../data/models/track.dart';
import '../../home/data/mock_home_data.dart';

/// Repeat mode options for queue playback.
enum MuseRepeatMode {
  off('Repeat Off'),
  all('Repeat All'),
  one('Repeat One');

  const MuseRepeatMode(this.label);

  final String label;

  MuseRepeatMode get next => switch (this) {
    MuseRepeatMode.off => MuseRepeatMode.all,
    MuseRepeatMode.all => MuseRepeatMode.one,
    MuseRepeatMode.one => MuseRepeatMode.off,
  };
}

/// High-level playback lifecycle states surfaced to UI components.
enum PlaybackStatus {
  idle,
  loading,
  buffering,
  playing,
  paused,
  completed,
  error,
}

/// Active rendering/audio backend used for the current item.
enum ActivePlayerBackend { none, directAudio, youtubeEmbedded }

/// Unified playable media descriptor across Jamendo, Radio Browser, Local
/// files, YouTube official embed, and Home preview items.
@immutable
class PlayableItem {
  const PlayableItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.providerType,
    required this.availability,
    required this.accentColor,
    this.album,
    this.duration,
    this.artworkUrl,
    this.fallbackIcon = Icons.music_note_rounded,
    this.streamUrl,
    this.localFilePath,
    this.youtubeVideoId,
    this.externalUrl,
    this.licenseName,
    this.attributionText,
    this.genres = const [],
    this.language,
    this.country,
    this.supportsBackgroundPlayback = false,
    this.isLiveStream = false,
    this.isPreviewClip = false,
  });

  final String id;
  final String title;
  final String artist;
  final MusicProviderType providerType;
  final PlaybackAvailability availability;
  final Color accentColor;
  final String? album;
  final Duration? duration;
  final String? artworkUrl;
  final IconData fallbackIcon;
  final String? streamUrl;
  final String? localFilePath;
  final String? youtubeVideoId;
  final String? externalUrl;
  final String? licenseName;
  final String? attributionText;
  final List<String> genres;
  final String? language;
  final String? country;

  /// Explicitly false for YouTube embedded and metadata-only items.
  final bool supportsBackgroundPlayback;
  final bool isLiveStream;
  final bool isPreviewClip;

  String get displaySourceLabel => providerType == MusicProviderType.local
      ? 'Local'
      : providerType == MusicProviderType.radioBrowser
      ? 'Radio'
      : '';

  PlayableItem copyWith({
    String? artworkUrl,
    String? album,
    List<String>? genres,
    String? streamUrl,
    PlaybackAvailability? availability,
    bool? supportsBackgroundPlayback,
  }) {
    return PlayableItem(
      id: id,
      title: title,
      artist: artist,
      providerType: providerType,
      availability: availability ?? this.availability,
      accentColor: accentColor,
      album: album ?? this.album,
      duration: duration,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      fallbackIcon: fallbackIcon,
      streamUrl: streamUrl ?? this.streamUrl,
      localFilePath: localFilePath,
      youtubeVideoId: youtubeVideoId,
      externalUrl: externalUrl,
      licenseName: licenseName,
      attributionText: attributionText,
      genres: genres ?? this.genres,
      language: language,
      country: country,
      supportsBackgroundPlayback:
          supportsBackgroundPlayback ?? this.supportsBackgroundPlayback,
      isLiveStream: isLiveStream,
      isPreviewClip: isPreviewClip,
    );
  }

  bool get isPlayable => availability.isPlayable;

  bool get hasDirectAudioUri =>
      availability == PlaybackAvailability.directAudio &&
      ((localFilePath != null && localFilePath!.isNotEmpty) ||
          (streamUrl != null && streamUrl!.isNotEmpty));

  bool get isYouTube =>
      providerType == MusicProviderType.youtube &&
      availability == PlaybackAvailability.embeddedPlayer &&
      youtubeVideoId != null &&
      youtubeVideoId!.isNotEmpty;

  factory PlayableItem.fromTrack(Track track) {
    final source = track.primarySource;
    final providerType = source?.providerType ?? MusicProviderType.musicBrainz;
    final availability =
        source?.availability ?? PlaybackAvailability.metadataOnly;

    return PlayableItem(
      id: track.id,
      title: track.title,
      artist: track.artistName,
      album: track.albumTitle,
      duration: track.duration,
      artworkUrl: track.artworkUrl,
      providerType: providerType,
      availability: availability,
      accentColor: providerType.accentColor,
      fallbackIcon: providerType == MusicProviderType.local
          ? Icons.folder_rounded
          : Icons.music_note_rounded,
      streamUrl: source?.streamUrl,
      localFilePath: providerType == MusicProviderType.local
          ? source?.providerTrackId
          : null,
      youtubeVideoId: providerType == MusicProviderType.youtube
          ? source?.providerTrackId
          : null,
      externalUrl: source?.externalUrl,
      licenseName: source?.licenseName,
      attributionText: source?.attributionText,
      genres: track.genres,
      language: track.language,
      country: track.country,
      supportsBackgroundPlayback: source?.supportsBackgroundPlayback ?? false,
      isPreviewClip: source?.isPreviewClip ?? false,
    );
  }

  factory PlayableItem.fromStation(RadioStation station) {
    return PlayableItem(
      id: station.id,
      title: station.name,
      artist: [
        if (station.country != null) station.country!,
        if (station.codec != null) station.codec!,
        if (station.bitrateKbps != null) '${station.bitrateKbps} kbps',
      ].join(' · '),
      album: 'Internet Radio',
      artworkUrl: station.artworkUrl,
      providerType: MusicProviderType.radioBrowser,
      availability: station.isPlayable
          ? PlaybackAvailability.directAudio
          : PlaybackAvailability.unavailable,
      accentColor: MusicProviderType.radioBrowser.accentColor,
      fallbackIcon: Icons.radio_rounded,
      streamUrl: station.streamUrl,
      externalUrl: station.homepageUrl,
      genres: station.tags,
      language: station.language,
      country: station.country,
      supportsBackgroundPlayback: station.isPlayable,
      isLiveStream: true,
    );
  }

  factory PlayableItem.fromLocalRecord(LocalTrackRecord record) {
    return PlayableItem.fromTrack(record.toTrack());
  }

  factory PlayableItem.fromMockTrack(MockTrack mock) {
    final providerType = switch (mock.source) {
      MockSource.deezer => MusicProviderType.deezer,
      MockSource.audius => MusicProviderType.audius,
      MockSource.jamendo => MusicProviderType.jamendo,
      MockSource.radioBrowser => MusicProviderType.radioBrowser,
      MockSource.local => MusicProviderType.local,
      MockSource.youtube => MusicProviderType.youtube,
      MockSource.metadataOnly => MusicProviderType.musicBrainz,
    };

    final availability = switch (mock.source) {
      MockSource.deezer ||
      MockSource.audius ||
      MockSource.jamendo ||
      MockSource.radioBrowser ||
      MockSource.local => PlaybackAvailability.directAudio,
      MockSource.youtube => PlaybackAvailability.embeddedPlayer,
      MockSource.metadataOnly => PlaybackAvailability.metadataOnly,
    };

    return PlayableItem(
      id: mock.id,
      title: mock.title,
      artist: mock.artist,
      album: mock.album,
      duration: mock.duration == Duration.zero ? null : mock.duration,
      providerType: providerType,
      availability: availability,
      accentColor: mock.coverColor,
      fallbackIcon: mock.coverIcon,
      localFilePath: mock.localFilePath,
      genres: [mock.genre],
      language: mock.language,
      supportsBackgroundPlayback:
          availability == PlaybackAvailability.directAudio &&
          mock.source != MockSource.deezer,
      isLiveStream: mock.source == MockSource.radioBrowser,
      isPreviewClip: mock.source == MockSource.deezer,
    );
  }

  /// Converts this playable descriptor into a canonical [Track] so it can be
  /// persisted in SQLite (`tracks`, `track_sources`, `liked_tracks`,
  /// `playlist_tracks`, and `listening_history`).
  Track toTrack() {
    final providerTrackId = switch (providerType) {
      MusicProviderType.local => localFilePath ?? id,
      MusicProviderType.youtube => youtubeVideoId ?? id,
      MusicProviderType.radioBrowser => id.replaceFirst(RegExp(r'^rb_'), ''),
      _ => id,
    };

    return Track(
      id: id,
      title: title,
      artistName: artist,
      albumTitle: album,
      duration: duration,
      genres: genres,
      language: language,
      country: country,
      artworkUrl: artworkUrl,
      sources: [
        TrackSource(
          providerType: providerType,
          providerTrackId: providerTrackId,
          availability: availability,
          streamUrl: streamUrl,
          externalUrl: externalUrl,
          licenseName: licenseName,
          attributionText: attributionText,
          supportsBackgroundPlayback: supportsBackgroundPlayback,
          isPreviewClip: isPreviewClip,
        ),
      ],
    );
  }

  /// Converts a live radio item into a [RadioStation] if applicable.
  RadioStation? toRadioStation() {
    if (!isLiveStream && providerType != MusicProviderType.radioBrowser) {
      return null;
    }
    return RadioStation(
      id: id,
      stationUuid: id.replaceFirst(RegExp(r'^rb_'), ''),
      name: title,
      streamUrl: streamUrl ?? '',
      country: country,
      language: language,
      tags: genres,
      homepageUrl: externalUrl,
      artworkUrl: artworkUrl,
      isPlayable: isPlayable,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayableItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          artist == other.artist &&
          providerType == other.providerType &&
          availability == other.availability &&
          streamUrl == other.streamUrl &&
          localFilePath == other.localFilePath &&
          youtubeVideoId == other.youtubeVideoId;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artist,
    providerType,
    availability,
    streamUrl,
    localFilePath,
    youtubeVideoId,
  );
}

/// Complete immutable snapshot of player and queue state.
@immutable
class PlayerState {
  const PlayerState({
    this.queue = const [],
    this.currentIndex = -1,
    this.status = PlaybackStatus.idle,
    this.position = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 0.8,
    this.shuffleEnabled = false,
    this.repeatMode = MuseRepeatMode.off,
    this.infiniteQueueEnabled = false,
    this.isLoadingInfiniteQueue = false,
    this.externalSeekRevision = 0,
    this.likedIds = const {},
    this.errorMessage,
    this.activeBackend = ActivePlayerBackend.none,
  });

  final List<PlayableItem> queue;
  final int currentIndex;
  final PlaybackStatus status;
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final double volume;
  final bool shuffleEnabled;
  final MuseRepeatMode repeatMode;
  final bool infiniteQueueEnabled;
  final bool isLoadingInfiniteQueue;
  final int externalSeekRevision;
  final Set<String> likedIds;
  final String? errorMessage;
  final ActivePlayerBackend activeBackend;

  PlayableItem? get currentItem =>
      (currentIndex >= 0 && currentIndex < queue.length)
      ? queue[currentIndex]
      : null;

  bool get isPlaying => status == PlaybackStatus.playing;

  bool get isLoadingOrBuffering =>
      status == PlaybackStatus.loading || status == PlaybackStatus.buffering;

  bool get hasQueue => queue.isNotEmpty && currentItem != null;

  bool get hasNext =>
      queue.length > 1 &&
      (repeatMode == MuseRepeatMode.all ||
          shuffleEnabled ||
          currentIndex < queue.length - 1);

  bool get hasPrevious =>
      queue.length > 1 &&
      (repeatMode == MuseRepeatMode.all || currentIndex > 0);

  double get progress {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  bool isLiked(String id) => likedIds.contains(id);

  PlayerState copyWith({
    List<PlayableItem>? queue,
    int? currentIndex,
    PlaybackStatus? status,
    Duration? position,
    Duration? bufferedPosition,
    Duration? duration,
    double? volume,
    bool? shuffleEnabled,
    MuseRepeatMode? repeatMode,
    bool? infiniteQueueEnabled,
    bool? isLoadingInfiniteQueue,
    int? externalSeekRevision,
    Set<String>? likedIds,
    String? errorMessage,
    bool clearError = false,
    ActivePlayerBackend? activeBackend,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      status: status ?? this.status,
      position: position ?? this.position,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      infiniteQueueEnabled: infiniteQueueEnabled ?? this.infiniteQueueEnabled,
      isLoadingInfiniteQueue:
          isLoadingInfiniteQueue ?? this.isLoadingInfiniteQueue,
      externalSeekRevision: externalSeekRevision ?? this.externalSeekRevision,
      likedIds: likedIds ?? this.likedIds,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      activeBackend: activeBackend ?? this.activeBackend,
    );
  }
}

/// Song-centric UI helpers for [PlayableItem].
extension PlayableItemUiX on PlayableItem {
  /// Clean pill label without surfacing platform or "Preview" clutter.
  String get uiBadgeLabel {
    if (isLiveStream) return 'Live Radio';
    if (providerType == MusicProviderType.local) return 'Local';
    if (providerType == MusicProviderType.radioBrowser) return 'Radio';
    // Never show "Song" or "Preview" pills in UI.
    return '';
  }

  /// Whether to show the source badge at all.
  bool get showBadge => uiBadgeLabel.isNotEmpty;

  /// Header subtitle for Now Playing (album name when known, else concise context).
  String get nowPlayingSubtitle {
    final trimmedAlbum = album?.trim() ?? '';
    if (trimmedAlbum.isNotEmpty) return trimmedAlbum;
    if (isLiveStream) return 'Live Radio';
    if (providerType == MusicProviderType.local) return 'Offline Audio';
    return '';
  }
}

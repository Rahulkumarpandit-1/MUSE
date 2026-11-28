import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';

/// Supported music and metadata providers in MUSE.
enum MusicProviderType {
  itunes(id: 'itunes', displayName: 'iTunes', accentColor: Color(0xFFFA586A)),
  deezer(id: 'deezer', displayName: 'Deezer', accentColor: Color(0xFF4CA8E0)),
  audius(id: 'audius', displayName: 'Audius', accentColor: Color(0xFFAF6CF5)),
  jamendo(
    id: 'jamendo',
    displayName: 'Jamendo',
    accentColor: MuseColors.secondary,
  ),
  radioBrowser(
    id: 'radio_browser',
    displayName: 'Radio Browser',
    accentColor: Color(0xFF6B9AE8),
  ),
  local(id: 'local', displayName: 'Local', accentColor: MuseColors.primary),
  youtube(
    id: 'youtube',
    displayName: 'YouTube',
    accentColor: Color(0xFFE86B6B),
  ),
  musicBrainz(
    id: 'musicbrainz',
    displayName: 'MusicBrainz',
    accentColor: MuseColors.tertiary,
  );

  const MusicProviderType({
    required this.id,
    required this.displayName,
    required this.accentColor,
  });

  final String id;
  final String displayName;
  final Color accentColor;

  static MusicProviderType fromId(String id) {
    return MusicProviderType.values.firstWhere(
      (e) => e.id == id,
      orElse: () => MusicProviderType.musicBrainz,
    );
  }
}

/// Describes how (and whether) an item can be played while respecting provider
/// policies and copyright constraints.
enum PlaybackAvailability {
  /// Direct audio stream or local file playable via `just_audio`.
  directAudio(label: 'Playable'),

  /// Official embedded player only (e.g. YouTube IFrame Player).
  embeddedPlayer(label: 'Full Song'),

  /// Rich metadata only (e.g. MusicBrainz release) — no playback stream.
  metadataOnly(label: 'Metadata Only'),

  /// Stream temporarily offline or format unsupported.
  unavailable(label: 'Unavailable');

  const PlaybackAvailability({required this.label});

  final String label;

  bool get isPlayable =>
      this == PlaybackAvailability.directAudio ||
      this == PlaybackAvailability.embeddedPlayer;

  static PlaybackAvailability fromName(String name) {
    return PlaybackAvailability.values.firstWhere(
      (e) => e.name == name,
      orElse: () => PlaybackAvailability.metadataOnly,
    );
  }
}

/// Provider-specific source record linked to a canonical [Track].
///
/// Mirrors the normalized `track_sources` table so a single song can hold
/// metadata from MusicBrainz alongside playable sources without duplicating
/// records.
@immutable
class TrackSource {
  const TrackSource({
    required this.providerType,
    required this.providerTrackId,
    required this.availability,
    this.streamUrl,
    this.externalUrl,
    this.licenseName,
    this.attributionText,
    this.bitrateKbps,
    this.supportsBackgroundPlayback = false,
    this.isPreviewClip = false,
  });

  final MusicProviderType providerType;
  final String providerTrackId;
  final PlaybackAvailability availability;
  final String? streamUrl;
  final String? externalUrl;
  final String? licenseName;
  final String? attributionText;
  final int? bitrateKbps;

  /// Explicitly indicates whether Android/desktop background audio is allowed
  /// and supported for this source (always false for embedded players and
  /// metadata-only records).
  final bool supportsBackgroundPlayback;

  /// True for official 30-second catalog previews (e.g. Deezer public search)
  /// so MUSE labels them transparently and prefers full-length tracks first.
  final bool isPreviewClip;

  bool get isPlayable => availability.isPlayable;

  String get sourceKey => '${providerType.id}:$providerTrackId';

  TrackSource copyWith({
    MusicProviderType? providerType,
    String? providerTrackId,
    PlaybackAvailability? availability,
    String? streamUrl,
    String? externalUrl,
    String? licenseName,
    String? attributionText,
    int? bitrateKbps,
    bool? supportsBackgroundPlayback,
    bool? isPreviewClip,
  }) {
    return TrackSource(
      providerType: providerType ?? this.providerType,
      providerTrackId: providerTrackId ?? this.providerTrackId,
      availability: availability ?? this.availability,
      streamUrl: streamUrl ?? this.streamUrl,
      externalUrl: externalUrl ?? this.externalUrl,
      licenseName: licenseName ?? this.licenseName,
      attributionText: attributionText ?? this.attributionText,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      supportsBackgroundPlayback:
          supportsBackgroundPlayback ?? this.supportsBackgroundPlayback,
      isPreviewClip: isPreviewClip ?? this.isPreviewClip,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackSource &&
          runtimeType == other.runtimeType &&
          providerType == other.providerType &&
          providerTrackId == other.providerTrackId &&
          availability == other.availability &&
          streamUrl == other.streamUrl &&
          externalUrl == other.externalUrl &&
          licenseName == other.licenseName &&
          attributionText == other.attributionText &&
          bitrateKbps == other.bitrateKbps &&
          supportsBackgroundPlayback == other.supportsBackgroundPlayback &&
          isPreviewClip == other.isPreviewClip;

  @override
  int get hashCode => Object.hash(
    providerType,
    providerTrackId,
    availability,
    streamUrl,
    externalUrl,
    licenseName,
    attributionText,
    bitrateKbps,
    supportsBackgroundPlayback,
    isPreviewClip,
  );
}

/// Song-centric UI labels for [MusicProviderType] so track cards, mini-player,
/// and Now Playing present clean music vocabulary without platform clutter.
extension MusicProviderUiX on MusicProviderType {
  String get uiLabel => switch (this) {
    MusicProviderType.youtube => 'Song',
    MusicProviderType.radioBrowser => 'Radio',
    MusicProviderType.local => 'Local',
    _ => displayName,
  };

  IconData get uiIcon => switch (this) {
    MusicProviderType.youtube => Icons.music_note_rounded,
    MusicProviderType.radioBrowser => Icons.radio_rounded,
    MusicProviderType.local => Icons.folder_rounded,
    _ => Icons.music_note_rounded,
  };
}

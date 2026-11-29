import 'dart:math' as math;

import '../../../core/theme/muse_colors.dart';
import '../../../data/models/track.dart';
import '../../library/domain/library_models.dart';
import '../domain/recommendation_models.dart';
import 'package:flutter/material.dart';

/// Pure local content-based scoring engine for MUSE (Phase 8).
///
/// Computes personalized track rankings, mix playlists, and explainable reason
/// labels at zero API or cloud cost using SQLite library signals and search
/// history.
class LocalRecommendationEngine {
  const LocalRecommendationEngine();

  /// Builds a normalized [UserTasteProfile] from SQLite likes, follows, saved
  /// albums/stations, playback history (completions & skips), and searches.
  UserTasteProfile buildProfile({
    required LibrarySnapshot library,
    List<String> searchHistory = const [],
    int feedResetEpochMs = 0,
    DateTime? now,
  }) {
    final referenceTime = now ?? DateTime.now();
    final artistWeights = <String, double>{};
    final artistDisplayNames = <String, String>{};
    final genreWeights = <String, double>{};
    final genreDisplayNames = <String, String>{};
    final languageWeights = <String, double>{};
    final countryWeights = <String, double>{};
    final skippedIds = <String>{};
    final recentAges = <String, double>{};
    var signalCount = 0;

    void addArtist(String rawName, double delta) {
      final clean = rawName.trim();
      final key = clean.toLowerCase();
      if (clean.isEmpty ||
          key == 'unknown artist' ||
          key == 'live radio stream') {
        return;
      }
      artistDisplayNames.putIfAbsent(key, () => clean);
      artistWeights[key] = (artistWeights[key] ?? 0) + delta;
    }

    void addGenre(String rawGenre, double delta) {
      final clean = rawGenre.trim();
      final key = clean.toLowerCase();
      if (clean.isEmpty) return;
      genreDisplayNames.putIfAbsent(key, () => clean);
      genreWeights[key] = (genreWeights[key] ?? 0) + delta;
    }

    void addLanguage(String? rawLang, double delta) {
      final clean = rawLang?.trim().toLowerCase() ?? '';
      if (clean.isEmpty) return;
      languageWeights[clean] = (languageWeights[clean] ?? 0) + delta;
    }

    void addCountry(String? rawCountry, double delta) {
      final clean = rawCountry?.trim().toLowerCase() ?? '';
      if (clean.isEmpty) return;
      countryWeights[clean] = (countryWeights[clean] ?? 0) + delta;
    }

    // 1. Liked tracks (strong positive signal)
    for (final liked in library.likedTracks) {
      signalCount++;
      addArtist(liked.track.artistName, 3.0);
      for (final g in liked.track.genres) {
        addGenre(g, 2.2);
      }
      addLanguage(liked.track.language, 1.2);
      addCountry(liked.track.country, 0.8);
    }

    // 2. Followed artists (strongest artist preference)
    for (final followed in library.followedArtists) {
      signalCount++;
      addArtist(followed.artist.name, 4.0);
      for (final g in followed.artist.genres) {
        addGenre(g, 2.4);
      }
      addCountry(followed.artist.country, 1.0);
    }

    // 3. Saved albums
    for (final saved in library.savedAlbums) {
      signalCount++;
      addArtist(saved.album.artistName, 2.5);
      for (final g in saved.album.genres) {
        addGenre(g, 1.8);
      }
    }

    // 4. Saved radio stations
    for (final station in library.savedStations) {
      signalCount++;
      for (final tag in station.station.tags) {
        addGenre(tag, 1.4);
      }
      addLanguage(station.station.language, 1.0);
      addCountry(station.station.country, 0.8);
    }

    // 5. Listening history (time-decayed completion + habit frequency bonus vs skip penalties)
    final filteredHistory = feedResetEpochMs > 0
        ? library.history
              .where(
                (entry) =>
                    entry.playedAt.millisecondsSinceEpoch >= feedResetEpochMs,
              )
              .toList()
        : library.history;

    final artistPlayCounts = <String, int>{};
    for (final entry in filteredHistory) {
      if (!entry.skipped) {
        final k = entry.track.artistName.trim().toLowerCase();
        if (k.isNotEmpty) {
          artistPlayCounts[k] = (artistPlayCounts[k] ?? 0) + 1;
        }
      }
    }

    for (final entry in filteredHistory) {
      signalCount++;
      final hoursAgo =
          math
              .max(0, referenceTime.difference(entry.playedAt).inMinutes)
              .toDouble() /
          60.0;
      final recencyFactor = 1.0 / (1.0 + (hoursAgo / 72.0));

      final prevAge = recentAges[entry.track.id];
      if (prevAge == null || hoursAgo < prevAge) {
        recentAges[entry.track.id] = hoursAgo;
      }

      if (entry.skipped) {
        skippedIds.add(entry.track.id);
        addArtist(entry.track.artistName, -0.6 * recencyFactor);
        for (final g in entry.track.genres) {
          addGenre(g, -0.3 * recencyFactor);
        }
      } else {
        final k = entry.track.artistName.trim().toLowerCase();
        final repeatBonus = ((artistPlayCounts[k] ?? 1) - 1).clamp(0, 4) * 0.35;
        final playWeight =
            (entry.completed
                ? 2.2
                : (entry.durationListenedMs >= 15000 ? 1.4 : 0.9)) +
            repeatBonus;
        addArtist(entry.track.artistName, playWeight * recencyFactor);
        for (final g in entry.track.genres) {
          addGenre(g, (playWeight * 0.85) * recencyFactor);
        }
        final inferredLang = entry.track.language?.trim().isNotEmpty == true
            ? entry.track.language!
            : (_isHindiTrack(entry.track) ? 'hindi' : 'english');
        addLanguage(inferredLang, 1.1 * recencyFactor);
        addCountry(entry.track.country, 0.6 * recencyFactor);
      }
    }

    // Re-key positive maps with display casing for clean UI reasons.
    final prettyArtists = <String, double>{
      for (final e in artistWeights.entries)
        if (e.value > 0) (artistDisplayNames[e.key] ?? e.key): e.value,
    };
    final prettyGenres = <String, double>{
      for (final e in genreWeights.entries)
        if (e.value > 0) (genreDisplayNames[e.key] ?? e.key): e.value,
    };

    final cleanSearchTerms = searchHistory
        .map((s) => s.trim())
        .where((s) => s.length >= 2)
        .toList();
    signalCount += cleanSearchTerms.length;

    return UserTasteProfile(
      artistWeights: prettyArtists,
      genreWeights: prettyGenres,
      languageWeights: languageWeights,
      countryWeights: countryWeights,
      recentSearchTerms: cleanSearchTerms,
      likedTrackIds: library.likedTrackIds,
      skippedTrackIds: skippedIds,
      recentTrackPlayAgesHours: recentAges,
      totalSignals: signalCount,
    );
  }

  /// Scores and ranks [candidates] against [library] signals and generates
  /// locally tailored [RecommendationMix] playlists.
  RecommendationResult scoreCatalog({
    required LibrarySnapshot library,
    required List<Track> candidates,
    List<String> searchHistory = const [],
    String genreFilter = 'All',
    String preferredLanguage = 'english',
    int feedResetEpochMs = 0,
    DateTime? now,
  }) {
    final profile = buildProfile(
      library: library,
      searchHistory: searchHistory,
      feedResetEpochMs: feedResetEpochMs,
      now: now,
    );

    if (candidates.isEmpty) {
      return RecommendationResult(profile: profile);
    }

    final normalizedFilter = genreFilter.trim().toLowerCase();
    final filterActive =
        normalizedFilter.isNotEmpty &&
        normalizedFilter != 'all' &&
        normalizedFilter != 'global top';
    final prefLang = preferredLanguage.trim().toLowerCase();
    final hindiListeningWeight = profile.languageWeights['hindi'] ?? 0.0;
    final englishListeningWeight = profile.languageWeights['english'] ?? 0.0;
    final adaptedToHindi =
        prefLang == 'english' &&
        hindiListeningWeight >= 5.5 &&
        hindiListeningWeight > englishListeningWeight * 1.15;
    final adaptedToEnglish =
        prefLang == 'hindi' &&
        englishListeningWeight >= 5.5 &&
        englishListeningWeight > hindiListeningWeight * 1.15;

    // Deduplicate candidates while keeping strongest playable track objects.
    final deduped = <String, Track>{};
    for (final c in candidates) {
      final existing = deduped[c.canonicalKey];
      deduped[c.canonicalKey] = existing == null ? c : existing.mergeWith(c);
    }

    final artistLowerWeights = {
      for (final e in profile.artistWeights.entries)
        e.key.toLowerCase(): e.value,
    };
    final genreLowerWeights = {
      for (final e in profile.genreWeights.entries)
        e.key.toLowerCase(): e.value,
    };

    final scored = <RecommendedTrack>[];
    for (final track in deduped.values) {
      if (filterActive && !_matchesGenre(track, normalizedFilter)) {
        continue;
      }

      var score = 0.0;
      final reasons = <String>[];

      // Playability & artwork readiness
      if (track.isPlayable) {
        score += 2.0;
        if (track.primarySource?.isPreviewClip == false) {
          score += 0.6;
        }
      } else {
        score -= 100.0;
      }
      if ((track.artworkUrl ?? '').isNotEmpty) {
        score += 0.4;
      }

      // 1. Artist affinity
      final artistKey = track.artistName.trim().toLowerCase();
      final artistAffinity = artistLowerWeights[artistKey] ?? 0.0;
      if (artistAffinity > 0) {
        score += artistAffinity * 2.2;
        final isFollowed = library.followedArtists.any(
          (a) => a.artist.name.trim().toLowerCase() == artistKey,
        );
        reasons.add(
          isFollowed
              ? 'Because you follow ${track.artistName}'
              : 'Matches your ${track.artistName} plays',
        );
      }

      // 2. Genre overlap
      var bestGenreWeight = 0.0;
      String? bestGenreLabel;
      for (final g in track.genres) {
        final w = genreLowerWeights[g.trim().toLowerCase()] ?? 0.0;
        if (w > bestGenreWeight) {
          bestGenreWeight = w;
          bestGenreLabel = g;
        }
      }
      if (bestGenreWeight > 0 && bestGenreLabel != null) {
        score += bestGenreWeight * 1.6;
        reasons.add('Because you enjoy $bestGenreLabel');
      }

      // 3. Language & country match + preferred feed language weighting
      final lang = track.language?.trim().toLowerCase() ?? '';
      if (lang.isNotEmpty && (profile.languageWeights[lang] ?? 0) > 0) {
        score += (profile.languageWeights[lang]! * 0.8).clamp(0.2, 2.0);
      }
      final country = track.country?.trim().toLowerCase() ?? '';
      if (country.isNotEmpty && (profile.countryWeights[country] ?? 0) > 0) {
        score += (profile.countryWeights[country]! * 0.6).clamp(0.2, 1.5);
      }
      if (!filterActive) {
        final isHindi = _isHindiTrack(track);
        if (prefLang == 'english' && !adaptedToHindi) {
          score += isHindi ? -3.2 : 2.2;
        } else if (prefLang == 'hindi' && !adaptedToEnglish) {
          score += isHindi ? 2.4 : -2.2;
        }
      }

      // 4. Search term resonance
      for (final term in profile.recentSearchTerms.take(5)) {
        final lowerTerm = term.toLowerCase();
        if (track.title.toLowerCase().contains(lowerTerm) ||
            artistKey.contains(lowerTerm) ||
            track.genres.any((g) => g.toLowerCase().contains(lowerTerm))) {
          score += 1.4;
          reasons.add('Matches search "$term"');
          break;
        }
      }

      // 5. Liked / Freshness / Skip balance
      final ageHours = profile.recentTrackPlayAgesHours[track.id];
      if (profile.skippedTrackIds.contains(track.id)) {
        score -= 4.5;
      } else if (profile.likedTrackIds.contains(track.id)) {
        if (ageHours == null || ageHours > 12) {
          score += 1.2;
          reasons.add('Liked favorite');
        }
      }

      if (ageHours != null && ageHours < 2.0) {
        // Gentle recency cooldown so freshly played track rotates slightly down.
        score -= 1.0;
      }

      final primaryReason = reasons.isNotEmpty
          ? reasons.first
          : (track.genres.isNotEmpty
                ? 'Trending ${track.genres.first} pick'
                : 'Global chart pick');

      scored.add(
        RecommendedTrack(
          track: track,
          score: score,
          primaryReason: primaryReason,
          reasons: reasons,
        ),
      );
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    // Apply mild artist diversity re-ranking for top list so one singer doesn't
    // crowd out all recommendations.
    final diversified = <RecommendedTrack>[];
    final artistCounts = <String, int>{};
    final pool = List<RecommendedTrack>.from(scored);
    while (pool.isNotEmpty) {
      pool.sort((a, b) {
        final aCount =
            artistCounts[a.track.artistName.trim().toLowerCase()] ?? 0;
        final bCount =
            artistCounts[b.track.artistName.trim().toLowerCase()] ?? 0;
        final adjustedA = a.score - (aCount * 4.5);
        final adjustedB = b.score - (bCount * 4.5);
        return adjustedB.compareTo(adjustedA);
      });
      final next = pool.removeAt(0);
      final k = next.track.artistName.trim().toLowerCase();
      artistCounts[k] = (artistCounts[k] ?? 0) + 1;
      diversified.add(next);
    }

    final mixes = _buildMixes(profile: profile, ranked: diversified);

    return RecommendationResult(
      profile: profile,
      rankedTracks: diversified,
      mixes: mixes,
    );
  }

  List<RecommendationMix> _buildMixes({
    required UserTasteProfile profile,
    required List<RecommendedTrack> ranked,
  }) {
    final playable = ranked
        .where((r) => r.track.isPlayable)
        .map((r) => r.track)
        .toList();
    if (playable.isEmpty) return const [];

    final mixes = <RecommendationMix>[];

    // Mix 1: Top Personalized Mix ("For You")
    final topMixTracks = playable.take(8).toList();
    mixes.add(
      RecommendationMix(
        id: 'rec_for_you',
        title: profile.hasSignals ? 'Made For You' : 'Global Singer Mix',
        subtitle: profile.topArtists.isNotEmpty
            ? 'Inspired by ${profile.topArtists.take(2).join(', ')}'
            : 'Top mainstream English Pop & R&B',
        badgeLabel: profile.hasSignals ? 'FOR YOU' : 'CHARTS',
        accentColor: MuseColors.primary,
        icon: Icons.auto_awesome_rounded,
        tracks: topMixTracks,
        artworkUrl: _firstArtwork(topMixTracks),
      ),
    );

    // Mix 2: Electro & Dance Mix (always curated when Electronic/Dance tracks exist)
    final electroTracks = playable.where(_isElectroTrack).take(10).toList();
    if (electroTracks.isNotEmpty) {
      mixes.add(
        RecommendationMix(
          id: 'rec_electro',
          title: 'Electro & Synth Mix',
          subtitle: 'Electronic, dance & synth-pop energy',
          badgeLabel: 'ELECTRO',
          accentColor: const Color(0xFF7B5CFF),
          icon: Icons.bolt_rounded,
          tracks: electroTracks,
          artworkUrl: _firstArtwork(electroTracks),
        ),
      );
    }

    // Mix 3: Auto Lo-Fi & Chill Focus Playlist (continuously updated)
    final lofiTracks = playable.where(_isLofiTrack).take(12).toList();
    if (lofiTracks.isNotEmpty) {
      mixes.add(
        RecommendationMix(
          id: 'rec_lofi',
          title: 'Lo-Fi & Chill Focus',
          subtitle:
              'Auto-updated chill beats & mellow focus · ${lofiTracks.length} tracks',
          badgeLabel: 'LO-FI',
          accentColor: const Color(0xFF5BC5A7),
          icon: Icons.nightlight_round,
          tracks: lofiTracks,
          artworkUrl: _firstArtwork(lofiTracks),
        ),
      );
    }

    // Mix 4: Auto Heavy-Rotation Singer / Vibe Playlist (e.g. Alan Walker & Electro)
    if (profile.topArtists.isNotEmpty) {
      final favArtist = profile.topArtists.first;
      final favWeight = profile.artistWeights[favArtist] ?? 0;
      if (favWeight >= 1.5) {
        final favLower = favArtist.toLowerCase();
        final isElectroArtist = _isElectroArtist(favLower);
        final byArtist = playable
            .where((t) => t.artistName.toLowerCase().contains(favLower))
            .toList();
        final topGenreLower = profile.topGenres.isNotEmpty
            ? profile.topGenres.first.toLowerCase()
            : '';
        final similarFresh = playable
            .where(
              (t) =>
                  !t.artistName.toLowerCase().contains(favLower) &&
                  (isElectroArtist
                      ? _isElectroTrack(t)
                      : (topGenreLower.isEmpty ||
                            _matchesGenre(t, topGenreLower))),
            )
            .take(8)
            .toList();
        final combined = <Track>[...byArtist.take(8), ...similarFresh];
        if (combined.isNotEmpty) {
          final autoTitle = isElectroArtist
              ? '$favArtist & Electro Mix'
              : '$favArtist Heavy Rotation';
          mixes.add(
            RecommendationMix(
              id: 'rec_top_artist_auto',
              title: autoTitle,
              subtitle:
                  'Auto playlist · ${combined.length} tracks & keeps adding new matches',
              badgeLabel: 'AUTO MIX',
              accentColor: const Color(0xFFF29B6E),
              icon: Icons.queue_music_rounded,
              tracks: combined,
              artworkUrl: _firstArtwork(combined),
            ),
          );
        }
      }
    }

    // Mix 4: Top Genre Mix (when user has genre preference distinct from Electro)
    if (profile.topGenres.isNotEmpty) {
      final favGenre = profile.topGenres.first;
      final lowerFav = favGenre.toLowerCase();
      final isElectroGenre = _electroKeywords.any(lowerFav.contains);
      if (!isElectroGenre || electroTracks.isEmpty) {
        final genreTracks = playable
            .where((t) => _matchesGenre(t, lowerFav))
            .toList();
        if (genreTracks.isNotEmpty) {
          mixes.add(
            RecommendationMix(
              id: 'rec_genre_$lowerFav',
              title: 'Your $favGenre Mix',
              subtitle: '${genreTracks.length} track(s) matching $favGenre',
              badgeLabel: 'TASTE',
              accentColor: MuseColors.secondary,
              icon: Icons.headphones_rounded,
              tracks: genreTracks,
              artworkUrl: _firstArtwork(genreTracks),
            ),
          );
        }
      }
    }

    // Mix 4: Fresh Discoveries (playable tracks not in recent history)
    final unheard = playable
        .where(
          (t) =>
              !profile.recentTrackPlayAgesHours.containsKey(t.id) &&
              !profile.likedTrackIds.contains(t.id),
        )
        .toList();
    if (unheard.isNotEmpty) {
      mixes.add(
        RecommendationMix(
          id: 'rec_discover_fresh',
          title: 'New Song Discovery',
          subtitle: 'Fresh releases & singers to explore',
          badgeLabel: 'DISCOVER',
          accentColor: MuseColors.tertiary,
          icon: Icons.explore_rounded,
          tracks: unheard.take(10).toList(),
          artworkUrl: _firstArtwork(unheard),
        ),
      );
    }

    return mixes;
  }

  static const List<String> _electroKeywords = [
    'electronic',
    'electro',
    'edm',
    'dance',
    'synth',
    'house',
    'techno',
    'trance',
  ];

  bool _isElectroTrack(Track track) {
    for (final g in track.genres) {
      final lower = g.toLowerCase();
      if (_electroKeywords.any(lower.contains)) return true;
    }
    final titleLower = track.title.toLowerCase();
    final artistLower = track.artistName.toLowerCase();
    return _electroKeywords.any(titleLower.contains) ||
        _isElectroArtist(artistLower);
  }

  static const List<String> _electroArtistHints = [
    'alan walker',
    'martin garrix',
    'marshmello',
    'avicii',
    'calvin harris',
    'david guetta',
    'kygo',
    'zedd',
    'illenium',
    'chainsmokers',
    'swedish house mafia',
    'dj snake',
    'tiesto',
    'deadmau5',
    'k-391',
  ];

  bool _isElectroArtist(String artistLower) {
    return _electroArtistHints.any(artistLower.contains);
  }

  static const List<String> _lofiKeywords = [
    'lofi',
    'lo-fi',
    'chill',
    'study',
    'ambient',
    'downtempo',
    'bedroom pop',
    'chillhop',
    'sleep',
  ];

  bool _isLofiTrack(Track track) {
    for (final g in track.genres) {
      final lower = g.toLowerCase();
      if (_lofiKeywords.any(lower.contains)) return true;
    }
    final combined =
        '${track.title.toLowerCase()} ${track.artistName.toLowerCase()} ${track.albumTitle?.toLowerCase() ?? ''}';
    return _lofiKeywords.any(combined.contains);
  }

  static const List<String> _hindiSignals = [
    'hindi',
    'bollywood',
    'punjabi',
    'arijit',
    'pritam',
    'shreya ghoshal',
    'diljit',
    'karan aujla',
    'ap dhillon',
    'sidhu moose',
    'atif aslam',
    'jubin nautiyal',
    'vishal',
    'amit trivedi',
    'neha kakkar',
    'badshah',
    'shubh',
    't-series',
    'zee music',
    'saregama',
  ];

  static bool _isHindiTrack(Track track) {
    final lang = track.language?.trim().toLowerCase() ?? '';
    if (lang.contains('hindi') || lang.contains('punjabi') || lang == 'hi') {
      return true;
    }
    for (final g in track.genres) {
      final lower = g.toLowerCase();
      if (lower.contains('bollywood') ||
          lower.contains('hindi') ||
          lower.contains('punjabi')) {
        return true;
      }
    }
    final text =
        '${track.artistName.toLowerCase()} ${track.title.toLowerCase()} ${track.albumTitle?.toLowerCase() ?? ''}';
    return _hindiSignals.any(text.contains);
  }

  String? _firstArtwork(List<Track> tracks) {
    for (final t in tracks) {
      if (t.artworkUrl != null && t.artworkUrl!.isNotEmpty) {
        return t.artworkUrl;
      }
    }
    return null;
  }

  bool _matchesGenre(Track track, String lowerGenre) {
    if (lowerGenre == 'electro' || lowerGenre == 'electronic') {
      return _isElectroTrack(track);
    }
    if (track.language != null &&
        track.language!.trim().toLowerCase().contains(lowerGenre)) {
      return true;
    }
    return track.genres.any((g) => g.trim().toLowerCase().contains(lowerGenre));
  }
}

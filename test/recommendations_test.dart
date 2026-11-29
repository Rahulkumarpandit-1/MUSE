import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/features/home/presentation/home_controller.dart';
import 'package:muse/features/home/presentation/home_providers.dart';
import 'package:muse/features/library/domain/library_models.dart';
import 'package:muse/features/library/presentation/library_controller.dart';
import 'package:muse/features/recommendations/recommendations.dart';

Track _makeTrack({
  required String id,
  required String title,
  required String artist,
  List<String> genres = const ['Pop'],
  String? language = 'English',
  String? country = 'USA',
  bool playable = true,
  bool preview = true,
  String? artworkUrl = 'https://img.example/art.jpg',
}) {
  return Track(
    id: id,
    title: title,
    artistName: artist,
    genres: genres,
    language: language,
    country: country,
    artworkUrl: artworkUrl,
    sources: [
      TrackSource(
        providerType: playable
            ? (preview ? MusicProviderType.itunes : MusicProviderType.youtube)
            : MusicProviderType.musicBrainz,
        providerTrackId: id,
        availability: playable
            ? (preview
                  ? PlaybackAvailability.directAudio
                  : PlaybackAvailability.embeddedPlayer)
            : PlaybackAvailability.metadataOnly,
        streamUrl: playable && preview ? 'https://cdn.example/$id.m4a' : null,
        isPreviewClip: playable && preview,
      ),
    ],
  );
}

void main() {
  group('LocalRecommendationEngine', () {
    const engine = LocalRecommendationEngine();

    test(
      'builds weighted taste profile from likes, follows, history, and search while penalizing skips',
      () {
        final now = DateTime(2026, 11, 28, 12, 0);
        final likedTrack = _makeTrack(
          id: 't_like',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          genres: const ['Pop', 'Synth-Pop'],
        );
        final completedTrack = _makeTrack(
          id: 't_done',
          title: 'Snooze',
          artist: 'SZA',
          genres: const ['R&B'],
        );
        final skippedTrack = _makeTrack(
          id: 't_skip',
          title: 'Noise Track',
          artist: 'Skipped Singer',
          genres: const ['Hard Rock'],
        );

        final snapshot = LibrarySnapshot(
          likedTracks: [LikedTrackEntry(track: likedTrack, likedAt: now)],
          followedArtists: [
            FollowedArtistEntry(
              artist: const Artist(
                id: 'art_sza',
                name: 'SZA',
                providerType: MusicProviderType.itunes,
                providerArtistId: 'sza',
                genres: ['R&B'],
                country: 'USA',
              ),
              followedAt: now,
            ),
          ],
          history: [
            ListeningHistoryEntry(
              id: 1,
              track: completedTrack,
              playedAt: now.subtract(const Duration(hours: 6)),
              durationListenedMs: 180000,
              completed: true,
              sourceProvider: MusicProviderType.itunes,
            ),
            ListeningHistoryEntry(
              id: 2,
              track: skippedTrack,
              playedAt: now.subtract(const Duration(hours: 1)),
              durationListenedMs: 4000,
              skipped: true,
              sourceProvider: MusicProviderType.itunes,
            ),
          ],
        );

        final profile = engine.buildProfile(
          library: snapshot,
          searchHistory: const ['The Weeknd'],
          now: now,
        );

        expect(profile.hasSignals, isTrue);
        expect(profile.topArtists.first, 'SZA');
        expect(profile.topArtists, contains('The Weeknd'));
        expect(profile.artistWeights.containsKey('Skipped Singer'), isFalse);
        expect(profile.skippedTrackIds, contains('t_skip'));
        expect(profile.topGenres, containsAll(['R&B', 'Pop']));
      },
    );

    test(
      'ranks followed artist and preferred genre higher than skipped/unplayable tracks with reasons & mixes',
      () {
        final now = DateTime(2026, 11, 28, 12, 0);
        final snapshot = LibrarySnapshot(
          followedArtists: [
            FollowedArtistEntry(
              artist: const Artist(
                id: 'art_dua',
                name: 'Dua Lipa',
                providerType: MusicProviderType.itunes,
                providerArtistId: 'dua',
                genres: ['Pop'],
              ),
              followedAt: now,
            ),
          ],
          history: [
            ListeningHistoryEntry(
              id: 10,
              track: _makeTrack(
                id: 'c_skip',
                title: 'Skip Song',
                artist: 'Random Band',
                genres: const ['Metal'],
              ),
              playedAt: now.subtract(const Duration(minutes: 30)),
              skipped: true,
              sourceProvider: MusicProviderType.itunes,
            ),
          ],
        );

        final candidates = [
          _makeTrack(
            id: 'c_unplayable',
            title: 'Metadata Track',
            artist: 'Dua Lipa',
            genres: const ['Pop'],
            playable: false,
          ),
          _makeTrack(
            id: 'c_skip',
            title: 'Skip Song',
            artist: 'Random Band',
            genres: const ['Metal'],
          ),
          _makeTrack(
            id: 'c_other',
            title: 'Jazz Night',
            artist: 'Miles Trio',
            genres: const ['Jazz'],
          ),
          _makeTrack(
            id: 'c_dua',
            title: 'Houdini',
            artist: 'Dua Lipa',
            genres: const ['Pop'],
          ),
          _makeTrack(
            id: 'c_pop_alt',
            title: 'Espresso',
            artist: 'Sabrina Carpenter',
            genres: const ['Pop'],
          ),
        ];

        final result = engine.scoreCatalog(
          library: snapshot,
          candidates: candidates,
          searchHistory: const ['Sabrina'],
          now: now,
        );

        expect(result.rankedTracks.first.track.id, 'c_dua');
        expect(
          result.rankedTracks.first.primaryReason,
          'Because you follow Dua Lipa',
        );
        expect(result.rankedTracks[1].track.id, 'c_pop_alt');
        expect(result.rankedTracks.last.track.id, 'c_unplayable');
        expect(
          result.rankedTracks.indexWhere((r) => r.track.id == 'c_other') <
              result.rankedTracks.indexWhere((r) => r.track.id == 'c_skip'),
          isTrue,
        );

        // Curates Made For You, Your Taste Mix, and New Song Discovery mixes.
        expect(result.mixes.length, greaterThanOrEqualTo(2));
        expect(result.mixes.first.title, 'Made For You');
        expect(result.mixes.first.artworkUrl, 'https://img.example/art.jpg');
      },
    );

    test(
      'creates Electro & Synth Mix when electronic or dance tracks exist',
      () {
        final electroTrack = _makeTrack(
          id: 'e1',
          title: 'Midnight Lights',
          artist: 'Nova Pulse',
          genres: const ['Electronic', 'Electro'],
        );
        final popTrack = _makeTrack(
          id: 'p1',
          title: 'Pop Anthem',
          artist: 'Pop Singer',
          genres: const ['Pop'],
        );

        final result = engine.scoreCatalog(
          library: const LibrarySnapshot(),
          candidates: [popTrack, electroTrack],
        );

        final electroMix = result.mixes
            .where((m) => m.id == 'rec_electro')
            .firstOrNull;
        expect(electroMix, isNotNull);
        expect(electroMix!.title, 'Electro & Synth Mix');
        expect(electroMix.tracks.map((t) => t.id), ['e1']);
      },
    );

    test(
      'applies artist diversity penalty so one singer does not dominate top slots',
      () {
        final candidates = [
          _makeTrack(id: 'd1', title: 'Track 1', artist: 'The Weeknd'),
          _makeTrack(id: 'd2', title: 'Track 2', artist: 'The Weeknd'),
          _makeTrack(id: 'd3', title: 'Track 3', artist: 'The Weeknd'),
          _makeTrack(id: 's1', title: 'Hit Song', artist: 'Sabrina Carpenter'),
        ];
        final snapshot = LibrarySnapshot(
          likedTracks: [
            LikedTrackEntry(track: candidates.first, likedAt: DateTime.now()),
          ],
        );

        final result = engine.scoreCatalog(
          library: snapshot,
          candidates: candidates,
        );

        // First slot goes to The Weeknd, but Sabrina breaks into top 3 via diversity.
        final topThreeArtists = result.rankedTracks
            .take(3)
            .map((r) => r.track.artistName)
            .toSet();
        expect(topThreeArtists.length, 2);
      },
    );

    test(
      'auto-creates heavy-rotation singer playlist and expands it with matching genre discoveries',
      () {
        final liked = _makeTrack(
          id: 'a1',
          title: 'Starboy',
          artist: 'The Weeknd',
          genres: const ['R&B'],
        );
        final otherBySame = _makeTrack(
          id: 'a2',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          genres: const ['R&B'],
        );
        final freshDiscovery = _makeTrack(
          id: 'f1',
          title: 'Snooze',
          artist: 'SZA',
          genres: const ['R&B'],
        );

        final snapshot = LibrarySnapshot(
          likedTracks: [LikedTrackEntry(track: liked, likedAt: DateTime.now())],
        );

        final result = engine.scoreCatalog(
          library: snapshot,
          candidates: [liked, otherBySame, freshDiscovery],
        );

        final autoMix = result.mixes
            .where((m) => m.id == 'rec_top_artist_auto')
            .firstOrNull;
        expect(autoMix, isNotNull);
        expect(autoMix!.title, 'The Weeknd Heavy Rotation');
        expect(
          autoMix.tracks.map((t) => t.id),
          containsAll(['a1', 'a2', 'f1']),
        );
      },
    );

    test(
      'auto-creates Alan Walker & Electro Mix plus Lo-Fi & Chill Focus playlist',
      () {
        final faded = _makeTrack(
          id: 'aw1',
          title: 'Faded',
          artist: 'Alan Walker',
          genres: const ['Electronic', 'Electro'],
        );
        final electroDiscovery = _makeTrack(
          id: 'el2',
          title: 'High On Life',
          artist: 'Martin Garrix',
          genres: const ['EDM'],
        );
        final lofiBeat = _makeTrack(
          id: 'lf1',
          title: 'Rainy Study Beats',
          artist: 'Chillhop Music',
          genres: const ['Lo-Fi', 'Chill'],
        );

        final snapshot = LibrarySnapshot(
          history: [
            ListeningHistoryEntry(
              id: 1,
              track: faded,
              playedAt: DateTime.now(),
              durationListenedMs: 180000,
              completed: true,
              sourceProvider: MusicProviderType.youtube,
            ),
          ],
        );

        final result = engine.scoreCatalog(
          library: snapshot,
          candidates: [faded, electroDiscovery, lofiBeat],
        );

        final alanMix = result.mixes
            .where((m) => m.id == 'rec_top_artist_auto')
            .firstOrNull;
        expect(alanMix, isNotNull);
        expect(alanMix!.title, 'Alan Walker & Electro Mix');
        expect(alanMix.tracks.map((t) => t.id), containsAll(['aw1', 'el2']));

        final lofiMix = result.mixes
            .where((m) => m.id == 'rec_lofi')
            .firstOrNull;
        expect(lofiMix, isNotNull);
        expect(lofiMix!.title, 'Lo-Fi & Chill Focus');
        expect(lofiMix.tracks.map((t) => t.id), ['lf1']);
      },
    );

    test(
      'prioritizes preferredLanguage and resets historical drift via feedResetEpochMs',
      () {
        final now = DateTime.now();
        final engSong = _makeTrack(
          id: 'en1',
          title: 'Blinding Lights',
          artist: 'The Weeknd',
          genres: const ['Pop'],
          language: 'English',
        );
        final hindiSong = _makeTrack(
          id: 'hi1',
          title: 'Kesariya',
          artist: 'Arijit Singh',
          genres: const ['Bollywood'],
          language: 'Hindi',
        );

        final driftedLibrary = LibrarySnapshot(
          history: [
            for (int i = 0; i < 4; i++)
              ListeningHistoryEntry(
                id: i + 1,
                track: hindiSong,
                playedAt: now.subtract(Duration(minutes: 10 + i)),
                durationListenedMs: 200000,
                completed: true,
                sourceProvider: MusicProviderType.youtube,
              ),
          ],
        );

        // Before reset: heavy recent Hindi history shifts feed organically.
        final adapted = engine.scoreCatalog(
          library: driftedLibrary,
          candidates: [engSong, hindiSong],
          preferredLanguage: 'english',
          now: now,
        );
        expect(adapted.rankedTracks.first.track.id, 'hi1');

        // After reset epoch: old Hindi history is ignored -> clean English feed.
        final restored = engine.scoreCatalog(
          library: driftedLibrary,
          candidates: [engSong, hindiSong],
          preferredLanguage: 'english',
          feedResetEpochMs: now.millisecondsSinceEpoch,
          now: now,
        );
        expect(restored.rankedTracks.first.track.id, 'en1');
      },
    );
  });

  group('recommendationsProvider integration', () {
    test(
      'reacts to library likes, home live tracks, and genre filter',
      () async {
        final trackPop = _makeTrack(
          id: 'p1',
          title: 'Levitating',
          artist: 'Dua Lipa',
          genres: const ['Pop'],
        );
        final trackRnb = _makeTrack(
          id: 'r1',
          title: 'Kill Bill',
          artist: 'SZA',
          genres: const ['R&B'],
        );

        final container = ProviderContainer(
          overrides: [
            homeAutoLoadProvider.overrideWithValue(false),
            homeDiscoveryProvider.overrideWith(
              () => _FixedHomeController(
                HomeDiscoveryState(liveTracks: [trackPop, trackRnb]),
              ),
            ),
            libraryControllerProvider.overrideWith(
              () => _FixedLibraryController(
                LibrarySnapshot(
                  likedTracks: [
                    LikedTrackEntry(track: trackRnb, likedAt: DateTime.now()),
                  ],
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(libraryControllerProvider.future);
        var rec = container.read(recommendationsProvider);
        expect(rec.rankedTracks.first.track.id, 'r1');

        container.read(homeFilterProvider.notifier).select('Pop');
        rec = container.read(recommendationsProvider);
        expect(rec.rankedTracks.length, 1);
        expect(rec.rankedTracks.first.track.id, 'p1');
      },
    );
  });
}

class _FixedHomeController extends HomeDiscoveryController {
  _FixedHomeController(this.initial);

  final HomeDiscoveryState initial;

  @override
  HomeDiscoveryState build() => initial;
}

class _FixedLibraryController extends LibraryController {
  _FixedLibraryController(this.initial);

  final LibrarySnapshot initial;

  @override
  Future<LibrarySnapshot> build() async => initial;
}

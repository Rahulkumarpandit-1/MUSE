import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:muse/core/storage/muse_database.dart';
import 'package:muse/core/theme/theme.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/features/library/data/library_repository.dart';
import 'package:muse/features/library/presentation/library_collections_screens.dart';
import 'package:muse/features/library/presentation/library_controller.dart';
import 'package:muse/features/library/presentation/library_screen.dart';
import 'package:muse/features/player/data/audio_engine.dart';
import 'package:muse/features/player/domain/playback_models.dart';
import 'package:muse/features/player/presentation/player_controller.dart';
import 'package:muse/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:muse/features/playlists/presentation/playlist_dialogs.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _sampleTrack(String id, String title, {String? artworkUrl}) {
  return Track(
    id: id,
    title: title,
    artistName: 'Artist $id',
    albumTitle: 'Album $id',
    duration: const Duration(minutes: 3, seconds: 15),
    genres: const ['Electronic', 'Ambient'],
    language: 'English',
    artworkUrl: artworkUrl,
    sources: [
      TrackSource(
        providerType: MusicProviderType.jamendo,
        providerTrackId: 'jam_$id',
        availability: PlaybackAvailability.directAudio,
        streamUrl: 'https://example.com/$id.mp3',
        supportsBackgroundPlayback: true,
      ),
    ],
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LibraryRepository (normalized SQLite)', () {
    test(
      'persists liked tracks, saved albums, followed artists, and saved stations without cascade loss on upsert',
      () async {
        final db = await MuseDatabase.openInMemory();
        final repo = LibraryRepository(database: db);
        addTearDown(repo.dispose);
        addTearDown(db.close);

        final track = _sampleTrack('t1', 'Midnight Horizon');
        expect(await repo.toggleLikeTrack(track), isTrue);

        // Record history & re-upsert track with richer metadata (artworkUrl).
        // Must NOT trigger ON DELETE CASCADE on liked_tracks or listening_history.
        final enriched = _sampleTrack(
          't1',
          'Midnight Horizon',
          artworkUrl: 'https://example.com/art.jpg',
        );
        final historyId = await repo.recordListeningEvent(
          track: enriched,
          sourceProvider: MusicProviderType.jamendo,
        );
        await repo.updateListeningOutcome(
          historyId: historyId,
          durationListenedMs: 120000,
          completed: true,
        );

        final liked = await repo.loadLikedTracks();
        expect(liked.length, 1);
        expect(liked.first.track.artworkUrl, 'https://example.com/art.jpg');

        final history = await repo.loadListeningHistory();
        expect(history.length, 1);
        expect(history.first.completed, isTrue);
        expect(history.first.durationListenedMs, 120000);

        // Save album & toggle back off
        const album = Album(
          id: 'alb_1',
          title: 'Nordic Skies',
          artistName: 'Hanna Solberg',
          providerType: MusicProviderType.musicBrainz,
          providerAlbumId: 'mb_alb_1',
          releaseYear: 2024,
        );
        expect(await repo.toggleSaveAlbum(album), isTrue);
        expect((await repo.loadSavedAlbums()).length, 1);
        expect(await repo.toggleSaveAlbum(album), isFalse);
        expect((await repo.loadSavedAlbums()), isEmpty);

        // Follow artist
        const artist = Artist(
          id: 'art_1',
          name: 'Kaito Takahashi',
          providerType: MusicProviderType.jamendo,
          providerArtistId: 'j_art_1',
          genres: ['Electronic'],
          country: 'Japan',
        );
        expect(await repo.toggleFollowArtist(artist), isTrue);
        final followed = await repo.loadFollowedArtists();
        expect(followed.map((e) => e.artist.name), ['Kaito Takahashi']);

        // Save radio station
        const station = RadioStation(
          id: 'rb_1',
          stationUuid: 'uuid_fip',
          name: 'FIP Paris',
          streamUrl: 'https://example.com/fip.mp3',
          country: 'France',
          codec: 'MP3',
          bitrateKbps: 192,
        );
        expect(await repo.toggleSaveRadioStation(station), isTrue);
        final stations = await repo.loadSavedStations();
        expect(stations.map((e) => e.station.name), ['FIP Paris']);

        // Preferences
        await repo.setPreference('theme_density', 'comfortable');
        expect(await repo.getPreference('theme_density'), 'comfortable');
      },
    );

    test(
      'creates, renames, adds, reorders, removes, and deletes playlists cleanly',
      () async {
        final db = await MuseDatabase.openInMemory();
        final repo = LibraryRepository(database: db);
        addTearDown(repo.dispose);
        addTearDown(db.close);

        final playlist = await repo.createPlaylist(
          name: 'Late Night Coding',
          description: 'Focus beats',
        );
        await repo.renamePlaylist(
          playlistId: playlist.id,
          name: 'Deep Focus',
          description: 'Ambient & downtempo',
        );

        final t1 = _sampleTrack('t1', 'First');
        final t2 = _sampleTrack('t2', 'Second');
        final t3 = _sampleTrack('t3', 'Third');

        expect(
          await repo.addTrackToPlaylist(playlistId: playlist.id, track: t1),
          isTrue,
        );
        // Duplicate track in same playlist should return false and not duplicate.
        expect(
          await repo.addTrackToPlaylist(playlistId: playlist.id, track: t1),
          isFalse,
        );
        expect(
          await repo.addTrackToPlaylist(playlistId: playlist.id, track: t2),
          isTrue,
        );
        expect(
          await repo.addTrackToPlaylist(playlistId: playlist.id, track: t3),
          isTrue,
        );

        // Move index 0 -> index 2 (post-removal index per ReorderableListView.onReorderItem).
        await repo.reorderPlaylistTracks(
          playlistId: playlist.id,
          oldIndex: 0,
          newIndex: 2,
        );
        var detail = await repo.loadPlaylistDetail(playlist.id);
        expect(detail?.playlist.name, 'Deep Focus');
        expect(detail?.tracks.map((t) => t.id).toList(), ['t2', 't3', 't1']);

        await repo.removeTrackFromPlaylist(
          playlistId: playlist.id,
          trackId: 't3',
        );
        detail = await repo.loadPlaylistDetail(playlist.id);
        expect(detail?.tracks.map((t) => t.id).toList(), ['t2', 't1']);

        await repo.deletePlaylist(playlist.id);
        expect(await repo.loadPlaylists(), isEmpty);
        expect(await repo.loadPlaylistDetail(playlist.id), isNull);
      },
    );
  });

  group('LibraryController & PlayerNotifier integration', () {
    test(
      'syncs likes and logs listening history when playing tracks',
      () async {
        final db = await MuseDatabase.openInMemory();
        final repo = LibraryRepository(database: db);
        final engine = NoopAudioEngine();
        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(engine),
            libraryRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(db.close);

        await container.read(libraryControllerProvider.future);

        final track = _sampleTrack('trk_sync', 'Solar Drift');
        await container.read(playerProvider.notifier).toggleLikeTrack(track);
        expect(container.read(playerProvider).isLiked('trk_sync'), isTrue);

        await container
            .read(playerProvider.notifier)
            .playItem(PlayableItem.fromTrack(track));
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final snapshot = container.read(libraryControllerProvider).value!;
        expect(snapshot.isTrackLiked('trk_sync'), isTrue);
        expect(snapshot.history.any((h) => h.track.id == 'trk_sync'), isTrue);
      },
    );
  });

  group('Library, Playlist & Collection widgets', () {
    testWidgets(
      'LibraryScreen shows live SQLite counts, PlaylistDetailScreen plays, and AddToPlaylist sheet works',
      (tester) async {
        final db = await MuseDatabase.openInMemory();
        final repo = LibraryRepository(database: db);
        final track = _sampleTrack('ui_t1', 'Harbor Fog');
        await repo.toggleLikeTrack(track);
        final pl = await repo.createPlaylist(name: 'Harbor Mix');
        await repo.addTrackToPlaylist(playlistId: pl.id, track: track);

        final container = ProviderContainer(
          overrides: [
            audioEngineProvider.overrideWithValue(NoopAudioEngine()),
            libraryRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(db.close);

        await container.read(libraryControllerProvider.future);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: const LibraryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Your Library'), findsOneWidget);
        expect(
          find.text('1 saved track(s) · SQLite persisted'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Harbor Mix'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Harbor Mix'), findsOneWidget);

        // Open LikedTracksScreen and verify liked song row renders.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: const LikedTracksScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Harbor Fog'), findsOneWidget);

        // Open PlaylistDetailScreen and verify track + reorder handle render.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: PlaylistDetailScreen(playlistId: pl.id),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Harbor Mix'), findsNWidgets(2));
        expect(find.text('Harbor Fog'), findsOneWidget);

        // Test AddToPlaylist sheet adding another track.
        final extraTrack = _sampleTrack('ui_t2', 'Paper Lanterns');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: MuseTheme.dark,
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => showAddToPlaylistSheet(ctx, extraTrack),
                    child: const Text('Add Track'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Add Track'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Harbor Mix'));
        await tester.pumpAndSettle();

        final updatedDetail = await repo.loadPlaylistDetail(pl.id);
        expect(updatedDetail?.tracks.map((t) => t.id).toList(), [
          'ui_t1',
          'ui_t2',
        ]);
      },
    );
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse/core/storage/muse_database.dart';
import 'package:muse/core/theme/muse_theme.dart';
import 'package:muse/data/models/music_source.dart';
import 'package:muse/data/models/track.dart';
import 'package:muse/features/library/data/library_repository.dart';
import 'package:muse/features/settings/presentation/settings_screen.dart';
import 'package:muse/features/sync/data/library_serializer.dart';
import 'package:muse/features/sync/data/supabase_sync_service.dart';
import 'package:muse/features/sync/domain/sync_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('LibrarySerializer', () {
    test(
      'round-trips full library through export and import with playlists and likes',
      () async {
        final db1 = await MuseDatabase.openInMemory();
        final repo1 = LibraryRepository(database: db1);

        const track = Track(
          id: 'test-1',
          title: 'Test Song',
          artistName: 'Test Artist',
          genres: ['Pop', 'R&B'],
          sources: [
            TrackSource(
              providerType: MusicProviderType.itunes,
              providerTrackId: 'itunes-test-1',
              availability: PlaybackAvailability.directAudio,
              streamUrl: 'https://example.com/song.m4a',
            ),
          ],
        );

        await repo1.toggleLikeTrack(track);
        final playlist = await repo1.createPlaylist(name: 'My Playlist');
        await repo1.addTrackToPlaylist(playlistId: playlist.id, track: track);

        final exportData = await LibrarySerializer.exportDatabase(db1);

        expect(
          exportData['format_version'],
          LibrarySerializer.backupFormatVersion,
        );
        expect(exportData['tracks'], isA<List>());
        expect((exportData['tracks'] as List).length, 1);
        expect((exportData['liked_tracks'] as List).length, 1);
        expect((exportData['playlists'] as List).length, 1);
        expect((exportData['playlist_tracks'] as List).length, 1);

        final db2 = await MuseDatabase.openInMemory();
        final result = await LibrarySerializer.importDatabase(db2, exportData);
        expect(result.totalRows, greaterThan(0));

        final repo2 = LibraryRepository(database: db2);
        final snapshot = await repo2.loadSnapshot();
        expect(snapshot.likedTracks.length, 1);
        expect(snapshot.likedTracks.first.track.title, 'Test Song');
        expect(snapshot.likedTracks.first.track.genres, contains('Pop'));
        expect(snapshot.playlists.length, 1);
        expect(snapshot.playlists.first.name, 'My Playlist');
        expect(snapshot.playlists.first.trackCount, 1);

        await db1.close();
        await db2.close();
      },
    );

    test('handles empty database export gracefully', () async {
      final db = await MuseDatabase.openInMemory();
      final data = await LibrarySerializer.exportDatabase(db);

      expect(data['format_version'], LibrarySerializer.backupFormatVersion);
      expect(data['tracks'], isA<List>());
      expect((data['tracks'] as List), isEmpty);
      expect((data['liked_tracks'] as List), isEmpty);
      expect((data['playlists'] as List), isEmpty);

      await db.close();
    });

    test('rejects malformed import data without crashing', () async {
      final db = await MuseDatabase.openInMemory();
      final result = await LibrarySerializer.importDatabase(db, {
        'tracks': 'not a list',
        'liked_tracks': [
          {'invalid': true},
        ],
      });

      expect(result.totalRows, 0);
      await db.close();
    });
  });

  group('SyncState', () {
    test('copyWith preserves unchanged fields', () {
      const initial = SyncState(
        isAuthenticated: true,
        userId: 'user-1',
        email: 'test@test.com',
      );

      final updated = initial.copyWith(status: SyncStatus.syncing);
      expect(updated.status, SyncStatus.syncing);
      expect(updated.isAuthenticated, isTrue);
      expect(updated.userId, 'user-1');
      expect(updated.email, 'test@test.com');
    });

    test('defaults to idle, unauthenticated', () {
      const state = SyncState();
      expect(state.status, SyncStatus.idle);
      expect(state.isAuthenticated, isFalse);
      expect(state.userId, isNull);
      expect(state.email, isNull);
      expect(state.lastSyncAt, isNull);
      expect(state.errorMessage, isNull);
    });
  });

  group('SupabaseSyncService', () {
    test(
      'authenticates, uploads (POST then PATCH), downloads, and signs out',
      () async {
        final existingRows = <Map<String, dynamic>>[];

        final client = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/auth/v1/signup')) {
            return http.Response(
              jsonEncode({
                'access_token': 'tok-123',
                'refresh_token': 'ref-123',
                'user': {'id': 'user-uuid-1'},
              }),
              200,
            );
          }
          if (path.endsWith('/rest/v1/library_backups') &&
              request.method == 'GET') {
            return http.Response(jsonEncode(existingRows), 200);
          }
          if (path.endsWith('/rest/v1/library_backups') &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            existingRows.add({'id': 'row-1', ...body});
            return http.Response('', 201);
          }
          if (path.endsWith('/rest/v1/library_backups') &&
              request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            existingRows[0] = {'id': 'row-1', ...body};
            return http.Response('', 204);
          }
          return http.Response('Not found', 404);
        });

        final service = SupabaseSyncService(
          supabaseUrl: 'https://demo.supabase.co/',
          supabaseAnonKey: 'anon-key',
          client: client,
        );

        await service.signInAnonymously();
        expect(service.isAuthenticated, isTrue);
        expect(service.userId, 'user-uuid-1');

        await service.uploadBackup({'format_version': 1, 'tracks': []});
        await service.uploadBackup({
          'format_version': 1,
          'tracks': [
            {'id': 't1'},
          ],
        });

        final downloaded = await service.downloadLatestBackup();
        expect(downloaded, isNotNull);
        expect((downloaded!['tracks'] as List).length, 1);

        await service.signOut();
        expect(service.isAuthenticated, isFalse);
      },
    );

    test(
      'surfaces email confirmation notice when signup returns no token',
      () async {
        final client = MockClient((request) async {
          if (request.url.path.endsWith('/auth/v1/token')) {
            return http.Response('Invalid login', 400);
          }
          return http.Response(
            jsonEncode({
              'user': {'id': 'user-pending', 'email': 'a@b.com'},
            }),
            200,
          );
        });

        final service = SupabaseSyncService(
          supabaseUrl: 'https://demo.supabase.co',
          supabaseAnonKey: 'anon-key',
          client: client,
        );

        await expectLater(
          () => service.signInWithEmail('a@b.com', 'secret123'),
          throwsA(
            isA<SyncException>().having(
              (e) => e.message,
              'message',
              anyOf(
                contains('Confirm your email'),
                contains('confirm your account'),
              ),
            ),
          ),
        );
      },
    );
  });

  group('SettingsScreen Sync UI', () {
    testWidgets('shows Cloud Sync & Backup and opens dialog', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MuseTheme.dark,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Cloud Sync & Backup'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Cloud Sync & Backup'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Export Library Backup'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Export Library Backup'), findsOneWidget);
      expect(find.text('Import Library Backup'), findsOneWidget);
    });
  });
}

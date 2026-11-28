import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/features/downloads/downloads.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DownloadRepository', () {
    test(
      'downloads direct-audio tracks with progress, converts to local Track, and cleans up on remove',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'muse_downloads_test_',
        );
        addTearDown(() async {
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        });

        final fakeBytes = List<int>.generate(2048, (i) => i % 256);
        final mockClient = MockClient.streaming((request, bodyStream) async {
          return http.StreamedResponse(
            Stream.value(fakeBytes),
            200,
            contentLength: fakeBytes.length,
          );
        });

        final repo = DownloadRepository(
          httpClient: mockClient,
          directoryProvider: () async => tempDir,
        );

        const directTrack = Track(
          id: 'jam_dl_1',
          title: 'Neon Horizon',
          artistName: 'Kaito Mori',
          albumTitle: 'Night Signals',
          genres: ['Electronic'],
          duration: Duration(minutes: 3, seconds: 10),
          sources: [
            TrackSource(
              providerType: MusicProviderType.jamendo,
              providerTrackId: 'jam_1',
              availability: PlaybackAvailability.directAudio,
              streamUrl: 'https://cdn.example.com/neon_horizon.mp3',
              licenseName: 'CC BY-NC',
              supportsBackgroundPlayback: true,
            ),
          ],
        );

        final progressSteps = <double>[];
        final result = await repo.downloadTrack(
          directTrack,
          onProgress: progressSteps.add,
        );

        expect(result.status, DownloadOutcomeStatus.downloaded);
        expect(result.record, isNotNull);
        expect(result.record!.fileSizeBytes, fakeBytes.length);
        expect(File(result.record!.filePath).existsSync(), isTrue);
        expect(progressSteps.last, 1.0);

        final loaded = await repo.loadRecords();
        expect(loaded.length, 1);
        final offlineTrack = loaded.first.toTrack();
        expect(
          offlineTrack.primarySource?.providerType,
          MusicProviderType.local,
        );
        expect(
          offlineTrack.primarySource?.availability,
          PlaybackAvailability.directAudio,
        );
        expect(offlineTrack.primarySource?.supportsBackgroundPlayback, isTrue);

        // Removing download deletes file and metadata entry cleanly.
        final remaining = await repo.removeDownload(directTrack.id);
        expect(remaining, isEmpty);
        expect(File(result.record!.filePath).existsSync(), isFalse);
      },
    );

    test(
      'refuses unauthorized offline extraction of online-only embedded streams',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'muse_downloads_refuse_',
        );
        addTearDown(() async {
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        });

        final repo = DownloadRepository(
          httpClient: MockClient((_) async => http.Response('', 500)),
          directoryProvider: () async => tempDir,
        );

        const streamOnlyTrack = Track(
          id: 'yt_dl_1',
          title: 'Snooze',
          artistName: 'SZA',
          sources: [
            TrackSource(
              providerType: MusicProviderType.youtube,
              providerTrackId: 'vid_snooze',
              availability: PlaybackAvailability.embeddedPlayer,
              supportsBackgroundPlayback: false,
            ),
          ],
        );

        final res = await repo.downloadTrack(streamOnlyTrack);
        expect(res.status, DownloadOutcomeStatus.requiresDirectSource);
        expect(await repo.loadRecords(), isEmpty);
      },
    );
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse/core/errors/app_failure.dart';
import 'package:muse/core/network/muse_http_client.dart';
import 'package:muse/core/network/rate_limiter.dart';
import 'package:muse/core/storage/local_library_store.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/data/providers/jamendo_provider.dart';
import 'package:muse/data/providers/local_music_provider.dart';
import 'package:muse/data/providers/musicbrainz_provider.dart';
import 'package:muse/data/providers/radio_browser_provider.dart';
import 'package:muse/data/providers/youtube_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('MuseHttpClient', () {
    test(
      'deduplicates concurrent requests and caches JSON responses',
      () async {
        var callCount = 0;
        final mockClient = MockClient((request) async {
          callCount++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(jsonEncode({'ok': true}), 200);
        });

        final client = MuseHttpClient(client: mockClient);
        final uri = Uri.https('example.org', '/test');

        final results = await Future.wait([
          client.getJsonMap(
            uri,
            providerName: 'Test',
            cacheTtl: const Duration(minutes: 5),
          ),
          client.getJsonMap(
            uri,
            providerName: 'Test',
            cacheTtl: const Duration(minutes: 5),
          ),
        ]);

        expect(results[0]['ok'], isTrue);
        expect(results[1]['ok'], isTrue);
        expect(callCount, 1);

        // Cached read should not hit HTTP again.
        await client.getJsonMap(
          uri,
          providerName: 'Test',
          cacheTtl: const Duration(minutes: 5),
        );
        expect(callCount, 1);
        client.dispose();
      },
    );

    test(
      'maps invalid JSON and 429 rate limits to typed AppFailures',
      () async {
        final badJsonClient = MuseHttpClient(
          client: MockClient((_) async => http.Response('not-json', 200)),
        );
        await expectLater(
          badJsonClient.getJsonMap(
            Uri.https('example.org', '/bad'),
            providerName: 'BadAPI',
          ),
          throwsA(isA<ValidationFailure>()),
        );
        badJsonClient.dispose();

        final rateLimitedClient = MuseHttpClient(
          client: MockClient(
            (_) async => http.Response('', 429, headers: {'retry-after': '5'}),
          ),
        );
        await expectLater(
          rateLimitedClient.getJsonMap(
            Uri.https('example.org', '/limit'),
            providerName: 'LimitedAPI',
          ),
          throwsA(
            isA<RateLimitFailure>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 5),
            ),
          ),
        );
        rateLimitedClient.dispose();
      },
    );
  });

  group('RadioBrowserProvider', () {
    test('falls back across mirrors and flags invalid streams', () async {
      final hostsCalled = <String>[];
      final httpClient = MuseHttpClient(
        client: MockClient((request) async {
          hostsCalled.add(request.url.host);
          if (request.url.host == 'bad.mirror') {
            return http.Response('Server Error', 500);
          }
          return http.Response(
            jsonEncode([
              {
                'stationuuid': 'uuid-1',
                'name': 'FIP Jazz',
                'url_resolved': 'https://stream.example.com/fip.aac',
                'country': 'France',
                'countrycode': 'FR',
                'language': 'French',
                'tags': 'jazz,soul',
                'codec': 'AAC',
                'bitrate': 192,
                'votes': 1200,
                'lastcheckok': 1,
              },
              {
                'stationuuid': 'uuid-2',
                'name': 'Broken Station',
                'url_resolved': '',
                'url': 'not-a-valid-url',
                'lastcheckok': 0,
              },
            ]),
            200,
          );
        }),
      );

      final provider = RadioBrowserProvider(
        httpClient: httpClient,
        mirrorHosts: const ['bad.mirror', 'good.mirror'],
      );

      final outcome = await provider.search(
        const SearchQuery(text: 'Jazz', entityType: SearchEntityType.stations),
      );

      expect(hostsCalled, ['bad.mirror', 'good.mirror']);
      expect(outcome.stations.length, 2);
      expect(outcome.stations[0].isPlayable, isTrue);
      expect(outcome.stations[0].bitrateKbps, 192);
      expect(outcome.stations[1].isPlayable, isFalse);
      httpClient.dispose();
    });
  });

  group('MusicBrainzProvider', () {
    test('enforces rate limiter and emits metadataOnly tracks', () async {
      final timestamps = <DateTime>[];
      final httpClient = MuseHttpClient(
        client: MockClient((request) async {
          timestamps.add(DateTime.now());
          if (request.url.path.contains('/recording/')) {
            return http.Response(
              jsonEncode({
                'recordings': [
                  {
                    'id': 'mbid-rec-1',
                    'title': 'Blue In Green',
                    'length': 327000,
                    'artist-credit': [
                      {'name': 'Miles Davis'},
                    ],
                    'releases': [
                      {
                        'title': 'Kind of Blue',
                        'date': '1959-08-17',
                        'country': 'US',
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'artists': [], 'release-groups': []}),
            200,
          );
        }),
      );

      final provider = MusicBrainzProvider(
        httpClient: httpClient,
        rateLimiter: RateLimiter(minInterval: const Duration(milliseconds: 50)),
      );

      final outcome = await provider.search(
        const SearchQuery(text: 'Blue In Green'),
      );

      expect(outcome.tracks.length, 1);
      final track = outcome.tracks.first;
      expect(track.artistName, 'Miles Davis');
      expect(track.releaseYear, 1959);
      expect(
        track.primarySource?.availability,
        PlaybackAvailability.metadataOnly,
      );
      expect(track.primarySource?.supportsBackgroundPlayback, isFalse);
      expect(timestamps.length, 3);
      expect(
        timestamps[1].difference(timestamps[0]),
        greaterThanOrEqualTo(const Duration(milliseconds: 40)),
      );
      httpClient.dispose();
    });
  });

  group('JamendoProvider & YouTubeProvider', () {
    test(
      'Jamendo returns empty when unconfigured and parses CC tracks when configured',
      () async {
        final unconfigured = JamendoProvider(
          httpClient: MuseHttpClient(
            client: MockClient((_) async => http.Response('', 500)),
          ),
          clientId: '',
        );
        final emptyOutcome = await unconfigured.search(
          const SearchQuery(text: 'Ambient'),
        );
        expect(emptyOutcome.isEmpty, isTrue);

        final httpClient = MuseHttpClient(
          client: MockClient((request) async {
            expect(request.url.queryParameters['client_id'], 'demo_client_id');
            return http.Response(
              jsonEncode({
                'headers': {'status': 'success', 'code': 0},
                'results': [
                  {
                    'id': 987,
                    'name': 'Paper Lanterns',
                    'artist_name': 'Kaito Mori',
                    'album_name': 'Kyoto Nocturnes',
                    'duration': 215,
                    'audio': 'https://cdn.jamendo.com/track/987.mp3',
                    'license_ccurl':
                        'https://creativecommons.org/licenses/by-nc-sa/4.0/',
                    'shareurl': 'https://www.jamendo.com/track/987',
                  },
                ],
              }),
              200,
            );
          }),
        );

        final provider = JamendoProvider(
          httpClient: httpClient,
          clientId: 'demo_client_id',
        );
        final outcome = await provider.search(
          const SearchQuery(
            text: 'Lanterns',
            entityType: SearchEntityType.tracks,
          ),
        );

        expect(outcome.tracks.length, 1);
        final track = outcome.tracks.first;
        expect(track.title, 'Paper Lanterns');
        expect(
          track.primarySource?.availability,
          PlaybackAvailability.directAudio,
        );
        expect(track.primarySource?.licenseName, 'CC BY-NC-SA');
        expect(track.primarySource?.supportsBackgroundPlayback, isTrue);
        httpClient.dispose();
      },
    );

    test(
      'YouTubeProvider uses embeddedPlayer and parses ISO-8601 durations',
      () async {
        expect(
          YouTubeProvider.parseIso8601Duration('PT4M12S'),
          const Duration(minutes: 4, seconds: 12),
        );

        final httpClient = MuseHttpClient(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/search')) {
              return http.Response(
                jsonEncode({
                  'items': [
                    {
                      'id': {'videoId': 'abc123'},
                      'snippet': {
                        'title': 'Desert Roads &amp; Echoes',
                        'channelTitle': 'Tarik Benali',
                        'publishedAt': '2026-01-10T00:00:00Z',
                        'thumbnails': {
                          'high': {
                            'url':
                                'https://i.ytimg.com/vi/abc123/hqdefault.jpg',
                          },
                        },
                      },
                    },
                  ],
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'abc123',
                    'contentDetails': {'duration': 'PT3M56S'},
                  },
                ],
              }),
              200,
            );
          }),
        );

        final provider = YouTubeProvider(
          httpClient: httpClient,
          apiKey: 'yt_test_key',
        );
        final outcome = await provider.search(
          const SearchQuery(text: 'Desert'),
        );

        expect(outcome.tracks.length, 1);
        final track = outcome.tracks.first;
        expect(track.title, 'Desert Roads & Echoes');
        expect(track.duration, const Duration(minutes: 3, seconds: 56));
        expect(
          track.primarySource?.availability,
          PlaybackAvailability.embeddedPlayer,
        );
        expect(track.primarySource?.supportsBackgroundPlayback, isFalse);
        expect(track.primarySource?.streamUrl, isNull);
        httpClient.dispose();
      },
    );
  });

  group('LocalLibraryStore & LocalMusicProvider', () {
    test(
      'imports audio files with filename fallback and searches locally',
      () async {
        SharedPreferences.setMockInitialValues({});
        final tempDir = await Directory.systemTemp.createTemp(
          'muse_local_test_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        final mp3File = File(
          '${tempDir.path}${Platform.pathSeparator}Kaito Mori - Midnight Horizon.mp3',
        );
        await mp3File.writeAsBytes([0, 1, 2, 3]);
        final ignoredFile = File(
          '${tempDir.path}${Platform.pathSeparator}notes.txt',
        );
        await ignoredFile.writeAsString('ignore');

        final store = LocalLibraryStore();
        final records = await store.scanDirectory(tempDir.path);

        expect(records.length, 1);
        expect(records.first.artist, 'Kaito Mori');
        expect(records.first.title, 'Midnight Horizon');

        final provider = LocalMusicProvider(store: store);
        final outcome = await provider.search(
          const SearchQuery(text: 'Midnight'),
        );
        expect(outcome.tracks.length, 1);
        expect(
          outcome.tracks.first.primarySource?.availability,
          PlaybackAvailability.directAudio,
        );
        expect(
          outcome.tracks.first.primarySource?.supportsBackgroundPlayback,
          isTrue,
        );
      },
    );
  });
}

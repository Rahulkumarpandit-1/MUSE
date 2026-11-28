import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse/core/errors/app_failure.dart';
import 'package:muse/core/network/muse_http_client.dart';
import 'package:muse/core/network/rate_limiter.dart';
import 'package:muse/core/storage/local_library_store.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/data/providers/audius_provider.dart';
import 'package:muse/data/providers/deezer_provider.dart';
import 'package:muse/data/providers/itunes_provider.dart';
import 'package:muse/data/providers/jamendo_provider.dart';
import 'package:muse/data/providers/local_music_provider.dart';
import 'package:muse/data/providers/musicbrainz_provider.dart';
import 'package:muse/data/providers/radio_browser_provider.dart';
import 'package:muse/data/providers/youtube_provider.dart';
import 'package:muse/data/providers/youtube_stream_resolver.dart';
import 'package:muse/features/home/data/mock_home_data.dart';
import 'package:muse/features/home/presentation/home_controller.dart';
import 'package:muse/shared/state/app_providers.dart';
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

  group('DeezerProvider', () {
    test('fetches charts and labels playable tracks as 30s Previews', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.host, 'api.deezer.com');
        expect(request.url.path, '/chart/0');
        return http.Response(
          jsonEncode({
            'tracks': {
              'data': [
                {
                  'id': 3135556,
                  'title': 'Blinding Lights',
                  'duration': 200,
                  'preview': 'https://cdnt-preview.dzcdn.net/sample.mp3',
                  'link': 'https://www.deezer.com/track/3135556',
                  'artist': {'id': 4050205, 'name': 'The Weeknd'},
                  'album': {
                    'id': 137217782,
                    'title': 'After Hours',
                    'cover_big': 'https://cdn-images.dzcdn.net/after_hours.jpg',
                  },
                },
              ],
            },
            'artists': {
              'data': [
                {
                  'id': 4050205,
                  'name': 'The Weeknd',
                  'picture_big': 'https://cdn-images.dzcdn.net/weeknd.jpg',
                },
              ],
            },
          }),
          200,
        );
      });

      final provider = DeezerProvider(
        httpClient: MuseHttpClient(client: mockClient),
        rateLimiter: RateLimiter(minInterval: Duration.zero),
      );
      final charts = await provider.fetchCharts(limit: 5);

      expect(charts.tracks.length, 1);
      final track = charts.tracks.first;
      expect(track.title, 'Blinding Lights');
      expect(track.artistName, 'The Weeknd');
      expect(track.duration, const Duration(seconds: 30));
      expect(track.artworkUrl, 'https://cdn-images.dzcdn.net/after_hours.jpg');
      expect(track.primarySource?.isPreviewClip, isTrue);
      expect(track.primarySource?.licenseName, '30s Preview');
      expect(track.primarySource?.supportsBackgroundPlayback, isFalse);

      expect(charts.artists.length, 1);
      expect(charts.artists.first.name, 'The Weeknd');
    });

    test('searches tracks, artists, and albums on Deezer', () async {
      final paths = <String>[];
      final mockClient = MockClient((request) async {
        paths.add(request.url.path);
        return http.Response(jsonEncode({'data': []}), 200);
      });

      final provider = DeezerProvider(
        httpClient: MuseHttpClient(client: mockClient),
        rateLimiter: RateLimiter(minInterval: Duration.zero),
      );
      await provider.search(
        const SearchQuery(text: 'Dua Lipa', entityType: SearchEntityType.all),
      );

      expect(
        paths,
        containsAll(['/search/track', '/search/artist', '/search/album']),
      );
    });
  });

  group('AudiusProvider', () {
    test('fetches trending full-length tracks and respects opt-outs', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.host, 'api.audius.co');
        expect(request.url.path, '/v1/tracks/trending');
        expect(request.url.queryParameters['app_name'], 'MUSE');
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'aud1',
                'title': 'Midnight Neon',
                'duration': 195,
                'genre': 'Electronic',
                'is_streamable': true,
                'permalink': '/novapulse/midnight-neon',
                'user': {'id': 'u1', 'name': 'Nova Pulse'},
                'artwork': {'480x480': 'https://audius.co/art1.jpg'},
              },
              {
                'id': 'aud2',
                'title': 'Opted Out Track',
                'duration': 180,
                'is_streamable': false,
                'user': {'id': 'u2', 'name': 'Restricted Singer'},
              },
            ],
          }),
          200,
        );
      });

      final provider = AudiusProvider(
        httpClient: MuseHttpClient(client: mockClient),
      );
      final tracks = await provider.fetchTrendingTracks(genre: 'Electronic');

      expect(tracks.length, 2);
      final streamable = tracks.first;
      expect(
        streamable.primarySource?.availability,
        PlaybackAvailability.directAudio,
      );
      expect(streamable.primarySource?.isPreviewClip, isFalse);
      expect(streamable.primarySource?.supportsBackgroundPlayback, isTrue);
      expect(
        streamable.primarySource?.streamUrl,
        'https://api.audius.co/v1/tracks/aud1/stream?app_name=MUSE',
      );

      final optedOut = tracks[1];
      expect(
        optedOut.primarySource?.availability,
        PlaybackAvailability.metadataOnly,
      );
      expect(optedOut.primarySource?.streamUrl, isNull);
      expect(optedOut.primarySource?.supportsBackgroundPlayback, isFalse);
    });
  });

  group('YouTubeProvider Singer Parsing', () {
    test(
      'extracts singer and clean title from official/topic videos and populates artists',
      () async {
        final mockClient = MockClient((request) async {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': {'videoId': 'yt_dua_1'},
                  'snippet': {
                    'title': 'Dua Lipa - Houdini (Official Video)',
                    'channelTitle': 'Dua Lipa - Topic',
                  },
                },
              ],
            }),
            200,
          );
        });

        final provider = YouTubeProvider(
          httpClient: MuseHttpClient(client: mockClient),
          apiKey: 'demo_key',
        );
        final outcome = await provider.search(
          const SearchQuery(
            text: 'Dua Lipa Houdini',
            entityType: SearchEntityType.all,
          ),
        );

        expect(outcome.tracks.length, 1);
        expect(outcome.tracks.first.title, 'Houdini');
        expect(outcome.tracks.first.artistName, 'Dua Lipa');
        expect(outcome.artists.length, 1);
        expect(outcome.artists.first.name, 'Dua Lipa');
      },
    );
  });

  group('MusicBrainz Cover Art Archive & Source Priority', () {
    test(
      'attaches Cover Art Archive artwork URLs and prioritizes full direct > YouTube > 30s preview',
      () async {
        final mockClient = MockClient((request) async {
          if (request.url.path.startsWith('/ws/2/recording')) {
            return http.Response(
              jsonEncode({
                'recordings': [
                  {
                    'id': 'rec-1',
                    'title': 'Kill Bill',
                    'length': 153000,
                    'artist-credit': [
                      {
                        'name': 'SZA',
                        'artist': {'id': 'art-sza', 'name': 'SZA'},
                      },
                    ],
                    'releases': [
                      {'id': 'rel-sos', 'title': 'SOS'},
                    ],
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'release-groups': [
                {
                  'id': 'rg-sos',
                  'title': 'SOS',
                  'artist-credit': [
                    {'name': 'SZA'},
                  ],
                },
              ],
            }),
            200,
          );
        });

        final mb = MusicBrainzProvider(
          httpClient: MuseHttpClient(client: mockClient),
          rateLimiter: RateLimiter(minInterval: Duration.zero),
        );
        final outcome = await mb.search(
          const SearchQuery(text: 'SOS SZA', entityType: SearchEntityType.all),
        );

        expect(
          outcome.tracks.first.artworkUrl,
          'https://coverartarchive.org/release/rel-sos/front-250',
        );
        expect(
          outcome.albums.first.artworkUrl,
          'https://coverartarchive.org/release-group/rg-sos/front-250',
        );

        const combined = Track(
          id: 't1',
          title: 'Merged',
          artistName: 'Artist',
          sources: [
            TrackSource(
              providerType: MusicProviderType.musicBrainz,
              providerTrackId: 'mb1',
              availability: PlaybackAvailability.metadataOnly,
            ),
            TrackSource(
              providerType: MusicProviderType.deezer,
              providerTrackId: 'dz1',
              availability: PlaybackAvailability.directAudio,
              streamUrl: 'https://preview.mp3',
              isPreviewClip: true,
            ),
            TrackSource(
              providerType: MusicProviderType.youtube,
              providerTrackId: 'yt1',
              availability: PlaybackAvailability.embeddedPlayer,
            ),
            TrackSource(
              providerType: MusicProviderType.audius,
              providerTrackId: 'aud1',
              availability: PlaybackAvailability.directAudio,
              streamUrl: 'https://audius.co/stream',
              supportsBackgroundPlayback: true,
            ),
          ],
        );

        expect(combined.primarySource?.providerType, MusicProviderType.audius);

        final ytAndPreview = Track(
          id: 't2',
          title: 'YT vs Preview',
          artistName: 'Artist',
          sources: combined.sources.take(3).toList(),
        );
        expect(
          ytAndPreview.primarySource?.providerType,
          MusicProviderType.youtube,
        );

        final previewAndMetadata = Track(
          id: 't3',
          title: 'Preview vs Metadata',
          artistName: 'Artist',
          sources: combined.sources.take(2).toList(),
        );
        expect(
          previewAndMetadata.primarySource?.providerType,
          MusicProviderType.deezer,
        );
      },
    );
  });

  group('HomeDiscoveryController', () {
    test(
      'loads full-length songs via configured Music API without querying iTunes, Deezer, Jamendo, or Audius',
      () async {
        SharedPreferences.setMockInitialValues({
          'muse_cfg_youtube_api_key': 'valid_test_key',
        });
        final requestedHosts = <String>[];
        final mockClient = MockClient((request) async {
          requestedHosts.add(request.url.host);
          if (request.url.host == 'www.googleapis.com' &&
              request.url.path.endsWith('/search')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': {'videoId': 'yt_song_1'},
                    'snippet': {
                      'title': 'Sabrina Carpenter - Espresso (Official Audio)',
                      'channelTitle': 'SabrinaCarpenterVEVO',
                      'channelId': 'ch_sabrina',
                      'publishedAt': '2024-04-12T00:00:00Z',
                      'thumbnails': {
                        'high': {
                          'url':
                              'https://i.ytimg.com/vi/yt_song_1/hqdefault.jpg',
                        },
                      },
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.host == 'www.googleapis.com' &&
              request.url.path.endsWith('/videos')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'yt_song_1',
                    'contentDetails': {'duration': 'PT2M55S'},
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final container = ProviderContainer(
          overrides: [
            museHttpClientProvider.overrideWithValue(
              MuseHttpClient(client: mockClient),
            ),
            homeAutoLoadProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        await container.read(museConfigProvider.future);
        await container
            .read(homeDiscoveryProvider.notifier)
            .loadForFilter('All');
        final state = container.read(homeDiscoveryProvider);

        expect(state.isLoading, isFalse);
        expect(state.youtubeWarning, isNull);
        expect(state.liveTracks.length, 1);
        expect(state.liveTracks.first.title, 'Espresso');
        expect(state.liveTracks.first.artistName, 'Sabrina Carpenter');
        expect(state.liveArtists.first.name, 'Sabrina Carpenter');
        expect(state.liveAlbums.length, 1);
        expect(requestedHosts, isNot(contains('api.deezer.com')));
        expect(requestedHosts, isNot(contains('itunes.apple.com')));
        expect(requestedHosts, isNot(contains('api.jamendo.com')));
        expect(requestedHosts, isNot(contains('api.audius.co')));

        // Resolution finds matching live track smoothly.
        final resolved = await container
            .read(homeDiscoveryProvider.notifier)
            .resolveMockTrack(MockHomeCatalog.recommendedTracks.first);
        expect(resolved.track?.isPlayable, isTrue);
      },
    );

    test(
      'surfaces key warning when Music API returns an authorization error',
      () async {
        SharedPreferences.setMockInitialValues({
          'muse_cfg_youtube_api_key': 'bad_key',
        });
        final requestedHosts = <String>[];
        final mockClient = MockClient((request) async {
          requestedHosts.add(request.url.host);
          if (request.url.host == 'www.googleapis.com') {
            return http.Response(
              jsonEncode({
                'error': {'message': 'API key not valid.'},
              }),
              403,
            );
          }
          return http.Response('{}', 404);
        });

        final container = ProviderContainer(
          overrides: [
            museHttpClientProvider.overrideWithValue(
              MuseHttpClient(client: mockClient),
            ),
            homeAutoLoadProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        await container.read(museConfigProvider.future);
        await container
            .read(homeDiscoveryProvider.notifier)
            .loadForFilter('All');
        final state = container.read(homeDiscoveryProvider);

        expect(state.youtubeWarning, isNotNull);
        expect(state.liveTracks, isEmpty);
        expect(requestedHosts, isNot(contains('api.deezer.com')));
        expect(requestedHosts, isNot(contains('itunes.apple.com')));
        expect(requestedHosts, isNot(contains('api.audius.co')));
      },
    );

    test(
      'filters out >10m compilation spam from regular YouTube search while allowing Extended Mixes',
      () async {
        final mockClient = MockClient((request) async {
          if (request.url.path.endsWith('/search')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': {'videoId': 'v_single'},
                    'snippet': {
                      'title': 'The Weeknd - Starboy (Official Audio)',
                      'channelTitle': 'The Weeknd - Topic',
                      'channelId': 'ch_weeknd',
                      'publishedAt': '2016-11-25T00:00:00Z',
                    },
                  },
                  {
                    'id': {'videoId': 'v_jukebox'},
                    'snippet': {
                      'title': 'Top 50 Nonstop English Jukebox Mix 2026',
                      'channelTitle': 'Everpop Radio',
                      'channelId': 'ch_spam',
                      'publishedAt': '2026-01-01T00:00:00Z',
                    },
                  },
                  {
                    'id': {'videoId': 'v_long'},
                    'snippet': {
                      'title': 'SZA - Snooze (Extended Session)',
                      'channelTitle': 'Random Mixer',
                      'channelId': 'ch_long',
                      'publishedAt': '2025-01-01T00:00:00Z',
                    },
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/videos')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': 'v_single',
                    'contentDetails': {'duration': 'PT3M50S'},
                  },
                  {
                    'id': 'v_jukebox',
                    'contentDetails': {'duration': 'PT45M00S'},
                  },
                  {
                    'id': 'v_long',
                    'contentDetails': {'duration': 'PT18M10S'},
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        });

        final yt = YouTubeProvider(
          httpClient: MuseHttpClient(client: mockClient),
          apiKey: 'k',
        );

        final regular = await yt.search(
          const SearchQuery(
            text: 'The Weeknd',
            entityType: SearchEntityType.all,
          ),
        );
        expect(regular.tracks.map((t) => t.id), ['yt_vid_v_single']);
        expect(regular.artists.map((a) => a.name), ['The Weeknd']);

        final extended = await yt.search(
          const SearchQuery(
            text: 'SZA',
            entityType: SearchEntityType.tracks,
            allowLongMixes: true,
          ),
        );
        expect(
          extended.tracks.map((t) => t.id),
          containsAll(['yt_vid_v_single', 'yt_vid_v_jukebox', 'yt_vid_v_long']),
        );
      },
    );

    test(
      'activates per-key rate-limit cooldown after HTTP 429 and resets on clearCooldown',
      () async {
        YouTubeProvider.clearCooldown('quota_key');
        var calls = 0;
        final mockClient = MockClient((_) async {
          calls++;
          return http.Response('{"error":{"message":"quotaExceeded"}}', 429);
        });

        final yt = YouTubeProvider(
          httpClient: MuseHttpClient(client: mockClient),
          apiKey: 'quota_key',
        );

        await expectLater(
          yt.search(const SearchQuery(text: 'SZA')),
          throwsA(isA<RateLimitFailure>()),
        );
        expect(calls, 1);
        expect(YouTubeProvider.isKeyInCooldown('quota_key'), isTrue);

        // Subsequent searches short-circuit without issuing redundant HTTP 429s.
        await expectLater(
          yt.search(const SearchQuery(text: 'Bruno Mars')),
          throwsA(isA<RateLimitFailure>()),
        );
        expect(calls, 1);

        YouTubeProvider.clearCooldown('quota_key');
        expect(YouTubeProvider.isKeyInCooldown('quota_key'), isFalse);
      },
    );

    test(
      'fails over seamlessly to backup comma-separated YouTube API key when first key hits 429',
      () async {
        YouTubeProvider.clearCooldown('key1, key2');
        final keysTried = <String>[];
        final mockClient = MockClient((request) async {
          final usedKey = request.url.queryParameters['key'] ?? '';
          keysTried.add(usedKey);
          if (usedKey == 'key1') {
            return http.Response('{"error":{"message":"quotaExceeded"}}', 429);
          }
          if (request.url.path.endsWith('/search')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': {'videoId': 'v_backup'},
                    'snippet': {
                      'title': 'The Weeknd - Blinding Lights (Official Audio)',
                      'channelTitle': 'The Weeknd - Topic',
                      'channelId': 'ch_w',
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{"items":[]}', 200);
        });

        final yt = YouTubeProvider(
          httpClient: MuseHttpClient(client: mockClient),
          apiKey: 'key1, key2',
        );

        final out = await yt.search(const SearchQuery(text: 'The Weeknd'));
        expect(keysTried, containsAll(['key1', 'key2']));
        expect(out.tracks.map((t) => t.id), ['yt_vid_v_backup']);
        expect(YouTubeProvider.isKeyInCooldown('key1'), isTrue);
        expect(YouTubeProvider.isKeyInCooldown('key1, key2'), isFalse);
      },
    );
  });

  group('ITunesProvider', () {
    test('searches songs and derives artist & album artwork cleanly', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.host, 'itunes.apple.com');
        if (request.url.queryParameters['entity'] == 'song') {
          return http.Response(
            jsonEncode({
              'resultCount': 1,
              'results': [
                {
                  'trackId': 1363310482,
                  'trackName': 'Call Out My Name',
                  'artistId': 479756766,
                  'artistName': 'The Weeknd',
                  'collectionId': 1363309866,
                  'collectionName': 'My Dear Melancholy,',
                  'primaryGenreName': 'R&B/Soul',
                  'trackTimeMillis': 228382,
                  'artworkUrl100':
                      'https://is1-ssl.mzstatic.com/image/thumb/x/100x100bb.jpg',
                  'previewUrl': 'https://audio-ssl.itunes.apple.com/call.m4a',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'resultCount': 0, 'results': []}),
          200,
        );
      });

      final provider = ITunesProvider(
        httpClient: MuseHttpClient(client: mockClient),
        rateLimiter: RateLimiter(minInterval: Duration.zero),
      );
      final outcome = await provider.search(
        const SearchQuery(text: 'The Weeknd', entityType: SearchEntityType.all),
      );

      expect(outcome.tracks.length, 1);
      final track = outcome.tracks.first;
      expect(track.title, 'Call Out My Name');
      expect(track.artistName, 'The Weeknd');
      expect(
        track.artworkUrl,
        'https://is1-ssl.mzstatic.com/image/thumb/x/600x600bb.jpg',
      );
      expect(track.primarySource?.isPreviewClip, isTrue);
      expect(track.primarySource?.licenseName, '30s Preview');
      expect(
        track.primarySource?.streamUrl,
        'https://audio-ssl.itunes.apple.com/call.m4a',
      );
      expect(outcome.artists.length, 1);
      expect(outcome.artists.first.artworkUrl, track.artworkUrl);
    });

    test(
      'YouTubeProvider falls back to zero-quota search when API key hits 429 rate limit',
      () async {
        final mockClient = MockClient(
          (_) async => http.Response('', 429, headers: {'retry-after': '60'}),
        );

        final provider = YouTubeProvider(
          httpClient: MuseHttpClient(client: mockClient),
          apiKey: 'quota_exhausted_key_test',
          fallbackSearch: (query, limit) async => const [
            FallbackYouTubeVideo(
              videoId: 'fb_vid_1',
              title: 'Beyoncé - Halo (Official Audio)',
              author: 'Beyoncé - Topic',
              channelId: 'ch_beyonce',
              thumbnailUrl: 'https://img.youtube.com/vi/fb_vid_1/mqdefault.jpg',
              duration: Duration(minutes: 4, seconds: 21),
              publishYear: 2008,
            ),
          ],
        );

        final outcome = await provider.search(
          const SearchQuery(text: 'Halo', entityType: SearchEntityType.all),
        );

        expect(outcome.tracks.length, 1);
        expect(outcome.tracks.first.title, 'Halo');
        expect(outcome.tracks.first.artistName, 'Beyoncé');
        expect(outcome.artists.length, 1);
        expect(outcome.artists.first.name, 'Beyoncé');
        YouTubeProvider.clearCooldown('quota_exhausted_key_test');
      },
    );

    test(
      'HomeDiscoveryController interleaves tracks across artists so one artist never crowds Home',
      () async {
        SharedPreferences.setMockInitialValues({
          'muse_cfg_youtube_api_key': 'valid_home_key',
        });
        final mockClient = MockClient((request) async {
          if (request.url.path.endsWith('/search')) {
            return http.Response(
              jsonEncode({
                'items': [
                  {
                    'id': {'videoId': 'p1'},
                    'snippet': {
                      'title': 'Post Malone - Circles (Official Audio)',
                      'channelTitle': 'Post Malone',
                    },
                  },
                  {
                    'id': {'videoId': 'p2'},
                    'snippet': {
                      'title': 'Post Malone - Better Now (Official Audio)',
                      'channelTitle': 'Post Malone',
                    },
                  },
                  {
                    'id': {'videoId': 'p3'},
                    'snippet': {
                      'title': 'Post Malone - I Fall Apart (Official Audio)',
                      'channelTitle': 'Post Malone',
                    },
                  },
                  {
                    'id': {'videoId': 'w1'},
                    'snippet': {
                      'title': 'The Weeknd - Blinding Lights (Official Audio)',
                      'channelTitle': 'The Weeknd',
                    },
                  },
                  {
                    'id': {'videoId': 'd1'},
                    'snippet': {
                      'title': 'Dua Lipa - Levitating (Official Audio)',
                      'channelTitle': 'Dua Lipa',
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'items': []}), 200);
        });

        final container = ProviderContainer(
          overrides: [
            museHttpClientProvider.overrideWithValue(
              MuseHttpClient(client: mockClient),
            ),
            homeAutoLoadProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);

        await container.read(museConfigProvider.future);
        await container
            .read(homeDiscoveryProvider.notifier)
            .loadForFilter('All', forceRefresh: true);

        final tracks = container.read(homeDiscoveryProvider).liveTracks;
        expect(tracks.length, 5);
        // First 3 slots should feature 3 distinct artists instead of 3 Post Malone songs.
        expect(tracks.take(3).map((t) => t.artistName).toSet().length, 3);
      },
    );
  });
}

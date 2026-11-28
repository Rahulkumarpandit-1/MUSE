import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muse/core/errors/app_failure.dart';
import 'package:muse/core/network/muse_http_client.dart';
import 'package:muse/core/theme/theme.dart';
import 'package:muse/data/models/lyrics.dart';
import 'package:muse/data/providers/lyrics_provider.dart';
import 'package:muse/data/providers/lyrics_providers_impl.dart';
import 'package:muse/data/repositories/lyrics_repository.dart';
import 'package:muse/shared/state/app_providers.dart';
import 'package:muse/shared/widgets/lyrics_sheet.dart';

class _FailingLyricsProvider implements LyricsProvider {
  const _FailingLyricsProvider();

  @override
  String get providerName => 'LRCLIB';

  @override
  LyricsSourceType get sourceType => LyricsSourceType.lrclib;

  @override
  Future<LyricsResult?> fetchLyrics(LyricsQuery query) async {
    throw const NetworkFailure(message: 'Simulated LRCLIB outage');
  }
}

class _StubFallbackLyricsProvider implements LyricsProvider {
  const _StubFallbackLyricsProvider(this.text);

  final String text;

  @override
  String get providerName => 'lyrics.ovh';

  @override
  LyricsSourceType get sourceType => LyricsSourceType.lyricsOvh;

  @override
  Future<LyricsResult?> fetchLyrics(LyricsQuery query) async {
    return LyricsResult(
      trackTitle: query.title,
      artistName: query.artist,
      source: sourceType,
      plainLyrics: text,
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('LyricsResult.parseLrc', () {
    test('parses sorted synced LRC timestamps cleanly', () {
      final lines = LyricsResult.parseLrc(
        '[00:28.50] Second line\n[00:10.00] First line\n[invalid] Ignored',
      );

      expect(lines.length, 2);
      expect(lines[0].timestamp, const Duration(seconds: 10));
      expect(lines[0].text, 'First line');
      expect(
        lines[1].timestamp,
        const Duration(seconds: 28, milliseconds: 500),
      );
      expect(lines[1].text, 'Second line');
    });
  });

  group('LRCLIB & lyrics.ovh providers', () {
    test(
      'LrclibLyricsProvider falls back from /api/get 404 to /api/search',
      () async {
        final paths = <String>[];
        final httpClient = MuseHttpClient(
          client: MockClient((request) async {
            paths.add(request.url.path);
            if (request.url.path == '/api/get') {
              return http.Response('Not Found', 404);
            }
            return http.Response(
              jsonEncode([
                {
                  'trackName': 'Velvet Brass',
                  'artistName': 'Clara Vance Quartet',
                  'instrumental': false,
                  'plainLyrics': 'Brass in the evening rain',
                  'syncedLyrics': '[00:05.00] Brass in the evening rain',
                },
              ]),
              200,
            );
          }),
        );

        final provider = LrclibLyricsProvider(httpClient: httpClient);
        final result = await provider.fetchLyrics(
          const LyricsQuery(
            title: 'Velvet Brass',
            artist: 'Clara Vance Quartet',
          ),
        );

        expect(paths, ['/api/get', '/api/search']);
        expect(result, isNotNull);
        expect(result!.source, LyricsSourceType.lrclib);
        expect(result.hasSyncedLyrics, isTrue);
        expect(result.syncedLines.first.text, 'Brass in the evening rain');
        httpClient.dispose();
      },
    );

    test(
      'LyricsOvhProvider returns plain lyrics and handles 404 gracefully',
      () async {
        final httpClient = MuseHttpClient(
          client: MockClient((request) async {
            if (request.url.path.contains('Missing')) {
              return http.Response(
                jsonEncode({'error': 'No lyrics found'}),
                404,
              );
            }
            return http.Response(
              jsonEncode({'lyrics': 'Line one\nLine two'}),
              200,
            );
          }),
        );

        final provider = LyricsOvhProvider(httpClient: httpClient);
        final hit = await provider.fetchLyrics(
          const LyricsQuery(title: 'Song', artist: 'Artist'),
        );
        final miss = await provider.fetchLyrics(
          const LyricsQuery(title: 'Missing', artist: 'Artist'),
        );

        expect(hit?.plainLyrics, 'Line one\nLine two');
        expect(miss, isNull);
        httpClient.dispose();
      },
    );

    test(
      'NeteaseLyricsProvider parses synced LRC and LyristLyricsProvider parses plain lyrics',
      () async {
        final neteaseClient = MuseHttpClient(
          client: MockClient((request) async {
            if (request.url.path.contains('/search/get/web')) {
              return http.Response(
                jsonEncode({
                  'result': {
                    'songs': [
                      {'id': 42, 'name': 'Midnight City'},
                    ],
                  },
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'lrc': {'lyric': '[00:12.00] Waiting in a car'},
              }),
              200,
            );
          }),
        );
        final netease = NeteaseLyricsProvider(httpClient: neteaseClient);
        final netRes = await netease.fetchLyrics(
          const LyricsQuery(title: 'Midnight City', artist: 'M83'),
        );
        expect(netRes?.source, LyricsSourceType.netease);
        expect(netRes?.hasSyncedLyrics, isTrue);
        expect(netRes?.syncedLines.first.text, 'Waiting in a car');
        neteaseClient.dispose();

        final lyristClient = MuseHttpClient(
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'title': 'Midnight City',
                'artist': 'M83',
                'lyrics': 'Waiting in a car\nWaiting for a ride',
              }),
              200,
            ),
          ),
        );
        final lyrist = LyristLyricsProvider(httpClient: lyristClient);
        final lyRes = await lyrist.fetchLyrics(
          const LyricsQuery(title: 'Midnight City', artist: 'M83'),
        );
        expect(lyRes?.source, LyricsSourceType.lyrist);
        expect(lyRes?.plainLyrics, contains('Waiting for a ride'));
        lyristClient.dispose();
      },
    );
  });

  group('LyricsRepository fallback chain', () {
    test(
      'falls back automatically when primary provider fails and caches result',
      () async {
        final repo = LyricsRepository(
          providers: const [
            EmbeddedLocalLyricsProvider(),
            _FailingLyricsProvider(),
            _StubFallbackLyricsProvider('Fallback verse line'),
          ],
        );

        final outcome = await repo.fetchLyrics(
          const LyricsQuery(title: 'Horizon', artist: 'Kaito Mori'),
        );

        expect(outcome.found, isTrue);
        expect(outcome.result?.source, LyricsSourceType.lyricsOvh);
        expect(outcome.result?.plainLyrics, 'Fallback verse line');
        expect(outcome.attemptedProviders, [
          'Embedded Tag',
          'LRCLIB',
          'lyrics.ovh',
        ]);
        expect(outcome.providerErrors.length, 1);
        expect(
          outcome.providerErrors.first,
          contains('Simulated LRCLIB outage'),
        );
      },
    );
  });

  testWidgets(
    'showMuseLyricsSheet displays fallback source badge and lyrics text',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lyricsProvidersProvider.overrideWithValue(const [
              EmbeddedLocalLyricsProvider(),
              _FailingLyricsProvider(),
              _StubFallbackLyricsProvider(
                'Echoes across the sand\nUnder quiet stars',
              ),
            ]),
          ],
          child: MaterialApp(
            theme: MuseTheme.dark,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showMuseLyricsSheet(
                      context,
                      title: 'Sahara Echoes',
                      artist: 'Tarik Benali',
                    ),
                    child: const Text('Open Lyrics'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Lyrics'));
      await tester.pumpAndSettle();

      expect(find.text('Sahara Echoes'), findsOneWidget);
      expect(find.text('Source: lyrics.ovh'), findsOneWidget);
      expect(
        find.text('Fallback (Embedded Tag → LRCLIB → lyrics.ovh)'),
        findsOneWidget,
      );
      expect(
        find.text('Echoes across the sand\nUnder quiet stars'),
        findsOneWidget,
      );
    },
  );
}

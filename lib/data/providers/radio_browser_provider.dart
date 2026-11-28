import '../../core/errors/app_failure.dart';
import '../../core/network/muse_http_client.dart';
import '../models/music_source.dart';
import '../models/radio_station.dart';
import '../models/search_models.dart';
import 'music_provider.dart';

/// Live Radio Browser API adapter (`https://de1.api.radio-browser.info`).
///
/// Free, community-maintained directory with zero API key requirement.
/// Handles unreachable mirrors gracefully by falling back across servers.
class RadioBrowserProvider
    implements SearchableMusicProvider, RadioDirectoryProvider {
  RadioBrowserProvider({required this.httpClient, List<String>? mirrorHosts})
    : _mirrorHosts = mirrorHosts ?? _defaultMirrors;

  static const List<String> _defaultMirrors = [
    'de1.api.radio-browser.info',
    'at1.api.radio-browser.info',
    'nl1.api.radio-browser.info',
  ];

  final MuseHttpClient httpClient;
  final List<String> _mirrorHosts;

  @override
  MusicProviderType get providerType => MusicProviderType.radioBrowser;

  @override
  String get displayName => 'Radio Browser';

  @override
  bool get isLiveIntegration => true;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    final wantsStations =
        query.entityType == SearchEntityType.all ||
        query.entityType == SearchEntityType.stations;

    if (!wantsStations || query.isEmpty) {
      return ProviderSearchOutcome(providerType: providerType);
    }

    final stopwatch = Stopwatch()..start();
    final params = <String, String>{
      'name': query.text.trim(),
      'limit': query.limitPerProvider.toString(),
      'hidebroken': 'true',
      'order': 'votes',
      'reverse': 'true',
      if (query.country != null && query.country!.trim().isNotEmpty)
        'country': query.country!.trim(),
      if (query.language != null && query.language!.trim().isNotEmpty)
        'language': query.language!.trim(),
      if (query.genre != null && query.genre!.trim().isNotEmpty)
        'tag': query.genre!.trim(),
    };

    final stations = await _fetchStations('/json/stations/search', params);
    stopwatch.stop();

    return ProviderSearchOutcome(
      providerType: providerType,
      stations: stations,
      latency: stopwatch.elapsed,
    );
  }

  @override
  Future<List<RadioStation>> discoverStations({
    String? country,
    String? language,
    String? tag,
    int limit = 20,
  }) {
    final params = <String, String>{
      'limit': limit.toString(),
      'hidebroken': 'true',
      'order': 'votes',
      'reverse': 'true',
      if (country != null && country.trim().isNotEmpty)
        'country': country.trim(),
      if (language != null && language.trim().isNotEmpty)
        'language': language.trim(),
      if (tag != null && tag.trim().isNotEmpty) 'tag': tag.trim(),
    };
    return _fetchStations('/json/stations/search', params);
  }

  Future<List<RadioStation>> _fetchStations(
    String path,
    Map<String, String> queryParams,
  ) async {
    AppFailure? lastFailure;

    for (final host in _mirrorHosts) {
      final uri = Uri.https(host, path, queryParams);
      try {
        final rawList = await httpClient.getJsonList(
          uri,
          providerName: displayName,
          cacheTtl: const Duration(minutes: 5),
        );
        return _parseStations(rawList);
      } on AppFailure catch (e) {
        lastFailure = e;
      }
    }

    throw lastFailure ??
        const ProviderFailure(
          providerName: 'Radio Browser',
          message: 'All Radio Browser mirrors failed.',
        );
  }

  List<RadioStation> _parseStations(List<dynamic> rawList) {
    final stations = <RadioStation>[];
    for (final item in rawList) {
      if (item is! Map<String, dynamic>) continue;

      final uuid = (item['stationuuid'] as String?)?.trim() ?? '';
      final name = (item['name'] as String?)?.trim() ?? '';
      if (uuid.isEmpty || name.isEmpty) continue;

      final resolvedUrl = (item['url_resolved'] as String?)?.trim() ?? '';
      final fallbackUrl = (item['url'] as String?)?.trim() ?? '';
      final streamUrl = resolvedUrl.isNotEmpty ? resolvedUrl : fallbackUrl;

      final parsedUri = Uri.tryParse(streamUrl);
      final hasValidScheme =
          parsedUri != null &&
          (parsedUri.scheme == 'http' || parsedUri.scheme == 'https') &&
          parsedUri.host.isNotEmpty;

      final lastCheckOk = item['lastcheckok'];
      final checkHealthy = lastCheckOk == null || lastCheckOk == 1;

      final rawTags = (item['tags'] as String?) ?? '';
      final tags = rawTags
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .take(5)
          .toList();

      final bitrateRaw = item['bitrate'];
      final bitrate = bitrateRaw is int
          ? bitrateRaw
          : int.tryParse('$bitrateRaw');

      final votesRaw = item['votes'];
      final votes = votesRaw is int ? votesRaw : int.tryParse('$votesRaw') ?? 0;

      stations.add(
        RadioStation(
          id: 'rb_$uuid',
          stationUuid: uuid,
          name: name,
          streamUrl: streamUrl,
          country: _nonEmpty(item['country']),
          countryCode: _nonEmpty(item['countrycode']),
          language: _nonEmpty(item['language']),
          tags: tags,
          codec: _nonEmpty(item['codec']),
          bitrateKbps: (bitrate != null && bitrate > 0) ? bitrate : null,
          homepageUrl: _nonEmpty(item['homepage']),
          artworkUrl: _sanitizeArtworkUrl(item['favicon']),
          votes: votes,
          isPlayable: hasValidScheme && checkHealthy,
        ),
      );
    }
    return stations;
  }

  String? _sanitizeArtworkUrl(Object? raw) {
    final url = _nonEmpty(raw);
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    // Android BitmapFactory/CachedNetworkImage cannot decode inline SVGs.
    if (uri.path.toLowerCase().endsWith('.svg')) return null;
    return url;
  }

  String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

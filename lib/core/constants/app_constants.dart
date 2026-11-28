/// MUSE — Application constants.
library;

/// Identifiers used for GoRouter named routes.
abstract final class RouteNames {
  static const String home = 'home';
  static const String search = 'search';
  static const String radio = 'radio';
  static const String library_ = 'library';
  static const String libraryLiked = 'libraryLiked';
  static const String libraryAlbums = 'libraryAlbums';
  static const String libraryArtists = 'libraryArtists';
  static const String libraryHistory = 'libraryHistory';
  static const String libraryStations = 'libraryStations';
  static const String libraryIndie = 'libraryIndie';
  static const String playlistDetail = 'playlistDetail';
  static const String settings = 'settings';
  static const String nowPlaying = 'nowPlaying';
}

/// Route paths.
abstract final class RoutePaths {
  static const String home = '/';
  static const String search = '/search';
  static const String radio = '/radio';
  static const String library_ = '/library';
  static const String libraryLiked = '/library/liked';
  static const String libraryAlbums = '/library/albums';
  static const String libraryArtists = '/library/artists';
  static const String libraryHistory = '/library/history';
  static const String libraryStations = '/library/stations';
  static const String libraryIndie = '/library/indie';
  static String libraryPlaylist(String id) => '/library/playlist/$id';
  static const String settings = '/settings';
  static const String nowPlaying = '/now-playing';
}

/// App-wide string constants.
abstract final class AppStrings {
  static const String appName = 'MUSE';
  static const String appVersion = '0.7.0';
  static const String appTagline = 'Discover Music Across Sources';
}

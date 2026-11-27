/// MUSE — Application constants.
library;

/// Identifiers used for GoRouter named routes.
abstract final class RouteNames {
  static const String home = 'home';
  static const String search = 'search';
  static const String radio = 'radio';
  static const String library_ = 'library';
  static const String settings = 'settings';
  static const String nowPlaying = 'nowPlaying';
}

/// Route paths.
abstract final class RoutePaths {
  static const String home = '/';
  static const String search = '/search';
  static const String radio = '/radio';
  static const String library_ = '/library';
  static const String settings = '/settings';
  static const String nowPlaying = '/now-playing';
}

/// App-wide string constants.
abstract final class AppStrings {
  static const String appName = 'MUSE';
  static const String appVersion = '0.5.0';
  static const String appTagline = 'Discover Music Across Sources';
}

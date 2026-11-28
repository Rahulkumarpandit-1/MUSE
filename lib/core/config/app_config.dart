import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Environment and optional user-provided API configuration for MUSE.
///
/// Build-time `--dart-define` values always take precedence and keep keys out
/// of source control:
/// ```bash
/// flutter run \
///   --dart-define=JAMENDO_CLIENT_ID=your_id \
///   --dart-define=YOUTUBE_API_KEY=your_key
/// ```
@immutable
class MuseConfig {
  const MuseConfig({
    this.jamendoClientId = '',
    this.youtubeApiKey = '',
    this.supabaseUrl = '',
    this.supabaseAnonKey = '',
  });

  static const String envJamendoClientId = String.fromEnvironment(
    'JAMENDO_CLIENT_ID',
  );
  static const String envYoutubeApiKey = String.fromEnvironment(
    'YOUTUBE_API_KEY',
  );
  static const String envSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String envSupabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
  );
  static const String legacyBundledYoutubeApiKey =
      'AIzaSyBTsRnC3FfbynX9ckSwSiT2_d9-DxPv76Y';
  static const String secondaryBundledYoutubeApiKey =
      'AIzaSyDmZ29qXGUiPmYCqWKwjinY3_MHsuhI2ls';
  static const String bundledYoutubeApiKey =
      '$legacyBundledYoutubeApiKey,$secondaryBundledYoutubeApiKey';

  final String jamendoClientId;
  final String youtubeApiKey;
  final String supabaseUrl;
  final String supabaseAnonKey;

  bool get hasJamendoKey => jamendoClientId.trim().isNotEmpty;
  bool get hasYoutubeKey => youtubeApiKey.trim().isNotEmpty;
  bool get hasSupabaseConfig =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  bool get jamendoFromEnv => envJamendoClientId.trim().isNotEmpty;
  bool get youtubeFromEnv => envYoutubeApiKey.trim().isNotEmpty;
  bool get supabaseFromEnv =>
      envSupabaseUrl.trim().isNotEmpty && envSupabaseAnonKey.trim().isNotEmpty;

  MuseConfig copyWith({
    String? jamendoClientId,
    String? youtubeApiKey,
    String? supabaseUrl,
    String? supabaseAnonKey,
  }) {
    return MuseConfig(
      jamendoClientId: jamendoClientId ?? this.jamendoClientId,
      youtubeApiKey: youtubeApiKey ?? this.youtubeApiKey,
      supabaseUrl: supabaseUrl ?? this.supabaseUrl,
      supabaseAnonKey: supabaseAnonKey ?? this.supabaseAnonKey,
    );
  }
}

/// Persists optional user-entered API credentials locally on the device.
class MuseConfigStore {
  MuseConfigStore({this._prefs});

  static const String _jamendoKey = 'muse_cfg_jamendo_client_id';
  static const String _youtubeKey = 'muse_cfg_youtube_api_key';
  static const String _supabaseUrlKey = 'muse_cfg_supabase_url';
  static const String _supabaseAnonKeyKey = 'muse_cfg_supabase_anon_key';

  final SharedPreferencesAsync? _prefs;

  Future<MuseConfig> load() async {
    String storedJamendo = '';
    String storedYoutube = '';
    String storedSupabaseUrl = '';
    String storedSupabaseAnonKey = '';

    if (_prefs != null) {
      storedJamendo = (await _prefs.getString(_jamendoKey)) ?? '';
      storedYoutube = (await _prefs.getString(_youtubeKey)) ?? '';
      storedSupabaseUrl = (await _prefs.getString(_supabaseUrlKey)) ?? '';
      storedSupabaseAnonKey =
          (await _prefs.getString(_supabaseAnonKeyKey)) ?? '';
    } else {
      final prefs = await SharedPreferences.getInstance();
      storedJamendo = prefs.getString(_jamendoKey) ?? '';
      storedYoutube = prefs.getString(_youtubeKey) ?? '';
      storedSupabaseUrl = prefs.getString(_supabaseUrlKey) ?? '';
      storedSupabaseAnonKey = prefs.getString(_supabaseAnonKeyKey) ?? '';
    }

    final trimmedStoredYt = storedYoutube.trim();
    final effectiveYoutubeKey = MuseConfig.envYoutubeApiKey.trim().isNotEmpty
        ? MuseConfig.envYoutubeApiKey.trim()
        : trimmedStoredYt.isEmpty
        ? MuseConfig.bundledYoutubeApiKey
        : (trimmedStoredYt == MuseConfig.legacyBundledYoutubeApiKey
              ? MuseConfig.bundledYoutubeApiKey
              : trimmedStoredYt);

    return MuseConfig(
      jamendoClientId: MuseConfig.envJamendoClientId.trim().isNotEmpty
          ? MuseConfig.envJamendoClientId.trim()
          : storedJamendo.trim(),
      youtubeApiKey: effectiveYoutubeKey,
      supabaseUrl: MuseConfig.envSupabaseUrl.trim().isNotEmpty
          ? MuseConfig.envSupabaseUrl.trim()
          : storedSupabaseUrl.trim(),
      supabaseAnonKey: MuseConfig.envSupabaseAnonKey.trim().isNotEmpty
          ? MuseConfig.envSupabaseAnonKey.trim()
          : storedSupabaseAnonKey.trim(),
    );
  }

  Future<void> saveLocalKeys({
    required String jamendoClientId,
    required String youtubeApiKey,
    String? supabaseUrl,
    String? supabaseAnonKey,
  }) async {
    if (_prefs != null) {
      await _prefs.setString(_jamendoKey, jamendoClientId.trim());
      await _prefs.setString(_youtubeKey, youtubeApiKey.trim());
      if (supabaseUrl != null) {
        await _prefs.setString(_supabaseUrlKey, supabaseUrl.trim());
      }
      if (supabaseAnonKey != null) {
        await _prefs.setString(_supabaseAnonKeyKey, supabaseAnonKey.trim());
      }
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_jamendoKey, jamendoClientId.trim());
    await prefs.setString(_youtubeKey, youtubeApiKey.trim());
    if (supabaseUrl != null) {
      await prefs.setString(_supabaseUrlKey, supabaseUrl.trim());
    }
    if (supabaseAnonKey != null) {
      await prefs.setString(_supabaseAnonKeyKey, supabaseAnonKey.trim());
    }
  }
}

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
  const MuseConfig({this.jamendoClientId = '', this.youtubeApiKey = ''});

  static const String envJamendoClientId = String.fromEnvironment(
    'JAMENDO_CLIENT_ID',
  );
  static const String envYoutubeApiKey = String.fromEnvironment(
    'YOUTUBE_API_KEY',
  );

  final String jamendoClientId;
  final String youtubeApiKey;

  bool get hasJamendoKey => jamendoClientId.trim().isNotEmpty;
  bool get hasYoutubeKey => youtubeApiKey.trim().isNotEmpty;

  bool get jamendoFromEnv => envJamendoClientId.trim().isNotEmpty;
  bool get youtubeFromEnv => envYoutubeApiKey.trim().isNotEmpty;

  MuseConfig copyWith({String? jamendoClientId, String? youtubeApiKey}) {
    return MuseConfig(
      jamendoClientId: jamendoClientId ?? this.jamendoClientId,
      youtubeApiKey: youtubeApiKey ?? this.youtubeApiKey,
    );
  }
}

/// Persists optional user-entered API credentials locally on the device.
class MuseConfigStore {
  MuseConfigStore({this._prefs});

  static const String _jamendoKey = 'muse_cfg_jamendo_client_id';
  static const String _youtubeKey = 'muse_cfg_youtube_api_key';

  final SharedPreferencesAsync? _prefs;

  Future<MuseConfig> load() async {
    String storedJamendo = '';
    String storedYoutube = '';

    if (_prefs != null) {
      storedJamendo = (await _prefs.getString(_jamendoKey)) ?? '';
      storedYoutube = (await _prefs.getString(_youtubeKey)) ?? '';
    } else {
      final prefs = await SharedPreferences.getInstance();
      storedJamendo = prefs.getString(_jamendoKey) ?? '';
      storedYoutube = prefs.getString(_youtubeKey) ?? '';
    }

    return MuseConfig(
      jamendoClientId: MuseConfig.envJamendoClientId.trim().isNotEmpty
          ? MuseConfig.envJamendoClientId.trim()
          : storedJamendo.trim(),
      youtubeApiKey: MuseConfig.envYoutubeApiKey.trim().isNotEmpty
          ? MuseConfig.envYoutubeApiKey.trim()
          : storedYoutube.trim(),
    );
  }

  Future<void> saveLocalKeys({
    required String jamendoClientId,
    required String youtubeApiKey,
  }) async {
    if (_prefs != null) {
      await _prefs.setString(_jamendoKey, jamendoClientId.trim());
      await _prefs.setString(_youtubeKey, youtubeApiKey.trim());
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_jamendoKey, jamendoClientId.trim());
    await prefs.setString(_youtubeKey, youtubeApiKey.trim());
  }
}

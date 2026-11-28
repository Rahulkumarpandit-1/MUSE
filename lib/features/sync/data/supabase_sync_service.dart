import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight Supabase REST client for MUSE library cloud sync.
///
/// Uses the Supabase REST API directly (no `supabase_flutter` dependency)
/// with the existing `http` package for zero added bundle size.
///
/// Required Supabase setup:
/// 1. Create a Supabase project at https://supabase.com
/// 2. Enable anonymous auth in Authentication → Providers
/// 3. Run the following SQL in the SQL Editor:
///    ```sql
///    CREATE TABLE library_backups (
///      id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
///      user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
///      backup_data jsonb NOT NULL,
///      backup_version text NOT NULL DEFAULT '1',
///      device_name text DEFAULT 'MUSE',
///      created_at timestamptz DEFAULT now(),
///      updated_at timestamptz DEFAULT now()
///    );
///    ALTER TABLE library_backups ENABLE ROW LEVEL SECURITY;
///    CREATE POLICY "Users manage own backups" ON library_backups
///      FOR ALL USING (auth.uid() = user_id)
///      WITH CHECK (auth.uid() = user_id);
///    ```
class SupabaseSyncService {
  SupabaseSyncService({
    required String supabaseUrl,
    required this.supabaseAnonKey,
    http.Client? client,
  }) : supabaseUrl = supabaseUrl.trim().replaceFirst(RegExp(r'/+$'), ''),
       _ownsClient = client == null,
       _client = client ?? http.Client();

  /// Ready-to-run SQL schema & Row-Level Security policy for Supabase.
  static const String setupSql = '''
CREATE TABLE IF NOT EXISTS library_backups (
  id uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id uuid REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL,
  backup_data jsonb NOT NULL,
  backup_version text NOT NULL DEFAULT '1',
  device_name text DEFAULT 'MUSE',
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);
ALTER TABLE library_backups ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users manage own backups" ON library_backups
  FOR ALL USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);
''';

  final String supabaseUrl;
  final String supabaseAnonKey;
  final bool _ownsClient;
  final http.Client _client;

  static const _keyAccessToken = 'muse_supa_access_token';
  static const _keyRefreshToken = 'muse_supa_refresh_token';
  static const _keyUserId = 'muse_supa_user_id';
  static const _keyEmail = 'muse_supa_email';

  String? _accessToken;
  String? _refreshToken;
  String? _userId;
  String? _email;

  String? get userId => _userId;
  String? get email => _email;
  bool get isAuthenticated => _accessToken != null && _userId != null;

  Map<String, String> get _headers => {
    'apikey': supabaseAnonKey,
    'Authorization': 'Bearer ${_accessToken ?? supabaseAnonKey}',
    'Content-Type': 'application/json',
  };

  // ── Session Persistence ──────────────────────────────────────────────

  /// Restores a previously persisted Supabase session and refreshes the
  /// access token if a refresh token is available.
  Future<void> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _accessToken = prefs.getString(_keyAccessToken);
      _refreshToken = prefs.getString(_keyRefreshToken);
      _userId = prefs.getString(_keyUserId);
      _email = prefs.getString(_keyEmail);

      if (_refreshToken != null) {
        await _refreshAccessToken();
      }
    } catch (_) {
      // Silently fail — user can re-authenticate.
    }
  }

  Future<void> _persistSession() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      _accessToken != null
          ? prefs.setString(_keyAccessToken, _accessToken!)
          : prefs.remove(_keyAccessToken),
      _refreshToken != null
          ? prefs.setString(_keyRefreshToken, _refreshToken!)
          : prefs.remove(_keyRefreshToken),
      _userId != null
          ? prefs.setString(_keyUserId, _userId!)
          : prefs.remove(_keyUserId),
      _email != null
          ? prefs.setString(_keyEmail, _email!)
          : prefs.remove(_keyEmail),
    ]);
  }

  // ── Authentication ───────────────────────────────────────────────────

  /// Signs in anonymously. Requires anonymous auth enabled in Supabase.
  Future<void> signInAnonymously() async {
    final uri = Uri.parse('$supabaseUrl/auth/v1/signup');
    final response = await _client
        .post(
          uri,
          headers: {
            'apikey': supabaseAnonKey,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'data': <String, dynamic>{}}),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw SyncException(
        'Anonymous sign-in failed (${response.statusCode}). '
        'Enable anonymous auth in Supabase → Authentication → Providers.',
      );
    }

    _parseAuthResponse(response.body);
    await _persistSession();
  }

  /// Signs in or registers with email and password.
  Future<void> signInWithEmail(String email, String password) async {
    // Try password sign-in first.
    var uri = Uri.parse('$supabaseUrl/auth/v1/token?grant_type=password');
    var response = await _client
        .post(
          uri,
          headers: {
            'apikey': supabaseAnonKey,
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode == 400) {
      // Account may not exist — try sign-up.
      uri = Uri.parse('$supabaseUrl/auth/v1/signup');
      response = await _client
          .post(
            uri,
            headers: {
              'apikey': supabaseAnonKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(const Duration(seconds: 15));
    }

    if (response.statusCode != 200) {
      throw SyncException('Authentication failed (${response.statusCode}).');
    }

    _parseAuthResponse(response.body);
    if (_accessToken == null || _accessToken!.isEmpty) {
      throw SyncException(
        'Check your email to confirm your account, then sign in again.',
      );
    }
    _email = email;
    await _persistSession();
  }

  Future<void> _refreshAccessToken() async {
    if (_refreshToken == null) return;

    final uri = Uri.parse(
      '$supabaseUrl/auth/v1/token?grant_type=refresh_token',
    );
    try {
      final response = await _client
          .post(
            uri,
            headers: {
              'apikey': supabaseAnonKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refresh_token': _refreshToken}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        _parseAuthResponse(response.body);
        await _persistSession();
      } else {
        await _clearSession();
      }
    } catch (_) {
      await _clearSession();
    }
  }

  void _parseAuthResponse(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    _accessToken = json['access_token'] as String?;
    _refreshToken = json['refresh_token'] as String?;
    final user = json['user'] as Map<String, dynamic>?;
    _userId = user?['id'] as String?;
    final userEmail = user?['email'] as String?;
    if (userEmail != null && userEmail.isNotEmpty) {
      _email = userEmail;
    }
  }

  // ── Backup Operations ────────────────────────────────────────────────

  /// Uploads (upserts) a library backup to Supabase.
  Future<void> uploadBackup(Map<String, dynamic> libraryData) async {
    if (!isAuthenticated) throw SyncException('Not signed in.');

    // Check for existing backup.
    final checkUri = Uri.parse(
      '$supabaseUrl/rest/v1/library_backups?user_id=eq.$_userId&select=id',
    );
    final checkResp = await _client
        .get(checkUri, headers: _headers)
        .timeout(const Duration(seconds: 15));

    final existing = checkResp.statusCode == 200
        ? (jsonDecode(checkResp.body) as List)
        : <dynamic>[];

    final payload = jsonEncode({
      'user_id': _userId,
      'backup_data': libraryData,
      'backup_version': '1',
      'device_name': 'MUSE',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });

    final http.Response writeResp;
    if (existing.isNotEmpty) {
      final id = (existing.first as Map)['id'];
      writeResp = await _client
          .patch(
            Uri.parse('$supabaseUrl/rest/v1/library_backups?id=eq.$id'),
            headers: _headers,
            body: payload,
          )
          .timeout(const Duration(seconds: 20));
    } else {
      writeResp = await _client
          .post(
            Uri.parse('$supabaseUrl/rest/v1/library_backups'),
            headers: {..._headers, 'Prefer': 'return=minimal'},
            body: payload,
          )
          .timeout(const Duration(seconds: 20));
    }

    if (writeResp.statusCode >= 300) {
      throw SyncException(
        'Upload failed (${writeResp.statusCode}). '
        'Ensure the library_backups table exists with RLS enabled.',
      );
    }
  }

  /// Downloads the most recent cloud backup for the current user.
  Future<Map<String, dynamic>?> downloadLatestBackup() async {
    if (!isAuthenticated) throw SyncException('Not signed in.');

    final uri = Uri.parse(
      '$supabaseUrl/rest/v1/library_backups'
      '?user_id=eq.$_userId'
      '&order=updated_at.desc'
      '&limit=1'
      '&select=backup_data,updated_at',
    );
    final response = await _client
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      throw SyncException('Download failed (${response.statusCode}).');
    }

    final rows = jsonDecode(response.body) as List;
    if (rows.isEmpty) return null;

    return (rows.first as Map<String, dynamic>)['backup_data']
        as Map<String, dynamic>?;
  }

  // ── Sign Out ─────────────────────────────────────────────────────────

  /// Clears the local session. Does not revoke the Supabase token.
  Future<void> signOut() async {
    await _clearSession();
  }

  Future<void> _clearSession() async {
    _accessToken = null;
    _refreshToken = null;
    _userId = null;
    _email = null;
    await _persistSession();
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

/// Exception thrown by [SupabaseSyncService] operations.
class SyncException implements Exception {
  SyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

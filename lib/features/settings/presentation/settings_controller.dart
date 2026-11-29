import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/muse_theme.dart';
import '../../../data/models/lyrics.dart';
import '../../home/presentation/home_controller.dart';
import '../../player/presentation/player_controller.dart';
import '../../recommendations/presentation/recommendations_controller.dart';

/// User's primary music feed language preference.
///
/// Defaults to [english] and adapts dynamically when the listener spends
/// heavy recent listening sessions in another language, unless reset via
/// [MuseSettingsController.resetDiscoveryFeed].
enum MuseMusicLanguagePref {
  english('english', 'English'),
  hindi('hindi', 'Hindi'),
  mixed('mixed', 'Both');

  const MuseMusicLanguagePref(this.id, this.label);
  final String id;
  final String label;

  static MuseMusicLanguagePref fromId(String? id) {
    return MuseMusicLanguagePref.values.firstWhere(
      (e) => e.id == id,
      orElse: () => MuseMusicLanguagePref.english,
    );
  }
}

/// Persisted visual & playback preferences controllable live from Settings.
@immutable
class MuseSettingsPreferences {
  const MuseSettingsPreferences({
    this.accentPalette = MuseAccentPalette.amberGold,
    this.autoPlaySimilar = true,
    this.openPlayerOnPlay = true,
    this.sleepTimerMinutes,
    this.sleepTimerEndOfTrack = false,
    this.primaryLyricsProvider = MuseLyricsProviderPref.auto,
    this.preferredLanguage = MuseMusicLanguagePref.english,
    this.feedResetEpochMs = 0,
  });

  final MuseAccentPalette accentPalette;
  final bool autoPlaySimilar;
  final bool openPlayerOnPlay;
  final int? sleepTimerMinutes;
  final bool sleepTimerEndOfTrack;
  final MuseLyricsProviderPref primaryLyricsProvider;
  final MuseMusicLanguagePref preferredLanguage;
  final int feedResetEpochMs;

  bool get hasSleepTimer =>
      sleepTimerEndOfTrack ||
      (sleepTimerMinutes != null && sleepTimerMinutes! > 0);

  String get sleepTimerBadgeLabel {
    if (sleepTimerEndOfTrack) return 'End of song';
    if (sleepTimerMinutes != null && sleepTimerMinutes! > 0) {
      return '${sleepTimerMinutes}m set';
    }
    return 'Off';
  }

  MuseSettingsPreferences copyWith({
    MuseAccentPalette? accentPalette,
    bool? autoPlaySimilar,
    bool? openPlayerOnPlay,
    int? sleepTimerMinutes,
    bool clearSleepTimer = false,
    bool? sleepTimerEndOfTrack,
    MuseLyricsProviderPref? primaryLyricsProvider,
    MuseMusicLanguagePref? preferredLanguage,
    int? feedResetEpochMs,
  }) {
    return MuseSettingsPreferences(
      accentPalette: accentPalette ?? this.accentPalette,
      autoPlaySimilar: autoPlaySimilar ?? this.autoPlaySimilar,
      openPlayerOnPlay: openPlayerOnPlay ?? this.openPlayerOnPlay,
      sleepTimerMinutes: clearSleepTimer
          ? null
          : (sleepTimerMinutes ?? this.sleepTimerMinutes),
      sleepTimerEndOfTrack: clearSleepTimer
          ? false
          : (sleepTimerEndOfTrack ?? this.sleepTimerEndOfTrack),
      primaryLyricsProvider:
          primaryLyricsProvider ?? this.primaryLyricsProvider,
      preferredLanguage: preferredLanguage ?? this.preferredLanguage,
      feedResetEpochMs: feedResetEpochMs ?? this.feedResetEpochMs,
    );
  }
}

class MuseSettingsController extends Notifier<MuseSettingsPreferences> {
  static const _paletteKey = 'muse_pref_accent_palette';
  static const _autoPlayKey = 'muse_pref_auto_play_similar';
  static const _openPlayerKey = 'muse_pref_open_player_on_play';
  static const _lyricsProviderKey = 'muse_pref_primary_lyrics_provider';
  static const _musicLanguageKey = 'muse_pref_music_language';
  static const _feedResetEpochKey = 'muse_pref_feed_reset_epoch_ms';

  Timer? _sleepTimer;
  bool _disposed = false;

  @override
  MuseSettingsPreferences build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _sleepTimer?.cancel();
    });
    if (kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST')) {
      Future.microtask(_load);
    }
    return const MuseSettingsPreferences();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final palette = MuseAccentPalette.fromId(prefs.getString(_paletteKey));
      final autoPlay = prefs.getBool(_autoPlayKey) ?? true;
      final openPlayer = prefs.getBool(_openPlayerKey) ?? true;
      final lyricsPref = MuseLyricsProviderPref.fromId(
        prefs.getString(_lyricsProviderKey),
      );
      final langPref = MuseMusicLanguagePref.fromId(
        prefs.getString(_musicLanguageKey),
      );
      final feedResetEpoch = prefs.getInt(_feedResetEpochKey) ?? 0;
      state = MuseSettingsPreferences(
        accentPalette: palette,
        autoPlaySimilar: autoPlay,
        openPlayerOnPlay: openPlayer,
        primaryLyricsProvider: lyricsPref,
        preferredLanguage: langPref,
        feedResetEpochMs: feedResetEpoch,
      );
      if (ref.read(playerProvider).infiniteQueueEnabled != autoPlay) {
        ref.read(playerProvider.notifier).toggleInfiniteQueue();
      }
    } catch (_) {}
  }

  Future<void> setAccentPalette(MuseAccentPalette palette) async {
    state = state.copyWith(accentPalette: palette);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_paletteKey, palette.id);
    } catch (_) {}
  }

  Future<void> setPrimaryLyricsProvider(MuseLyricsProviderPref pref) async {
    state = state.copyWith(primaryLyricsProvider: pref);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lyricsProviderKey, pref.id);
    } catch (_) {}
  }

  /// Switches the user's primary feed language (`english`, `hindi`, `mixed`),
  /// clears cached home shelves, and refreshes discovery immediately.
  Future<void> setPreferredLanguage(MuseMusicLanguagePref language) async {
    if (state.preferredLanguage == language) return;
    state = state.copyWith(preferredLanguage: language);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_musicLanguageKey, language.id);
    } catch (_) {}
    await _refreshDiscoveryFeeds();
  }

  /// Clears previous home feed caches and marks the current timestamp so
  /// older listening history no longer pulls Home away from [preferredLanguage].
  Future<void> resetDiscoveryFeed() async {
    final epoch = DateTime.now().millisecondsSinceEpoch;
    state = state.copyWith(feedResetEpochMs: epoch);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_feedResetEpochKey, epoch);
    } catch (_) {}
    await clearCaches();
    await _refreshDiscoveryFeeds();
  }

  Future<void> _refreshDiscoveryFeeds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where(
        (k) => k.startsWith('muse_home_cache_'),
      );
      for (final k in keys.toList()) {
        await prefs.remove(k);
      }
    } catch (_) {}

    ref.invalidate(globalTopSongsProvider);
    ref.invalidate(electroFeedProvider);
    ref.invalidate(topArtistDiscoveryProvider);
    ref.invalidate(recommendationsProvider);

    if (ref.read(homeAutoLoadProvider)) {
      await ref
          .read(homeDiscoveryProvider.notifier)
          .loadForFilter('All', forceRefresh: true);
    }
  }

  Future<void> setAutoPlaySimilar(bool enabled) async {
    state = state.copyWith(autoPlaySimilar: enabled);
    if (ref.read(playerProvider).infiniteQueueEnabled != enabled) {
      ref.read(playerProvider.notifier).toggleInfiniteQueue();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoPlayKey, enabled);
    } catch (_) {}
  }

  Future<void> setOpenPlayerOnPlay(bool enabled) async {
    state = state.copyWith(openPlayerOnPlay: enabled);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_openPlayerKey, enabled);
    } catch (_) {}
  }

  void setSleepTimer(int? minutes, {bool endOfTrack = false}) {
    _sleepTimer?.cancel();
    if (endOfTrack) {
      state = state.copyWith(clearSleepTimer: true, sleepTimerEndOfTrack: true);
      return;
    }
    if (minutes == null || minutes <= 0) {
      state = state.copyWith(clearSleepTimer: true);
      return;
    }
    state = state.copyWith(
      sleepTimerMinutes: minutes,
      sleepTimerEndOfTrack: false,
    );
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      if (_disposed) return;
      state = state.copyWith(clearSleepTimer: true);
      if (ref.read(playerProvider).isPlaying) {
        ref.read(playerProvider.notifier).togglePlayPause();
      }
    });
  }

  void consumeEndOfTrackSleepTimer() {
    if (!state.sleepTimerEndOfTrack) return;
    _sleepTimer?.cancel();
    state = state.copyWith(clearSleepTimer: true);
  }

  Future<void> clearCaches() async {
    PaintingBinding.instance.imageCache.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where(
        (k) =>
            k.startsWith('muse_home_cache_') ||
            k == 'muse_yt_resolved_cache_v1',
      );
      for (final k in keys.toList()) {
        await prefs.remove(k);
      }
      ref.invalidate(globalTopSongsProvider);
      ref.invalidate(electroFeedProvider);
    } catch (_) {}
  }
}

final settingsPreferencesProvider =
    NotifierProvider<MuseSettingsController, MuseSettingsPreferences>(
      MuseSettingsController.new,
    );

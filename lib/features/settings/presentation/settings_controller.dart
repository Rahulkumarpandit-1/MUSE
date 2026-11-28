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
  });

  final MuseAccentPalette accentPalette;
  final bool autoPlaySimilar;
  final bool openPlayerOnPlay;
  final int? sleepTimerMinutes;
  final bool sleepTimerEndOfTrack;
  final MuseLyricsProviderPref primaryLyricsProvider;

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
    );
  }
}

class MuseSettingsController extends Notifier<MuseSettingsPreferences> {
  static const _paletteKey = 'muse_pref_accent_palette';
  static const _autoPlayKey = 'muse_pref_auto_play_similar';
  static const _openPlayerKey = 'muse_pref_open_player_on_play';
  static const _lyricsProviderKey = 'muse_pref_primary_lyrics_provider';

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
      state = MuseSettingsPreferences(
        accentPalette: palette,
        autoPlaySimilar: autoPlay,
        openPlayerOnPlay: openPlayer,
        primaryLyricsProvider: lyricsPref,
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

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import '../features/player/data/audio_engine.dart';
import '../features/player/data/muse_audio_handler.dart';

/// One-time setup that runs before the first frame.
///
/// Initializes the Windows `media_kit` backend for `just_audio` and sets up
/// `audio_service` for Android background playback & media notification
/// controls.
Future<AudioEngine> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize libmpv audio backend on Windows desktop.
  if (!kIsWeb && Platform.isWindows) {
    JustAudioMediaKit.ensureInitialized(windows: true, linux: false);
    JustAudioMediaKit.title = 'MUSE';
  }

  // Lock the status-bar style to light icons on dark background.
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Color(0xFF161619),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Allow portrait and landscape on tablets / desktop.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  return initializePlatformAudioEngine();
}

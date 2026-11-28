import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/theme.dart';
import '../features/player/data/audio_engine.dart';
import '../features/player/presentation/player_controller.dart';
import '../shared/widgets/muse_splash_overlay.dart';
import 'router.dart';

/// Root widget for the MUSE application.
///
/// Wraps everything in a [ProviderScope] (Riverpod) and
/// applies the custom MUSE dark theme.
class MuseApp extends StatefulWidget {
  const MuseApp({this.audioEngine, super.key});

  final AudioEngine? audioEngine;

  @override
  State<MuseApp> createState() => _MuseAppState();
}

class _MuseAppState extends State<MuseApp> {
  late final GoRouter _router = createRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        if (widget.audioEngine != null)
          audioEngineProvider.overrideWithValue(widget.audioEngine!),
      ],
      child: MaterialApp.router(
        title: 'MUSE',
        debugShowCheckedModeBanner: false,
        theme: MuseTheme.dark,
        routerConfig: _router,
        builder: (_, child) =>
            MuseSplashOverlay(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}

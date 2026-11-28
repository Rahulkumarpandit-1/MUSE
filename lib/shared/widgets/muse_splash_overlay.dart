import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/muse_colors.dart';
import '../../core/theme/muse_spacing.dart';
import 'glass_container.dart';
import 'muse_logo.dart';

/// Smooth obsidian animated launch splash shown briefly when starting MUSE.
///
/// Automatically bypassed inside `flutter test` so widget tests execute
/// deterministically without animation timer delays.
class MuseSplashOverlay extends StatefulWidget {
  const MuseSplashOverlay({required this.child, super.key});

  final Widget child;

  @override
  State<MuseSplashOverlay> createState() => _MuseSplashOverlayState();
}

class _MuseSplashOverlayState extends State<MuseSplashOverlay>
    with SingleTickerProviderStateMixin {
  late final bool _skipSplash =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
  late final AnimationController _ctrl;
  late final Animation<double> _scale;
  late final Animation<double> _fadeIn;
  bool _dismissed = false;
  bool _fadingOut = false;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    if (_skipSplash) {
      _dismissed = true;
      return;
    }

    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _scale = Tween<double>(
      begin: 0.84,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack));
    _fadeIn = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));

    _ctrl.forward();
    _holdTimer = Timer(const Duration(milliseconds: 950), () {
      if (!mounted) return;
      setState(() => _fadingOut = true);
      Timer(const Duration(milliseconds: 360), () {
        if (mounted) setState(() => _dismissed = true);
      });
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    if (!_skipSplash) _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    // Keep widget.child in a permanent Stack slot even after _dismissed so the
    // root Navigator / Overlay / MediaQuery tree is never reparented mid-session.
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!_dismissed)
          IgnorePointer(
            ignoring: _fadingOut,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 360),
              opacity: _fadingOut ? 0.0 : 1.0,
              child: MuseAmbientBackdrop(
                child: Center(
                  child: AnimatedBuilder(
                    animation: _ctrl,
                    builder: (context, _) => Opacity(
                      opacity: _fadeIn.value,
                      child: Transform.scale(
                        scale: _scale.value,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const MuseLogoMark(size: 96),
                            const SizedBox(height: MuseSpacing.xl),
                            Text(
                              'MUSE',
                              style: textTheme.displaySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: 6.0,
                                color: MuseColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: MuseSpacing.xs),
                            Text(
                              'Songs · Mixes · Discovery',
                              style: textTheme.bodyMedium?.copyWith(
                                color: MuseColors.primaryLight,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

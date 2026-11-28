import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/radio_station.dart';
import '../../../data/providers/music_provider.dart';
import '../../../data/providers/radio_browser_provider.dart';
import '../../../shared/state/app_providers.dart';
import '../../player/domain/playback_models.dart';
import '../../player/presentation/player_controller.dart';
import '../../search/presentation/search_providers.dart';
import '../data/radio_discovery_service.dart';
import '../domain/radio_models.dart';

/// Controls whether [RadioController] automatically loads live stations on startup.
///
/// Enabled in real Android/Windows builds and skipped by default inside headless
/// `flutter test` unless explicitly overridden in Radio tests.
final radioAutoLoadProvider = Provider<bool>((ref) {
  return !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');
});

/// Live [RadioDirectoryProvider] backed by [RadioBrowserProvider].
final radioDirectoryProvider = Provider<RadioDirectoryProvider>((ref) {
  return RadioBrowserProvider(httpClient: ref.watch(museHttpClientProvider));
});

/// Radio & discovery generator service.
final radioDiscoveryServiceProvider = Provider<RadioDiscoveryService>((ref) {
  return RadioDiscoveryService(
    radioProvider: ref.watch(radioDirectoryProvider),
    searchRepository: ref.watch(unifiedSearchRepositoryProvider),
  );
});

/// Immutable UI state for [RadioScreen].
@immutable
class RadioState {
  const RadioState({
    this.mode = RadioMode.artist,
    this.activeFacet = 'The Weeknd',
    this.isLoading = false,
    this.mix,
    this.errorMessage,
  });

  final RadioMode mode;
  final String activeFacet;
  final bool isLoading;
  final GeneratedRadioMix? mix;
  final String? errorMessage;

  RadioState copyWith({
    RadioMode? mode,
    String? activeFacet,
    bool? isLoading,
    GeneratedRadioMix? mix,
    bool clearMix = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return RadioState(
      mode: mode ?? this.mode,
      activeFacet: activeFacet ?? this.activeFacet,
      isLoading: isLoading ?? this.isLoading,
      mix: clearMix ? null : (mix ?? this.mix),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Manages Radio modes, facet filters, continuous mix generation, and playback.
class RadioController extends Notifier<RadioState> {
  int _requestSequence = 0;
  bool _disposed = false;

  @override
  RadioState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);

    final shouldAutoLoad = ref.read(radioAutoLoadProvider);
    if (shouldAutoLoad) {
      Future.microtask(
        () => startArtistRadio(
          RadioDiscoveryPresets.sampleArtists.first,
          autoPlay: false,
        ),
      );
      return const RadioState(isLoading: true);
    }

    return const RadioState();
  }

  Future<void> loadPopularStations() async {
    final seq = ++_requestSequence;
    state = state.copyWith(
      mode: RadioMode.stations,
      activeFacet: '',
      isLoading: true,
      clearError: true,
    );

    try {
      final mix = await ref
          .read(radioDiscoveryServiceProvider)
          .loadPopularStations();
      if (_disposed || seq != _requestSequence) return;
      state = state.copyWith(isLoading: false, mix: mix, clearError: true);
    } catch (e) {
      if (_disposed || seq != _requestSequence) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to load radio directory: $e',
      );
    }
  }

  void setMode(RadioMode mode) {
    if (state.mode == mode) return;
    final defaultFacet = switch (mode) {
      RadioMode.stations => '',
      RadioMode.genre => RadioDiscoveryPresets.genres.first,
      RadioMode.language => RadioDiscoveryPresets.languages.first,
      RadioMode.country => RadioDiscoveryPresets.countries.first,
      RadioMode.extendedMixes =>
        RadioDiscoveryPresets.extendedMixCategories.first,
      RadioMode.artist => '',
    };

    state = state.copyWith(
      mode: mode,
      activeFacet: defaultFacet,
      clearError: true,
    );
    if (mode == RadioMode.stations) {
      loadPopularStations();
    } else if (defaultFacet.isNotEmpty) {
      loadFacetMix(mode: mode, facet: defaultFacet);
    }
  }

  Future<void> loadFacetMix({
    required RadioMode mode,
    required String facet,
    bool autoPlay = false,
  }) async {
    final seq = ++_requestSequence;
    state = state.copyWith(
      mode: mode,
      activeFacet: facet,
      isLoading: true,
      clearError: true,
    );

    try {
      final mix = await ref
          .read(radioDiscoveryServiceProvider)
          .generateFacetRadio(mode: mode, facet: facet);
      if (_disposed || seq != _requestSequence) return;
      state = state.copyWith(isLoading: false, mix: mix, clearError: true);
      if (autoPlay && mix.hasPlayableItems) {
        await playMix(mix);
      }
    } catch (e) {
      if (_disposed || seq != _requestSequence) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to generate ${mode.title}: $e',
      );
    }
  }

  Future<void> startArtistRadio(
    String artistName, {
    List<String> genres = const [],
    String? country,
    bool autoPlay = true,
  }) async {
    final clean = artistName.trim();
    if (clean.isEmpty) return;

    final seq = ++_requestSequence;
    state = state.copyWith(
      mode: RadioMode.artist,
      activeFacet: clean,
      isLoading: true,
      clearError: true,
    );

    try {
      final mix = await ref
          .read(radioDiscoveryServiceProvider)
          .buildArtistRadio(
            artistName: clean,
            seedGenres: genres,
            country: country,
          );
      if (_disposed || seq != _requestSequence) return;
      state = state.copyWith(isLoading: false, mix: mix, clearError: true);
      if (autoPlay && mix.hasPlayableItems) {
        await playMix(mix);
      }
    } catch (e) {
      if (_disposed || seq != _requestSequence) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to build Artist Radio for "$clean": $e',
      );
    }
  }

  Future<void> playMix(GeneratedRadioMix mix, {int startIndex = 0}) {
    return ref
        .read(playerProvider.notifier)
        .playQueue(mix.playableItems, startIndex: startIndex);
  }

  Future<bool> playStation(
    RadioStation station,
    List<RadioStation> allStations,
  ) async {
    if (!station.isPlayable) return false;
    final playable = allStations
        .where((s) => s.isPlayable)
        .map(PlayableItem.fromStation)
        .toList();
    await ref
        .read(playerProvider.notifier)
        .playItem(PlayableItem.fromStation(station), queue: playable);
    return true;
  }
}

final radioControllerProvider = NotifierProvider<RadioController, RadioState>(
  RadioController.new,
);

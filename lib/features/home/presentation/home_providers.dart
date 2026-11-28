import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds the active Home discovery filter pill (e.g. `'All'`, `'Jazz'`).
class HomeFilterNotifier extends Notifier<String> {
  @override
  String build() => 'All';

  void select(String filter) {
    state = state == filter && filter != 'All' ? 'All' : filter;
  }

  void reset() => state = 'All';
}

final homeFilterProvider = NotifierProvider<HomeFilterNotifier, String>(
  HomeFilterNotifier.new,
);

/// Tracks whether the optional YouTube API key banner on Home was dismissed.
class HomeBannerDismissedNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void dismiss() => state = true;
}

final homeBannerDismissedProvider =
    NotifierProvider<HomeBannerDismissedNotifier, bool>(
      HomeBannerDismissedNotifier.new,
    );

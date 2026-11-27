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

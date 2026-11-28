import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:muse/core/errors/app_failure.dart';
import 'package:muse/core/theme/theme.dart';
import 'package:muse/data/models/models.dart';
import 'package:muse/data/providers/providers.dart';
import 'package:muse/features/search/presentation/search_providers.dart';
import 'package:muse/features/search/presentation/search_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/preview_search_providers.dart';

class _ErrorPreviewProvider implements SearchableMusicProvider {
  const _ErrorPreviewProvider();

  @override
  MusicProviderType get providerType => MusicProviderType.youtube;

  @override
  String get displayName => 'YouTube';

  @override
  bool get isLiveIntegration => false;

  @override
  Future<ProviderSearchOutcome> search(SearchQuery query) async {
    throw const NetworkFailure(message: 'Simulated outage');
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestSearchApp({
    List<SearchableMusicProvider>? providersOverride,
  }) {
    return ProviderScope(
      overrides: [
        if (providersOverride != null)
          searchableProvidersProvider.overrideWithValue(providersOverride),
      ],
      child: MaterialApp(theme: MuseTheme.dark, home: const SearchScreen()),
    );
  }

  testWidgets('SearchScreen displays idle discovery chips and runs searches', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      buildTestSearchApp(providersOverride: createPreviewSearchProviders()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Quick Discovery'), findsOneWidget);
    expect(find.text('Browse by Category'), findsOneWidget);
    expect(find.text('Artist Song Stations'), findsOneWidget);
    // Removed Stations entity filter chip from Search screen.
    expect(find.widgetWithText(ChoiceChip, 'Stations'), findsNothing);

    // Submit query via search TextField.
    await tester.enterText(find.byType(TextField), 'Midnight');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    // Displays deduplicated track and merged badge ("Jamendo +1").
    expect(find.text('Midnight Horizon'), findsOneWidget);
    expect(find.text('Jamendo +1'), findsOneWidget);

    // Clearing search reveals Recent Searches with persisted "Midnight" entry.
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Recent Searches'), findsOneWidget);
    expect(find.text('Midnight'), findsOneWidget);
  });

  testWidgets(
    'SearchScreen shows empty state and non-blocking provider errors',
    (tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = [
        createPreviewSearchProviders().first,
        const _ErrorPreviewProvider(),
      ];

      await tester.pumpWidget(buildTestSearchApp(providersOverride: providers));
      await tester.pumpAndSettle();

      // Searching "Jazz" shows partial failure warning + healthy Jamendo result.
      await tester.enterText(find.byType(TextField), 'Jazz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Some sources could not respond: YouTube'),
        findsOneWidget,
      );
      expect(find.text('Velvet Brass'), findsOneWidget);

      // Searching unmatched text shows Empty State.
      await tester.enterText(find.byType(TextField), 'NonexistentQueryXYZ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(find.text('No matches for "NonexistentQueryXYZ"'), findsOneWidget);
      expect(find.text('Reset Filters'), findsOneWidget);
    },
  );
}

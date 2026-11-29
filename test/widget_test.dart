import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:muse/app/app.dart';
import 'package:muse/core/theme/theme.dart';
import 'package:muse/shared/widgets/player_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    // Prevent GoogleFonts from making live HTTP calls during headless tests.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  void setViewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('MuseApp applies custom dark design system', (tester) async {
    setViewport(tester, const Size(400, 800));

    await tester.pumpWidget(const MuseApp());
    await tester.pumpAndSettle();

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.theme?.scaffoldBackgroundColor, MuseColors.background);
    expect(materialApp.theme?.colorScheme.primary, MuseColors.primary);
    expect(materialApp.theme?.brightness, Brightness.dark);
  });

  testWidgets(
    'Mobile layout renders bottom navigation, shows mini-player on play, and switches tabs',
    (tester) async {
      setViewport(tester, const Size(400, 800));

      await tester.pumpWidget(const MuseApp());
      await tester.pumpAndSettle();

      // Home tab renders without desktop sidebar; mini-player is hidden until playing.
      expect(find.text('MUSE'), findsNothing);
      expect(find.text('Play Something'), findsOneWidget);

      // Tap a playable Quick Pick to start playback and reveal mobile mini-player.
      await tester.tap(find.text('Global Pop Hits').first);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MusePlayerBar),
          matching: find.text('Blinding Lights'),
        ),
        findsOneWidget,
      );

      // Scroll slightly to confirm lower discovery sections render smoothly.
      await tester.scrollUntilVisible(
        find.text('Recently Played'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Recently Played'), findsOneWidget);

      // Switch to Search.
      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      expect(find.text('Browse by Category'), findsOneWidget);

      // Switch to Radio tab (Singer Stations & Mixes).
      await tester.tap(find.text('Radio').last);
      await tester.pumpAndSettle();
      expect(find.text('Singer Stations & Mixes'), findsOneWidget);

      // Switch to Library.
      await tester.tap(find.text('Library').last);
      await tester.pumpAndSettle();
      expect(find.text('Your Library'), findsOneWidget);
    },
  );

  testWidgets(
    'Medium layout (600-839 px) renders collapsed rail & player bar',
    (tester) async {
      setViewport(tester, const Size(720, 760));

      await tester.pumpWidget(const MuseApp());
      await tester.pumpAndSettle();

      // Collapsed rail hides text brand label and shows icon tooltips instead.
      expect(find.text('MUSE'), findsNothing);
      expect(find.byTooltip('Home'), findsOneWidget);
      expect(find.byTooltip('Search'), findsOneWidget);
      expect(find.byTooltip('Radio'), findsOneWidget);
      expect(find.byTooltip('Library'), findsOneWidget);
      expect(find.byTooltip('Settings'), findsNWidgets(2));

      await tester.tap(find.byTooltip('Settings').first);
      await tester.pumpAndSettle();
      expect(find.text('Music & Audio'), findsOneWidget);
      expect(find.text('Theme & Appearance'), findsOneWidget);
    },
  );

  testWidgets('Desktop layout renders expanded sidebar, player bar & Home UI', (
    tester,
  ) async {
    setViewport(tester, const Size(1280, 800));

    await tester.pumpWidget(const MuseApp());
    await tester.pumpAndSettle();

    // Desktop sidebar and idle player bar render cleanly.
    expect(find.text('MUSE'), findsOneWidget);
    expect(find.text('Nothing playing'), findsOneWidget);
    expect(find.text('Play Something'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Recently Played'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Recently Played'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('English Pop Mix'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Personalized Mixes'), findsAtLeastNWidgets(2));

    // Scroll back up to genre filter chips before toggling filter.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home_filter_R&B')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );

    // Selecting a Home filter chip updates the visible tracks.
    await tester.tap(find.byKey(const ValueKey('home_filter_R&B')));
    await tester.pumpAndSettle();

    // Scroll down to Recommended Tracks inside Home's CustomScrollView.
    await tester.scrollUntilVisible(
      find.text('Snooze'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Snooze'), findsOneWidget);
    expect(find.text('Blinding Lights'), findsNothing);

    // Selecting another track updates the persistent bottom player bar.
    await tester.tap(find.text('Snooze').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MusePlayerBar),
        matching: find.text('Snooze'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MusePlayerBar),
        matching: find.text('SZA'),
      ),
      findsOneWidget,
    );

    // Navigate to Settings via sidebar and verify live theme palette options.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Music & Audio'), findsOneWidget);
    expect(find.text('Violet Pulse'), findsOneWidget);
    await tester.tap(find.text('Violet Pulse'));
    await tester.pumpAndSettle();

    // Navigate to Library via sidebar and verify glass dashboard grid cards.
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('Your Library'), findsOneWidget);
    expect(find.text('Liked Songs'), findsAtLeastNWidgets(1));
    expect(find.text('Offline Downloads'), findsOneWidget);
    expect(find.text('Saved Radio Stations'), findsOneWidget);
  });
}

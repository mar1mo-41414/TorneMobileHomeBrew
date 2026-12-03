/// Tests for the start tab and the shell's lazy tab
/// mounting (state.dart's StartTabNotifier, app_shell.dart):
/// a stored start tab opens the app on that tab, an absent
/// or corrupt value opens on Home, and screens are built
/// only from their first visit on.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/app_shell.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/home_screen.dart';
import 'package:tmhb/ui/live_screen.dart';
import 'package:tmhb/ui/titles_screen.dart';

void main() {
  group('parseStartTab', () {
    test('reads a valid index', () {
      expect(parseStartTab('0'), AppTabs.home);
      expect(parseStartTab('3'), AppTabs.titles);
      expect(parseStartTab('5'), AppTabs.settings);
    });

    test('falls back to Home for anything else', () {
      expect(parseStartTab(null), AppTabs.home);
      expect(parseStartTab(''), AppTabs.home);
      expect(parseStartTab('abc'), AppTabs.home);
      expect(parseStartTab('6'), AppTabs.home);
      expect(parseStartTab('-1'), AppTabs.home);
    });
  });

  Future<void> pumpShell(WidgetTester tester, {String? startTab}) async {
    final store = InMemoryKeyValueStore();
    if (startTab != null) await store.write('start_tab', startTab);
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('only the home screen is built at launch by default', (
    tester,
  ) async {
    await pumpShell(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(LiveScreen), findsNothing);
    expect(find.byType(TitlesScreen), findsNothing);
    expect(find.byType(EpgScreen), findsNothing);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, AppTabs.home);
  });

  testWidgets('a stored start tab opens the app on that tab', (tester) async {
    await pumpShell(tester, startTab: '3');
    expect(find.byType(TitlesScreen), findsOneWidget);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, AppTabs.titles);
    // Unvisited screens are still unbuilt.
    expect(find.byType(EpgScreen), findsNothing);
  });

  testWidgets('a corrupt stored start tab opens on Home', (tester) async {
    await pumpShell(tester, startTab: '99');
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, AppTabs.home);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('visiting a tab builds it, and it stays built', (tester) async {
    await pumpShell(tester);
    expect(find.byType(TitlesScreen), findsNothing);
    await tester.tap(find.text('録画済み'));
    await tester.pumpAndSettle();
    expect(find.byType(TitlesScreen), findsOneWidget);
    await tester.tap(find.text('ホーム'));
    await tester.pumpAndSettle();
    // Back on Home, the visited titles screen stays in
    // the stack (IndexedStack keeps it; it is offstage,
    // so the finder needs the offstage skip off).
    expect(find.byType(TitlesScreen, skipOffstage: false), findsOneWidget);
  });
}

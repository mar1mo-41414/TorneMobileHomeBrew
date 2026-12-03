/// Selectable app icons (plan 173): the choice ids and their
/// fallback, the persisted provider (including restore in a
/// fresh container), the method-channel switcher, the picker
/// screen, and the settings tile that is shown unconditionally
/// (unlike the Nasuka suffix setting next to it).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/app_icon.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/app_icon_screen.dart';
import 'package:tmhb/ui/feature_credits.dart';
import 'package:tmhb/ui/settings_screen.dart';

/// Lets the notifiers' asynchronous restore / write-back settle.
Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

class FakeAppIconSwitcher implements AppIconSwitcher {
  FakeAppIconSwitcher({this.supported = true, this.applyResult = true});

  final bool supported;
  bool applyResult;
  final List<AppIconChoice> applied = [];

  @override
  bool get isSupported => supported;

  @override
  Future<bool> apply(AppIconChoice choice) async {
    applied.add(choice);
    return applyResult;
  }
}

ProviderContainer containerWith(
  InMemoryKeyValueStore store,
  AppIconSwitcher switcher,
) {
  final container = ProviderContainer(
    overrides: [
      keyValueStoreProvider.overrideWithValue(store),
      appIconSwitcherProvider.overrideWithValue(switcher),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('choice ids', () {
    test('round-trip through storage ids', () {
      for (final choice in AppIconChoice.values) {
        expect(AppIconChoice.fromId(choice.id), choice);
      }
    });

    test('unknown and missing ids fall back to the default', () {
      expect(AppIconChoice.fromId(null), AppIconChoice.newIcon);
      expect(AppIconChoice.fromId(''), AppIconChoice.newIcon);
      expect(AppIconChoice.fromId('bogus'), AppIconChoice.newIcon);
    });
  });

  group('choice provider', () {
    test('defaults to the new icon and persists a change', () async {
      final store = InMemoryKeyValueStore();
      final switcher = FakeAppIconSwitcher();
      final container = containerWith(store, switcher);
      expect(container.read(appIconChoiceProvider), AppIconChoice.newIcon);

      final applied = await container
          .read(appIconChoiceProvider.notifier)
          .set(AppIconChoice.legacy);
      expect(applied, isTrue);
      expect(container.read(appIconChoiceProvider), AppIconChoice.legacy);
      expect(await store.read(AppIconChoiceNotifier.storageKey), 'legacy');
      expect(switcher.applied, [AppIconChoice.legacy]);
    });

    test('a stored choice is restored in a fresh container', () async {
      final store = InMemoryKeyValueStore();
      await store.write(AppIconChoiceNotifier.storageKey, 'illustration');
      final container = containerWith(store, FakeAppIconSwitcher());
      container.read(appIconChoiceProvider);
      await flush();
      expect(container.read(appIconChoiceProvider), AppIconChoice.illustration);
    });

    test('a refused switch rolls the choice back', () async {
      final store = InMemoryKeyValueStore();
      final switcher = FakeAppIconSwitcher(applyResult: false);
      final container = containerWith(store, switcher);

      final applied = await container
          .read(appIconChoiceProvider.notifier)
          .set(AppIconChoice.legacy);
      expect(applied, isFalse);
      expect(switcher.applied, [AppIconChoice.legacy]);
      expect(container.read(appIconChoiceProvider), AppIconChoice.newIcon);
      expect(await store.read(AppIconChoiceNotifier.storageKey), 'new');
    });

    test('a refused switch rolls back to the choice in force', () async {
      final store = InMemoryKeyValueStore();
      final switcher = FakeAppIconSwitcher();
      final container = containerWith(store, switcher);
      expect(
        await container
            .read(appIconChoiceProvider.notifier)
            .set(AppIconChoice.illustration),
        isTrue,
      );
      switcher.applyResult = false;
      final applied = await container
          .read(appIconChoiceProvider.notifier)
          .set(AppIconChoice.legacy);
      expect(applied, isFalse);
      expect(container.read(appIconChoiceProvider), AppIconChoice.illustration);
      expect(
        await store.read(AppIconChoiceNotifier.storageKey),
        'illustration',
      );
    });

    test('an unsupported platform records the choice as before', () async {
      final store = InMemoryKeyValueStore();
      final switcher = FakeAppIconSwitcher(
        supported: false,
        applyResult: false,
      );
      final container = containerWith(store, switcher);
      final applied = await container
          .read(appIconChoiceProvider.notifier)
          .set(AppIconChoice.legacy);
      // Nothing was applied, but with no switch there is no
      // failure to roll back from: the choice stays recorded.
      expect(applied, isFalse);
      expect(container.read(appIconChoiceProvider), AppIconChoice.legacy);
      expect(await store.read(AppIconChoiceNotifier.storageKey), 'legacy');
    });
  });

  group('method channel switcher', () {
    const channel = MethodChannel('test/app_icon');

    test('hands the choice id to the platform side', () async {
      MethodCall? seen;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            seen = call;
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final switcher = MethodChannelAppIconSwitcher(
        channel: channel,
        isAndroid: true,
        isIOS: false,
      );
      expect(switcher.isSupported, isTrue);
      expect(await switcher.apply(AppIconChoice.illustration), isTrue);
      expect(seen?.method, 'setIcon');
      expect(seen?.arguments, 'illustration');
    });

    test('an unanswered channel reads as not applied', () async {
      final switcher = MethodChannelAppIconSwitcher(
        channel: channel,
        isAndroid: false,
        isIOS: true,
      );
      expect(await switcher.apply(AppIconChoice.newIcon), isFalse);
    });

    test('desktop platforms never touch the channel', () async {
      var calls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls++;
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final switcher = MethodChannelAppIconSwitcher(
        channel: channel,
        isAndroid: false,
        isIOS: false,
      );
      expect(switcher.isSupported, isFalse);
      expect(await switcher.apply(AppIconChoice.legacy), isFalse);
      expect(calls, 0);
    });
  });

  group('picker screen', () {
    testWidgets('shows all three icons and applies a tap', (tester) async {
      final store = InMemoryKeyValueStore();
      final switcher = FakeAppIconSwitcher();
      final container = containerWith(store, switcher);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: AppIconScreen()),
        ),
      );
      await tester.pump();
      for (final choice in AppIconChoice.values) {
        expect(find.text(choice.label), findsOneWidget);
      }
      await tester.tap(find.text(AppIconChoice.legacy.label));
      // No flush() here: inside testWidgets the fake clock only
      // advances through pumps, and the notifier's write-back
      // chain is microtasks, which a pump settles.
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(container.read(appIconChoiceProvider), AppIconChoice.legacy);
      expect(await store.read(AppIconChoiceNotifier.storageKey), 'legacy');
      expect(switcher.applied, [AppIconChoice.legacy]);
    });

    testWidgets('a refused switch keeps the check on the current icon', (
      tester,
    ) async {
      final store = InMemoryKeyValueStore();
      final switcher = FakeAppIconSwitcher(applyResult: false);
      final container = containerWith(store, switcher);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: AppIconScreen()),
        ),
      );
      await tester.pump();
      await tester.tap(find.text(AppIconChoice.legacy.label));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('アイコンを変更できませんでした'), findsOneWidget);
      expect(container.read(appIconChoiceProvider), AppIconChoice.newIcon);
      expect(await store.read(AppIconChoiceNotifier.storageKey), 'new');
      final checkedTile = find.ancestor(
        of: find.byIcon(Icons.check),
        matching: find.byType(ListTile),
      );
      expect(checkedTile, findsOneWidget);
      expect(
        find.descendant(
          of: checkedTile,
          matching: find.text(AppIconChoice.newIcon.label),
        ),
        findsOneWidget,
      );
    });
  });

  group('settings section', () {
    testWidgets('the icon tile is shown without the Easter egg', (
      tester,
    ) async {
      final container = containerWith(
        InMemoryKeyValueStore(),
        FakeAppIconSwitcher(),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: AppInfoSection()),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('アプリアイコン'), findsOneWidget);
      expect(find.text('取り込み元の機能'), findsOneWidget);
      // The suffix tile stays hidden until Nasuka is summoned;
      // the icon tile is not part of the egg.
      expect(find.text('ナスカの語尾'), findsNothing);
    });
  });

  group('feature credits', () {
    test('the icon is credited and Nasuka stays first', () {
      expect(featureCredits.first.name, contains('ナスカ'));
      expect(
        featureCredits.any((credit) => credit.name.contains('アプリアイコン')),
        isTrue,
      );
    });
  });
}

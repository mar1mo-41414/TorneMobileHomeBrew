import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/rec_ng_dismissal.dart';

RegisteredNasne _reg(String host) => RegisteredNasne(
  host: host,
  udn: 'uuid:$host',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

RecNgItem _item({
  required String id,
  String? title,
  DateTime? start,
  int? serviceId,
}) => RecNgItem(
  id: id,
  title: title,
  startTime: start,
  serviceId: serviceId,
  raw: const {},
);

void main() {
  group('recNgDismissKey', () {
    test('distinguishes entries that reuse the same id', () {
      final reg = _reg('192.0.2.1');
      final a = _item(
        id: '7',
        title: '番組A',
        start: DateTime.utc(2026, 12, 1, 10),
        serviceId: 101,
      );
      final b = _item(
        id: '7',
        title: '番組B',
        start: DateTime.utc(2026, 12, 2, 10),
        serviceId: 101,
      );
      expect(recNgDismissKey(reg, a), isNot(recNgDismissKey(reg, b)));
    });

    test('distinguishes hosts and is stable for the same entry', () {
      final item = _item(
        id: '7',
        title: '番組A',
        start: DateTime.utc(2026, 12, 1, 10),
        serviceId: 101,
      );
      expect(
        recNgDismissKey(_reg('192.0.2.1'), item),
        recNgDismissKey(_reg('192.0.2.1'), item),
      );
      expect(
        recNgDismissKey(_reg('192.0.2.1'), item),
        isNot(recNgDismissKey(_reg('192.0.2.2'), item)),
      );
    });
  });

  group('visibleRecNgItems', () {
    test('hides dismissed entries and keeps the unit order', () {
      final reg = _reg('192.0.2.1');
      final a = _item(id: '1', title: 'A', start: DateTime.utc(2026, 12, 1));
      final b = _item(id: '2', title: 'B', start: DateTime.utc(2026, 12, 2));
      final c = _item(id: '3', title: 'C', start: DateTime.utc(2026, 12, 3));
      final visible = visibleRecNgItems(reg, [a, b, c], {
        recNgDismissKey(reg, b),
      });
      expect(visible, [a, c]);
    });
  });

  group('DismissedRecNgKeysNotifier', () {
    test('decodes the stored set; corrupt values decode empty', () {
      expect(
        DismissedRecNgKeysNotifier.decodeDismissedRecNgKeys('["a","b",""]'),
        {'a', 'b'},
      );
      expect(
        DismissedRecNgKeysNotifier.decodeDismissedRecNgKeys('not json'),
        isEmpty,
      );
      expect(
        DismissedRecNgKeysNotifier.decodeDismissedRecNgKeys('{"a":1}'),
        isEmpty,
      );
    });

    test('dismiss, dismissAll and restore round-trip through the store',
        () async {
      final store = InMemoryKeyValueStore();
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(dismissedRecNgKeysProvider.notifier);
      // Let the restore microtask settle before mutating.
      await Future<void>.delayed(Duration.zero);

      await notifier.dismiss('h|1|a');
      await notifier.dismissAll(['h|2|b', 'h|3|c', 'h|2|b']);
      expect(container.read(dismissedRecNgKeysProvider), {
        'h|1|a',
        'h|2|b',
        'h|3|c',
      });
      expect(await store.read('dismissed_rec_ng_keys'),
          '["h|1|a","h|2|b","h|3|c"]');

      await notifier.restore('h|2|b');
      expect(container.read(dismissedRecNgKeysProvider), {'h|1|a', 'h|3|c'});

      // A fresh container restores the persisted set.
      final container2 = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container2.dispose);
      container2.read(dismissedRecNgKeysProvider);
      await Future<void>.delayed(Duration.zero);
      expect(container2.read(dismissedRecNgKeysProvider), {'h|1|a', 'h|3|c'});
    });

    test('a dismissal made before the restore lands is not lost', () async {
      final store = InMemoryKeyValueStore();
      await store.write('dismissed_rec_ng_keys', '["old"]');
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(dismissedRecNgKeysProvider.notifier);
      // Dismiss synchronously, before the restore microtask runs:
      // the dirty guard keeps the restore from overwriting it,
      // and the merge keeps both.
      final pending = notifier.dismiss('new');
      await pending;
      await Future<void>.delayed(Duration.zero);
      expect(container.read(dismissedRecNgKeysProvider), {'old', 'new'});
    });
  });
}

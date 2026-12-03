/// Reserved-programme display style (adopted from
/// nullpon19's fork): the stored form's parse, the
/// per-style tile decoration decisions, and the setting's
/// persistence through the key-value store.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/epg_reserved.dart';
import 'package:tmhb/ui/epg_reserved_style.dart';

void main() {
  group('parseEpgReservedStyle', () {
    test('every style name parses back to its style', () {
      for (final style in EpgReservedStyle.values) {
        expect(parseEpgReservedStyle(style.name), style);
      }
    });

    test('nothing stored is the frame the guide has always painted', () {
      expect(parseEpgReservedStyle(null), EpgReservedStyle.frame);
      expect(parseEpgReservedStyle(''), EpgReservedStyle.frame);
    });

    test('an unknown name falls back to the frame, never a guess', () {
      expect(parseEpgReservedStyle('neon'), EpgReservedStyle.frame);
      expect(parseEpgReservedStyle('FRAME'), EpgReservedStyle.frame);
    });
  });

  group('per-style tile decisions', () {
    test('the frame styles frame a reserved tile; the fill does not', () {
      for (final style in [EpgReservedStyle.frame, EpgReservedStyle.frameDot]) {
        final decoration = epgReservedForegroundDecoration(style, true);
        expect(decoration, isNotNull, reason: '$style');
        final border = decoration!.border as Border;
        expect(border.top.color, epgReservedFrameColor);
        expect(border.top.width, epgReservedFrameWidth);
      }
      expect(
        epgReservedForegroundDecoration(EpgReservedStyle.fill, true),
        isNull,
      );
    });

    test('an unreserved tile is unmarked under every style', () {
      for (final style in EpgReservedStyle.values) {
        expect(epgReservedForegroundDecoration(style, false), isNull);
        expect(epgReservedFillsTile(style, false), isFalse);
        expect(epgReservedShowsDot(style, false), isFalse);
      }
    });

    test('only the fill style fills, only the dot style dots', () {
      expect(epgReservedFillsTile(EpgReservedStyle.fill, true), isTrue);
      expect(epgReservedFillsTile(EpgReservedStyle.frame, true), isFalse);
      expect(epgReservedFillsTile(EpgReservedStyle.frameDot, true), isFalse);
      expect(epgReservedShowsDot(EpgReservedStyle.frameDot, true), isTrue);
      expect(epgReservedShowsDot(EpgReservedStyle.frame, true), isFalse);
      expect(epgReservedShowsDot(EpgReservedStyle.fill, true), isFalse);
    });
  });

  group('EpgReservedStyleNotifier', () {
    test('defaults to the frame and restores a stored style', () async {
      final store = InMemoryKeyValueStore();
      await store.write('epg_reserved_style', 'fill');
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      expect(
        container.read(epgReservedStyleProvider),
        EpgReservedStyle.frame,
        reason: 'the restore is asynchronous; the default shows first',
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(epgReservedStyleProvider), EpgReservedStyle.fill);
    });

    test('set persists the style name for the next start', () async {
      final store = InMemoryKeyValueStore();
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await container
          .read(epgReservedStyleProvider.notifier)
          .set(EpgReservedStyle.frameDot);
      expect(
        container.read(epgReservedStyleProvider),
        EpgReservedStyle.frameDot,
      );
      expect(await store.read('epg_reserved_style'), 'frameDot');
    });

    test('a corrupt stored value restores as the frame', () async {
      final store = InMemoryKeyValueStore();
      await store.write('epg_reserved_style', 'corrupt');
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(epgReservedStyleProvider), EpgReservedStyle.frame);
    });
  });
}

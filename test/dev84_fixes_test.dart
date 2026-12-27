/// Dev +84 fixes (plan 226): ARIB channel-logo palette
/// repair, honke chrome popup placement/labels, and
/// hiding already-registered units from the settings
/// discovery list.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/channel_badge.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/settings_screen.dart';
import 'package:tmhb/ui/widgets.dart';

// ---------------------------------------------------------------------------
// PNG fixtures (CRC written independently of the parser's copy)
// ---------------------------------------------------------------------------

int _pngCrc(List<int> data) {
  var crc = 0xffffffff;
  for (final byte in data) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return (crc ^ 0xffffffff) & 0xffffffff;
}

Uint8List _chunk(String type, List<int> data) {
  final out = BytesBuilder();
  out.add([
    (data.length >> 24) & 0xff,
    (data.length >> 16) & 0xff,
    (data.length >> 8) & 0xff,
    data.length & 0xff,
  ]);
  final typeAndData = [...type.codeUnits, ...data];
  out.add(typeAndData);
  final crc = _pngCrc(typeAndData);
  out.add([
    (crc >> 24) & 0xff,
    (crc >> 16) & 0xff,
    (crc >> 8) & 0xff,
    crc & 0xff,
  ]);
  return out.toBytes();
}

/// A 1x1 indexed PNG as the unit serves it: colour type 3,
/// no PLTE unless [withPlte].
Uint8List _indexedPng({bool withPlte = false, int colorType = 3}) {
  final out = BytesBuilder();
  out.add([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  out.add(_chunk('IHDR', [0, 0, 0, 1, 0, 0, 0, 1, 8, colorType, 0, 0, 0]));
  if (withPlte) out.add(_chunk('PLTE', [1, 2, 3, 4, 5, 6]));
  out.add(_chunk('IDAT', ZLibEncoder().convert([0, 7])));
  out.add(_chunk('IEND', const []));
  return out.toBytes();
}

List<({String type, List<int> data, int crc})> _chunksOf(List<int> png) {
  final chunks = <({String type, List<int> data, int crc})>[];
  var pos = 8;
  while (pos + 8 <= png.length) {
    final length =
        (png[pos] << 24) |
        (png[pos + 1] << 16) |
        (png[pos + 2] << 8) |
        png[pos + 3];
    chunks.add((
      type: String.fromCharCodes(png.sublist(pos + 4, pos + 8)),
      data: png.sublist(pos + 8, pos + 8 + length),
      crc:
          (png[pos + 8 + length] << 24) |
          (png[pos + 9 + length] << 16) |
          (png[pos + 10 + length] << 8) |
          png[pos + 11 + length],
    ));
    pos += 12 + length;
  }
  return chunks;
}

void main() {
  group('ARIB logo palette repair', () {
    test('PLTE-less indexed PNG gains PLTE + tRNS after IHDR', () {
      final repaired = repairAribChannelLogoPng(_indexedPng());
      final chunks = _chunksOf(repaired);
      expect(chunks.map((c) => c.type), [
        'IHDR',
        'PLTE',
        'tRNS',
        'IDAT',
        'IEND',
      ]);
      // Every chunk CRC (inserted ones included) is a
      // valid PNG CRC-32.
      for (final chunk in chunks) {
        expect(
          chunk.crc,
          _pngCrc([...chunk.type.codeUnits, ...chunk.data]),
          reason: chunk.type,
        );
      }
      final plte = chunks[1].data;
      expect(plte.length, 128 * 3);
      // 0 black, 1 red, 2 green, 3 yellow, 4 blue,
      // 5 magenta, 6 cyan, 7 white.
      expect(plte.sublist(0, 24), [
        0, 0, 0, 255, 0, 0, 0, 255, 0, 255, 255, 0, //
        0, 0, 255, 255, 0, 255, 0, 255, 255, 255, 255, 255,
      ]);
      final trns = chunks[2].data;
      expect(trns.length, 128);
      expect(trns[8], 0, reason: 'index 8 is transparent');
      expect(trns[0], 255);
      expect(trns[64], 255);
      expect(trns[65], 128);
      expect(trns[127], 128);
    });

    test('a PNG that already carries PLTE passes through unchanged', () {
      final png = _indexedPng(withPlte: true);
      expect(repairAribChannelLogoPng(png), png);
    });

    test('a non-indexed PNG passes through unchanged', () {
      final png = _indexedPng(colorType: 2);
      expect(repairAribChannelLogoPng(png), png);
    });

    test('parseChannelLogos repairs the logos it extracts', () {
      final png = _indexedPng();
      final record = BytesBuilder();
      final total = 20 + png.length;
      record.add([
        0, 0, total >> 8, total & 0xff, //
        0, 0, 1, 0, 0, 0x2a, 0, 0, 0, 0,
        0x33, 0x33, 0, 0, png.length >> 8, png.length & 0xff,
      ]);
      record.add(png);
      final raw = ZLibEncoder()
          .convert(record.toBytes())
          .map((b) => b ^ epgXorKey)
          .toList();
      final logos = parseChannelLogos(raw);
      expect(_chunksOf(logos[0x3333]!).map((c) => c.type), [
        'IHDR',
        'PLTE',
        'tRNS',
        'IDAT',
        'IEND',
      ]);
    });
  });

  group('unregisteredDiscoveredDevices', () {
    NasneDevice device(String host, {String udn = '', String name = 'nasne'}) =>
        NasneDevice(
          host: host,
          descriptionUrl: Uri.parse('http://$host/'),
          friendlyName: name,
          modelName: 'nasne',
          manufacturer: '',
          udn: udn,
          services: const {},
        );
    RegisteredNasne reg(String host, {String udn = ''}) => RegisteredNasne(
      host: host,
      udn: udn,
      friendlyName: 'nasne',
      macAddr: '00:11:22:33:44:55',
    );

    test('host match hides, unregistered stays, order preserved', () {
      final found = [
        device('192.0.2.1'),
        device('192.0.2.2'),
        device('192.0.2.3'),
      ];
      final visible = unregisteredDiscoveredDevices(found, [reg('192.0.2.2')]);
      expect(visible.map((d) => d.host), ['192.0.2.1', '192.0.2.3']);
    });

    test('host match trims and ignores case', () {
      final visible = unregisteredDiscoveredDevices(
        [device(' Nasne.Local ')],
        [reg('nasne.local')],
      );
      expect(visible, isEmpty);
    });

    test('UDN match hides even when the host moved', () {
      final visible = unregisteredDiscoveredDevices(
        [device('192.0.2.99', udn: ' uuid:abc ')],
        [reg('192.0.2.1', udn: 'uuid:abc')],
      );
      expect(visible, isEmpty);
    });

    test('empty UDNs never match each other', () {
      final visible = unregisteredDiscoveredDevices(
        [device('192.0.2.2', udn: '  ')],
        [reg('192.0.2.1', udn: '')],
      );
      expect(visible.map((d) => d.host), ['192.0.2.2']);
    });
  });

  group('settings discovery list', () {
    const existing = RegisteredNasne(
      host: '192.0.2.10',
      udn: 'uuid:existing',
      friendlyName: '既存機',
      macAddr: '00:11:22:33:44:55',
    );

    Future<void> pumpSettings(
      WidgetTester tester,
      List<NasneDevice> found,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
              InMemoryRegistrationStore(const [existing]),
            ),
            discoveryServiceProvider.overrideWithValue(_FakeDiscovery(found)),
            registrationServiceProvider.overrideWithValue(_FakeRegistration()),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('LAN 内の nasne を探す').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('LAN 内の nasne を探す').first);
      await tester.pumpAndSettle();
    }

    NasneDevice foundDevice(String host, String name, {String udn = ''}) =>
        NasneDevice(
          host: host,
          descriptionUrl: Uri.parse('http://$host/'),
          friendlyName: name,
          modelName: 'nasne',
          manufacturer: '',
          udn: udn,
          services: const {},
        );

    testWidgets('mixed results show only the unregistered unit', (
      tester,
    ) async {
      await pumpSettings(tester, [
        foundDevice('192.0.2.10', '既存発見', udn: 'uuid:existing'),
        foundDevice('192.0.2.20', '新規発見'),
      ]);
      expect(find.text('新規発見'), findsOneWidget);
      expect(find.text('既存発見'), findsNothing);
    });

    testWidgets('all registered shows the dedicated message, no checklist', (
      tester,
    ) async {
      await pumpSettings(tester, [
        foundDevice('192.0.2.10', '既存発見', udn: 'uuid:existing'),
      ]);
      expect(find.text('未登録の nasne はありませんでした。'), findsOneWidget);
      expect(find.text('見つかりませんでした。'), findsNothing);
      for (final item in discoveryChecklistItems) {
        expect(find.text(item), findsNothing);
      }
    });

    testWidgets('registering from the list removes the row', (tester) async {
      await pumpSettings(tester, [foundDevice('192.0.2.20', '新規発見')]);
      expect(find.text('192.0.2.20'), findsOneWidget);
      final tile = find.ancestor(
        of: find.text('192.0.2.20'),
        matching: find.byType(ListTile),
      );
      await tester.tap(find.descendant(of: tile, matching: find.text('登録')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      // The discovery row is gone; the unit now stands in
      // the registered list under its registered name.
      expect(find.text('192.0.2.20'), findsNothing);
      expect(find.text('新規発見'), findsNothing);
      expect(find.text('未登録の nasne はありませんでした。'), findsOneWidget);
    });
  });

  group('honke guide chrome and tab logo', () {
    const reg = RegisteredNasne(
      host: '192.0.2.1',
      udn: 'uuid:test',
      friendlyName: 'nasne',
      macAddr: '00:11:22:33:44:55',
    );

    Future<void> pumpGuide(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final jstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
      final firstDay = DateTime.utc(
        jstNow.year,
        jstNow.month,
        jstNow.day,
      ).add(const Duration(days: 1)).subtract(const Duration(hours: 9));
      final guide = EpgGuide(
        broadcastingType: 2,
        services: [
          EpgServiceGuide(
            channel: const Channel(
              broadcastingType: 2,
              networkId: 0x1111,
              transportStreamId: 0x2222,
              serviceId: 0x3333,
              serviceType: 1,
              channelNumber: 1,
              serviceName: 'テスト局',
            ),
            events: [
              EpgEvent(
                eventId: 1,
                start: firstDay.add(const Duration(hours: 10)),
                duration: const Duration(minutes: 60),
                title: '朝の番組',
                genreLevel1: 3,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
              InMemoryRegistrationStore(const [reg]),
            ),
            epgGuideProvider.overrideWith((ref, r) async => guide),
            channelLogosProvider.overrideWith(
              (ref, r) async => {
                0x3333: repairAribChannelLogoPng(_indexedPng()),
              },
            ),
            epgMobilePlatformProvider.overrideWithValue(true),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('the honke tab carries a non-empty logo on black', (
      tester,
    ) async {
      await pumpGuide(tester);
      final plate = tester.widget<ChannelLogoPlate>(
        find.byType(ChannelLogoPlate),
      );
      expect(plate.bytes, isNotEmpty);
      expect(plate.backgroundColor, Colors.black);
      expect(find.byType(Image), findsWidgets);
    });

    testWidgets('band popup is centred near 72% with official labels', (
      tester,
    ) async {
      await pumpGuide(tester);
      expect(find.text('地デジ'), findsOneWidget);
      await tester.tap(find.text('地デジ'));
      await tester.pumpAndSettle();
      // Menu items: 地デジ (selected, pink check) and BS.
      expect(find.text('地デジ'), findsWidgets);
      expect(find.text('BS'), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      final center = tester.getCenter(find.text('BS'));
      expect(center.dx, closeTo(390 * 0.72, 4));
    });

    testWidgets('date popup is centred at 50% with day-only labels', (
      tester,
    ) async {
      await pumpGuide(tester);
      final dateLabel = find.textContaining('日(').first;
      await tester.tap(dateLabel);
      await tester.pumpAndSettle();
      final items = find.textContaining('日(');
      expect(items, findsWidgets);
      for (final element in items.evaluate()) {
        final text = (element.widget as Text).data!;
        expect(text, matches(RegExp(r'^\d+日\(.\)$')), reason: text);
      }
      // The selected day's menu row sits at screen centre.
      final centers = [
        for (final element in items.evaluate())
          tester.getCenter(find.byWidget(element.widget)).dx,
      ];
      expect(centers.any((dx) => (dx - 195).abs() < 4), isTrue);
    });
  });
}

class _FakeDiscovery implements DiscoveryService {
  _FakeDiscovery(this.found);
  final List<NasneDevice> found;

  @override
  Future<List<NasneDevice>> discover({Duration? timeout}) async => found;

  @override
  Future<NasneDevice> describe(Uri location) async =>
      NasneDevice.direct(location.host);
}

class _FakeRegistration implements RegistrationService {
  @override
  Future<RegisteredNasne> register(NasneDevice device) async => RegisteredNasne(
    host: device.host,
    udn: device.udn.isEmpty ? 'uuid:new' : device.udn,
    friendlyName: '登録済み表示',
    macAddr: '00:11:22:33:44:66',
  );

  @override
  Future<bool> verify(RegisteredNasne registration) async => true;
}

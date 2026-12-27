/// Honke-style programme guide (plan 225, adopted from
/// nullpon19's fork mod.17): the stored style's parse,
/// the mobile-only gating, the band colours, the cell
/// text plan, the honke zoom density, persistence, and
/// the guide screen rendering the honke chrome on a
/// mobile platform while the classic grid stays on
/// desktop.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/app/variant.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/epg_guide_style.dart';
import 'package:tmhb/ui/epg_screen.dart';
import 'package:tmhb/ui/epg_zoom.dart';

void main() {
  group('parseEpgGuideStyle', () {
    test('every style name parses back to its style', () {
      for (final style in EpgGuideStyle.values) {
        expect(parseEpgGuideStyle(style.name), style);
      }
    });

    test('nothing stored is honke, the mobile default', () {
      expect(parseEpgGuideStyle(null), EpgGuideStyle.honke);
      expect(parseEpgGuideStyle(''), EpgGuideStyle.honke);
      expect(parseEpgGuideStyle('neon'), EpgGuideStyle.honke);
    });
  });

  group('epgHonkeEffective', () {
    test('honke renders only on mobile non-TV', () {
      expect(
        epgHonkeEffective(
          style: EpgGuideStyle.honke,
          isMobilePlatform: true,
          isTv: false,
        ),
        isTrue,
      );
      expect(
        epgHonkeEffective(
          style: EpgGuideStyle.honke,
          isMobilePlatform: false,
          isTv: false,
        ),
        isFalse,
        reason: 'desktop keeps the classic grid',
      );
      expect(
        epgHonkeEffective(
          style: EpgGuideStyle.honke,
          isMobilePlatform: true,
          isTv: true,
        ),
        isFalse,
        reason: 'the TV edition keeps the classic grid',
      );
      expect(
        epgHonkeEffective(
          style: EpgGuideStyle.classic,
          isMobilePlatform: true,
          isTv: false,
        ),
        isFalse,
      );
    });
  });

  group('band colours', () {
    test('three-hour bands map to the rainbow ruler', () {
      expect(epgHonkeBandIndex(0), 0);
      expect(epgHonkeBandIndex(2), 0);
      expect(epgHonkeBandIndex(3), 1);
      expect(epgHonkeBandIndex(23), 7);
      expect(epgHonkeBandColor(0), const Color(0xFF368014));
      expect(epgHonkeBandColor(12), const Color(0xFFEE9734));
      expect(epgHonkeBandColor(21), const Color(0xFF941090));
    });

    test('minute box colours are the high-contrast set, grey when ended', () {
      expect(epgHonkeMinuteBoxColor(6, ended: false), const Color(0xFF0098DA));
      expect(epgHonkeMinuteBoxColor(6, ended: true), epgHonkeMinuteBoxEnded);
    });

    test('only drama, movie and anime are tinted', () {
      expect(epgHonkeGenreGradient(3), isNotNull);
      expect(epgHonkeGenreGradient(6), isNotNull);
      expect(epgHonkeGenreGradient(7), isNotNull);
      for (final genre in [0, 1, 2, 4, 5, 8, 15, null]) {
        expect(epgHonkeGenreGradient(genre), isNull, reason: '$genre');
      }
    });

    test('the excerpt prefers the short text', () {
      expect(epgHonkeExcerpt(shortText: ' 短い ', description: '長い'), '短い');
      expect(epgHonkeExcerpt(shortText: ' ', description: '長い'), '長い');
      expect(epgHonkeExcerpt(), isNull);
    });
  });

  group('epgHonkeCellTextPlan', () {
    test('title takes its lines, description the rest', () {
      final plan = epgHonkeCellTextPlan(
        height: 64,
        titleLineHeightPx: 12,
        descriptionLineHeightPx: 10,
        titleLinesNeeded: 2,
        hasExcerpt: true,
      );
      expect(plan.titleLines, 2);
      expect(plan.descriptionLines, 4);
    });

    test('a long title caps at what fits, leaving no description', () {
      final plan = epgHonkeCellTextPlan(
        height: 32,
        titleLineHeightPx: 12,
        descriptionLineHeightPx: 10,
        titleLinesNeeded: 9,
        hasExcerpt: true,
      );
      expect(plan.titleLines, 2);
      expect(plan.descriptionLines, 0);
    });

    test('a tiny cell still shows one title line', () {
      final plan = epgHonkeCellTextPlan(
        height: 8,
        titleLineHeightPx: 12,
        descriptionLineHeightPx: 10,
        titleLinesNeeded: 3,
        hasExcerpt: true,
      );
      expect(plan.titleLines, 1);
      expect(plan.descriptionLines, 0);
    });
  });

  group('honke zoom density', () {
    test('scale 1.0 is 64dp per hour and three columns', () {
      final metrics = computeEpgZoomMetrics(
        1.0,
        honke: true,
        gridViewportWidth: 360,
      );
      expect(metrics.pxPerMinute, 64 / 60);
      expect(metrics.channelWidth, 120);
      expect(metrics.titleFontSize, 9.7);
      expect(metrics.descriptionFontSize, 8.1);
      expect(metrics.minuteBoxSize, 12);
    });

    test('the pinch zoom scales the honke density', () {
      final metrics = computeEpgZoomMetrics(
        1.5,
        honke: true,
        gridViewportWidth: 360,
      );
      expect(metrics.pxPerMinute, 64 / 60 * 1.5);
      expect(metrics.channelWidth, 180);
    });

    test('the classic density is unchanged', () {
      final metrics = computeEpgZoomMetrics(1.0);
      expect(metrics.pxPerMinute, epgBasePxPerMinute);
      expect(metrics.channelWidth, epgBaseChannelWidth);
    });
  });

  group('EpgGuideStyleNotifier', () {
    test('defaults to honke and restores a stored classic', () async {
      final store = InMemoryKeyValueStore();
      await store.write('epg_guide_style', 'classic');
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      expect(container.read(epgGuideStyleProvider), EpgGuideStyle.honke);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(epgGuideStyleProvider), EpgGuideStyle.classic);
    });

    test('set persists the style name', () async {
      final store = InMemoryKeyValueStore();
      final container = ProviderContainer(
        overrides: [keyValueStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await container
          .read(epgGuideStyleProvider.notifier)
          .set(EpgGuideStyle.classic);
      expect(await store.read('epg_guide_style'), 'classic');
    });

    test('effective provider gates desktop and TV to classic', () async {
      final store = InMemoryKeyValueStore();
      final desktop = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          epgMobilePlatformProvider.overrideWithValue(false),
        ],
      );
      addTearDown(desktop.dispose);
      expect(desktop.read(epgHonkeEffectiveProvider), isFalse);

      final tv = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          epgMobilePlatformProvider.overrideWithValue(true),
          appVariantProvider.overrideWithValue(AppVariant.tv),
        ],
      );
      addTearDown(tv.dispose);
      expect(tv.read(epgHonkeEffectiveProvider), isFalse);

      final mobile = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          epgMobilePlatformProvider.overrideWithValue(true),
        ],
      );
      addTearDown(mobile.dispose);
      expect(mobile.read(epgHonkeEffectiveProvider), isTrue);
    });
  });

  group('guide screen', () {
    const reg = RegisteredNasne(
      host: '192.0.2.1',
      udn: 'uuid:test',
      friendlyName: 'nasne',
      macAddr: '00:11:22:33:44:55',
    );

    EpgGuide guide() {
      final jstNow = DateTime.now().toUtc().add(const Duration(hours: 9));
      final firstDay = DateTime.utc(
        jstNow.year,
        jstNow.month,
        jstNow.day,
      ).add(const Duration(days: 1)).subtract(const Duration(hours: 9));
      return EpgGuide(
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
                title: '朝の番組[字]',
                shortText: '説明の抜粋です',
                genreLevel1: 3,
              ),
            ],
          ),
        ],
      );
    }

    Future<void> pumpGuide(
      WidgetTester tester, {
      required bool mobile,
      Size size = const Size(390, 844),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registrationStoreProvider.overrideWithValue(
              InMemoryRegistrationStore(const [reg]),
            ),
            epgGuideProvider.overrideWith((ref, r) async => guide()),
            channelLogosProvider.overrideWith(
              (ref, r) async => const <int, List<int>>{},
            ),
            epgMobilePlatformProvider.overrideWithValue(mobile),
          ],
          child: const MaterialApp(home: EpgScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('mobile renders the honke chrome and cell', (tester) async {
      await pumpGuide(tester, mobile: true);
      // The 36dp chrome: now button, band dropdown.
      expect(find.text('現在'), findsOneWidget);
      expect(find.text('地デジ'), findsOneWidget);
      // No classic app bar title or day chips.
      expect(find.text('番組表'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      // The cell: minute box, cleaned title, excerpt.
      expect(find.text('00'), findsWidgets);
      expect(find.text('朝の番組'), findsOneWidget);
      expect(find.text('説明の抜粋です'), findsOneWidget);
      // The channel tab: 3-digit number and station name.
      expect(find.text('001'), findsOneWidget);
      expect(find.text('テスト局'), findsOneWidget);
    });

    testWidgets('the honke chrome places its controls by fraction', (
      tester,
    ) async {
      await pumpGuide(tester, mobile: true);
      final date = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data?.contains('日(') ?? false) &&
            widget.data != '現在',
      );
      expect(date, findsOneWidget);
      // Now on the left, the date at the screen's centre,
      // the band right of centre, search at the right
      // edge (plan 227).
      expect(
        tester.getCenter(find.text('現在')).dx,
        closeTo(390 * epgHonkeChromeNowFraction, 2),
      );
      expect(
        tester.getCenter(date).dx,
        closeTo(390 * epgHonkeChromeDateFraction, 10),
      );
      expect(
        tester.getCenter(find.text('地デジ')).dx,
        closeTo(390 * epgHonkeChromeBandFraction, 10),
      );
      expect(
        tester.getCenter(find.byIcon(Icons.search)).dx,
        closeTo(390 - 72, 2),
      );
      expect(
        tester.getCenter(find.byIcon(Icons.refresh)).dx,
        closeTo(390 - 24, 2),
      );
    });

    testWidgets('the honke chrome keeps its proportions in landscape', (
      tester,
    ) async {
      await pumpGuide(tester, mobile: true, size: const Size(844, 390));
      final date = find.byWidgetPredicate(
        (widget) => widget is Text && (widget.data?.contains('日(') ?? false),
      );
      expect(date, findsOneWidget);
      expect(
        tester.getCenter(date).dx,
        closeTo(844 * epgHonkeChromeDateFraction, 10),
      );
      expect(
        tester.getCenter(find.text('地デジ')).dx,
        closeTo(844 * epgHonkeChromeBandFraction, 10),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('desktop keeps the classic grid', (tester) async {
      await pumpGuide(tester, mobile: false);
      expect(find.text('番組表'), findsOneWidget);
      expect(find.text('現在'), findsNothing);
      expect(find.byType(ChoiceChip), findsWidgets);
    });
  });
}

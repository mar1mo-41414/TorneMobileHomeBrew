/// Broadcast-mark miniature badges (adopted from
/// nullpon19's fork): the title parse — which marks are
/// taken out, which stay — and the badge widgets' rendering.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/ui/epg_title_badges.dart';

void main() {
  group('parseBroadcastTitleBadges', () {
    test('attribute marks are taken out and the title is cleaned', () {
      final parsed = parseBroadcastTitleBadges('[字][二]ニュース番組');
      expect(parsed.cleanTitle, 'ニュース番組');
      expect(parsed.attributeMarks, ['字', '二']);
      expect(parsed.inlineMarks, isEmpty);
    });

    test('premiere and final markers become inline marks', () {
      final parsed = parseBroadcastTitleBadges('[新]ドラマ[終]');
      expect(parsed.cleanTitle, 'ドラマ');
      expect(parsed.inlineMarks, [
        BroadcastInlineMark.shin,
        BroadcastInlineMark.shu,
      ]);
    });

    test('marks are deduplicated, in title order', () {
      final parsed = parseBroadcastTitleBadges('[再]番組[字][再][字]');
      expect(parsed.cleanTitle, '番組');
      expect(parsed.attributeMarks, ['再', '字']);
    });

    test('multi-character marks are recognised', () {
      final parsed = parseBroadcastTitleBadges('[PPV][HV]映画');
      expect(parsed.cleanTitle, '映画');
      expect(parsed.attributeMarks, ['PPV', 'HV']);
    });

    test('full-width brackets parse the same', () {
      final parsed = parseBroadcastTitleBadges('\uFF3B字\uFF3D番組\u3010生\u3011');
      expect(parsed.cleanTitle, '番組');
      expect(parsed.attributeMarks, ['字', '生']);
    });

    test('unknown bracketed text stays in the title', () {
      final parsed = parseBroadcastTitleBadges('[第3話] アニメ[字]');
      expect(parsed.cleanTitle, '[第3話] アニメ');
      expect(parsed.attributeMarks, ['字']);
    });

    test('a long bracketed phrase is not a mark token at all', () {
      final parsed = parseBroadcastTitleBadges('[完全新作アニメ] 番組');
      expect(parsed.cleanTitle, '[完全新作アニメ] 番組');
      expect(parsed.attributeMarks, isEmpty);
      expect(parsed.inlineMarks, isEmpty);
    });

    test('leftover whitespace collapses', () {
      final parsed = parseBroadcastTitleBadges('番組 [字] スペシャル');
      expect(parsed.cleanTitle, '番組 スペシャル');
    });

    test('a title of nothing but marks falls back to the raw title', () {
      final parsed = parseBroadcastTitleBadges('[字]');
      expect(parsed.cleanTitle, '[字]');
      expect(parsed.attributeMarks, ['字']);
    });

    test('a title without marks is untouched', () {
      final parsed = parseBroadcastTitleBadges('普通の番組');
      expect(parsed.cleanTitle, '普通の番組');
      expect(parsed.attributeMarks, isEmpty);
      expect(parsed.inlineMarks, isEmpty);
    });
  });

  group('widgets', () {
    testWidgets('BroadcastTitleText renders the cleaned title', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: BroadcastTitleText(title: '[新][字]ドラマ')),
        ),
      );
      // The title renders as rich text (the chip is a widget
      // span), so the cleaned title is checked on the span
      // tree's plain text.
      final rich = tester.widget<RichText>(find.byType(RichText).first);
      expect(rich.text.toPlainText(), contains('ドラマ'));
      expect(rich.text.toPlainText(), isNot(contains('[新]')));
      expect(find.byType(BroadcastInlineBadge), findsOneWidget);
      // The attribute mark is not part of the title text here;
      // it belongs to the badge rows.
      expect(find.byType(BroadcastMarkBadge), findsNothing);
    });

    testWidgets('BroadcastTitleRow shows attribute badges at the edge', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: BroadcastTitleRow(title: '[字][再]番組')),
        ),
      );
      expect(find.text('番組'), findsOneWidget);
      expect(find.byType(BroadcastMarkBadge), findsNWidgets(2));
    });

    testWidgets('BroadcastMarkBadgesRow renders nothing without marks', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: BroadcastMarkBadgesRow(title: '普通の番組')),
        ),
      );
      expect(find.byType(BroadcastMarkBadge), findsNothing);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: BroadcastMarkBadgesRow(title: '[デ]番組')),
        ),
      );
      expect(find.byType(BroadcastMarkBadge), findsOneWidget);
    });
  });
}

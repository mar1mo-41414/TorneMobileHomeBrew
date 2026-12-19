/// TV remote reachability (plan 222): every button the TV
/// variant shows must be reachable and operable with the
/// D-pad, OK and back alone. The subtitle toggle (plan
/// 221) was the first app-bar action found unreachable
/// behind the TV bar's focus scope; this file pins the
/// rest of that audit — the remaining app-bar actions in
/// the bar, the mini guide strip taking focus, the hide
/// timer waiting out a menu, and the slider that used to
/// trap traversal — driven by key events only.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/variant.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/feature_credits.dart';
import 'package:tmhb/ui/player_mini_guide.dart';
import 'package:tmhb/ui/player_tv_controls.dart';
import 'package:tmhb/ui/player_tv_controls_policy.dart';
import 'package:tmhb/ui/settings_screen.dart';
import 'package:tmhb/ui/tv_focus.dart';

/// Whether the primary focus sits inside [finder]'s widget.
bool focusIsInside(Finder finder) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  final targets = finder.evaluate();
  if (targets.length != 1) return false;
  final target = targets.single;
  var inside = false;
  context.visitAncestorElements((element) {
    if (element == target) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

class _Bar {
  final playing = StreamController<bool>.broadcast();
  final position = StreamController<Duration>.broadcast();
  final duration = StreamController<Duration>.broadcast();
  final seekable = ValueNotifier<bool>(true);
  final List<double> rates = [];
  final List<int> audio = [];
  int jikkyoToggles = 0;
  int jikkyoSettings = 0;
  int miniGuideToggles = 0;
  int catchUpToggles = 0;
  int zapPrevious = 0;
  int zapNext = 0;
  int fullscreenToggles = 0;

  Widget build({bool live = false, bool full = true, bool suspended = false}) {
    return MaterialApp(
      home: Scaffold(
        body: TvVideoControls(
          playingStream: playing.stream,
          positionStream: position.stream,
          durationStream: duration.stream,
          initialPlaying: true,
          initialPosition: const Duration(seconds: 100),
          initialDuration: const Duration(seconds: 600),
          seekable: seekable,
          live: live,
          chapters: const [],
          onTogglePlayPause: () {},
          onPlay: () {},
          onPause: () {},
          onSkip: (_) {},
          onChapterSeek: (_) {},
          onSeek: (_) {},
          onToggleFullscreen: () => fullscreenToggles++,
          isFullscreen: () => false,
          onZapPrevious: full && live ? () => zapPrevious++ : null,
          onZapNext: full && live ? () => zapNext++ : null,
          playbackRate: full && !live ? 1.0 : null,
          onSelectPlaybackRate: rates.add,
          audioTrackCount: full ? 2 : 1,
          selectedAudioIndex: 0,
          onSelectAudioTrack: audio.add,
          jikkyoOn: true,
          onToggleJikkyo: full ? () => jikkyoToggles++ : null,
          onOpenJikkyoSettings: full ? () => jikkyoSettings++ : null,
          onToggleMiniGuide: full && live ? () => miniGuideToggles++ : null,
          catchUpLabel: full && live ? '30秒遅れ' : null,
          catchUpOn: true,
          onToggleCatchUp: () => catchUpToggles++,
          suspended: suspended,
        ),
      ),
    );
  }
}

void main() {
  testWidgets('recording bar: speed and audio menus work by remote', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final bar = _Bar();
    await tester.pumpWidget(bar.build());
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byTooltip('再生速度'), findsOneWidget);
    expect(find.byTooltip('音声'), findsOneWidget);
    expect(find.byTooltip('ニコニコ実況'), findsOneWidget);
    expect(find.byTooltip('実況調整'), findsOneWidget);

    // Play/pause -> +10 s -> speed. OK opens the menu,
    // down twice from 1倍 lands on 1.5倍.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('1.5倍'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(bar.rates, [1.5]);

    // Focus is back on the speed button; right is audio.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('副音声'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(bar.audio, [1]);

    // Right again: Jikkyo toggle, then its adjustment,
    // then fullscreen.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.jikkyoToggles, 1);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.jikkyoSettings, 1);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.fullscreenToggles, 1);
  });

  testWidgets('bar actions stay out when their condition does not hold', (
    tester,
  ) async {
    final bar = _Bar();
    await tester.pumpWidget(bar.build(full: false));
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byTooltip('再生速度'), findsNothing);
    expect(find.byTooltip('音声'), findsNothing);
    expect(find.byTooltip('ニコニコ実況'), findsNothing);
    expect(find.byTooltip('実況調整'), findsNothing);
    expect(find.byTooltip('全画面'), findsOneWidget);
  });

  testWidgets('live bar: channel movement, catch-up and mini guide', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final bar = _Bar();
    await tester.pumpWidget(bar.build(live: true));
    // Left raises the bar on live (up/down zap).
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.byTooltip('前のチャンネル'), findsOneWidget);
    expect(find.byTooltip('次のチャンネル'), findsOneWidget);
    expect(find.byTooltip('ミニ番組表'), findsOneWidget);
    expect(find.text('30秒遅れ'), findsOneWidget);
    expect(find.byTooltip('再生速度'), findsNothing);

    // Left from pause is the previous channel.
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.zapPrevious, 1);
    // Right twice crosses pause to the next channel.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.zapNext, 1);
    // Then catch-up, audio, Jikkyo, adjustment, mini guide.
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.catchUpToggles, 1);
    await press(tester, LogicalKeyboardKey.arrowRight); // audio
    await press(tester, LogicalKeyboardKey.arrowRight); // jikkyo
    await press(tester, LogicalKeyboardKey.arrowRight); // adjustment
    await press(tester, LogicalKeyboardKey.arrowRight); // mini guide
    await press(tester, LogicalKeyboardKey.enter);
    expect(bar.miniGuideToggles, 1);
  });

  testWidgets('the hide timer waits while a bar menu is open', (tester) async {
    final bar = _Bar();
    await tester.pumpWidget(bar.build());
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('1.5倍'), findsOneWidget);

    // Two hide delays pass with the menu up: neither the
    // menu nor the bar under it may go away.
    await tester.pump(tvControlsHideDelay * 2);
    await tester.pump();
    expect(find.text('1.5倍'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('再生速度'), findsOneWidget);
  });

  testWidgets('suspended bar stays down and passes keys', (tester) async {
    final bar = _Bar();
    await tester.pumpWidget(bar.build(live: true));
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.byTooltip('一時停止'), findsOneWidget);

    await tester.pumpWidget(bar.build(live: true, suspended: true));
    await tester.pump();
    expect(find.byTooltip('一時停止'), findsNothing);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.byTooltip('一時停止'), findsNothing);

    // Clearing the suspension brings the bar back up.
    await tester.pumpWidget(bar.build(live: true));
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip('一時停止'), findsOneWidget);
  });

  testWidgets('AppSlider on TV: left/right step, up/down traverse', (
    tester,
  ) async {
    var value = 50.0;
    final changed = <double>[];
    final ended = <double>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVariantProvider.overrideWithValue(AppVariant.tv)],
        child: MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => ListView(
                children: [
                  ListTile(title: const Text('above'), onTap: () {}),
                  AppSlider(
                    value: value,
                    min: 0,
                    max: 100,
                    divisions: 10,
                    onChanged: (v) => setState(() {
                      value = v;
                      changed.add(v);
                    }),
                    onChangeEnd: ended.add,
                  ),
                  ListTile(title: const Text('below'), onTap: () {}),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusIsInside(find.widgetWithText(ListTile, 'above')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusIsInside(find.byType(AppSlider)), isTrue);

    // Right steps the value; the release commits it.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(changed, [60.0]);
    expect(ended, [60.0]);

    // Down leaves the slider — the stock slider trapped
    // traversal here (plan 222).
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusIsInside(find.widgetWithText(ListTile, 'below')), isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusIsInside(find.byType(AppSlider)), isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusIsInside(find.widgetWithText(ListTile, 'above')), isTrue);
  });

  testWidgets('AppSlider on the standard variant is a plain Slider', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVariantProvider.overrideWithValue(AppVariant.standard)],
        child: MaterialApp(
          home: Scaffold(
            body: AppSlider(value: 1, min: 0, max: 2, onChanged: (_) {}),
          ),
        ),
      ),
    );
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('log share dialog takes focus on TV only', (tester) async {
    for (final variant in AppVariant.values) {
      bool? result;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appVariantProvider.overrideWithValue(variant)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () async {
                    result = await showDialog<bool>(
                      context: context,
                      builder: (_) => const DebugLogShareChoiceDialog(),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final latest = find.widgetWithText(FilledButton, '最新のログだけ共有');
      expect(focusIsInside(latest), variant.isTv, reason: '$variant autofocus');
      if (variant.isTv) {
        await press(tester, LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(result, isTrue);
      } else {
        await tester.tap(latest);
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('feature credits scroll by D-pad on TV', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVariantProvider.overrideWithValue(AppVariant.tv)],
        child: const MaterialApp(home: FeatureCreditsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    // Every row is display-only; the anchors give the
    // D-pad somewhere to stand. Walk to the last row.
    for (var i = 0; i < featureCredits.length + 2; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(find.text(featureCredits.last.name), findsOneWidget);
    expect(
      focusIsInside(
        find.ancestor(
          of: find.text(featureCredits.last.name),
          matching: find.byType(TvFocusAnchor),
        ),
      ),
      isTrue,
    );
  });

  testWidgets('mini guide strip takes focus and rows answer OK', (
    tester,
  ) async {
    final now = DateTime.now();
    const channel = Channel(
      broadcastingType: 2,
      networkId: 1,
      transportStreamId: 1,
      serviceId: 1,
      serviceType: 1,
      channelNumber: 1,
      serviceName: 'チャンネル1',
    );
    final event = EpgEvent(
      eventId: 1,
      start: now.subtract(const Duration(minutes: 10)),
      duration: const Duration(minutes: 30),
      title: '番組1',
    );
    EpgEvent? tapped;
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerMiniGuideStrip(
            entries: [MiniGuideEntry(channel: channel, now: event)],
            loading: false,
            currentServiceKey: null,
            onEventTap: (_, e) => tapped = e,
            onClose: () => closed = true,
            autofocusClose: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Focus starts on the close button; down reaches the
    // programme row and OK opens it.
    expect(
      focusIsInside(
        find.ancestor(
          of: find.byTooltip('閉じる'),
          matching: find.byType(IconButton),
        ),
      ),
      isTrue,
    );
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(tapped?.eventId, 1);
    expect(closed, isFalse);
  });
}

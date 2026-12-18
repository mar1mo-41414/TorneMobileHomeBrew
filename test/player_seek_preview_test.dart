/// Seek-bar thumbnail preview (plan 220): the per-title
/// controller (map fetched once, bounded frame cache,
/// newest-request-wins fetching), the card geometry, and
/// the click OSD's drag preview.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/player_click_osd.dart';
import 'package:tmhb/ui/player_seek_preview.dart';

Uint8List _png() => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII=',
);

void main() {
  group('SeekPreviewController', () {
    test('the map is fetched once and entries resolve nearest', () async {
      var mapLoads = 0;
      final controller = SeekPreviewController(
        SeekThumbnailSource(
          loadMap: () async {
            mapLoads++;
            return const [
              Duration.zero,
              Duration(seconds: 15),
              Duration(seconds: 30),
            ];
          },
          loadEntry: (_) async => _png(),
        ),
      );
      expect(controller.entryFor(const Duration(seconds: 20)), isNull);
      await controller.ensureMap();
      await controller.ensureMap();
      expect(mapLoads, 1);
      expect(controller.entryFor(const Duration(seconds: 20)), 1);
      expect(controller.entryFor(const Duration(seconds: 23)), 2);
      expect(controller.entryFor(const Duration(minutes: 5)), 2);
    });

    test('a failed map load retries on the next ensure', () async {
      var attempts = 0;
      final controller = SeekPreviewController(
        SeekThumbnailSource(
          loadMap: () async {
            attempts++;
            if (attempts == 1) throw StateError('unit busy');
            return const [Duration.zero];
          },
          loadEntry: (_) async => null,
        ),
      );
      expect(await controller.ensureMap(), isEmpty);
      expect(await controller.ensureMap(), [Duration.zero]);
      expect(attempts, 2);
    });

    test('frames are cached and the cache is bounded', () async {
      var fetches = 0;
      final controller = SeekPreviewController(
        SeekThumbnailSource(
          loadMap: () async => const [],
          loadEntry: (entry) async {
            fetches++;
            return Uint8List.fromList([entry]);
          },
        ),
      );
      await controller.entryImage(3);
      await controller.entryImage(3);
      expect(fetches, 1);
      for (var i = 0; i < SeekPreviewController.cacheCap + 5; i++) {
        await controller.entryImage(100 + i);
      }
      // The oldest entries were evicted; the newest stay.
      expect(controller.cachedEntry(3), isNull);
      expect(
        controller.cachedEntry(100 + SeekPreviewController.cacheCap + 4),
        isNotNull,
      );
    });

    test('a fast scrub fetches one at a time, newest wins', () async {
      final gates = <int, Completer<Uint8List?>>{};
      final started = <int>[];
      final controller = SeekPreviewController(
        SeekThumbnailSource(
          loadMap: () async => const [],
          loadEntry: (entry) {
            started.add(entry);
            return (gates[entry] = Completer<Uint8List?>()).future;
          },
        ),
      );
      final first = controller.entryImage(1);
      final superseded = controller.entryImage(2);
      final newest = controller.entryImage(3);
      // Only the first fetch is running; 2 was replaced by 3.
      expect(started, [1]);
      expect(await superseded, isNull);
      gates[1]!.complete(Uint8List.fromList([1]));
      expect(await first, [1]);
      await Future<void>.delayed(Duration.zero);
      expect(started, [1, 3]);
      gates[3]!.complete(Uint8List.fromList([3]));
      expect(await newest, [3]);
    });

    test('a failed frame answers null and is not cached', () async {
      var fetches = 0;
      final controller = SeekPreviewController(
        SeekThumbnailSource(
          loadMap: () async => const [],
          loadEntry: (_) async {
            fetches++;
            return null;
          },
        ),
      );
      expect(await controller.entryImage(9), isNull);
      expect(await controller.entryImage(9), isNull);
      expect(fetches, 2);
    });
  });

  group('geometry', () {
    test('the card centres on the thumb and stays in the area', () {
      expect(seekPreviewCardLeft(thumbX: 400, areaWidth: 800), 320);
      expect(seekPreviewCardLeft(thumbX: 0, areaWidth: 800), 8);
      expect(seekPreviewCardLeft(thumbX: 800, areaWidth: 800), 632);
      expect(seekPreviewCardLeft(thumbX: 50, areaWidth: 120), 8);
    });

    test('the drag target follows the bar extent', () {
      const duration = Duration(minutes: 10);
      expect(
        seekPreviewTarget(x: 16, left: 16, right: 816, duration: duration),
        Duration.zero,
      );
      expect(
        seekPreviewTarget(x: 416, left: 16, right: 816, duration: duration),
        const Duration(minutes: 5),
      );
      expect(
        seekPreviewTarget(x: 900, left: 16, right: 816, duration: duration),
        duration,
      );
      expect(
        seekPreviewTarget(
          x: 416,
          left: 16,
          right: 816,
          duration: Duration.zero,
        ),
        isNull,
      );
    });
  });

  testWidgets('the card shows the frame and the drag time', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SeekPreviewCard(
            image: _png(),
            position: const Duration(minutes: 12, seconds: 34),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('seek-preview-card')), findsOneWidget);
    expect(find.text('12:34'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('the card shows the time alone without a frame', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SeekPreviewCard(
            image: null,
            position: Duration(hours: 1, minutes: 2, seconds: 3),
          ),
        ),
      ),
    );
    expect(find.text('1:02:03'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('click OSD drag shows the preview card', (tester) async {
    final controller = SeekPreviewController(
      SeekThumbnailSource(
        loadMap: () async => [
          for (var i = 0; i < 40; i++) Duration(seconds: i * 15),
        ],
        loadEntry: (_) async => _png(),
      ),
    );
    await controller.ensureMap();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 450,
            child: PlayerClickOsd(
              playingStream: const Stream<bool>.empty(),
              positionStream: const Stream<Duration>.empty(),
              durationStream: const Stream<Duration>.empty(),
              initialPlaying: true,
              initialPosition: Duration.zero,
              initialDuration: const Duration(minutes: 10),
              onTogglePlay: () {},
              live: false,
              chapters: const [],
              seekable: ValueNotifier<bool>(true),
              seekPreview: controller,
              volume: 80,
              muted: false,
              jikkyoAvailable: false,
              jikkyoOn: false,
              isFullscreen: false,
              onSkip: (_) {},
              onChapter: (_) {},
              onSeek: (_) {},
              onPrevious: null,
              onNext: null,
              onVolume: (_) {},
              onVolumeEnd: () {},
              onToggleMute: () {},
              onToggleJikkyo: () {},
              onMiniPlayer: null,
              onToggleFullscreen: () {},
            ),
          ),
        ),
      ),
    );
    // Open the menu, then drag the seek slider.
    await tester.tapAt(const Offset(400, 200));
    await tester.pump();
    final slider = find.byKey(const ValueKey('click-osd-seek-slider'));
    expect(slider, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('seek-preview-card')), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(find.byKey(const ValueKey('seek-preview-card')), findsNothing);
  });
}

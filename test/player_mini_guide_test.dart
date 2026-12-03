/// Tests for the mini guide (player_mini_guide.dart):
/// now/next extraction per service, the exclusion of
/// services with nothing around the instant, reservation
/// attachment, and the strip's tap reporting.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/epg_reserved.dart';
import 'package:tmhb/ui/player_mini_guide.dart';

Channel _channel(int serviceId) => Channel(
  broadcastingType: 2,
  networkId: 1,
  transportStreamId: 1,
  serviceId: serviceId,
  serviceType: 1,
  channelNumber: serviceId,
  serviceName: 'チャンネル$serviceId',
);

EpgEvent _event(int id, DateTime start, int minutes) => EpgEvent(
  eventId: id,
  start: start,
  duration: Duration(minutes: minutes),
  title: '番組$id',
);

final _now = DateTime(2026, 12, 3, 12, 0);

EpgGuide _guide(List<EpgServiceGuide> services) =>
    EpgGuide(broadcastingType: 2, services: services);

void main() {
  group('buildMiniGuideEntries', () {
    test('extracts the on-air and the next programme per service', () {
      final entries = buildMiniGuideEntries(
        guides: [
          _guide([
            EpgServiceGuide(
              channel: _channel(1),
              events: [
                _event(1, _now.subtract(const Duration(minutes: 30)), 60),
                _event(2, _now.add(const Duration(minutes: 30)), 30),
                _event(3, _now.add(const Duration(minutes: 60)), 30),
              ],
            ),
          ]),
        ],
        now: _now,
      );
      expect(entries, hasLength(1));
      expect(entries.single.now?.eventId, 1);
      expect(entries.single.next?.eventId, 2);
    });

    test('a service with only past programmes is left out', () {
      final entries = buildMiniGuideEntries(
        guides: [
          _guide([
            EpgServiceGuide(
              channel: _channel(1),
              events: [_event(1, _now.subtract(const Duration(hours: 2)), 30)],
            ),
            EpgServiceGuide(
              channel: _channel(2),
              events: [_event(2, _now.add(const Duration(minutes: 5)), 30)],
            ),
          ]),
        ],
        now: _now,
      );
      expect(entries.map((e) => e.channel.serviceId), [2]);
      expect(entries.single.now, isNull);
      expect(entries.single.next?.eventId, 2);
    });

    test('a programme starting exactly now is on air', () {
      final entries = buildMiniGuideEntries(
        guides: [
          _guide([
            EpgServiceGuide(
              channel: _channel(1),
              events: [_event(1, _now, 30)],
            ),
          ]),
        ],
        now: _now,
      );
      expect(entries.single.now?.eventId, 1);
    });

    test('reservations attach through the index', () {
      final channel = _channel(1);
      final event = _event(7, _now, 30);
      final index = EpgReservedIndex.fromSchedules([
        RecordSchedule(
          id: '9',
          start: _now,
          durationSeconds: 1800,
          conditionId: '1',
          channel: const ScheduleChannel(
            broadcastingType: 2,
            channelType: 0,
            serviceId: 1,
          ),
          desiredQualityMode: 100,
          desiredMatchingId: '0x7880,0x7880,0xDE00,0x0007',
          reservationCreatorId: 'test',
          priorityFlag: 0,
          recordDestinationId: '0',
        ),
      ]);
      final entries = buildMiniGuideEntries(
        guides: [
          _guide([
            EpgServiceGuide(channel: channel, events: [event]),
          ]),
        ],
        now: _now,
        reservedIndex: index,
      );
      expect(entries.single.nowSchedule?.id, '9');
    });
  });

  group('zapServiceKey', () {
    test('joins the triple, and is null when a part is missing', () {
      expect(zapServiceKey(1, 2, 3), '1/2/3');
      expect(zapServiceKey(null, 2, 3), isNull);
      expect(zapServiceKey(1, null, 3), isNull);
      expect(zapServiceKey(1, 2, null), isNull);
    });
  });

  testWidgets('the strip reports a programme tap and the close button', (
    tester,
  ) async {
    final nowEvent = _event(1, _now.subtract(const Duration(minutes: 10)), 60);
    final entry = MiniGuideEntry(channel: _channel(1), now: nowEvent);
    (MiniGuideEntry, EpgEvent)? tapped;
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerMiniGuideStrip(
            entries: [entry],
            loading: false,
            currentServiceKey: entry.serviceKey,
            onEventTap: (e, event) => tapped = (e, event),
            onClose: () => closed = true,
          ),
        ),
      ),
    );
    expect(find.text('チャンネル1'), findsOneWidget);
    expect(find.text('番組1'), findsOneWidget);
    await tester.tap(find.text('番組1'));
    expect(tapped?.$2.eventId, 1);
    await tester.tap(find.byIcon(Icons.close));
    expect(closed, isTrue);
  });
}

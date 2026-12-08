import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/auto_record_checker.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/auto_record_policy.dart';

const _channel = Channel(
  broadcastingType: 2,
  networkId: 32736,
  transportStreamId: 32736,
  serviceId: 1024,
  serviceType: 1,
  channelNumber: 1,
  serviceName: 'テスト放送',
);

const _scheduleChannel = ScheduleChannel(
  broadcastingType: 2,
  channelType: 2,
  serviceId: 1024,
);

final _now = DateTime.utc(2026, 12, 7, 0);

EpgEvent _event(String title, {int hoursFromNow = 2, int eventId = 1}) =>
    EpgEvent(
      eventId: eventId,
      start: _now.add(Duration(hours: hoursFromNow)),
      duration: const Duration(hours: 1),
      title: title,
    );

EpgGuide _guide(List<EpgEvent> events) => EpgGuide(
  broadcastingType: 2,
  services: [EpgServiceGuide(channel: _channel, events: events)],
);

RecordSchedule _existing(String id, DateTime start) => RecordSchedule(
  id: id,
  start: start,
  durationSeconds: 3600,
  conditionId: '1',
  channel: _scheduleChannel,
  desiredQualityMode: 100,
  desiredMatchingId: '0x0,0x0,0x400,0x0',
  reservationCreatorId: '2000',
  priorityFlag: 0,
  recordDestinationId: 'HDD',
);

class _FakeSchedules implements ScheduleService {
  _FakeSchedules([List<RecordSchedule>? initial]) : items = [...?initial];

  final List<RecordSchedule> items;
  final List<NewRecordSchedule> created = [];
  final Map<DateTime, List<RecordSchedule>> conflictsByStart = {};
  final Set<DateTime> failCreateAt = {};
  bool failList = false;
  int _nextId = 900;

  @override
  Future<List<RecordSchedule>> listSchedules({
    int startingIndex = 0,
    int requestedCount = 50,
  }) async {
    if (failList) {
      throw NasneError.soapFault(errorCode: '500', source: 'soap:list');
    }
    if (startingIndex >= items.length) return const [];
    final end = startingIndex + requestedCount;
    return items.sublist(
      startingIndex,
      end > items.length ? items.length : end,
    );
  }

  @override
  Future<String> createSchedule(NewRecordSchedule schedule) async {
    if (failCreateAt.contains(schedule.start)) {
      throw NasneError.soapFault(errorCode: '500', source: 'soap:create');
    }
    created.add(schedule);
    items.add(_existing('${_nextId++}', schedule.start));
    return '$_nextId';
  }

  @override
  Future<void> updateSchedule(ScheduleUpdate update) async {}

  @override
  Future<void> deleteSchedule(String id) async {}

  @override
  Future<List<RecordSchedule>> checkConflicts(
    NewRecordSchedule candidate,
  ) async => conflictsByStart[candidate.start] ?? const [];
}

AutoRecordRule _rule(String id, String keyword, {bool onceOnly = false}) =>
    AutoRecordRule(id: id, keyword: keyword, onceOnly: onceOnly);

AutoRecordTarget _target(_FakeSchedules service, List<EpgEvent> events) =>
    AutoRecordTarget(
      reg: const RegisteredNasne(
        host: '192.168.0.10',
        udn: 'uuid:test',
        friendlyName: 'test',
        macAddr: '00:11:22:33:44:55',
      ),
      guides: [_guide(events)],
      schedules: service,
    );

void main() {
  group('checker', () {
    test('creates reservations for matches on the device', () async {
      final service = _FakeSchedules();
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A'), _event('ドラマB', hoursFromNow: 3)]),
        ],
        now: _now,
      );
      expect(result.createdCount, 1);
      expect(result.created.single.title, '映画A');
      expect(service.created.single.eventId, 1);
      expect(result.hasFailures, isFalse);
    });

    test('ended programmes are never matched', () async {
      final service = _FakeSchedules();
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A', hoursFromNow: -2)]),
        ],
        now: _now,
      );
      expect(result.createdCount, 0);
    });

    test('two rules matching one programme create one reservation', () async {
      final service = _FakeSchedules();
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画'), _rule('r2', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A')]),
        ],
        now: _now,
      );
      expect(result.createdCount, 1);
      expect(result.skippedDuplicates, 1);
    });

    test('an existing exact reservation is skipped as a duplicate', () async {
      final start = _now.add(const Duration(hours: 2));
      final service = _FakeSchedules([_existing('1', start)]);
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A')]),
        ],
        now: _now,
      );
      expect(result.createdCount, 0);
      expect(result.skippedDuplicates, 1);
    });

    test(
      'once-only rule is consumed by a creation and by a duplicate',
      () async {
        final service = _FakeSchedules();
        final first = await runAutoRecordCheck(
          rules: [_rule('r1', '映画', onceOnly: true)],
          consumedOnce: const {},
          targets: [
            _target(service, [
              _event('映画A'),
              _event('映画B', hoursFromNow: 4, eventId: 2),
            ]),
          ],
          now: _now,
        );
        expect(first.createdCount, 1);
        expect(first.consumedOnce.keys, ['r1']);

        // A second run with the consumed record creates nothing.
        final second = await runAutoRecordCheck(
          rules: [_rule('r1', '映画', onceOnly: true)],
          consumedOnce: first.consumedOnce,
          targets: [
            _target(service, [_event('映画C', hoursFromNow: 6, eventId: 3)]),
          ],
          now: _now,
        );
        expect(second.createdCount, 0);
      },
    );

    test('a failed creation does not consume a once-only rule', () async {
      final service = _FakeSchedules();
      service.failCreateAt.add(_now.add(const Duration(hours: 2)));
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画', onceOnly: true)],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A')]),
        ],
        now: _now,
      );
      expect(result.createdCount, 0);
      expect(result.failures, hasLength(1));
      expect(result.consumedOnce, isEmpty);
    });

    test('one failure does not stop later programmes', () async {
      final service = _FakeSchedules();
      service.failCreateAt.add(_now.add(const Duration(hours: 2)));
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [
            _event('映画A'),
            _event('映画B', hoursFromNow: 4, eventId: 2),
          ]),
        ],
        now: _now,
      );
      expect(result.createdCount, 1);
      expect(result.failures, hasLength(1));
      expect(result.summary, contains('失敗1件'));
    });

    test('a conflict is reported but creation still proceeds', () async {
      final service = _FakeSchedules();
      final start = _now.add(const Duration(hours: 2));
      service.conflictsByStart[start] = [
        _existing('7', start.add(const Duration(minutes: 30))),
      ];
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A')]),
        ],
        now: _now,
      );
      expect(result.createdCount, 1);
      expect(result.created.single.hadConflict, isTrue);
    });

    test('the device cap stops creation before it is exceeded', () async {
      final service = _FakeSchedules([
        for (var i = 0; i < 100; i++)
          _existing('$i', _now.add(Duration(days: 30, hours: i % 24))),
      ]);
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(service, [_event('映画A')]),
        ],
        now: _now,
      );
      expect(result.createdCount, 0);
      expect(result.capReached, isTrue);
    });

    test('a device-level failure is isolated to that device', () async {
      final bad = _FakeSchedules()..failList = true;
      final good = _FakeSchedules();
      final result = await runAutoRecordCheck(
        rules: [_rule('r1', '映画')],
        consumedOnce: const {},
        targets: [
          _target(bad, [_event('映画A')]),
          _target(good, [_event('映画A')]),
        ],
        now: _now,
      );
      expect(result.createdCount, 1);
      expect(result.devices.first.error, isNotNull);
      expect(result.devices.last.error, isNull);
    });
  });
}

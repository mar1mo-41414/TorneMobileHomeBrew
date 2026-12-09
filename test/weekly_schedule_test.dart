import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/app/weekly_schedule.dart';
import 'package:tmhb/core/core.dart';

const _channel = ScheduleChannel(
  broadcastingType: 2,
  channelType: 2,
  serviceId: 1234,
);

RecordSchedule _schedule(
  String id,
  DateTime start, {
  int durationSeconds = 1800,
  int quality = 100,
  String destination = 'HDD',
}) => RecordSchedule(
  id: id,
  start: start,
  durationSeconds: durationSeconds,
  conditionId: '1',
  channel: _channel,
  desiredQualityMode: quality,
  desiredMatchingId: '0x0,0x0,0x1234,0x0',
  reservationCreatorId: '2000',
  priorityFlag: 0,
  recordDestinationId: destination,
);

NewRecordSchedule _candidate(DateTime start, {int eventId = 42}) =>
    NewRecordSchedule(
      start: start,
      durationSeconds: 1800,
      channel: _channel,
      networkId: 0x1234,
      eventId: eventId,
    );

void _withConflictPriorityGroup() {
  group('WeeklySchedulePlan.withConflictPriority (plan 197)', () {
    test('only the conflicted candidates gain priorityFlag 1', () {
      final base = DateTime.parse('2026-12-14T21:00:00+09:00');
      final plain = _candidate(base);
      final conflicted = _candidate(base.add(const Duration(days: 7)));
      final duplicate = _candidate(base.add(const Duration(days: 14)));
      final plan = WeeklySchedulePlan(
        candidates: [plain, conflicted, duplicate],
        duplicates: [duplicate],
        toCreate: [plain, conflicted],
        conflicts: [
          WeeklyScheduleConflict(
            candidate: conflicted,
            conflicts: [_schedule('900', base)],
          ),
        ],
        existingCount: 3,
      );
      final mapped = plan.withConflictPriority();
      expect(mapped.toCreate[0].priorityFlag, 0);
      expect(mapped.toCreate[1].priorityFlag, 1);
      expect(mapped.duplicates.single.priorityFlag, 0);
      expect(mapped.existingCount, 3);
      // The original plan is untouched.
      expect(plan.toCreate[1].priorityFlag, 0);
    });

    test('a plan without conflicts is returned unchanged', () {
      final plan = WeeklySchedulePlan(
        candidates: const [],
        duplicates: const [],
        toCreate: const [],
        conflicts: const [],
        existingCount: 0,
      );
      expect(identical(plan.withConflictPriority(), plan), isTrue);
    });
  });
}

class _FakeSchedules implements ScheduleService {
  _FakeSchedules([List<RecordSchedule>? initial]) : items = [...?initial];

  final List<RecordSchedule> items;
  final List<NewRecordSchedule> created = [];
  final List<String> deleted = [];
  final Map<DateTime, List<RecordSchedule>> conflicts = {};
  DateTime? failCreateAt;
  String? failDeleteId;
  int _nextId = 500;

  @override
  Future<List<RecordSchedule>> listSchedules({
    int startingIndex = 0,
    int requestedCount = 50,
  }) async {
    if (startingIndex >= items.length) return const [];
    final end = startingIndex + requestedCount;
    return items.sublist(
      startingIndex,
      end > items.length ? items.length : end,
    );
  }

  @override
  Future<String> createSchedule(NewRecordSchedule schedule) async {
    if (schedule.start == failCreateAt) {
      throw NasneError.soapFault(
        errorCode: '500',
        source: 'soap:X_CreateRecordSchedule',
      );
    }
    created.add(schedule);
    final id = '${_nextId++}';
    items.add(
      _schedule(
        id,
        schedule.start,
        durationSeconds: schedule.durationSeconds,
        quality: schedule.desiredQualityMode,
        destination: schedule.recordDestinationId,
      ),
    );
    return id;
  }

  @override
  Future<void> updateSchedule(ScheduleUpdate update) async {}

  @override
  Future<void> deleteSchedule(String id) async {
    if (id == failDeleteId) {
      throw NasneError.soapFault(
        errorCode: '500',
        source: 'soap:X_DeleteRecordSchedule',
      );
    }
    deleted.add(id);
    items.removeWhere((s) => s.id == id);
  }

  @override
  Future<List<RecordSchedule>> checkConflicts(
    NewRecordSchedule candidate,
  ) async => conflicts[candidate.start] ?? const [];
}

void main() {
  _withConflictPriorityGroup();
  final first = DateTime.utc(2026, 12, 7, 12);

  group('weekly candidates', () {
    test('creates weekly occurrences and clears the event id after first', () {
      final candidates = weeklyScheduleCandidates(_candidate(first), 4);

      expect(candidates.map((c) => c.start), [
        first,
        first.add(const Duration(days: 7)),
        first.add(const Duration(days: 14)),
        first.add(const Duration(days: 21)),
      ]);
      expect(candidates.map((c) => c.eventId), [42, 0, 0, 0]);
    });
  });

  group('weekly groups', () {
    test('groups an exact seven-day chain with the same settings', () {
      final groups = weeklyScheduleGroups([
        _schedule('3', first.add(const Duration(days: 14))),
        _schedule('1', first),
        _schedule('2', first.add(const Duration(days: 7))),
        _schedule('other', first.add(const Duration(days: 7)), quality: 230),
      ]);

      expect(groups.keys, containsAll(['1', '2', '3']));
      expect(groups.containsKey('other'), isFalse);
      expect(groups['2']!.occurrenceOf('2'), 2);
      expect(groups['2']!.total, 3);
    });

    test('a missing week splits the visible chain', () {
      final groups = weeklyScheduleGroups([
        _schedule('1', first),
        _schedule('2', first.add(const Duration(days: 7))),
        _schedule('4', first.add(const Duration(days: 21))),
        _schedule('5', first.add(const Duration(days: 28))),
      ]);

      expect(groups['1']!.total, 2);
      expect(groups['4']!.total, 2);
      expect(groups['5']!.occurrenceOf('5'), 2);
    });
  });

  group('weekly creation plan', () {
    test('skips exact duplicates and reports other conflicts', () async {
      final duplicate = _schedule('10', first.add(const Duration(days: 7)));
      final conflict = _schedule(
        '11',
        first.add(const Duration(days: 14, minutes: 15)),
      );
      final service = _FakeSchedules([duplicate]);
      service.conflicts[first.add(const Duration(days: 14))] = [conflict];

      final plan = await planWeeklySchedules(
        service,
        weeklyScheduleCandidates(_candidate(first), 4),
      );

      expect(plan.existingCount, 1);
      expect(plan.duplicates.map((c) => c.start), [
        first.add(const Duration(days: 7)),
      ]);
      expect(plan.toCreate, hasLength(3));
      expect(plan.conflicts, hasLength(1));
      expect(
        plan.conflicts.single.candidate.start,
        first.add(const Duration(days: 14)),
      );
      expect(plan.exceedsCap, isFalse);
    });

    test('detects that the device reservation cap would be exceeded', () async {
      final existing = [
        for (var i = 0; i < 98; i++)
          _schedule('$i', first.add(Duration(days: 100 + i))),
      ];
      final service = _FakeSchedules(existing);

      final plan = await planWeeklySchedules(
        service,
        weeklyScheduleCandidates(_candidate(first), 4),
      );

      expect(plan.existingCount, 98);
      expect(plan.toCreate, hasLength(4));
      expect(plan.exceedsCap, isTrue);
    });
  });

  group('weekly creation result', () {
    test('stops at the first failure and reports the partial result', () async {
      final service = _FakeSchedules()
        ..failCreateAt = first.add(const Duration(days: 14));
      final plan = await planWeeklySchedules(
        service,
        weeklyScheduleCandidates(_candidate(first), 4),
      );

      final result = await createWeeklySchedules(service, plan);

      expect(result.isComplete, isFalse);
      expect(result.created.map((c) => c.start), [
        first,
        first.add(const Duration(days: 7)),
      ]);
      expect(
        result.failedCandidate!.start,
        first.add(const Duration(days: 14)),
      );
      expect(result.notAttempted.map((c) => c.start), [
        first.add(const Duration(days: 21)),
      ]);
      expect(service.created, hasLength(2));
    });

    test(
      'retrying after a partial failure does not duplicate successes',
      () async {
        final service = _FakeSchedules()
          ..failCreateAt = first.add(const Duration(days: 14));
        final candidates = weeklyScheduleCandidates(_candidate(first), 4);
        final firstPlan = await planWeeklySchedules(service, candidates);
        await createWeeklySchedules(service, firstPlan);

        service.failCreateAt = null;
        final retryPlan = await planWeeklySchedules(service, candidates);
        final retry = await createWeeklySchedules(service, retryPlan);

        expect(retryPlan.duplicates, hasLength(2));
        expect(retry.isComplete, isTrue);
        expect(retry.created, hasLength(2));
        expect(service.items, hasLength(4));
      },
    );
  });

  group('weekly deletion', () {
    test('reports a partial group deletion', () async {
      final schedules = [
        _schedule('1', first),
        _schedule('2', first.add(const Duration(days: 7))),
        _schedule('3', first.add(const Duration(days: 14))),
      ];
      final service = _FakeSchedules(schedules)..failDeleteId = '2';
      final group = weeklyScheduleGroups(schedules)['1']!;

      final result = await deleteWeeklyScheduleGroup(service, group);

      expect(result.isComplete, isFalse);
      expect(result.deleted.map((s) => s.id), ['1']);
      expect(result.failed!.id, '2');
      expect(result.notAttempted.map((s) => s.id), ['3']);
      expect(service.items.map((s) => s.id), ['2', '3']);
    });
  });
}

/// Weekly recording reservations built from ordinary one-off
/// reservations.
///
/// The XSRS material available to the app carries no confirmed
/// recurrence field: created items contain a concrete start time and
/// duration, and a repeating reservation made elsewhere appears in
/// the list only as its next concrete occurrence. This layer therefore
/// materialises a bounded number of weekly one-off reservations
/// instead of inventing protocol fields. The bound is explicit in the
/// form, exact duplicates are skipped on retry, the device cap is
/// checked before any creation, and a failure part-way through is
/// reported as a partial result rather than as success.
library;

import '../core/core.dart';

/// Occurrence counts offered by the reservation form. Thirteen is
/// roughly one television season; the smaller and larger choices let
/// the user trade convenience against the device's reservation cap.
const weeklyScheduleCountOptions = <int>[4, 8, 13, 26];

const defaultWeeklyScheduleCount = 13;

/// Measured device reservation cap: the 101st reservation is refused.
const maxRecordSchedules = 100;

/// A visible chain of reservations exactly seven days apart with the
/// same channel and recording settings.
///
/// This is an inference from the concrete list items, not a native
/// repeat rule read from the device. Deleting or recording one
/// occurrence can therefore split or shorten the visible chain.
class WeeklyScheduleGroup {
  WeeklyScheduleGroup(List<RecordSchedule> schedules)
    : schedules = List.unmodifiable(schedules);

  final List<RecordSchedule> schedules;

  int get total => schedules.length;

  /// One-based position of [id] in this visible chain, or null when
  /// the reservation is not part of the chain.
  int? occurrenceOf(String id) {
    final index = schedules.indexWhere((s) => s.id == id);
    return index < 0 ? null : index + 1;
  }
}

/// Groups reservations into visible weekly chains, keyed by schedule
/// id. Only chains of at least two occurrences are returned.
Map<String, WeeklyScheduleGroup> weeklyScheduleGroups(
  List<RecordSchedule> schedules,
) {
  final byKey = <String, List<RecordSchedule>>{};
  for (final schedule in schedules) {
    byKey.putIfAbsent(_groupKey(schedule), () => []).add(schedule);
  }

  final result = <String, WeeklyScheduleGroup>{};
  for (final sameSettings in byKey.values) {
    sameSettings.sort((a, b) {
      final byStart = a.start.compareTo(b.start);
      return byStart != 0 ? byStart : a.id.compareTo(b.id);
    });
    final chains = <List<RecordSchedule>>[];
    for (final schedule in sameSettings) {
      List<RecordSchedule>? chain;
      for (final candidate in chains) {
        if (candidate.last.start.add(const Duration(days: 7)) ==
            schedule.start) {
          chain = candidate;
          break;
        }
      }
      if (chain == null) {
        chains.add([schedule]);
      } else {
        chain.add(schedule);
      }
    }
    for (final chain in chains) {
      if (chain.length < 2) continue;
      final group = WeeklyScheduleGroup(chain);
      for (final schedule in chain) {
        result[schedule.id] = group;
      }
    }
  }
  return result;
}

String _groupKey(RecordSchedule s) => [
  s.channel.broadcastingType,
  s.channel.channelType,
  s.channel.serviceId,
  s.durationSeconds,
  s.desiredQualityMode,
  s.priorityFlag,
  s.recordDestinationId,
].join(':');

/// Expands [base] into [count] weekly candidates.
///
/// Only the first candidate may keep an EPG event id. Later weeks are
/// manual time-based reservations because their event ids are not
/// known from the selected programme; reusing the first event id
/// would associate them with the wrong programme.
List<NewRecordSchedule> weeklyScheduleCandidates(
  NewRecordSchedule base,
  int count,
) {
  if (count < 1) {
    throw ArgumentError.value(count, 'count', 'must be positive');
  }
  return [
    for (var i = 0; i < count; i++)
      NewRecordSchedule(
        start: base.start.add(Duration(days: 7 * i)),
        durationSeconds: base.durationSeconds,
        channel: base.channel,
        networkId: base.networkId,
        eventId: i == 0 ? base.eventId : 0,
        desiredQualityMode: base.desiredQualityMode,
        conditionId: base.conditionId,
        reservationCreatorId: base.reservationCreatorId,
        priorityFlag: base.priorityFlag,
        recordDestinationId: base.recordDestinationId,
      ),
  ];
}

/// Whether [existing] already covers exactly the same channel, start
/// and duration as [candidate]. Quality and destination are not part
/// of duplicate identity: creating another reservation for the same
/// programme slot would still be a duplicate recording.
bool isExactScheduleDuplicate(
  RecordSchedule existing,
  NewRecordSchedule candidate,
) =>
    existing.channel.broadcastingType == candidate.channel.broadcastingType &&
    existing.channel.channelType == candidate.channel.channelType &&
    existing.channel.serviceId == candidate.channel.serviceId &&
    existing.start == candidate.start &&
    existing.durationSeconds == candidate.durationSeconds;

class WeeklyScheduleConflict {
  const WeeklyScheduleConflict({
    required this.candidate,
    required this.conflicts,
  });

  final NewRecordSchedule candidate;
  final List<RecordSchedule> conflicts;
}

/// A preflighted weekly creation: duplicates removed, conflicts
/// collected, and the device cap evaluated before anything is sent.
class WeeklySchedulePlan {
  const WeeklySchedulePlan({
    required this.candidates,
    required this.duplicates,
    required this.toCreate,
    required this.conflicts,
    required this.existingCount,
  });

  final List<NewRecordSchedule> candidates;
  final List<NewRecordSchedule> duplicates;
  final List<NewRecordSchedule> toCreate;
  final List<WeeklyScheduleConflict> conflicts;
  final int existingCount;

  bool get exceedsCap => existingCount + toCreate.length > maxRecordSchedules;

  /// A copy of this plan in which every candidate the user
  /// was warned about — and chose to create anyway — carries
  /// priorityFlag 1: the device refuses an overlapping create
  /// with Fault 830 unless the flag is set (plan 196 / 197).
  /// Candidates without conflicts keep the flag they were
  /// built with, as do the skipped duplicates.
  WeeklySchedulePlan withConflictPriority() {
    final conflicted = {for (final c in conflicts) c.candidate};
    if (conflicted.isEmpty) return this;
    NewRecordSchedule map(NewRecordSchedule c) =>
        conflicted.contains(c) ? c.copyWith(priorityFlag: 1) : c;
    return WeeklySchedulePlan(
      candidates: [for (final c in candidates) map(c)],
      duplicates: duplicates,
      toCreate: [for (final c in toCreate) map(c)],
      conflicts: conflicts,
      existingCount: existingCount,
    );
  }
}

/// Reads every reservation, paging past the service's 50-item page.
/// Paging stops at a short page or a page adding no new id, matching
/// the reservation-list provider's guard against doubles that ignore
/// paging.
Future<List<RecordSchedule>> listAllSchedules(ScheduleService service) async {
  final all = <RecordSchedule>[];
  final seen = <String>{};
  var index = 0;
  while (true) {
    final page = await service.listSchedules(
      startingIndex: index,
      requestedCount: 50,
    );
    var added = 0;
    for (final schedule in page) {
      if (seen.add(schedule.id)) {
        all.add(schedule);
        added++;
      }
    }
    if (page.length < 50 || added == 0) break;
    index += page.length;
  }
  return all;
}

/// Preflights [candidates] against the device's current reservations.
///
/// Exact duplicates are marked for skipping. Every other candidate is
/// conflict-checked individually, so a conflict in a later week is
/// shown before creation rather than discovered after earlier weeks
/// have already been created.
Future<WeeklySchedulePlan> planWeeklySchedules(
  ScheduleService service,
  List<NewRecordSchedule> candidates,
) async {
  final existing = await listAllSchedules(service);
  final duplicates = <NewRecordSchedule>[];
  final toCreate = <NewRecordSchedule>[];
  final conflicts = <WeeklyScheduleConflict>[];

  for (final candidate in candidates) {
    if (existing.any((s) => isExactScheduleDuplicate(s, candidate))) {
      duplicates.add(candidate);
      continue;
    }
    final found = await service.checkConflicts(candidate);
    final exact = found.where((s) => isExactScheduleDuplicate(s, candidate));
    if (exact.isNotEmpty) {
      // The conflict list can reveal an exact duplicate that the
      // paged list did not surface. Treat it as already reserved,
      // not as an ordinary overlap to warn about.
      duplicates.add(candidate);
      continue;
    }
    toCreate.add(candidate);
    if (found.isNotEmpty) {
      conflicts.add(
        WeeklyScheduleConflict(candidate: candidate, conflicts: found),
      );
    }
  }

  return WeeklySchedulePlan(
    candidates: List.unmodifiable(candidates),
    duplicates: List.unmodifiable(duplicates),
    toCreate: List.unmodifiable(toCreate),
    conflicts: List.unmodifiable(conflicts),
    existingCount: existing.length,
  );
}

class WeeklyScheduleCreateResult {
  const WeeklyScheduleCreateResult({
    required this.created,
    required this.skippedDuplicates,
    this.failedCandidate,
    this.error,
    required this.notAttempted,
  });

  final List<NewRecordSchedule> created;
  final List<NewRecordSchedule> skippedDuplicates;
  final NewRecordSchedule? failedCandidate;
  final NasneError? error;
  final List<NewRecordSchedule> notAttempted;

  bool get isComplete => failedCandidate == null;
}

/// Creates the planned occurrences sequentially and stops at the
/// first failure. Stopping keeps the state explainable: the result
/// names what was created, what failed, and what was not attempted.
/// Retrying the same form is safe because preflight skips the exact
/// duplicates that already landed.
Future<WeeklyScheduleCreateResult> createWeeklySchedules(
  ScheduleService service,
  WeeklySchedulePlan plan,
) async {
  final created = <NewRecordSchedule>[];
  for (var i = 0; i < plan.toCreate.length; i++) {
    final candidate = plan.toCreate[i];
    try {
      await service.createSchedule(candidate);
      created.add(candidate);
    } on NasneError catch (error) {
      return WeeklyScheduleCreateResult(
        created: List.unmodifiable(created),
        skippedDuplicates: plan.duplicates,
        failedCandidate: candidate,
        error: error,
        notAttempted: List.unmodifiable(plan.toCreate.sublist(i + 1)),
      );
    }
  }
  return WeeklyScheduleCreateResult(
    created: List.unmodifiable(created),
    skippedDuplicates: plan.duplicates,
    notAttempted: const [],
  );
}

class WeeklyScheduleDeleteResult {
  const WeeklyScheduleDeleteResult({
    required this.deleted,
    this.failed,
    this.error,
    required this.notAttempted,
  });

  final List<RecordSchedule> deleted;
  final RecordSchedule? failed;
  final NasneError? error;
  final List<RecordSchedule> notAttempted;

  bool get isComplete => failed == null;
}

/// Deletes every visible occurrence in [group], stopping at the
/// first failure and reporting the partial result explicitly.
Future<WeeklyScheduleDeleteResult> deleteWeeklyScheduleGroup(
  ScheduleService service,
  WeeklyScheduleGroup group,
) async {
  final deleted = <RecordSchedule>[];
  for (var i = 0; i < group.schedules.length; i++) {
    final schedule = group.schedules[i];
    try {
      await service.deleteSchedule(schedule.id);
      deleted.add(schedule);
    } on NasneError catch (error) {
      return WeeklyScheduleDeleteResult(
        deleted: List.unmodifiable(deleted),
        failed: schedule,
        error: error,
        notAttempted: List.unmodifiable(group.schedules.sublist(i + 1)),
      );
    }
  }
  return WeeklyScheduleDeleteResult(
    deleted: List.unmodifiable(deleted),
    notAttempted: const [],
  );
}

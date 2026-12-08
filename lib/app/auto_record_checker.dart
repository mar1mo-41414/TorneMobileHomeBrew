/// The おまかせ録画 (auto record) checker (plan 192): evaluates
/// the viewer's rules, in priority (list) order, against the
/// EPG of every registered nasne and creates the matching
/// reservations through the existing schedule service — the
/// same create path as a manual reservation, with no new
/// reservation API route.
///
/// Per device the checker reuses the weekly-reservation
/// machinery's guarantees (app/weekly_schedule.dart): the whole
/// reservation list is read (paging included), exact duplicates
/// are skipped, and the 100-reservation device cap is checked
/// before each creation, never after. Two rules matching the
/// same programme on one device create one reservation: the
/// second candidate is an exact duplicate of the one created
/// earlier in the same run.
///
/// Differences from the weekly flow, by design:
///  * a conflict reported by X_GetConflictList does not stop
///    creation. A manual form can ask the viewer; an unattended
///    check cannot, so the reservation is created and the
///    conflict is counted in the run result for the viewer to
///    see afterwards.
///  * one candidate's failure does not stop the run. The weekly
///    flow stops because its candidates are one viewer's single
///    intent; a checker's candidates are independent programmes,
///    so a failure is recorded per programme and the run goes
///    on. Device-level failures (guide / list fetch) are
///    recorded per device and the next device still runs.
///
/// A once-only rule is consumed when it fires: when its
/// reservation is created, or when the programme it matches is
/// already reserved (the rule's intent is satisfied either
/// way). A failed creation does not consume it, so the next
/// run retries. Consumption is returned in the result; the
/// caller persists it (the checker itself writes nothing).
library;

import '../core/core.dart';
import '../ui/auto_record_policy.dart';
import 'weekly_schedule.dart';

/// One device to check: its registration (identity / display),
/// the guides already fetched for it (any bands), and its
/// schedule service.
class AutoRecordTarget {
  const AutoRecordTarget({
    required this.reg,
    required this.guides,
    required this.schedules,
  });

  final RegisteredNasne reg;
  final List<EpgGuide> guides;
  final ScheduleService schedules;
}

class AutoRecordCreated {
  const AutoRecordCreated({
    required this.host,
    required this.rule,
    required this.title,
    required this.start,
    required this.channelName,
    required this.hadConflict,
  });

  final String host;
  final AutoRecordRule rule;
  final String? title;
  final DateTime start;
  final String channelName;
  final bool hadConflict;
}

class AutoRecordFailure {
  const AutoRecordFailure({
    required this.host,
    required this.message,
    this.ruleName,
    this.title,
  });

  final String host;
  final String? ruleName;
  final String? title;
  final String message;
}

class AutoRecordDeviceResult {
  const AutoRecordDeviceResult({
    required this.host,
    required this.created,
    required this.skippedDuplicates,
    required this.capReached,
    this.error,
  });

  final String host;
  final int created;
  final int skippedDuplicates;
  final bool capReached;

  /// Device-level failure (guide / reservation list), if any.
  final String? error;
}

class AutoRecordRunResult {
  const AutoRecordRunResult({
    required this.startedAt,
    required this.created,
    required this.failures,
    required this.devices,
    required this.consumedOnce,
  });

  final DateTime startedAt;
  final List<AutoRecordCreated> created;
  final List<AutoRecordFailure> failures;
  final List<AutoRecordDeviceResult> devices;

  /// The full consumed-once record after this run (input plus
  /// what this run consumed). The caller persists this map.
  final Map<String, String> consumedOnce;

  int get createdCount => created.length;
  int get skippedDuplicates =>
      devices.fold(0, (sum, d) => sum + d.skippedDuplicates);
  bool get capReached => devices.any((d) => d.capReached);
  bool get hasFailures =>
      failures.isNotEmpty || devices.any((d) => d.error != null);

  /// One-line summary for a snack / the screen's result area.
  String get summary {
    final parts = <String>['$createdCount件を予約'];
    if (skippedDuplicates > 0) parts.add('重複$skippedDuplicates件をスキップ');
    if (capReached) parts.add('予約上限に到達した機体あり');
    if (failures.isNotEmpty) parts.add('失敗${failures.length}件');
    final deviceErrors = devices.where((d) => d.error != null).length;
    if (deviceErrors > 0) parts.add('取得失敗$deviceErrors台');
    return parts.join('、');
  }
}

bool _sameSlot(NewRecordSchedule a, NewRecordSchedule b) =>
    a.channel.broadcastingType == b.channel.broadcastingType &&
    a.channel.channelType == b.channel.channelType &&
    a.channel.serviceId == b.channel.serviceId &&
    a.start == b.start &&
    a.durationSeconds == b.durationSeconds;

/// Runs one check over [targets]. [consumedOnce] is the record
/// as persisted before the run; the result carries the updated
/// record. Programmes that have already ended at [now] are
/// never matched; programmes on air now still are (the EPG
/// search's rule).
Future<AutoRecordRunResult> runAutoRecordCheck({
  required List<AutoRecordRule> rules,
  required Map<String, String> consumedOnce,
  required List<AutoRecordTarget> targets,
  required DateTime now,
  DiagLog diag = const DiagLog.none(),
}) async {
  final consumed = {...consumedOnce};
  final createdAll = <AutoRecordCreated>[];
  final failures = <AutoRecordFailure>[];
  final deviceResults = <AutoRecordDeviceResult>[];

  // Every match across every device, in one deterministic
  // order: rule priority first, then programme start.
  final enabledRules = [
    for (final rule in rules)
      if (rule.enabled && !consumed.containsKey(rule.id)) rule,
  ];

  for (final target in targets) {
    final host = target.reg.host;
    List<RecordSchedule> existing;
    try {
      existing = await listAllSchedules(target.schedules);
    } on NasneError catch (e) {
      diag(DiagCategory.autoRecord, 'list failed: host=$host error=$e');
      deviceResults.add(
        AutoRecordDeviceResult(
          host: host,
          created: 0,
          skippedDuplicates: 0,
          capReached: false,
          error: '$e',
        ),
      );
      continue;
    }

    // Flatten this device's events once, in start order.
    final events = <(Channel, EpgEvent)>[
      for (final guide in target.guides)
        for (final service in guide.services)
          for (final event in service.events)
            if (event.end.isAfter(now)) (service.channel, event),
    ]..sort((a, b) => a.$2.start.compareTo(b.$2.start));

    final planned = <NewRecordSchedule>[];
    var skipped = 0;
    var createdHere = 0;
    var capReached = false;

    for (final rule in enabledRules) {
      if (consumed.containsKey(rule.id)) continue;
      for (final (channel, event) in events) {
        if (!autoRecordRuleMatches(rule, channel, event)) continue;
        final candidate = autoRecordCandidate(rule, channel, event);
        final duplicate =
            existing.any((s) => isExactScheduleDuplicate(s, candidate)) ||
            planned.any((p) => _sameSlot(p, candidate));
        if (duplicate) {
          skipped++;
          if (rule.onceOnly) {
            consumed[rule.id] = autoRecordEventKey(channel, event);
            diag(
              DiagCategory.autoRecord,
              'once rule consumed by existing reservation: '
              'rule=${rule.id} host=$host',
            );
            break;
          }
          continue;
        }
        if (existing.length + planned.length >= maxRecordSchedules) {
          capReached = true;
          diag(DiagCategory.autoRecord, 'reservation cap reached: host=$host');
          break;
        }
        var hadConflict = false;
        try {
          final conflicts = await target.schedules.checkConflicts(candidate);
          // A conflict entry that is the candidate itself is an
          // exact duplicate the list did not surface (the weekly
          // plan's rule): treat it as already reserved.
          if (conflicts.any((s) => isExactScheduleDuplicate(s, candidate))) {
            skipped++;
            if (rule.onceOnly) {
              consumed[rule.id] = autoRecordEventKey(channel, event);
              break;
            }
            continue;
          }
          hadConflict = conflicts.isNotEmpty;
          await target.schedules.createSchedule(candidate);
        } on NasneError catch (e) {
          failures.add(
            AutoRecordFailure(
              host: host,
              ruleName: rule.displayName,
              title: event.title,
              message: '$e',
            ),
          );
          diag(
            DiagCategory.autoRecord,
            'create failed: host=$host rule=${rule.id} error=$e',
          );
          continue;
        }
        planned.add(candidate);
        createdHere++;
        createdAll.add(
          AutoRecordCreated(
            host: host,
            rule: rule,
            title: event.title,
            start: event.start,
            channelName: channel.serviceName,
            hadConflict: hadConflict,
          ),
        );
        diag(
          DiagCategory.autoRecord,
          'created: host=$host rule=${rule.id} '
          'title=${event.title ?? ''} conflict=$hadConflict',
        );
        if (rule.onceOnly) {
          consumed[rule.id] = autoRecordEventKey(channel, event);
          break;
        }
      }
      if (capReached) break;
    }

    deviceResults.add(
      AutoRecordDeviceResult(
        host: host,
        created: createdHere,
        skippedDuplicates: skipped,
        capReached: capReached,
      ),
    );
  }

  diag(
    DiagCategory.autoRecord,
    'check done: created=${createdAll.length} failures=${failures.length} '
    'devices=${deviceResults.length}',
  );
  return AutoRecordRunResult(
    startedAt: now,
    created: List.unmodifiable(createdAll),
    failures: List.unmodifiable(failures),
    devices: List.unmodifiable(deviceResults),
    consumedOnce: Map.unmodifiable(consumed),
  );
}

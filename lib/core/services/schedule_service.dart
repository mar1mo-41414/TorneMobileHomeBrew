/// ScheduleService implementation over UPnP SOAP XSRS (plan 12.3).
library;

import '../diagnostics.dart';
import '../endpoints.dart';
import '../errors.dart';
import '../models/schedule.dart';
import '../parsing/xsrs.dart';
import '../transport/soap_transport.dart';
import 'interfaces.dart';

/// The event id element of a listed reservation's
/// desiredMatchingID, or null when the value does not parse.
/// The listed form is the server-normalised four elements
/// (`0x<network>,0x<ts>,0x<service>,0x<event>`); the send form
/// (`,,0x<network>,0x<event>`) ends in the same element, so the
/// last element decides in both shapes.
int? scheduleEventIdOf(String desiredMatchingId) {
  final last = desiredMatchingId.split(',').last.trim();
  if (last.isEmpty) return null;
  try {
    return last.startsWith('0x') || last.startsWith('0X')
        ? int.parse(last.substring(2), radix: 16)
        : int.parse(last);
  } on FormatException {
    return null;
  }
}

/// Ids of the manual-reservation zombies in [schedules]
/// (plan 74.7 / 194): a manual reservation (event id 0) stays
/// listed after its broadcast ends, and while one remains the
/// device answers every X_CreateRecordSchedule with Fault 830.
/// EPG-linked reservations are removed by the device itself,
/// and a manual reservation that is still airing or in the
/// future is a live reservation, not a zombie — neither is
/// ever returned here.
List<String> expiredManualScheduleIds(
  List<RecordSchedule> schedules,
  DateTime now,
) => [
  for (final s in schedules)
    if (scheduleEventIdOf(s.desiredMatchingId) == 0 && !s.end.isAfter(now))
      s.id,
];

class SoapScheduleService implements ScheduleService {
  SoapScheduleService({
    required this._soap,
    required this._controlUrl,
    DiagLog? diagLog,
  }) : _diag = diagLog ?? const DiagLog.none();

  final SoapTransport _soap;
  final Uri _controlUrl;
  final DiagLog _diag;

  static const String _serviceType =
      'urn:schemas-xsrs-org:service:X_ScheduledRecording:2';

  Future<SoapResponse> _call(String action,
      [Map<String, String> args = const {}]) {
    SoapServices.scheduledRecording.action(action); // validates the name
    return _soap.call(
      controlUrl: _controlUrl,
      serviceType: _serviceType,
      action: action,
      args: args,
    );
  }

  Map<String, String> _listArgs(int startingIndex, int requestedCount) => {
        'SearchCriteria': '',
        'Filter': '*',
        'StartingIndex': '$startingIndex',
        'RequestedCount': '$requestedCount',
        'SortCriteria': '',
      };

  @override
  Future<List<RecordSchedule>> listSchedules({
    int startingIndex = 0,
    int requestedCount = 50,
  }) async {
    final resp = await _call(
        'X_GetRecordScheduleList', _listArgs(startingIndex, requestedCount));
    final result = resp.result;
    if (result == null) {
      throw NasneError.parse('soap:X_GetRecordScheduleList',
          cause: 'missing Result');
    }
    return [
      for (final item in parseXsrsItems(result, 'soap:X_GetRecordScheduleList'))
        recordScheduleFromXsrs(item, source: 'soap:X_GetRecordScheduleList'),
    ];
  }

  @override
  Future<String> createSchedule(NewRecordSchedule schedule) async {
    try {
      return await _createOnce(schedule);
    } on NasneError catch (e) {
      // Fault 830 is the manual-reservation zombie rule
      // (plan 74.7 / 194): an ended manual reservation stays
      // listed and blocks every further create until it is
      // deleted. Remove exactly those leftovers and retry
      // once. An 830 with no zombie listed is a different
      // failure and propagates unchanged, as does any other
      // fault.
      if (e.category != NasneErrorCategory.soapFault || e.code != '830') {
        rethrow;
      }
      final zombies = expiredManualScheduleIds(
        await _listAllSchedules(),
        DateTime.now(),
      );
      if (zombies.isEmpty) rethrow;
      for (final id in zombies) {
        await deleteSchedule(id);
      }
      _diag(
        DiagCategory.reservation,
        'create blocked by Fault 830; removed expired manual '
        'reservations ${zombies.join(',')} and retrying',
      );
      return _createOnce(schedule);
    }
  }

  Future<String> _createOnce(NewRecordSchedule schedule) async {
    final elements = buildXsrsDocument(buildCreateItemXml(schedule));
    final resp = await _call('X_CreateRecordSchedule', {'Elements': elements});
    final rawId = resp.values['RecordScheduleID'];
    if (rawId == null || rawId.isEmpty) {
      throw NasneError.parse('soap:X_CreateRecordSchedule',
          cause: 'missing RecordScheduleID in response');
    }
    // The response form carries a literal "0x" prefix over the decimal
    // list id and fails deletion with 803 (plan 11.7); keep only the
    // normalised form.
    return normalizeScheduleId(rawId);
  }

  /// The whole schedule list, paging past the 50-item page the
  /// single call returns (the device holds up to 100). The
  /// paging stop rules mirror schedulesProvider (plan 120): a
  /// short page, or a page adding no new id, ends the walk.
  Future<List<RecordSchedule>> _listAllSchedules() async {
    final all = <RecordSchedule>[];
    final seen = <String>{};
    var index = 0;
    while (true) {
      final page = await listSchedules(
        startingIndex: index,
        requestedCount: 50,
      );
      var added = 0;
      for (final s in page) {
        if (seen.add(s.id)) {
          all.add(s);
          added++;
        }
      }
      if (page.length < 50 || added == 0) break;
      index += page.length;
    }
    return all;
  }

  @override
  Future<void> updateSchedule(ScheduleUpdate update) async {
    if (!update.hasChangeField) {
      // Measured rule (phase 1 update matrix): the device faults
      // priorityFlag-only updates with 853 and updates without
      // priorityFlag with 402, so require the mandatory priorityFlag
      // (in the model) plus at least one change field, client-side.
      throw NasneError.validation('soap:X_UpdateRecordSchedule',
          'update needs priorityFlag plus at least one change field');
    }
    final elements = buildXsrsDocument(buildUpdateItemXml(update));
    await _call('X_UpdateRecordSchedule', {'Elements': elements});
  }

  @override
  Future<void> deleteSchedule(String id) async {
    await _call('X_DeleteRecordSchedule', {'RecordScheduleID': id});
  }

  @override
  Future<List<RecordSchedule>> checkConflicts(
      NewRecordSchedule candidate) async {
    // Phase 1 re-confirmation (plan 13): the phase 0 Fault from this
    // action was NOT a reservation-count quirk. A variant matrix on
    // the real device isolated the cause: the phase 0 candidate used
    // the compact +0900 datetime notation, which the xsrs write-side
    // actions reject (Fault 402 without an item id attribute, 803
    // with id=""); the colon form +09:00 succeeds at any reservation
    // count, including zero. A Fault here is therefore a genuine
    // request-shape error and propagates unchanged.
    final elements = buildXsrsDocument(buildCreateItemXml(candidate));
    final resp = await _call('X_GetConflictList', {'Elements': elements});
    final result = resp.result;
    if (result == null) return const [];
    return [
      for (final item in parseXsrsItems(result, 'soap:X_GetConflictList'))
        recordScheduleFromXsrs(item, source: 'soap:X_GetConflictList'),
    ];
  }
}

/// Chase follow-on policy (fork import): only a still-
/// recording title on the same channel, starting at the
/// current programme's scheduled end, is followed into.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/models/schedule.dart';
import 'package:tmhb/core/models/title.dart';
import 'package:tmhb/ui/player_chase_policy.dart';

const _channelA = ScheduleChannel(
  broadcastingType: 1,
  channelType: 0,
  serviceId: 101,
);
const _channelB = ScheduleChannel(
  broadcastingType: 1,
  channelType: 0,
  serviceId: 102,
);

RecordedTitle _t(
  String id, {
  ScheduleChannel? channel = _channelA,
  String? start = '2026-12-03T19:00:00+09:00',
  int? durationSeconds = 3600,
  bool recording = false,
}) => RecordedTitle(
  id: id,
  title: '番組$id',
  channel: channel,
  scheduledStart: start == null ? null : DateTime.parse(start),
  scheduledDurationSeconds: durationSeconds,
  recordingFlag: recording,
);

void main() {
  group('nextChaseTitle', () {
    final current = _t('1', recording: true);

    test('follows the next slot on the same channel while it records', () {
      final next = _t(
        '2',
        start: '2026-12-03T20:00:00+09:00',
        durationSeconds: 1800,
        recording: true,
      );
      expect(nextChaseTitle(current: current, titles: [current, next]), next);
    });

    test('a small guide slip is within tolerance', () {
      final next = _t(
        '2',
        start: '2026-12-03T20:01:00+09:00',
        durationSeconds: 1800,
        recording: true,
      );
      expect(
        nextChaseTitle(current: current, titles: [current, next]),
        isNotNull,
      );
    });

    test('does not follow another channel or a finished recording', () {
      final otherChannel = _t(
        '2',
        channel: _channelB,
        start: '2026-12-03T20:00:00+09:00',
        recording: true,
      );
      final notRecording = _t(
        '3',
        start: '2026-12-03T20:00:00+09:00',
        recording: false,
      );
      final late = _t('4', start: '2026-12-03T21:00:00+09:00', recording: true);
      expect(
        nextChaseTitle(
          current: current,
          titles: [current, otherChannel, notRecording, late],
        ),
        isNull,
      );
    });

    test('a current title without a slot cannot be followed', () {
      final noSlot = _t('9', durationSeconds: null, recording: true);
      final next = _t('2', start: '2026-12-03T20:00:00+09:00', recording: true);
      expect(nextChaseTitle(current: noSlot, titles: [noSlot, next]), isNull);
    });
  });
}

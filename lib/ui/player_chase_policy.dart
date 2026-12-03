/// Chase playback follow-on policy (fork import): when a
/// chased recording finishes — the recording ended while the
/// viewer was catching up — the programme that follows it on
/// the same channel may itself be recording, and the viewing
/// can continue straight into chasing that one. This file
/// decides which title that is; the screen performs the swap.
library;

import '../core/models/title.dart';

/// The title to continue chasing after [current]'s recording
/// ends: a title on the same channel (the same service) whose
/// scheduled start falls at the end of [current]'s scheduled
/// slot — within a small tolerance for guide rounding — and
/// that is itself still recording. Both the channel match and
/// the time adjacency are required, so an unrelated recording
/// elsewhere is never followed into. Null when there is no
/// such title.
RecordedTitle? nextChaseTitle({
  required RecordedTitle current,
  required List<RecordedTitle> titles,
  Duration tolerance = const Duration(minutes: 2),
}) {
  final channel = current.channel;
  final start = current.scheduledStart;
  final durationSeconds = current.scheduledDurationSeconds;
  if (channel == null || start == null || durationSeconds == null) {
    return null;
  }
  final end = start.add(Duration(seconds: durationSeconds));
  RecordedTitle? best;
  for (final t in titles) {
    if (t.id == current.id || !t.recordingFlag) continue;
    final c = t.channel;
    if (c == null) continue;
    if (c.serviceId != channel.serviceId ||
        c.broadcastingType != channel.broadcastingType) {
      continue;
    }
    final s = t.scheduledStart;
    if (s == null) continue;
    final delta = s.difference(end).abs();
    if (delta > tolerance) continue;
    if (best == null || s.isBefore(best.scheduledStart!)) best = t;
  }
  return best;
}

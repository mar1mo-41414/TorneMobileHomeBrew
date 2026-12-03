/// Chase-playback (recording timeshift) resume arithmetic.
///
/// A recording in progress can be played from its head while
/// the unit keeps writing (plan 90): the stream simply ends —
/// or breaks with a framing error — when the reader catches up
/// with the write head. Resuming means re-asking with a DLNA
/// time seek at an estimate of the position already served,
/// then discarding the overlap so the plaintext continues
/// byte-exactly. This file holds the estimates as pure
/// arithmetic; the proxy owns the waiting and the re-asking.
library;

/// The recording's state, sampled when a chase stream ends:
/// whether the unit is still recording it, the content size
/// snapshot the title list currently reports (a growing value
/// while the recording runs), and when the recording started.
class ChaseRecordingStatus {
  const ChaseRecordingStatus({
    required this.stillRecording,
    this.cleartextSize,
    this.scheduledStart,
  });

  final bool stillRecording;
  final int? cleartextSize;
  final DateTime? scheduledStart;
}

/// Samples the recording's current state (the engine wires the
/// title list into this). Null when the state cannot be read —
/// the stream then ends as an ordinary end.
typedef ChaseStatusSource = Future<ChaseRecordingStatus?> Function();

/// How far behind the estimated position a resume aims, in
/// seconds: the estimate is built from averages, and landing
/// BEFORE the served position only costs discarded overlap,
/// while landing past it would skip content outright.
const double chaseResumeSafetySeconds = 5;

/// Estimates the position (in seconds from the recording's
/// head) to resume a chase stream at, from what the session
/// has served so far and the recording's growth.
/// [plainBytesServed] is the plaintext handed downstream;
/// [plainBytesDecoded] is the plaintext the decryptor
/// produced, which runs ahead of the served count by the
/// overlap each resume re-decodes.
///
/// The title list's size snapshot covers the whole recording
/// so far, so size / elapsed recording time is the content's
/// average cipher rate; the session's own plain/cipher ratio
/// converts it to a plaintext rate, and the served plaintext
/// divided by that rate is the position reached. The safety
/// margin then steps back from it. Null when any input is
/// missing or degenerate — the caller ends the stream instead
/// of guessing.
double? estimateChaseResumeSeconds({
  required int plainBytesServed,
  required int plainBytesDecoded,
  required int cipherBytesServed,
  required ChaseRecordingStatus status,
  required DateTime now,
  double safetySeconds = chaseResumeSafetySeconds,
}) {
  final size = status.cleartextSize;
  final start = status.scheduledStart;
  if (size == null || size <= 0 || start == null) return null;
  if (plainBytesServed <= 0 || plainBytesDecoded <= 0) return null;
  if (cipherBytesServed <= 0) return null;
  final elapsedSeconds = now.difference(start).inMicroseconds / 1e6;
  if (elapsedSeconds <= 0) return null;
  final cipherRate = size / elapsedSeconds;
  // The plain/cipher conversion uses the DECODED totals: a
  // resume re-decodes its overlap, so the decoded count runs
  // ahead of what was actually served downstream, and only
  // the decoded pair measures the stream's own ratio. The
  // position reached, on the other hand, is the SERVED count:
  // what the player has (or will) play.
  final plainRate = cipherRate * plainBytesDecoded / cipherBytesServed;
  if (plainRate <= 0) return null;
  final reached = plainBytesServed / plainRate;
  final resume = reached - safetySeconds;
  return resume > 0 ? resume : 0;
}

/// How many plaintext bytes of a resumed stream to discard so
/// it continues exactly where the served stream stopped.
///
/// [resumeStartCipherByte] is the byte position the source
/// declared for the resumed stream (its TimeSeekRange answer).
/// Cipher and plaintext positions differ by the PCP overhead;
/// the session's served ratio converts between them. A resume
/// that starts at or past the served position discards nothing
/// (the estimate aimed behind; a source that starts ahead
/// leaves a gap the caller logs).
int chaseSkipPlainBytes({
  required int plainBytesServed,
  required int plainBytesDecoded,
  required int cipherBytesServed,
  required int resumeStartCipherByte,
}) {
  if (plainBytesServed <= 0 || plainBytesDecoded <= 0) return 0;
  if (cipherBytesServed <= 0) return 0;
  final resumePlainStart =
      resumeStartCipherByte * plainBytesDecoded ~/ cipherBytesServed;
  final skip = plainBytesServed - resumePlainStart;
  return skip > 0 ? skip : 0;
}

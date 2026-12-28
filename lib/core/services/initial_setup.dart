/// Initial-setup (地域設定・チャンネルスキャン・完了) decision
/// logic (plan 230), kept pure so the guard and the scan
/// progress judgement are testable without a unit.
///
/// The wire parameters themselves live in the endpoint table
/// and [SettingsService]; they follow the unit's own Web UI
/// (nasneHOME): area set, then a terrestrial channel scan
/// (`broadcastingType=2` — the Web UI never scans BS/CS, the
/// satellite bands ride on a fixed channel list), progress
/// polled once a second, and `finishSetup` sent only after
/// the scan reaches 100%.
library;

/// Why an initial-setup run may not start, in viewer terms.
/// Null from [initialSetupBlockReason] means the run may
/// start.
///
/// The shape mirrors the speed test's do-not-interrupt gate
/// (plan 222 era, `speedTestBlockReason`): a channel scan
/// holds the tuner and rebuilds the channel list, so it
/// refuses to start while the unit is recording, is about
/// to record, or has DTCP-IP viewers connected. The caller
/// treats a gate check that itself fails as a refusal too —
/// not knowing is not permission (fail-closed).
String? initialSetupBlockReason({
  required bool recordingNow,
  required Duration? untilNextRecording,
  required int dtcpClientCount,
}) {
  if (recordingNow) {
    return '録画中のため実行できません。録画が終わってからお試しください。';
  }
  if (untilNextRecording != null &&
      untilNextRecording <= const Duration(minutes: 2)) {
    return 'まもなく録画が始まるため実行できません。録画が終わってからお試しください。';
  }
  if (dtcpClientCount > 0) {
    return '視聴中の端末があるため実行できません。視聴を終えてからお試しください。';
  }
  return null;
}

/// What one progress observation means for a scan this app
/// started.
enum ChannelScanPhase {
  /// Start was accepted but the unit has not reported any
  /// progress yet. An idle unit also reports
  /// `status=1 / 0%`, so this state alone proves nothing —
  /// it is only meaningful in the context after a
  /// successful Start (plan 230).
  waiting,

  /// The scan is under way.
  scanning,

  /// `completePercent` reached 100. Only now may the
  /// caller send `finishSetup`.
  complete,

  /// The scan ended without reaching 100, never got
  /// going, or ran past the overall cap. `finishSetup`
  /// must not be sent.
  failed,
}

/// Judges the progress stream of one terrestrial channel
/// scan from its Start.
///
/// Measured / Web-UI semantics (plan 230): progress reads
/// `{status, completePercent}`; `status == 1` is
/// failure-or-idle, and `completePercent == 100` is
/// completion. The tracker therefore decides in context:
/// before any progress, `status=1 / 0%` is the waiting
/// state for a grace period; once progress has been seen,
/// a return to `status=1` below 100% is a failure.
class ChannelScanTracker {
  ChannelScanTracker({
    this.waitingGrace = const Duration(seconds: 30),
    this.overallTimeout = const Duration(minutes: 15),
  });

  /// How long `status=1 / 0%` may persist after Start
  /// before the scan is judged never to have begun.
  final Duration waitingGrace;

  /// Hard cap on one scan. A terrestrial scan takes
  /// minutes; past this the run is judged failed rather
  /// than polled forever.
  final Duration overallTimeout;

  bool _sawProgress = false;

  /// Whether any observation so far reported progress
  /// above 0% (diagnostics).
  bool get sawProgress => _sawProgress;

  /// Feeds one observation taken [elapsed] after Start was
  /// accepted and returns its phase. [completePercent] is
  /// the unit's raw value; 100 (or above) is completion
  /// regardless of [status].
  ChannelScanPhase observe({
    required int status,
    required int completePercent,
    required Duration elapsed,
  }) {
    if (completePercent >= 100) return ChannelScanPhase.complete;
    if (completePercent > 0) _sawProgress = true;
    if (elapsed >= overallTimeout) return ChannelScanPhase.failed;
    if (_sawProgress) {
      // Progress was reported and the unit is back to the
      // idle/failure status below 100%: the scan ended
      // without completing.
      return status == 1
          ? ChannelScanPhase.failed
          : ChannelScanPhase.scanning;
    }
    if (status != 1) {
      // The unit left the idle status: the scan is under
      // way even though the percentage has not moved yet.
      return ChannelScanPhase.scanning;
    }
    return elapsed >= waitingGrace
        ? ChannelScanPhase.failed
        : ChannelScanPhase.waiting;
  }
}

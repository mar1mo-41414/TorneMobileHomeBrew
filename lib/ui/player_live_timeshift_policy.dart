/// Live timeshift, catch-up and freeze-recovery policy
/// (plan 175).
///
/// On this app a live stream's reservoir is the DTCP
/// proxy's prefetch bank (plans 126/129): while the viewer
/// pauses, the pump keeps filling the queue up to the
/// playback buffer setting's cap, so the timeshift depth is
/// the buffer setting's depth. The proxy measures the bank
/// in seconds ([LiveBankProbe]); this file holds the pure
/// decisions the player screen makes from that measurement:
///
/// - which rate drains the bank (the catch-up), with
///   hysteresis so the rate does not flap at the boundaries;
/// - when the catch-up engages at all: a small standing lag
///   is the pipeline's own delay, not a timeshift;
/// - when a live picture that stopped advancing counts as
///   silently frozen, and what happens then — a fresh
///   session restarts at the live edge by construction, so
///   re-syncing is restarting; after a bounded number of
///   automatic restarts the screen hands over to the
///   viewer through the existing interruption notice
///   (plan 80) instead of looping forever.
///
/// The catch-up rates and the 12-second freeze measure come
/// from the fork's playback work; the fork's own timeshift
/// rides the player's disc cache, which this app does not
/// use for live (plan 54), so the policy is re-based on the
/// proxy bank here.
library;

/// The lag, in seconds, at which automatic catch-up engages.
/// Below it the viewer counts as watching live; the standing
/// pipeline delay alone accounts for a second or three.
const double liveCatchUpEngageSeconds = 6.0;

/// The lag, in seconds, at or below which the viewer counts
/// as back at the live edge: the catch-up returns to 1.0.
const double liveCatchUpEdgeSeconds = 2.0;

/// The playback rate for draining a lag of [lagSeconds].
/// The steps trade catch-up speed against how much of the
/// bank each second of viewing consumes; [currentRate] is
/// the rate in force and widens each step's band (the
/// fork's hysteresis), so a lag hovering at a boundary does
/// not flip the rate back and forth.
double liveCatchUpRateForLag(double lagSeconds, {double? currentRate}) {
  if (lagSeconds <= liveCatchUpEdgeSeconds) return 1.0;
  if (currentRate != null) {
    if (currentRate >= 2.0 && lagSeconds > 115.0) return 2.0;
    if (currentRate >= 1.5 && lagSeconds > 25.0 && lagSeconds <= 120.0) {
      return 1.5;
    }
    if (currentRate >= 1.25 && lagSeconds <= 30.0) return 1.25;
  }
  if (lagSeconds > 120.0) return 2.0;
  if (lagSeconds > 30.0) return 1.5;
  return 1.25;
}

/// The rate the player should be running at for [lagSeconds]
/// given the rate in force and the viewer's catch-up
/// preference: 1.0 while the preference is off, 1.0 below
/// the engage line until a catch-up is under way, and the
/// stepped rate otherwise.
double liveCatchUpTargetRate({
  required double lagSeconds,
  required double currentRate,
  required bool autoCatchUpEnabled,
}) {
  if (!autoCatchUpEnabled) return 1.0;
  if (currentRate <= 1.0 && lagSeconds < liveCatchUpEngageSeconds) {
    return 1.0;
  }
  return liveCatchUpRateForLag(lagSeconds, currentRate: currentRate);
}

/// How long the play position may stay frozen — playing,
/// not buffering, no error — before the session counts as
/// silently stalled (the fork's mod.12 measure).
const Duration liveFreezeResyncThreshold = Duration(seconds: 12);

/// How many automatic re-syncs one player screen attempts
/// before handing the freeze to the viewer. A session that
/// played a full minute of content first earns the count
/// back (the screen resets it), so the bound is on
/// consecutive futile restarts, not on a long evening's
/// total.
const int liveFreezeMaxAutoResyncs = 2;

/// Content a re-synced session must play before the
/// automatic re-sync count resets.
const Duration liveFreezeResetPlayback = Duration(seconds: 60);

/// What the freeze watch should do with an observation.
enum LiveFreezeAction {
  /// Nothing: playback is advancing, or a state that owns
  /// the stall (buffering, an error, a channel switch, the
  /// interruption notice) is in charge.
  none,

  /// Restart the session at the live edge.
  resync,

  /// The automatic restarts are spent: hand over to the
  /// viewer through the interruption notice.
  giveUp,
}

/// The freeze decision (plan 175). [sincePositionAdvance] is
/// how long the position has not moved; [autoResyncsUsed] is
/// the count of automatic re-syncs since the last full
/// minute of clean playback.
LiveFreezeAction liveFreezeAction({
  required bool live,
  required bool playingNow,
  required bool bufferingNow,
  required bool interrupted,
  required bool hasError,
  required bool swapInFlight,
  required Duration sincePositionAdvance,
  required int autoResyncsUsed,
}) {
  if (!live ||
      !playingNow ||
      bufferingNow ||
      interrupted ||
      hasError ||
      swapInFlight) {
    return LiveFreezeAction.none;
  }
  if (sincePositionAdvance < liveFreezeResyncThreshold) {
    return LiveFreezeAction.none;
  }
  return autoResyncsUsed < liveFreezeMaxAutoResyncs
      ? LiveFreezeAction.resync
      : LiveFreezeAction.giveUp;
}

/// The lag as the viewer reads it on the player screen's
/// chip: seconds under a minute, minutes (and seconds) at
/// and above it.
String liveLagLabel(double lagSeconds) {
  final total = lagSeconds.floor();
  if (total < 60) return '$total秒遅れ';
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return seconds == 0 ? '$minutes分遅れ' : '$minutes分$seconds秒遅れ';
}

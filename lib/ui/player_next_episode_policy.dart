/// Next-episode autoplay policy (fork import): when a recorded
/// episode ends, the player advances to the next episode of the
/// same series. This file holds the pure decisions — the
/// countdown card's visibility and the playback hand-off types;
/// the screen owns the timers and the session swap.
library;

import '../core/models/title.dart';
import '../core/services/interfaces.dart';

/// One started next episode: its session, the episode itself,
/// and the episode after it (already resolved by the caller, so
/// a chain of episodes advances without re-deriving anything in
/// the player).
class NextEpisodePlayback {
  const NextEpisodePlayback({
    required this.session,
    required this.title,
    this.followingEpisode,
  });

  final PlaybackSession session;
  final RecordedTitle title;
  final RecordedTitle? followingEpisode;
}

/// Starts [episode]'s playback for the next-episode advance
/// and resolves the episode after it. Null when the episode
/// cannot be started (no playable res, say) — the advance then
/// simply does not happen and the finished episode's screen
/// state stands.
typedef NextEpisodeStarter = Future<NextEpisodePlayback?> Function(
  RecordedTitle episode,
);

/// The countdown card's state: whether it shows, and the whole
/// seconds left before the episode ends.
class NextEpisodeCountdownState {
  const NextEpisodeCountdownState({
    required this.visible,
    required this.remainingSeconds,
  });

  final bool visible;
  final int remainingSeconds;
}

/// The countdown shows only in the last stretch of a recorded
/// (not live) playback: long enough to read and act on, short
/// enough not to cover the programme. A dismissed card, an
/// in-flight switch, an interruption or an error all hide it,
/// and very short programmes never show it at all.
NextEpisodeCountdownState nextEpisodeCountdownState({
  required bool live,
  required bool hasNext,
  required bool dismissed,
  required bool switching,
  required bool interrupted,
  required bool hasError,
  required Duration position,
  required Duration duration,
}) {
  const minDuration = Duration(seconds: 45);
  const window = Duration(seconds: 15);
  final remaining = duration - position;
  final visible =
      !live &&
      hasNext &&
      !dismissed &&
      !switching &&
      !interrupted &&
      !hasError &&
      duration >= minDuration &&
      remaining > Duration.zero &&
      remaining <= window;
  return NextEpisodeCountdownState(
    visible: visible,
    remainingSeconds: remaining <= Duration.zero
        ? 0
        : (remaining.inMilliseconds + 999) ~/ 1000,
  );
}

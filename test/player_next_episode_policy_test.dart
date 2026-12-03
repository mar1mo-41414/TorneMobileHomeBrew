/// Next-episode countdown policy (fork import): the card
/// shows only in the last stretch of a long-enough recording,
/// and every suppressor hides it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/player_next_episode_policy.dart';

NextEpisodeCountdownState _state({
  bool live = false,
  bool hasNext = true,
  bool dismissed = false,
  bool switching = false,
  bool interrupted = false,
  bool hasError = false,
  Duration position = const Duration(minutes: 29, seconds: 50),
  Duration duration = const Duration(minutes: 30),
}) => nextEpisodeCountdownState(
  live: live,
  hasNext: hasNext,
  dismissed: dismissed,
  switching: switching,
  interrupted: interrupted,
  hasError: hasError,
  position: position,
  duration: duration,
);

void main() {
  group('nextEpisodeCountdownState', () {
    test('shows in the last 15 seconds with whole seconds left', () {
      final s = _state();
      expect(s.visible, isTrue);
      expect(s.remainingSeconds, 10);
    });

    test('rounds the remaining seconds up', () {
      final s = _state(
        position: const Duration(minutes: 29, seconds: 50, milliseconds: 1),
      );
      expect(s.remainingSeconds, 10);
    });

    test('hidden before the window and at the very end', () {
      expect(_state(position: const Duration(minutes: 29)).visible, isFalse);
      expect(_state(position: const Duration(minutes: 30)).visible, isFalse);
    });

    test('short programmes never show the card', () {
      expect(
        _state(
          position: const Duration(seconds: 30),
          duration: const Duration(seconds: 44),
        ).visible,
        isFalse,
      );
    });

    test('every suppressor hides it', () {
      expect(_state(live: true).visible, isFalse);
      expect(_state(hasNext: false).visible, isFalse);
      expect(_state(dismissed: true).visible, isFalse);
      expect(_state(switching: true).visible, isFalse);
      expect(_state(interrupted: true).visible, isFalse);
      expect(_state(hasError: true).visible, isFalse);
    });
  });
}

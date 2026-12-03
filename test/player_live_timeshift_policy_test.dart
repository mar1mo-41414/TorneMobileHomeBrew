/// Live timeshift policy tests (plan 175): the catch-up
/// rate steps and their hysteresis, the engage/edge lines
/// the target rate is built from, the freeze decision's
/// full matrix, and the lag label.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/ui/player_live_timeshift_policy.dart';

void main() {
  group('liveCatchUpRateForLag', () {
    test('at or below the edge line the rate is 1.0', () {
      expect(liveCatchUpRateForLag(0), 1.0);
      expect(liveCatchUpRateForLag(liveCatchUpEdgeSeconds), 1.0);
      expect(liveCatchUpRateForLag(1.0, currentRate: 1.5), 1.0);
    });

    test('the steps rise with the lag', () {
      expect(liveCatchUpRateForLag(3), 1.25);
      expect(liveCatchUpRateForLag(30), 1.25);
      expect(liveCatchUpRateForLag(31), 1.5);
      expect(liveCatchUpRateForLag(120), 1.5);
      expect(liveCatchUpRateForLag(121), 2.0);
      expect(liveCatchUpRateForLag(3600), 2.0);
    });

    test('hysteresis holds a rate inside its widened band', () {
      // At 1.25 the band reaches down to the edge line.
      expect(liveCatchUpRateForLag(2.5, currentRate: 1.25), 1.25);
      // At 1.5 the band reaches down to 25 s (the step
      // boundary is 30) and up to 120 s.
      expect(liveCatchUpRateForLag(26, currentRate: 1.5), 1.5);
      expect(liveCatchUpRateForLag(24, currentRate: 1.5), 1.25);
      expect(liveCatchUpRateForLag(119, currentRate: 1.5), 1.5);
      // At 2.0 the band reaches down to 115 s.
      expect(liveCatchUpRateForLag(116, currentRate: 2.0), 2.0);
      expect(liveCatchUpRateForLag(114, currentRate: 2.0), 1.5);
    });

    test('hysteresis never holds a rate past the edge line', () {
      expect(liveCatchUpRateForLag(1.5, currentRate: 2.0), 1.0);
    });
  });

  group('liveCatchUpTargetRate', () {
    test('the preference off pins the rate to 1.0', () {
      expect(
        liveCatchUpTargetRate(
          lagSeconds: 300,
          currentRate: 1.5,
          autoCatchUpEnabled: false,
        ),
        1.0,
      );
    });

    test('below the engage line a standing 1.0 stays 1.0', () {
      expect(
        liveCatchUpTargetRate(
          lagSeconds: liveCatchUpEngageSeconds - 0.1,
          currentRate: 1.0,
          autoCatchUpEnabled: true,
        ),
        1.0,
      );
      expect(
        liveCatchUpTargetRate(
          lagSeconds: liveCatchUpEngageSeconds,
          currentRate: 1.0,
          autoCatchUpEnabled: true,
        ),
        1.25,
      );
    });

    test('a catch-up under way follows the steps down to the edge', () {
      expect(
        liveCatchUpTargetRate(
          lagSeconds: 4,
          currentRate: 1.25,
          autoCatchUpEnabled: true,
        ),
        1.25,
      );
      expect(
        liveCatchUpTargetRate(
          lagSeconds: 1,
          currentRate: 1.25,
          autoCatchUpEnabled: true,
        ),
        1.0,
      );
    });
  });

  group('liveFreezeAction', () {
    LiveFreezeAction decide({
      bool live = true,
      bool playingNow = true,
      bool bufferingNow = false,
      bool interrupted = false,
      bool hasError = false,
      bool swapInFlight = false,
      Duration since = const Duration(seconds: 30),
      int used = 0,
    }) => liveFreezeAction(
      live: live,
      playingNow: playingNow,
      bufferingNow: bufferingNow,
      interrupted: interrupted,
      hasError: hasError,
      swapInFlight: swapInFlight,
      sincePositionAdvance: since,
      autoResyncsUsed: used,
    );

    test('a frozen live picture past the threshold re-syncs', () {
      expect(decide(), LiveFreezeAction.resync);
      expect(decide(since: liveFreezeResyncThreshold), LiveFreezeAction.resync);
    });

    test('under the threshold nothing happens', () {
      expect(decide(since: const Duration(seconds: 11)), LiveFreezeAction.none);
    });

    test('states that own the stall suppress the watch', () {
      expect(decide(live: false), LiveFreezeAction.none);
      expect(decide(playingNow: false), LiveFreezeAction.none);
      expect(decide(bufferingNow: true), LiveFreezeAction.none);
      expect(decide(interrupted: true), LiveFreezeAction.none);
      expect(decide(hasError: true), LiveFreezeAction.none);
      expect(decide(swapInFlight: true), LiveFreezeAction.none);
    });

    test('spent attempts hand over to the viewer', () {
      expect(decide(used: liveFreezeMaxAutoResyncs), LiveFreezeAction.giveUp);
      expect(
        decide(used: liveFreezeMaxAutoResyncs - 1),
        LiveFreezeAction.resync,
      );
    });
  });

  group('liveLagLabel', () {
    test('seconds under a minute, minutes at and above it', () {
      expect(liveLagLabel(0.4), '0秒遅れ');
      expect(liveLagLabel(45.9), '45秒遅れ');
      expect(liveLagLabel(60), '1分遅れ');
      expect(liveLagLabel(125), '2分5秒遅れ');
      expect(liveLagLabel(600), '10分遅れ');
    });
  });
}

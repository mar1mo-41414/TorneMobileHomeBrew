/// Reservation target-device policy (plan 191): when the
/// create form offers the target selector, and how a chosen
/// host resolves back to a registration.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/schedule_target_policy.dart';

const regA = RegisteredNasne(
  host: '192.0.2.10',
  udn: 'uuid:a',
  friendlyName: 'A',
  macAddr: '00:11:22:33:44:55',
);

const regB = RegisteredNasne(
  host: '192.0.2.11',
  udn: 'uuid:b',
  friendlyName: 'B',
  macAddr: '00:11:22:33:44:66',
);

void main() {
  group('canSelectReservationTarget', () {
    test('manual create with several devices offers the selector', () {
      expect(
        canSelectReservationTarget(
          registrationCount: 2,
          isCreate: true,
          hasPrefill: false,
        ),
        isTrue,
      );
      expect(
        canSelectReservationTarget(
          registrationCount: 3,
          isCreate: true,
          hasPrefill: false,
        ),
        isTrue,
      );
    });

    test('a single device never offers it', () {
      expect(
        canSelectReservationTarget(
          registrationCount: 1,
          isCreate: true,
          hasPrefill: false,
        ),
        isFalse,
      );
      expect(
        canSelectReservationTarget(
          registrationCount: 0,
          isCreate: true,
          hasPrefill: false,
        ),
        isFalse,
      );
    });

    test('an EPG prefill never offers it (channel/event are source-bound)', () {
      expect(
        canSelectReservationTarget(
          registrationCount: 2,
          isCreate: true,
          hasPrefill: true,
        ),
        isFalse,
      );
    });

    test('edit / time-change never offer it', () {
      expect(
        canSelectReservationTarget(
          registrationCount: 2,
          isCreate: false,
          hasPrefill: false,
        ),
        isFalse,
      );
    });
  });

  group('resolveReservationTarget', () {
    test('a registered host resolves to that device', () {
      expect(resolveReservationTarget([regA, regB], regB.host, regA), regB);
    });

    test('null or unknown hosts fall back', () {
      expect(resolveReservationTarget([regA, regB], null, regA), regA);
      expect(resolveReservationTarget([regA, regB], '192.0.2.99', regA), regA);
    });

    test('a fallback that was removed resolves to the first device', () {
      const regC = RegisteredNasne(
        host: '192.0.2.12',
        udn: 'uuid:c',
        friendlyName: 'C',
        macAddr: '00:11:22:33:44:77',
      );
      expect(resolveReservationTarget([regA, regB], null, regC), regA);
      expect(resolveReservationTarget(const [], null, regC), regC);
    });
  });

  group('reservationTargetChanged', () {
    test('compares by host', () {
      expect(reservationTargetChanged(regA, regB), isTrue);
      expect(reservationTargetChanged(regA, regA), isFalse);
    });
  });
}

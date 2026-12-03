/// Chase resume arithmetic (fork import): the resume
/// estimate aims behind the served position, and the overlap
/// discard converts a declared cipher start byte into the
/// plaintext bytes to drop.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/dtcp/chase_resume.dart';

ChaseRecordingStatus _status({int? size = 24000 * 60, DateTime? start}) =>
    ChaseRecordingStatus(
      stillRecording: true,
      cleartextSize: size,
      scheduledStart: start ?? DateTime.utc(2026, 12, 3, 12, 0, 0),
    );

void main() {
  group('estimateChaseResumeSeconds', () {
    test('estimates the reached position minus the safety margin', () {
      // 60 s of content at 24000 plain B/s; the session served
      // 30 s worth, with a 10% cipher overhead in its ratio.
      final now = DateTime.utc(2026, 12, 3, 12, 1, 0);
      final resume = estimateChaseResumeSeconds(
        plainBytesServed: 24000 * 30,
        plainBytesDecoded: 24000 * 30,
        cipherBytesServed: (24000 * 30 * 1.1).round(),
        status: _status(size: (24000 * 60 * 1.1).round()),
        now: now,
      );
      expect(resume, isNotNull);
      expect(resume!, closeTo(25, 0.6));
    });

    test('clamps at the head rather than going negative', () {
      final now = DateTime.utc(2026, 12, 3, 12, 1, 0);
      final resume = estimateChaseResumeSeconds(
        plainBytesServed: 24000 * 2,
        plainBytesDecoded: 24000 * 2,
        cipherBytesServed: 24000 * 2,
        status: _status(),
        now: now,
      );
      expect(resume, 0);
    });

    test('missing inputs estimate nothing', () {
      final now = DateTime.utc(2026, 12, 3, 12, 1, 0);
      expect(
        estimateChaseResumeSeconds(
          plainBytesServed: 100,
          plainBytesDecoded: 100,
          cipherBytesServed: 100,
          status: _status(size: null),
          now: now,
        ),
        isNull,
      );
      expect(
        estimateChaseResumeSeconds(
          plainBytesServed: 0,
          plainBytesDecoded: 0,
          cipherBytesServed: 0,
          status: _status(),
          now: now,
        ),
        isNull,
      );
    });
  });

  group('chaseSkipPlainBytes', () {
    test(
      'discards the overlap between the resume start and the served end',
      () {
        // Ratio 1.0: resume starts 1000 cipher bytes behind the
        // served end, so 1000 plaintext bytes are overlap.
        expect(
          chaseSkipPlainBytes(
            plainBytesServed: 5000,
            plainBytesDecoded: 5000,
            cipherBytesServed: 5000,
            resumeStartCipherByte: 4000,
          ),
          1000,
        );
      },
    );

    test('converts with the session ratio', () {
      // 10% overhead: cipher 4400 corresponds to plain 4000.
      expect(
        chaseSkipPlainBytes(
          plainBytesServed: 4000,
          plainBytesDecoded: 4000,
          cipherBytesServed: 4400,
          resumeStartCipherByte: 4400,
        ),
        0,
      );
      expect(
        chaseSkipPlainBytes(
          plainBytesServed: 4000,
          plainBytesDecoded: 4000,
          cipherBytesServed: 4400,
          resumeStartCipherByte: 3300,
        ),
        1000,
      );
    });

    test('a resume at or past the served end discards nothing', () {
      expect(
        chaseSkipPlainBytes(
          plainBytesServed: 5000,
          plainBytesDecoded: 5000,
          cipherBytesServed: 5000,
          resumeStartCipherByte: 6000,
        ),
        0,
      );
    });
  });
}

/// Plan 86.6 (#6): defensive extraction of a thumbnail image
/// from the thumbnailMapGet binary payload by magic bytes.
/// Plan 99: the map's entry count, and the decode of the
/// real payload format — AES-128-CBC (app-common key, zero
/// IV) over a 360x240 YUV 4:2:2 frame, served as a BMP.
/// Plan 228: the pair order is [U, Y_right, V, Y_left],
/// not standard UYVY.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart';
import 'package:tmhb/core/parsing/thumbnail.dart';

List<int> _jpeg({int pad = 64}) => [
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  ...List.filled(pad, 0x11),
  0xFF,
  0xD9,
];

List<int> _png() => [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, // signature
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, // IHDR header
  ...List.filled(13, 0x22),
  0x00, 0x00, 0x00, 0x00, // IEND length
  0x49, 0x45, 0x4E, 0x44, // IEND
  0xAE, 0x42, 0x60, 0x82, // CRC
];

void main() {
  group('extractThumbnailImage', () {
    test('a bare JPEG payload is returned whole', () {
      final payload = _jpeg();
      expect(extractThumbnailImage(payload), payload);
    });

    test('a bare PNG payload is returned whole', () {
      final payload = _png();
      expect(extractThumbnailImage(payload), payload);
    });

    test('a JPEG embedded behind a container header is extracted', () {
      final jpeg = _jpeg();
      final payload = [
        ...List.filled(16, 0x00),
        ...jpeg,
        ...List.filled(8, 0x7F),
      ];
      expect(extractThumbnailImage(payload), jpeg);
    });

    test('a PNG embedded behind a container header is extracted', () {
      final png = _png();
      final payload = [
        ...List.filled(4, 0x03),
        ...png,
        ...List.filled(4, 0x00),
      ];
      expect(extractThumbnailImage(payload), png);
    });

    test('the earliest image wins when both kinds are present', () {
      final png = _png();
      final payload = [...png, ..._jpeg()];
      expect(extractThumbnailImage(payload), png);
    });

    test('empty and image-free payloads yield null', () {
      expect(extractThumbnailImage(const []), isNull);
      expect(extractThumbnailImage(List.filled(128, 0x00)), isNull);
      expect(extractThumbnailImage('not an image'.codeUnits), isNull);
    });

    test('an embedded JPEG without an end marker yields null', () {
      final payload = [
        ...List.filled(8, 0x00),
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        ...List.filled(32, 0x11),
      ];
      expect(extractThumbnailImage(payload), isNull);
    });

    test('an embedded PNG without IEND yields null', () {
      final payload = [
        ...List.filled(8, 0x00),
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        ...List.filled(32, 0x22),
      ];
      expect(extractThumbnailImage(payload), isNull);
    });
  });

  group('thumbnailEntryCount', () {
    List<int> map(int count, {int? bytes}) {
      final out = <int>[
        (count >> 24) & 0xFF,
        (count >> 16) & 0xFF,
        (count >> 8) & 0xFF,
        count & 0xFF,
      ];
      for (var i = 0; i < count; i++) {
        out.addAll([0x00, 0x00, 0x0A, 0x00]);
      }
      return bytes == null ? out : out.sublist(0, bytes);
    }

    test('reads the big-endian count', () {
      expect(thumbnailEntryCount(map(3)), 3);
      expect(thumbnailEntryCount(map(0)), 0);
      expect(thumbnailEntryCount(map(242)), 242);
    });

    test('rejects truncated or absurd payloads', () {
      expect(thumbnailEntryCount(map(3, bytes: 8)), isNull);
      expect(thumbnailEntryCount(const []), isNull);
      expect(thumbnailEntryCount(const [0xFF, 0xFF, 0xFF, 0xFF]), isNull);
    });
  });

  group('parseThumbnailMap', () {
    // Values measured on a stock unit (plan 220): a
    // 1,794-second title whose map wraps past 2^24 at the
    // fifth entry. The unit is 512/90000 s, so the
    // ~2,639-unit steps are ~15 s.
    List<int> mapOf(List<int> values) {
      final out = <int>[];
      void u32(int v) => out.addAll([
        (v >> 24) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 8) & 0xFF,
        v & 0xFF,
      ]);
      u32(values.length);
      values.forEach(u32);
      return out;
    }

    test('entry 0 is the head and steps are about 15 seconds', () {
      final positions = parseThumbnailMap(
        mapOf([54106034, 54108673, 54111312, 54113952]),
      );
      expect(positions.length, 4);
      expect(positions.first, Duration.zero);
      expect(positions[1].inMilliseconds, closeTo(15017, 5));
      expect(positions[3].inSeconds, closeTo(45, 1));
    });

    test('values wrap modulo 2^24 mid-map', () {
      final positions = parseThumbnailMap(
        mapOf([67098556, 67101195, 67103835, 67106474, 50331897, 50334536]),
      );
      expect(positions.length, 6);
      for (var i = 1; i < positions.length; i++) {
        final step = positions[i] - positions[i - 1];
        expect(step.inSeconds, closeTo(15, 1), reason: 'step $i');
      }
    });

    test('empty and truncated payloads yield no positions', () {
      expect(parseThumbnailMap(const []), isEmpty);
      expect(parseThumbnailMap(mapOf(const [])), isEmpty);
      expect(parseThumbnailMap(const [0, 0, 0, 3, 0, 0]), isEmpty);
    });

    test('the nearest entry names the drag position', () {
      final positions = [
        Duration.zero,
        const Duration(seconds: 15),
        const Duration(seconds: 30),
      ];
      expect(thumbnailEntryForPosition(positions, Duration.zero), 0);
      expect(
        thumbnailEntryForPosition(positions, const Duration(seconds: 7)),
        0,
      );
      expect(
        thumbnailEntryForPosition(positions, const Duration(seconds: 8)),
        1,
      );
      expect(
        thumbnailEntryForPosition(positions, const Duration(minutes: 9)),
        2,
      );
      expect(thumbnailEntryForPosition(const [], Duration.zero), isNull);
    });
  });

  group('decodeThumbnailPayload', () {
    // The key is duplicated here on purpose: the fixture is
    // encrypted with the plan 99 app-common key so the test
    // fails if the production key ever drifts from it.
    const key = [
      0x33,
      0xa4,
      0x9d,
      0x7b,
      0x3d,
      0x0f,
      0x35,
      0x84,
      0x70,
      0x27,
      0x91,
      0x7d,
      0x64,
      0x17,
      0xdb,
      0x54,
    ];

    Uint8List encrypt(Uint8List plain) {
      final cipher = CBCBlockCipher(AESEngine())
        ..init(
          true,
          ParametersWithIV(
            KeyParameter(Uint8List.fromList(key)),
            Uint8List(16),
          ),
        );
      final out = Uint8List(plain.length);
      for (var off = 0; off < plain.length; off += 16) {
        cipher.processBlock(plain, off, out, off);
      }
      return out;
    }

    /// One UYVY frame filled with a single (U, Y, V) triple.
    Uint8List solidFrame(int u, int y, int v) {
      final frame = Uint8List(thumbnailPayloadSize);
      for (var i = 0; i < frame.length; i += 4) {
        frame[i] = u;
        frame[i + 1] = y;
        frame[i + 2] = v;
        frame[i + 3] = y;
      }
      return frame;
    }

    test('rejects payloads that are not exactly one frame', () {
      expect(decodeThumbnailPayload(const []), isNull);
      expect(decodeThumbnailPayload(List.filled(172799, 0)), isNull);
      expect(decodeThumbnailPayload(List.filled(172801, 0)), isNull);
    });

    test('a neutral frame decodes to a grey BMP', () {
      final bmp = decodeThumbnailPayload(encrypt(solidFrame(128, 128, 128)))!;
      expect(bmp.length, 54 + 360 * 240 * 3);
      expect(bmp[0], 0x42); // 'B'
      expect(bmp[1], 0x4D); // 'M'
      final head = ByteData.sublistView(bmp);
      expect(head.getInt32(18, Endian.little), 360);
      expect(head.getInt32(22, Endian.little), 240);
      expect(head.getUint16(28, Endian.little), 24);
      // Every pixel is (128, 128, 128) in BGR byte order.
      for (var i = 54; i < bmp.length; i++) {
        expect(bmp[i], 128);
      }
    });

    test('chrominance follows the BT.601 full-range conversion', () {
      // U=90, Y=76, V=255 -> R=254, G=0 (clamped), B=9.
      final bmp = decodeThumbnailPayload(encrypt(solidFrame(90, 76, 255)))!;
      expect(bmp[54], 9); // B
      expect(bmp[55], 0); // G
      expect(bmp[56], 254); // R
      // The second pixel of the pair shares the chroma.
      expect(bmp[57], 9);
      expect(bmp[58], 0);
      expect(bmp[59], 254);
    });

    test('luma order within a pair is right-then-left (plan 228)', () {
      // A solid frame cannot tell the two luma bytes apart,
      // which is how the swapped assignment survived from
      // the first implementation. This frame gives the left
      // and right pixel of every pair clearly different
      // luma, varying along the row, with neutral chroma so
      // each output pixel is grey at its luma value.
      // Plaintext pair order is [U, Y_right, V, Y_left].
      final frame = Uint8List(thumbnailPayloadSize);
      for (var y = 0; y < thumbnailHeight; y++) {
        for (var x = 0; x < thumbnailWidth; x += 2) {
          final i = (y * thumbnailWidth + x) * 2;
          final pair = x ~/ 2;
          frame[i] = 128; // U
          frame[i + 1] = 200 - pair; // Y_right
          frame[i + 2] = 128; // V
          frame[i + 3] = 30 + pair; // Y_left
        }
      }
      final bmp = decodeThumbnailPayload(encrypt(frame))!;
      // BMP rows are bottom-up, but luma depends only on x,
      // so the first stored row reads left to right as
      // 30, 200, 31, 199, 32, 198, ... in BGR triples.
      // The pre-fix (standard UYVY) assignment produced
      // 200, 30, 199, 31, ... — every pair swapped.
      const expected = [30, 200, 31, 199, 32, 198, 33, 197];
      for (var px = 0; px < expected.length; px++) {
        final dst = 54 + px * 3;
        expect(bmp[dst], expected[px], reason: 'pixel $px B');
        expect(bmp[dst + 1], expected[px], reason: 'pixel $px G');
        expect(bmp[dst + 2], expected[px], reason: 'pixel $px R');
      }
      // The last pair of the row follows the same order.
      final lastPair = thumbnailWidth ~/ 2 - 1;
      final dst = 54 + (thumbnailWidth - 2) * 3;
      expect(bmp[dst], 30 + lastPair);
      expect(bmp[dst + 3], 200 - lastPair);
    });
  });
}

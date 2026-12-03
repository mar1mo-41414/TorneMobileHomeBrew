/// Chase playback at the proxy (fork import): an unseekable
/// stream of a recording in progress ends at the write head;
/// while the unit keeps recording, the proxy waits and resumes
/// with a time seek, discarding the overlap so the player
/// receives the content byte-exactly over one connection. When
/// the recording ends, the final segment drains and the stream
/// closes as an ordinary end.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/core/dtcp/chase_resume.dart';

import 'dtcp_kat.dart';

Uint8List buildPcpPacket({
  required Uint8List exchangeKey,
  required int label,
  required int encryptionMode,
  required Uint8List nonce,
  required Uint8List plaintext,
}) {
  final derived = deriveContentKey(exchangeKey, encryptionMode, nonce);
  final paddedLength = (plaintext.length + 15) & ~15;
  final padded = Uint8List(paddedLength)
    ..setRange(0, plaintext.length, plaintext);
  final cipher = aesCbcEncrypt(derived.key, derived.iv, padded);
  final header = Uint8List(PcpHeader.size);
  header[0] = encryptionMode & 0x0F;
  header[1] = label;
  header.setRange(2, 10, nonce);
  final length = plaintext.length;
  header[10] = (length >> 24) & 0xFF;
  header[11] = (length >> 16) & 0xFF;
  header[12] = (length >> 8) & 0xFF;
  header[13] = length & 0xFF;
  return Uint8List.fromList([...header, ...cipher]);
}

/// A fake recording-in-progress source. The plaintext is framed
/// into fixed-size PCP packets; [recordedPackets] says how many
/// of them the "recording" has written so far, and the test
/// grows it between status samples. Plain GETs serve the
/// recorded prefix and end; time seeks map seconds at
/// [bytesPerSecond] to the packet containing that position and
/// answer with that packet's cipher offset.
class ChaseSource {
  ChaseSource({
    required this.plaintext,
    required this.exchangeKey,
    required this.label,
    required this.encryptionMode,
  });

  static const int packetPlainBytes = 12288;
  static const double bytesPerSecond = 24000;

  final Uint8List plaintext;
  final Uint8List exchangeKey;
  final int label;
  final int encryptionMode;

  int recordedPackets = 0;
  int timeSeekCount = 0;

  int get totalPackets =>
      (plaintext.length + packetPlainBytes - 1) ~/ packetPlainBytes;

  int packetWireBytes(int index) {
    final start = index * packetPlainBytes;
    final end = start + packetPlainBytes > plaintext.length
        ? plaintext.length
        : start + packetPlainBytes;
    final plain = end - start;
    return PcpHeader.size + ((plain + 15) & ~15);
  }

  int cipherOffsetOfPacket(int index) {
    var offset = 0;
    for (var i = 0; i < index; i++) {
      offset += packetWireBytes(i);
    }
    return offset;
  }

  int get recordedCipherBytes => cipherOffsetOfPacket(recordedPackets);

  double get recordedSeconds =>
      recordedPackets * packetPlainBytes / bytesPerSecond;

  Uint8List wireFromPacket(int firstPacket) {
    final nonce = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
    final builder = BytesBuilder(copy: false);
    for (var i = firstPacket; i < recordedPackets; i++) {
      final start = i * packetPlainBytes;
      final end = start + packetPlainBytes > plaintext.length
          ? plaintext.length
          : start + packetPlainBytes;
      builder.add(
        buildPcpPacket(
          exchangeKey: exchangeKey,
          label: label,
          encryptionMode: encryptionMode,
          nonce: nonce,
          plaintext: Uint8List.sublistView(plaintext, start, end),
        ),
      );
    }
    return builder.takeBytes();
  }

  HttpServer? _server;
  Uri get url => Uri.parse('http://127.0.0.1:${_server!.port}/chase');

  Future<void> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((request) async {
      final seekHeader = request.headers.value('timeseekrange.dlna.org');
      if (seekHeader != null) {
        timeSeekCount++;
        final match = RegExp(r'npt=([0-9.]+)-').firstMatch(seekHeader);
        final t = double.parse(match!.group(1)!);
        final targetPlain = (t * bytesPerSecond).floor();
        var packet = targetPlain ~/ packetPlainBytes;
        if (packet > recordedPackets) packet = recordedPackets;
        final startByte = cipherOffsetOfPacket(packet);
        final totalSeconds = plaintext.length / bytesPerSecond;
        request.response.headers.set(
          'TimeSeekRange.dlna.org',
          'npt=${(packet * packetPlainBytes / bytesPerSecond).toStringAsFixed(3)}-'
              '${totalSeconds.toStringAsFixed(3)}/'
              '${totalSeconds.toStringAsFixed(3)} '
              'bytes=$startByte-${cipherOffsetOfPacket(totalPackets) - 1}/'
              '${cipherOffsetOfPacket(totalPackets)}',
          preserveHeaderCase: true,
        );
        request.response.statusCode = HttpStatus.ok;
        request.response.add(wireFromPacket(packet));
        await request.response.close();
        return;
      }
      request.response.statusCode = HttpStatus.ok;
      request.response.add(wireFromPacket(0));
      await request.response.close();
    });
  }

  Future<void> stop() async {
    await _server?.close(force: true);
  }
}

void main() {
  final exchangeKey = hexToBytes(katPcpExchangeKey);
  const label = 0x2A;
  const encryptionMode = 0x04;

  test('the stream follows the write head and delivers the whole '
      'recording byte-exactly', () async {
    // 90 s of content at 24000 B/s.
    final plaintext = Uint8List.fromList(
      List.generate(24000 * 90, (i) => (i * 31 + 7) & 0xFF),
    );
    final source = ChaseSource(
      plaintext: plaintext,
      exchangeKey: exchangeKey,
      label: label,
      encryptionMode: encryptionMode,
    );
    // The recording starts with ~30 s written.
    source.recordedPackets = 59;
    await source.start();

    var samples = 0;
    Future<ChaseRecordingStatus?> status() async {
      samples++;
      if (samples == 1) {
        // The head advanced to ~60 s; still recording.
        source.recordedPackets = 118;
        return ChaseRecordingStatus(
          stillRecording: true,
          cleartextSize: source.recordedCipherBytes,
          scheduledStart: DateTime.now().subtract(
            Duration(microseconds: (source.recordedSeconds * 1e6).round()),
          ),
        );
      }
      if (samples == 2) {
        // Fully written, still flagged recording.
        source.recordedPackets = source.totalPackets;
        return ChaseRecordingStatus(
          stillRecording: true,
          cleartextSize: source.recordedCipherBytes,
          scheduledStart: DateTime.now().subtract(
            Duration(microseconds: (source.recordedSeconds * 1e6).round()),
          ),
        );
      }
      return const ChaseRecordingStatus(stillRecording: false);
    }

    final proxy = await DtcpProxy.start(
      contentUrl: source.url,
      keyForLabel: (_) async => exchangeKey,
      fetcher: DtcpMediaFetcher(),
      isChaseRecording: true,
      chaseStatusSource: status,
      chaseWait: const Duration(milliseconds: 10),
    );
    final client = HttpClient();
    try {
      final request = await client.getUrl(proxy.uri);
      final response = await request.close();
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        builder.add(chunk);
      }
      final received = builder.takeBytes();
      expect(received.length, plaintext.length);
      expect(received, plaintext);
      expect(source.timeSeekCount, greaterThanOrEqualTo(2));
      expect(samples, greaterThanOrEqualTo(3));
    } finally {
      client.close(force: true);
      await proxy.stop();
      await source.stop();
    }
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('a finished recording ends the stream without a resume', () async {
    final plaintext = Uint8List.fromList(
      List.generate(24000 * 10, (i) => (i * 17 + 3) & 0xFF),
    );
    final source = ChaseSource(
      plaintext: plaintext,
      exchangeKey: exchangeKey,
      label: label,
      encryptionMode: encryptionMode,
    );
    source.recordedPackets = source.totalPackets;
    await source.start();
    final proxy = await DtcpProxy.start(
      contentUrl: source.url,
      keyForLabel: (_) async => exchangeKey,
      fetcher: DtcpMediaFetcher(),
      isChaseRecording: true,
      chaseStatusSource: () async =>
          const ChaseRecordingStatus(stillRecording: false),
      chaseWait: const Duration(milliseconds: 10),
    );
    final client = HttpClient();
    try {
      final request = await client.getUrl(proxy.uri);
      final response = await request.close();
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        builder.add(chunk);
      }
      expect(builder.takeBytes(), plaintext);
      expect(source.timeSeekCount, 0);
    } finally {
      client.close(force: true);
      await proxy.stop();
      await source.stop();
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}

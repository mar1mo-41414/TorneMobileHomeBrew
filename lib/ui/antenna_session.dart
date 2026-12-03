/// One antenna measurement session, with the discipline
/// the channelPhysicalInfo endpoints demand (adopted
/// from nullpon19's fork): Start opens the session on one
/// physical channel, the first sample is read only after
/// the reading settles, and Stop closes the session on
/// every exit path — a session left open holds the tuner.
///
/// Both the monitor screen and the live-start diagnosis
/// measure through this class, so the discipline lives in
/// exactly one place.
library;

import 'dart:async';

import '../core/core.dart';

class AntennaMeasurementSession {
  AntennaMeasurementSession(this._info);

  final DeviceInfoService _info;
  bool _open = false;

  /// Whether a session is currently open.
  bool get isOpen => _open;

  /// Opens the session on [channel]'s physical channel.
  Future<void> start(Channel channel) async {
    await _info.startPhysicalInfo(channel);
    _open = true;
  }

  /// Reads the current sample of the open session.
  Future<AntennaSignalSample> sample() => _info.getPhysicalInfo();

  /// Closes the session. A failed close is not retried
  /// and not surfaced: the session is a measurement, not
  /// data, and the unit reclaims it when the next session
  /// starts or the tuner is next used. Safe to call when
  /// no session is open, and more than once.
  Future<void> stop() async {
    if (!_open) return;
    _open = false;
    try {
      await _info.stopPhysicalInfo();
    } catch (_) {
      // Best effort by design (see above).
    }
  }

  /// Measures [channel]: opens a session, waits for the
  /// reading to settle, takes [samples] samples about a
  /// second apart, and closes the session whatever
  /// happens. A sample that fails to read is skipped, not
  /// fatal — the run's remaining samples still speak.
  /// [onProgress] reports how many samples are in, for a
  /// progress display.
  Future<List<AntennaSignalSample>> measure(
    Channel channel, {
    int samples = 6,
    Duration settle = const Duration(milliseconds: 900),
    Duration interval = const Duration(seconds: 1),
    void Function(int done)? onProgress,
  }) async {
    final out = <AntennaSignalSample>[];
    try {
      await start(channel);
      await Future<void>.delayed(settle);
      for (var i = 0; i < samples; i++) {
        if (i > 0) await Future<void>.delayed(interval);
        try {
          out.add(await sample());
        } catch (_) {
          // One unread sample does not end the run.
        }
        onProgress?.call(out.length);
      }
    } finally {
      await stop();
    }
    return out;
  }
}

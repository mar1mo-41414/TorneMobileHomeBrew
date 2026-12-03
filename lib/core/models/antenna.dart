/// Antenna signal measurement (adopted from nullpon19's
/// fork): one sample of the `channelPhysicalInfoGet`
/// reading, and the physical-channel bookkeeping the
/// measurement screen and the live-start diagnosis share.
///
/// The measurement addresses a *physical* channel, not a
/// service: terrestrial channels by their frequency
/// channel number, satellite channels by their
/// transponder. Several services share one physical
/// channel, so the channel list is grouped by it before
/// anything is measured.
library;

import '../json_util.dart';
import 'channel.dart';

/// One reading of an open measurement session.
class AntennaSignalSample {
  const AntennaSignalSample({this.antennaLevel, this.ber, this.strength});

  /// The antenna level, on the band's own scale (see
  /// [antennaLevelMaxScale]).
  final int? antennaLevel;

  /// The bit error rate as the unit reports it. The
  /// response carries it as a number on some firmware and
  /// as a string on others; both parse.
  final double? ber;

  /// The signal strength, when the response carries it.
  final int? strength;

  factory AntennaSignalSample.fromJson(Map<String, dynamic> json) {
    final berRaw = json['BER'];
    return AntennaSignalSample(
      antennaLevel: optInt(json, 'antennaLevel'),
      ber: berRaw is num
          ? berRaw.toDouble()
          : berRaw is String
          ? double.tryParse(berRaw)
          : null,
      strength: optInt(json, 'strength'),
    );
  }
}

/// The top of the antenna level's scale for a band:
/// terrestrial (type 2) reads to 80, the satellite bands
/// (BS / CS) to 60 (measured by the fork's diagnostics).
int antennaLevelMaxScale(int broadcastingType) =>
    broadcastingType == 2 ? 80 : 60;

/// The physical channel a channel is measured on, as the
/// Start call addresses it: the frequency channel number
/// on terrestrial, the transponder on satellite. Null
/// when the channel carries neither (nothing to measure).
String? physicalChannelKey(Channel channel) =>
    channel.broadcastingType == 2 ? channel.freqChannelNo : channel.tp;

/// The physical channel in viewer terms: `UHF 27` /
/// `CATV 12` on terrestrial (a freqChannelNo starting
/// with C is a cable channel), `BS TP 3` / `CS TP 5` on
/// satellite.
String formatPhysicalChannelLabel(Channel channel) {
  final key = physicalChannelKey(channel);
  if (key == null) return '物理チャンネル不明';
  return switch (channel.broadcastingType) {
    2 => key.startsWith('C') ? 'CATV ${key.substring(1)}' : 'UHF $key',
    3 => 'BS TP $key',
    4 => 'CS TP $key',
    _ => 'TP $key',
  };
}

/// The band's channels grouped to one entry per physical
/// channel, for the measurement screen's channel picker:
/// services sharing a physical channel collapse to the
/// first full service (serviceType 1 preferred — a data
/// service's name does not stand for the channel), and
/// the result is ordered by channel number, the order
/// the channel list itself uses. Channels without a
/// physical address are left out.
List<Channel> groupPhysicalAntennaChannels(List<Channel> channels) {
  final byKey = <String, Channel>{};
  for (final channel in channels) {
    final key = physicalChannelKey(channel);
    if (key == null) continue;
    final existing = byKey[key];
    if (existing == null ||
        (existing.serviceType != 1 && channel.serviceType == 1)) {
      byKey[key] = channel;
    }
  }
  final grouped = byKey.values.toList()
    ..sort((a, b) => a.channelNumber.compareTo(b.channelNumber));
  return grouped;
}

/// Whether a run of samples reads as a poor signal: the
/// median level under a quarter of the band's scale.
/// The live-start diagnosis uses it to separate "the
/// antenna is not delivering" from "the signal is fine
/// and the failure is elsewhere". An empty run is not
/// evidence either way and reads as not poor.
bool antennaSamplesReadPoor(List<AntennaSignalSample> samples, int maxScale) {
  final levels = [
    for (final sample in samples)
      if (sample.antennaLevel != null) sample.antennaLevel!,
  ]..sort();
  if (levels.isEmpty) return false;
  final median = levels[levels.length ~/ 2];
  return median * 4 < maxScale;
}

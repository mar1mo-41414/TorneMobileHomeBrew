/// Tests for the antenna measurement model and the
/// physical-channel bookkeeping (models/antenna.dart).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:tmhb/core/core.dart';

Channel _channel({
  int type = 2,
  int serviceId = 100,
  int serviceType = 1,
  int channelNumber = 1,
  String? freq,
  String? tp,
}) => Channel(
  broadcastingType: type,
  networkId: 1,
  transportStreamId: 1,
  serviceId: serviceId,
  serviceType: serviceType,
  channelNumber: channelNumber,
  serviceName: 'サービス$serviceId',
  freqChannelNo: freq,
  tp: tp,
);

void main() {
  group('AntennaSignalSample.fromJson', () {
    test('reads a numeric BER', () {
      final sample = AntennaSignalSample.fromJson({
        'antennaLevel': 42,
        'BER': 1.2e-5,
        'strength': 70,
      });
      expect(sample.antennaLevel, 42);
      expect(sample.ber, 1.2e-5);
      expect(sample.strength, 70);
    });

    test('reads a string BER', () {
      final sample = AntennaSignalSample.fromJson({
        'antennaLevel': 42,
        'BER': '3.4e-6',
      });
      expect(sample.ber, 3.4e-6);
    });

    test('an absent reading stays null', () {
      final sample = AntennaSignalSample.fromJson({});
      expect(sample.antennaLevel, isNull);
      expect(sample.ber, isNull);
      expect(sample.strength, isNull);
    });
  });

  group('antennaLevelMaxScale', () {
    test('terrestrial is 80, satellite is 60', () {
      expect(antennaLevelMaxScale(2), 80);
      expect(antennaLevelMaxScale(3), 60);
      expect(antennaLevelMaxScale(4), 60);
    });
  });

  group('formatPhysicalChannelLabel', () {
    test('terrestrial UHF and CATV', () {
      expect(formatPhysicalChannelLabel(_channel(freq: '27')), 'UHF 27');
      expect(formatPhysicalChannelLabel(_channel(freq: 'C13')), 'CATV 13');
    });

    test('satellite transponders', () {
      expect(formatPhysicalChannelLabel(_channel(type: 3, tp: '3')), 'BS TP 3');
      expect(formatPhysicalChannelLabel(_channel(type: 4, tp: '5')), 'CS TP 5');
    });
  });

  group('groupPhysicalAntennaChannels', () {
    test('collapses services sharing a physical channel', () {
      final grouped = groupPhysicalAntennaChannels([
        _channel(serviceId: 100, freq: '27', channelNumber: 27),
        _channel(serviceId: 101, freq: '27', channelNumber: 27),
        _channel(serviceId: 102, freq: '28', channelNumber: 28),
      ]);
      expect(grouped.map((c) => c.serviceId), [100, 102]);
    });

    test('prefers a full service over a data service', () {
      final grouped = groupPhysicalAntennaChannels([
        _channel(serviceId: 200, serviceType: 192, tp: '3', type: 3),
        _channel(serviceId: 201, serviceType: 1, tp: '3', type: 3),
      ]);
      expect(grouped.single.serviceId, 201);
    });

    test('orders by channel number and drops unaddressable channels', () {
      final grouped = groupPhysicalAntennaChannels([
        _channel(serviceId: 102, freq: '28', channelNumber: 28),
        _channel(serviceId: 103),
        _channel(serviceId: 100, freq: '27', channelNumber: 27),
      ]);
      expect(grouped.map((c) => c.serviceId), [100, 102]);
    });
  });

  group('antennaSamplesReadPoor', () {
    AntennaSignalSample at(int level) =>
        AntennaSignalSample(antennaLevel: level);

    test('a low median reads poor', () {
      expect(
        antennaSamplesReadPoor([at(10), at(12), at(8), at(11)], 80),
        isTrue,
      );
    });

    test('a healthy median does not', () {
      expect(
        antennaSamplesReadPoor([at(60), at(62), at(58), at(61)], 80),
        isFalse,
      );
    });

    test('exactly a quarter of the scale is not poor', () {
      expect(antennaSamplesReadPoor([at(20), at(20), at(20)], 80), isFalse);
    });

    test('an empty run is not evidence', () {
      expect(antennaSamplesReadPoor(const [], 80), isFalse);
      expect(
        antennaSamplesReadPoor(const [AntennaSignalSample()], 80),
        isFalse,
      );
    });
  });
}

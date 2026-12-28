/// SettingsService implementation (plan 12.1).
///
/// Reads are plain GETs; writes go through the token-authenticated
/// POST path of the transport. The transport must have been built
/// with the registration's TokenProvider for the writes to succeed.
library;

import '../endpoints.dart';
import '../json_util.dart';
import '../models/device.dart';
import '../transport/webapi_transport.dart';
import 'interfaces.dart';

class WebApiSettingsService implements SettingsService {
  WebApiSettingsService(this._transport);

  final WebApiTransport _transport;

  @override
  Future<String> getBoxName() async {
    final json = await _transport.getJson(WebApiEndpoints.boxNameGet);
    return optString(json, 'name') ?? '';
  }

  @override
  Future<int> getMobileBitrate() async {
    final json = await _transport.getJson(WebApiEndpoints.mobileBitrateInfoGet);
    return optInt(json, 'bitrateInfo') ?? 0;
  }

  @override
  Future<void> setBoxName(String name) async {
    await _transport.postJson(
      WebApiEndpoints.boxNameSet,
      form: {'name': name},
    );
  }

  @override
  Future<void> setMobileBitrate(int bitrateInfo) async {
    await _transport.postJson(
      WebApiEndpoints.mobileBitrateInfoSet,
      form: {'bitrateInfo': '$bitrateInfo'},
    );
  }

  @override
  Future<void> setArea({
    required int areaIdentifierCode,
    required int pref,
  }) async {
    // The Web UI sends zipCode=0000000 when no postal code
    // was entered (plan 230); the area pair is the key.
    await _transport.postJson(
      WebApiEndpoints.areaInfoSet,
      form: {
        'areaIdentifierCode': '$areaIdentifierCode',
        'pref': '$pref',
        'zipCode': '0000000',
      },
    );
  }

  @override
  Future<void> startTerrestrialChannelScan() async {
    await _transport.postJson(
      WebApiEndpoints.channelScanStart,
      form: {'broadcastingType': '2'},
    );
  }

  @override
  Future<ChannelScanProgress> getTerrestrialChannelScanProgress() async {
    final json = await _transport.getJson(
      WebApiEndpoints.channelScanProgressGet,
      params: {'broadcastingType': '2'},
    );
    return ChannelScanProgress.fromJson(json);
  }

  @override
  Future<void> cancelTerrestrialChannelScan() async {
    // The Web UI gives cancel its long timeout (plan 230):
    // the unit may take a while to stop the scan, and a
    // client-side timeout would report failure for a
    // cancel that actually landed.
    await _transport.postJson(
      WebApiEndpoints.channelScanCancel,
      form: {'broadcastingType': '2'},
      timeout: const Duration(seconds: 60),
    );
  }

  @override
  Future<void> finishSetup() async {
    // The body is literally finishSetup=0, as the Web UI
    // sends it after a scan reaches 100% (plan 230).
    await _transport.postJson(
      WebApiEndpoints.finishSetup,
      form: {'finishSetup': '0'},
    );
  }
}

/// Initial setup on the unit (plan 230): the Web UI's
/// write family — `POST /config/areaInfoSet` with the
/// official area pair and `zipCode=0000000`,
/// `channelScanStart` / `channelScanCancel` /
/// `channelScanProgressGet` for the terrestrial scan
/// (`broadcastingType=2` only; BS/CS are never scanned),
/// and `POST /config/finishSetup` with the literal body
/// `finishSetup=0`, sent only after a 100% scan. Plus the
/// pure guard and progress judgement the screen drives.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/initial_setup_screen.dart';

void main() {
  group('WebApiSettingsService initial setup', () {
    late List<http.Request> seen;
    late WebApiSettingsService service;

    WebApiSettingsService buildService(
      Future<http.Response> Function(http.Request) handler,
    ) {
      return WebApiSettingsService(
        WebApiTransport(
          '192.0.2.1',
          client: MockClient(handler),
          tokenProvider: const TokenProvider('334455'),
        ),
      );
    }

    setUp(() {
      seen = [];
      service = buildService((request) async {
        seen.add(request);
        return http.Response(
          jsonEncode({'errorcode': 0, 'status': 0, 'completePercent': 42}),
          200,
        );
      });
    });

    test('setArea posts the pair with zipCode=0000000 and a token', () async {
      await service.setArea(areaIdentifierCode: 55, pref: 41);
      expect(seen, hasLength(1));
      expect(
        seen.single.url.toString(),
        'http://192.0.2.1:64210/config/areaInfoSet',
      );
      expect(seen.single.method, 'POST');
      expect(
        seen.single.body,
        'areaIdentifierCode=55&pref=41&zipCode=0000000',
      );
      expect(seen.single.headers['X-DTVToken'], isNotEmpty);
    });

    test('scan start posts broadcastingType=2 (terrestrial only)', () async {
      await service.startTerrestrialChannelScan();
      expect(seen, hasLength(1));
      expect(
        seen.single.url.toString(),
        'http://192.0.2.1:64210/config/channelScanStart',
      );
      expect(seen.single.method, 'POST');
      expect(seen.single.body, 'broadcastingType=2');
      expect(seen.single.headers['X-DTVToken'], isNotEmpty);
    });

    test('scan cancel posts broadcastingType=2 with a token', () async {
      await service.cancelTerrestrialChannelScan();
      expect(seen, hasLength(1));
      expect(
        seen.single.url.toString(),
        'http://192.0.2.1:64210/config/channelScanCancel',
      );
      expect(seen.single.method, 'POST');
      expect(seen.single.body, 'broadcastingType=2');
      expect(seen.single.headers['X-DTVToken'], isNotEmpty);
    });

    test('progress reads broadcastingType=2 without a token', () async {
      final progress = await service.getTerrestrialChannelScanProgress();
      expect(seen, hasLength(1));
      expect(
        seen.single.url.toString(),
        'http://192.0.2.1:64210/config/channelScanProgressGet'
        '?broadcastingType=2',
      );
      expect(seen.single.method, 'GET');
      expect(seen.single.headers['X-DTVToken'], isNull);
      expect(progress.status, 0);
      expect(progress.completePercent, 42);
    });

    test('finishSetup posts the literal finishSetup=0 body', () async {
      await service.finishSetup();
      expect(seen, hasLength(1));
      expect(
        seen.single.url.toString(),
        'http://192.0.2.1:64210/config/finishSetup',
      );
      expect(seen.single.method, 'POST');
      expect(seen.single.body, 'finishSetup=0');
      expect(seen.single.headers['X-DTVToken'], isNotEmpty);
    });

    test('a non-zero errorcode surfaces as a NasneError', () async {
      final failing = buildService(
        (request) async => http.Response(jsonEncode({'errorcode': 5}), 200),
      );
      await expectLater(
        failing.startTerrestrialChannelScan(),
        throwsA(isA<NasneError>()),
      );
      await expectLater(failing.finishSetup(), throwsA(isA<NasneError>()));
    });

    test('the endpoints are registered in the table', () {
      for (final endpoint in [
        WebApiEndpoints.areaInfoSet,
        WebApiEndpoints.channelScanStart,
        WebApiEndpoints.channelScanCancel,
        WebApiEndpoints.finishSetup,
        WebApiEndpoints.channelScanProgressGet,
      ]) {
        expect(WebApiEndpoints.all, contains(endpoint));
      }
      expect(WebApiEndpoints.areaInfoSet.authRequired, isTrue);
      expect(WebApiEndpoints.areaInfoSet.requiredParams, [
        'areaIdentifierCode',
        'pref',
        'zipCode',
      ]);
      expect(WebApiEndpoints.channelScanStart.authRequired, isTrue);
      expect(WebApiEndpoints.channelScanStart.requiredParams, [
        'broadcastingType',
      ]);
      expect(WebApiEndpoints.channelScanCancel.authRequired, isTrue);
      expect(WebApiEndpoints.finishSetup.authRequired, isTrue);
      expect(WebApiEndpoints.finishSetup.requiredParams, ['finishSetup']);
      // Progress is the one unauthenticated read of the family.
      expect(WebApiEndpoints.channelScanProgressGet.authRequired, isFalse);
    });
  });

  group('initialSetupBlockReason', () {
    test('allows the run when the unit is idle', () {
      expect(
        initialSetupBlockReason(
          recordingNow: false,
          untilNextRecording: const Duration(hours: 1),
          dtcpClientCount: 0,
        ),
        isNull,
      );
      expect(
        initialSetupBlockReason(
          recordingNow: false,
          untilNextRecording: null,
          dtcpClientCount: 0,
        ),
        isNull,
      );
    });

    test('refuses while recording, about to record, or viewed', () {
      expect(
        initialSetupBlockReason(
          recordingNow: true,
          untilNextRecording: null,
          dtcpClientCount: 0,
        ),
        contains('録画中'),
      );
      expect(
        initialSetupBlockReason(
          recordingNow: false,
          untilNextRecording: const Duration(minutes: 2),
          dtcpClientCount: 0,
        ),
        contains('まもなく録画'),
      );
      expect(
        initialSetupBlockReason(
          recordingNow: false,
          untilNextRecording: null,
          dtcpClientCount: 1,
        ),
        contains('視聴中'),
      );
    });
  });

  group('ChannelScanTracker', () {
    ChannelScanPhase observe(
      ChannelScanTracker tracker, {
      required int status,
      required int percent,
      required int elapsedSeconds,
    }) => tracker.observe(
      status: status,
      completePercent: percent,
      elapsed: Duration(seconds: elapsedSeconds),
    );

    test('idle reading after Start is waiting, then failure', () {
      final tracker = ChannelScanTracker();
      // An idle unit reports status=1 / 0%: right after a
      // successful Start that is the waiting state, not
      // yet a failure.
      expect(
        observe(tracker, status: 1, percent: 0, elapsedSeconds: 1),
        ChannelScanPhase.waiting,
      );
      expect(
        observe(tracker, status: 1, percent: 0, elapsedSeconds: 29),
        ChannelScanPhase.waiting,
      );
      expect(
        observe(tracker, status: 1, percent: 0, elapsedSeconds: 30),
        ChannelScanPhase.failed,
      );
    });

    test('leaving the idle status means scanning even at 0%', () {
      final tracker = ChannelScanTracker();
      expect(
        observe(tracker, status: 0, percent: 0, elapsedSeconds: 2),
        ChannelScanPhase.scanning,
      );
      expect(
        observe(tracker, status: 0, percent: 37, elapsedSeconds: 60),
        ChannelScanPhase.scanning,
      );
    });

    test('100% completes regardless of status', () {
      final tracker = ChannelScanTracker();
      expect(
        observe(tracker, status: 0, percent: 99, elapsedSeconds: 120),
        ChannelScanPhase.scanning,
      );
      expect(
        observe(tracker, status: 1, percent: 100, elapsedSeconds: 121),
        ChannelScanPhase.complete,
      );
    });

    test('returning to status=1 below 100% after progress fails', () {
      final tracker = ChannelScanTracker();
      expect(
        observe(tracker, status: 0, percent: 40, elapsedSeconds: 60),
        ChannelScanPhase.scanning,
      );
      expect(
        observe(tracker, status: 1, percent: 40, elapsedSeconds: 61),
        ChannelScanPhase.failed,
      );
    });

    test('a scan past the overall cap fails instead of polling on', () {
      final tracker = ChannelScanTracker();
      expect(
        observe(tracker, status: 0, percent: 80, elapsedSeconds: 60),
        ChannelScanPhase.scanning,
      );
      expect(
        observe(
          tracker,
          status: 0,
          percent: 80,
          elapsedSeconds: 15 * 60,
        ),
        ChannelScanPhase.failed,
      );
      // Completion still wins at the cap.
      expect(
        observe(
          tracker,
          status: 0,
          percent: 100,
          elapsedSeconds: 15 * 60,
        ),
        ChannelScanPhase.complete,
      );
    });
  });
  group('InitialSetupScreen', () {
    testWidgets('unfinished unit: area, scan to 100%, finishSetup',
        (tester) async {
      final settings = _FakeSettings()
        ..progress = const [
          ChannelScanProgress(status: 0, completePercent: 50),
          ChannelScanProgress(status: 0, completePercent: 100),
        ];
      await _pumpScreen(tester, settings: settings, finishSetup: false);
      expect(find.text('初期設定'), findsWidgets);
      // The current area is preselected and BS/CS are
      // stated out of scope.
      expect(find.text('福岡'), findsOneWidget);
      expect(find.textContaining('BS / CS はスキャン対象ではありません'),
          findsOneWidget);

      await tester.tap(find.text('地域を設定してスキャンを開始'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('50%'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.pump();
      expect(find.text('初期設定が完了しました。'), findsOneWidget);
      expect(settings.calls, ['setArea:55/41', 'scanStart', 'finishSetup']);
    });

    testWidgets('cancel never sends finishSetup', (tester) async {
      final settings = _FakeSettings()
        ..progress = const [
          ChannelScanProgress(status: 0, completePercent: 10),
        ];
      await _pumpScreen(tester, settings: settings, finishSetup: false);
      await tester.tap(find.text('地域を設定してスキャンを開始'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('10%'), findsOneWidget);
      await tester.tap(find.text('スキャンを中止'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('中止しました'), findsOneWidget);
      expect(settings.calls, ['setArea:55/41', 'scanStart', 'scanCancel']);
    });

    testWidgets('scan failure never sends finishSetup', (tester) async {
      final settings = _FakeSettings()
        ..progress = const [
          ChannelScanProgress(status: 0, completePercent: 40),
          ChannelScanProgress(status: 1, completePercent: 40),
        ];
      await _pumpScreen(tester, settings: settings, finishSetup: false);
      await tester.tap(find.text('地域を設定してスキャンを開始'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('完了しませんでした'), findsOneWidget);
      expect(settings.calls, ['setArea:55/41', 'scanStart']);
    });

    testWidgets('configured unit confirms before re-scanning',
        (tester) async {
      final settings = _FakeSettings();
      await _pumpScreen(tester, settings: settings, finishSetup: true);
      expect(find.text('地域変更・チャンネル再スキャン'), findsWidgets);
      await tester.tap(find.text('地域変更・再スキャンを開始'));
      await tester.pumpAndSettle();
      // The confirmation separates re-scan from initial
      // setup; cancelling it touches nothing.
      expect(find.textContaining('チャンネル一覧を作り直します'), findsOneWidget);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(settings.calls, isEmpty);
    });

    testWidgets('recording unit is refused before any write',
        (tester) async {
      final settings = _FakeSettings();
      final now = DateTime.now();
      await _pumpScreen(
        tester,
        settings: settings,
        finishSetup: false,
        schedules: [
          RecordSchedule(
            id: '1',
            start: now.subtract(const Duration(minutes: 10)),
            durationSeconds: 3600,
            conditionId: '1',
            channel: const ScheduleChannel(
              broadcastingType: 2,
              channelType: 2,
              serviceId: 1,
            ),
            desiredQualityMode: 100,
            desiredMatchingId: '0x0,0x0,0x0,0x0',
            reservationCreatorId: '2000',
            priorityFlag: 0,
            recordDestinationId: 'HDD',
          ),
        ],
      );
      await tester.tap(find.text('地域を設定してスキャンを開始'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('録画中のため実行できません'), findsOneWidget);
      expect(settings.calls, isEmpty);
    });
  });
}

// ---------------------------------------------------------------------------
// Screen flow (widget tests over fake services)
// ---------------------------------------------------------------------------

const _reg = RegisteredNasne(
  host: '192.0.2.10',
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

class _FakeSettings implements SettingsService {
  final List<String> calls = [];

  /// Progress readings served in order; the last repeats.
  List<ChannelScanProgress> progress = const [
    ChannelScanProgress(status: 0, completePercent: 100),
  ];
  int _progressIndex = 0;

  @override
  Future<void> setArea({
    required int areaIdentifierCode,
    required int pref,
  }) async => calls.add('setArea:$areaIdentifierCode/$pref');

  @override
  Future<void> startTerrestrialChannelScan() async => calls.add('scanStart');

  @override
  Future<ChannelScanProgress> getTerrestrialChannelScanProgress() async {
    final reading = progress[_progressIndex];
    if (_progressIndex < progress.length - 1) _progressIndex++;
    return reading;
  }

  @override
  Future<void> cancelTerrestrialChannelScan() async =>
      calls.add('scanCancel');

  @override
  Future<void> finishSetup() async => calls.add('finishSetup');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDeviceInfo implements DeviceInfoService {
  _FakeDeviceInfo({required this.finishSetup});

  final bool finishSetup;

  @override
  Future<DeviceInfo> getDeviceInfo() async => DeviceInfo(
    name: 'テストnasne',
    softwareVersion: '0260',
    areaIdentifierCode: '55',
    pref: '41',
    finishSetup: finishSetup,
  );

  @override
  Future<int> countDtcpClients() async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSchedules implements ScheduleService {
  _FakeSchedules(this.schedules);

  final List<RecordSchedule> schedules;

  @override
  Future<List<RecordSchedule>> listSchedules({
    int startingIndex = 0,
    int requestedCount = 50,
  }) async => schedules;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Unused
    implements
        TitleCatalogService,
        MetadataService,
        LiveCatalogService,
        PlaybackEngine {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required _FakeSettings settings,
  required bool finishSetup,
  List<RecordSchedule> schedules = const [],
}) async {
  final unused = _Unused();
  final services = DeviceServices(
    deviceInfo: _FakeDeviceInfo(finishSetup: finishSetup),
    settings: settings,
    schedules: _FakeSchedules(schedules),
    titles: unused,
    metadata: unused,
    live: unused,
    playback: unused,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [deviceServicesProvider(_reg).overrideWithValue(services)],
      child: const MaterialApp(home: InitialSetupScreen(reg: _reg)),
    ),
  );
  await tester.pump();
  await tester.pump();
}

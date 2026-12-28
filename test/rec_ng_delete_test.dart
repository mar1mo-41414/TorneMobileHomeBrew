/// Recording-failure list deletion on the unit (plan 229):
/// `POST /config/recNgListDelete` with `id=<entry id>` for one
/// entry and `id=0` for the whole list, token required
/// (verified on a real unit 2026-12-28).
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tmhb/core/core.dart';

void main() {
  group('WebApiDeviceInfoService recNg deletion', () {
    late List<http.Request> seen;
    late WebApiDeviceInfoService service;

    setUp(() {
      seen = [];
      final client = MockClient((request) async {
        seen.add(request);
        return http.Response(jsonEncode({'errorcode': 0}), 200);
      });
      service = WebApiDeviceInfoService(
        WebApiTransport(
          '192.0.2.1',
          client: client,
          tokenProvider: const TokenProvider('334455'),
        ),
      );
    });

    test('deleteRecNg posts the exact entry id with a token', () async {
      await service.deleteRecNg('17969576470000000001');
      expect(seen, hasLength(1));
      expect(
        seen.single.url.toString(),
        'http://192.0.2.1:64210/config/recNgListDelete',
      );
      expect(seen.single.method, 'POST');
      expect(seen.single.body, 'id=17969576470000000001');
      expect(seen.single.headers['X-DTVToken'], isNotEmpty);
    });

    test('deleteAllRecNg posts id=0 (the unit clear-all)', () async {
      await service.deleteAllRecNg();
      expect(seen, hasLength(1));
      expect(seen.single.body, 'id=0');
    });

    test('a non-zero errorcode surfaces as a NasneError', () async {
      final client = MockClient(
        (request) async => http.Response(jsonEncode({'errorcode': 5}), 200),
      );
      final failing = WebApiDeviceInfoService(
        WebApiTransport(
          '192.0.2.1',
          client: client,
          tokenProvider: const TokenProvider('334455'),
        ),
      );
      await expectLater(failing.deleteRecNg('1'), throwsA(isA<NasneError>()));
    });
  });

  test('the endpoint is registered in the table', () {
    expect(WebApiEndpoints.all, contains(WebApiEndpoints.recNgListDelete));
    expect(WebApiEndpoints.recNgListDelete.authRequired, isTrue);
    expect(WebApiEndpoints.recNgListDelete.requiredParams, ['id']);
  });
}

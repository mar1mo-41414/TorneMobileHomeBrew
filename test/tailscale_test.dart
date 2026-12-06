/// Tailscale integration tests (plan 175): the host and
/// applicability decisions are pure and pinned here; the
/// helper's platform calls are exercised through a fake
/// channel; the guard's pass-through cases are widget-tested
/// (the gate itself needs a unit that does not answer and a
/// Tailscale app, which a widget test cannot supply — its
/// flow is covered by the decisions it is built from).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tmhb/app/providers.dart';
import 'package:tmhb/app/state.dart';
import 'package:tmhb/app/tailscale.dart';
import 'package:tmhb/app/variant.dart';
import 'package:tmhb/core/core.dart';
import 'package:tmhb/ui/tailscale_guard.dart';

RegisteredNasne _reg(String host) => RegisteredNasne(
  host: host,
  udn: 'uuid:test',
  friendlyName: 'nasne',
  macAddr: '00:11:22:33:44:55',
);

class _FixedRegistrations extends RegistrationsNotifier {
  _FixedRegistrations(this._value);

  final List<RegisteredNasne> _value;

  @override
  Future<List<RegisteredNasne>> build() async => _value;
}

void main() {
  group('isTailscaleHost', () {
    test('accepts the Tailscale IPv4 range (100.64.0.0/10)', () {
      expect(isTailscaleHost('100.64.0.1'), isTrue);
      expect(isTailscaleHost('100.100.100.100'), isTrue);
      expect(isTailscaleHost('100.127.255.254'), isTrue);
    });

    test('rejects addresses outside the range', () {
      expect(isTailscaleHost('100.63.255.255'), isFalse);
      expect(isTailscaleHost('100.128.0.1'), isFalse);
      expect(isTailscaleHost('192.168.11.129'), isFalse);
      expect(isTailscaleHost('10.0.0.5'), isFalse);
    });

    test('accepts MagicDNS names, rejects other names', () {
      expect(isTailscaleHost('nasne.tailnet.ts.net'), isTrue);
      expect(isTailscaleHost('NASNE.TAILNET.TS.NET'), isTrue);
      expect(isTailscaleHost('example.com'), isFalse);
      expect(isTailscaleHost('nasne.local'), isFalse);
    });

    test('trims and rejects blanks and malformed values', () {
      expect(isTailscaleHost('  100.64.0.1  '), isTrue);
      expect(isTailscaleHost(''), isFalse);
      expect(isTailscaleHost('100.64.0'), isFalse);
      expect(isTailscaleHost('100.64.0.1.5'), isFalse);
      expect(isTailscaleHost('a.b.c.d'), isFalse);
    });
  });

  group('tailscaleGuardApplies', () {
    test('never applies off Android or without the app', () {
      expect(
        tailscaleGuardApplies(
          isAndroid: false,
          isTvVariant: true,
          tailscaleInstalled: true,
          registeredHosts: const ['100.64.0.1'],
        ),
        isFalse,
      );
      expect(
        tailscaleGuardApplies(
          isAndroid: true,
          isTvVariant: true,
          tailscaleInstalled: false,
          registeredHosts: const ['100.64.0.1'],
        ),
        isFalse,
      );
    });

    test('applies on the TV edition regardless of addressing', () {
      expect(
        tailscaleGuardApplies(
          isAndroid: true,
          isTvVariant: true,
          tailscaleInstalled: true,
          registeredHosts: const ['192.168.11.129'],
        ),
        isTrue,
      );
    });

    test('on standard Android it needs a tailnet-addressed unit', () {
      expect(
        tailscaleGuardApplies(
          isAndroid: true,
          isTvVariant: false,
          tailscaleInstalled: true,
          registeredHosts: const ['192.168.11.129'],
        ),
        isFalse,
      );
      expect(
        tailscaleGuardApplies(
          isAndroid: true,
          isTvVariant: false,
          tailscaleInstalled: true,
          registeredHosts: const ['192.168.11.129', '100.64.0.9'],
        ),
        isTrue,
      );
      expect(
        tailscaleGuardApplies(
          isAndroid: true,
          isTvVariant: false,
          tailscaleInstalled: true,
          registeredHosts: const [],
        ),
        isFalse,
      );
    });
  });

  group('TailscaleHelper', () {
    test('answers false off Android without touching the channel', () async {
      var calls = 0;
      final helper = TailscaleHelper(
        isAndroidOverride: false,
        channelCall: (_) async {
          calls++;
          return true;
        },
      );
      expect(await helper.isVpnActive(), isFalse);
      expect(await helper.isTailscaleInstalled(), isFalse);
      expect(await helper.tryConnectTailscale(), isFalse);
      expect(await helper.launchTailscale(), isFalse);
      expect(calls, 0);
    });

    test('passes the platform answers through on Android', () async {
      final seen = <String>[];
      final helper = TailscaleHelper(
        isAndroidOverride: true,
        channelCall: (method) async {
          seen.add(method);
          return method != 'isVpnActive';
        },
      );
      expect(await helper.isVpnActive(), isFalse);
      expect(await helper.isTailscaleInstalled(), isTrue);
      expect(await helper.tryConnectTailscale(), isTrue);
      expect(await helper.launchTailscale(), isTrue);
      expect(seen, [
        'isVpnActive',
        'isTailscaleInstalled',
        'tryConnectTailscale',
        'launchTailscale',
      ]);
    });

    test('iOS checks and opens the Tailscale deep link', () async {
      final seen = <(String, String)>[];
      final helper = TailscaleHelper(
        isAndroidOverride: false,
        isIOSOverride: true,
        channelCall: (_) async => throw StateError('Android channel used'),
        urlChannelCall: (method, url) async {
          seen.add((method, url));
          return true;
        },
      );
      expect(await helper.isTailscaleInstalled(), isTrue);
      expect(await helper.launchTailscale(), isTrue);
      expect(seen, [
        ('canOpenUrl', 'tailscale://navigate/main/devices'),
        ('openUrl', 'tailscale://navigate/main/devices'),
      ]);
    });

    test('a missing channel or a platform error reads as false', () async {
      final missing = TailscaleHelper(
        isAndroidOverride: true,
        channelCall: (_) async => throw MissingPluginException(),
      );
      expect(await missing.isTailscaleInstalled(), isFalse);
      final failing = TailscaleHelper(
        isAndroidOverride: true,
        channelCall: (_) async =>
            throw PlatformException(code: 'error', message: 'boom'),
      );
      expect(await failing.isVpnActive(), isFalse);
    });

    test('reachability of no hosts is false', () async {
      final helper = TailscaleHelper(isAndroidOverride: false);
      expect(await helper.isAnyNasneReachable(const []), isFalse);
      expect(await helper.isAnyNasneReachable(const ['  ']), isFalse);
    });
  });

  group('TailscaleGuard pass-through', () {
    Future<void> pumpGuard(
      WidgetTester tester, {
      required Widget Function(Widget child) wrap,
    }) async {
      await tester.pumpWidget(
        wrap(
          const MaterialApp(home: TailscaleGuard(child: Text('shell-body'))),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('shows the child untouched off Android', (tester) async {
      await pumpGuard(
        tester,
        wrap: (child) => ProviderScope(
          overrides: [
            tailscaleHelperProvider.overrideWithValue(
              TailscaleHelper(isAndroidOverride: false),
            ),
            registrationsProvider.overrideWith(
              () => _FixedRegistrations([_reg('100.64.0.1')]),
            ),
          ],
          child: child,
        ),
      );
      expect(find.text('shell-body'), findsOneWidget);
      expect(find.textContaining('接続を確認'), findsNothing);
    });

    testWidgets('shows the child when nothing is registered', (tester) async {
      await pumpGuard(
        tester,
        wrap: (child) => ProviderScope(
          overrides: [
            tailscaleHelperProvider.overrideWithValue(
              TailscaleHelper(
                isAndroidOverride: true,
                channelCall: (_) async => true,
              ),
            ),
            registrationsProvider.overrideWith(
              () => _FixedRegistrations(const []),
            ),
          ],
          child: child,
        ),
      );
      expect(find.text('shell-body'), findsOneWidget);
    });

    testWidgets('shows the child when Tailscale is not installed', (
      tester,
    ) async {
      await pumpGuard(
        tester,
        wrap: (child) => ProviderScope(
          overrides: [
            tailscaleHelperProvider.overrideWithValue(
              TailscaleHelper(
                isAndroidOverride: true,
                channelCall: (_) async => false,
              ),
            ),
            appVariantProvider.overrideWithValue(AppVariant.tv),
            registrationsProvider.overrideWith(
              () => _FixedRegistrations([_reg('192.168.11.129')]),
            ),
          ],
          child: child,
        ),
      );
      expect(find.text('shell-body'), findsOneWidget);
      expect(find.textContaining('接続を確認'), findsNothing);
    });
  });
}

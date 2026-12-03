/// Startup gate for units reached over Tailscale (plan 175):
/// on Android, when the Tailscale app is installed and a
/// registered unit sits on the tailnet (or the app is the TV
/// edition, whose cold boot races the VPN), the shell waits
/// until the unit actually answers before letting the screens
/// start their fetches — requests issued before the VPN is up
/// run into a network that is not there yet and can stall
/// discovery and HTTP for tens of seconds.
///
/// The flow: probe the registered units; if one answers, pass
/// through. If none answers and a VPN is already active, poll
/// for the unit (the VPN may still be settling). If no VPN is
/// active, ask Tailscale to connect in the background and
/// poll; failing that, ask the viewer (proceed anyway /
/// re-check / open Tailscale). Returning from the Tailscale
/// app re-runs the check, and a unit that answers after having
/// been unreachable gets a clean slate: the shared HTTP client
/// is dropped (its pooled sockets predate the VPN) and every
/// unit's data is refreshed.
///
/// Where the gate does not apply (see tailscaleGuardApplies)
/// the child is shown untouched, so the common home-LAN setup
/// never sees any of this.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/state.dart';
import '../app/tailscale.dart';
import '../app/variant.dart';
import '../core/core.dart';

enum _TailscaleDialogAction { dismiss, retry, openTailscale }

class TailscaleGuard extends ConsumerStatefulWidget {
  const TailscaleGuard({
    super.key,
    required this.child,
    this.probeTimeout = const Duration(milliseconds: 900),
    this.pollInterval = const Duration(milliseconds: 300),
    this.autoConnectMaxWait = const Duration(milliseconds: 6500),
    this.postVpnReachableMaxWait = const Duration(seconds: 12),
  });

  final Widget child;
  final Duration probeTimeout;
  final Duration pollInterval;
  final Duration autoConnectMaxWait;
  final Duration postVpnReachableMaxWait;

  @override
  ConsumerState<TailscaleGuard> createState() => _TailscaleGuardState();
}

class _TailscaleGuardState extends ConsumerState<TailscaleGuard>
    with WidgetsBindingObserver {
  bool _startupChecked = false;
  bool _startupScheduled = false;
  bool _gateActive = false;
  bool _checking = false;
  bool _dialogOpen = false;
  bool _dismissedForSession = false;
  bool _waitingForTailscaleReturn = false;
  bool _lastReachable = false;
  bool _showGateActions = false;
  String _statusMessage = 'nasne への接続を確認しています…';
  String? _checkedFirstHost;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _isTv => ref.read(appVariantProvider).isTv;

  void _releaseGate({bool markReachable = false}) {
    if (!mounted) return;
    if (markReachable) _lastReachable = true;
    _startupChecked = true;
    if (_gateActive || _showGateActions) {
      setState(() {
        _gateActive = false;
        _showGateActions = false;
      });
    }
  }

  void _updateGateStatus(String message, {bool showActions = true}) {
    if (!mounted) return;
    if (!_gateActive && _startupChecked) {
      _showSnack(message);
      return;
    }
    setState(() {
      _gateActive = true;
      _statusMessage = message;
      _showGateActions = showActions;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final helper = ref.read(tailscaleHelperProvider);
    if (!helper.isAndroid) return;
    final regs = ref.read(registrationsProvider).value ?? const [];
    if (regs.isEmpty) return;
    if (!tailscaleGuardApplies(
      isAndroid: true,
      isTvVariant: _isTv,
      tailscaleInstalled: ref.read(tailscaleInstalledProvider).value ?? false,
      registeredHosts: [for (final r in regs) r.host],
    )) {
      return;
    }
    if (_waitingForTailscaleReturn) {
      unawaited(_checkReachability(regs, force: true, fromReturn: true));
      return;
    }
    if (!_lastReachable && !_dismissedForSession) {
      unawaited(() async {
        final vpnActive = await helper.isVpnActive();
        if (!mounted || !vpnActive) return;
        await _checkReachability(regs, force: true, fromReturn: true);
      }());
    }
  }

  void _maybeScheduleStartupCheck(List<RegisteredNasne> regs) {
    if (_checking || _startupScheduled || regs.isEmpty) return;
    final firstHost = regs.first.host;
    if (_startupChecked && _checkedFirstHost == firstHost) return;
    _startupScheduled = true;
    _checkedFirstHost = firstHost;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startupScheduled = false;
      if (!mounted) return;
      unawaited(_checkReachability(regs));
    });
  }

  Future<bool> _pollUntilReachable(
    TailscaleHelper helper,
    List<String> hosts, {
    required Duration maxWait,
    bool ignoreDismissed = false,
  }) async {
    final wallClock = Stopwatch()..start();
    final steps = widget.pollInterval > Duration.zero
        ? (maxWait.inMilliseconds / widget.pollInterval.inMilliseconds)
              .ceil()
              .clamp(1, 100)
        : 1;
    for (var i = 0; i < steps; i++) {
      if (!mounted || (!ignoreDismissed && _dismissedForSession)) return false;
      final remaining = maxWait - wallClock.elapsed;
      if (remaining <= Duration.zero) return false;
      final stepTimeout = remaining < widget.probeTimeout
          ? remaining
          : widget.probeTimeout;
      if (await helper.isAnyNasneReachable(hosts, timeout: stepTimeout)) {
        return true;
      }
      if (!mounted || (!ignoreDismissed && _dismissedForSession)) return false;
      final afterRemaining = maxWait - wallClock.elapsed;
      if (afterRemaining <= Duration.zero) return false;
      final delay = afterRemaining < widget.pollInterval
          ? afterRemaining
          : widget.pollInterval;
      await Future<void>.delayed(delay);
    }
    return false;
  }

  Future<void> _checkReachability(
    List<RegisteredNasne> regs, {
    bool force = false,
    bool fromReturn = false,
  }) async {
    final helper = ref.read(tailscaleHelperProvider);
    if (!helper.isAndroid || regs.isEmpty) {
      _releaseGate();
      return;
    }
    if (_checking || _dialogOpen) return;
    if (force) {
      _dismissedForSession = false;
    } else if (_dismissedForSession) {
      _releaseGate();
      return;
    }

    _checking = true;
    final hosts = [for (final r in regs) r.host];
    final wasReachable = _lastReachable;
    final wasWaitingReturn = _waitingForTailscaleReturn;
    var shouldShowDialog = false;

    try {
      // The check only runs where the guard applies; a
      // listener may have scheduled it before that was known.
      bool installed;
      try {
        installed = await ref.read(tailscaleInstalledProvider.future);
      } catch (_) {
        installed = await helper.isTailscaleInstalled();
      }
      if (!mounted) return;
      if (!tailscaleGuardApplies(
        isAndroid: true,
        isTvVariant: _isTv,
        tailscaleInstalled: installed,
        registeredHosts: hosts,
      )) {
        _releaseGate();
        return;
      }

      if (await helper.isAnyNasneReachable(
        hosts,
        timeout: widget.probeTimeout,
      )) {
        if (!mounted) return;
        _waitingForTailscaleReturn = false;
        _lastReachable = true;
        final shouldReset =
            fromReturn || wasWaitingReturn || !wasReachable && _startupChecked;
        _releaseGate(markReachable: true);
        if (shouldReset) {
          resetNetworkAndInvalidateDevices(ref, regs);
          _showSnack('nasne に接続しました。情報を更新します。');
        }
        return;
      }
      if (!mounted || (!force && _dismissedForSession)) {
        _releaseGate();
        return;
      }

      if (await helper.isVpnActive()) {
        if (!mounted) return;
        _updateGateStatus('Tailscale 接続済み — nasne の応答を待機中…');
        final becameReachable = await _pollUntilReachable(
          helper,
          hosts,
          maxWait: widget.postVpnReachableMaxWait,
          ignoreDismissed: force,
        );
        if (!mounted) return;
        _waitingForTailscaleReturn = false;
        if (becameReachable) {
          _lastReachable = true;
          _releaseGate(markReachable: true);
          resetNetworkAndInvalidateDevices(ref, regs);
          _showSnack('nasne に接続しました');
          return;
        }
        if (fromReturn || wasWaitingReturn) {
          resetNetworkAndInvalidateDevices(ref, regs);
        }
        _releaseGate();
        return;
      }

      // No VPN and no answer: ask Tailscale to connect in the
      // background before putting a dialog in front of the
      // viewer.
      _updateGateStatus('Tailscale に自動接続しています…');
      final sent = await helper.tryConnectTailscale();
      if (!mounted || (!force && _dismissedForSession)) {
        _releaseGate();
        return;
      }

      if (sent) {
        final connectClock = Stopwatch()..start();
        final steps = widget.pollInterval > Duration.zero
            ? (widget.autoConnectMaxWait.inMilliseconds /
                      widget.pollInterval.inMilliseconds)
                  .ceil()
                  .clamp(1, 40)
            : 1;
        for (var i = 0; i < steps; i++) {
          final remainingDelay =
              widget.autoConnectMaxWait - connectClock.elapsed;
          if (remainingDelay <= Duration.zero) break;
          final delay = remainingDelay < widget.pollInterval
              ? remainingDelay
              : widget.pollInterval;
          await Future<void>.delayed(delay);
          if (!mounted || (!force && _dismissedForSession)) {
            _releaseGate();
            return;
          }
          final probeBudget = widget.autoConnectMaxWait - connectClock.elapsed;
          final stepTimeout =
              probeBudget > Duration.zero && probeBudget < widget.probeTimeout
              ? probeBudget
              : widget.probeTimeout;
          if (await helper.isAnyNasneReachable(hosts, timeout: stepTimeout)) {
            _waitingForTailscaleReturn = false;
            _lastReachable = true;
            _releaseGate(markReachable: true);
            resetNetworkAndInvalidateDevices(ref, regs);
            _showSnack('Tailscale に接続しました');
            return;
          }
          if (await helper.isVpnActive()) {
            _updateGateStatus('Tailscale 接続済み — nasne の応答を待機中…');
            final becameReachable = await _pollUntilReachable(
              helper,
              hosts,
              maxWait: widget.postVpnReachableMaxWait,
              ignoreDismissed: force,
            );
            if (!mounted) return;
            _waitingForTailscaleReturn = false;
            if (becameReachable) {
              _lastReachable = true;
              _releaseGate(markReachable: true);
              resetNetworkAndInvalidateDevices(ref, regs);
              _showSnack('nasne に接続しました');
            } else {
              _releaseGate();
            }
            return;
          }
        }
      }

      if (!mounted || (!force && _dismissedForSession)) {
        _releaseGate();
        return;
      }
      _startupChecked = true;
      shouldShowDialog = true;
    } finally {
      _checking = false;
    }

    if (shouldShowDialog && mounted && !_dismissedForSession) {
      await _showTailscaleDialog(regs, helper);
    }
  }

  Future<void> _showTailscaleDialog(
    List<RegisteredNasne> regs,
    TailscaleHelper helper,
  ) async {
    if (_dialogOpen || !mounted) return;
    _dialogOpen = true;
    if (mounted && _gateActive) {
      setState(() => _showGateActions = false);
    }
    final primaryReg = regs.first;
    _TailscaleDialogAction? action;
    try {
      action = await showDialog<_TailscaleDialogAction>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Tailscale が起動していません'),
          content: Text(
            'nasne (${primaryReg.host}) に接続できませんでした。\n'
            '外出先から利用する場合は Tailscale を起動して VPN をオンにしてください'
            '（戻ると自動で再確認します）。',
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext)
                      .pop(_TailscaleDialogAction.dismiss),
              child: const Text('このまま使う'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_TailscaleDialogAction.retry),
              child: const Text('再確認'),
            ),
            FilledButton(
              autofocus: _isTv,
              onPressed: () =>
                  Navigator.of(dialogContext)
                      .pop(_TailscaleDialogAction.openTailscale),
              child: const Text('Tailscale を開く'),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted) return;
    switch (action) {
      case _TailscaleDialogAction.retry:
        _dismissedForSession = false;
        unawaited(_checkReachability(regs, force: true));
      case _TailscaleDialogAction.openTailscale:
        _waitingForTailscaleReturn = true;
        _updateGateStatus('Tailscale の接続を待機しています…', showActions: true);
        unawaited(_openTailscale(helper));
      case _TailscaleDialogAction.dismiss:
      case null:
        _dismissedForSession = true;
        _waitingForTailscaleReturn = false;
        _releaseGate();
    }
  }

  Future<void> _openTailscale(TailscaleHelper helper) async {
    final launched = await helper.launchTailscale();
    if (!launched && mounted) {
      _waitingForTailscaleReturn = false;
      _releaseGate();
      _showSnack('Tailscale アプリが見つかりませんでした');
    }
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildStartupGate() {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 28,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_checking)
                      const CircularProgressIndicator()
                    else
                      const Icon(Icons.vpn_lock, size: 40),
                    const SizedBox(height: 18),
                    Text(
                      _statusMessage,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (_showGateActions) ...[
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          TextButton(
                            onPressed: () {
                              _dismissedForSession = true;
                              _waitingForTailscaleReturn = false;
                              _releaseGate();
                            },
                            child: const Text('このまま進む'),
                          ),
                          FilledButton.icon(
                            onPressed: () {
                              _waitingForTailscaleReturn = true;
                              unawaited(
                                _openTailscale(
                                  ref.read(tailscaleHelperProvider),
                                ),
                              );
                            },
                            icon: const Icon(Icons.vpn_lock),
                            label: const Text('Tailscale を開く'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(tailscaleLaunchSignalProvider, (_, _) {
      _waitingForTailscaleReturn = true;
    });

    final helper = ref.watch(tailscaleHelperProvider);
    if (!helper.isAndroid) return widget.child;

    final regsAsync = ref.watch(registrationsProvider);
    final regs = regsAsync.value ?? const <RegisteredNasne>[];
    final installedAsync = ref.watch(tailscaleInstalledProvider);
    final isTv = ref.watch(appVariantProvider).isTv;

    ref.listen<AsyncValue<List<RegisteredNasne>>>(registrationsProvider, (
      prev,
      next,
    ) {
      final list = next.value;
      if (list != null && list.isNotEmpty) {
        _maybeScheduleStartupCheck(list);
      } else if (next.hasValue || next.hasError) {
        _releaseGate();
      }
    });
    ref.listen<RegisteredNasne?>(selectedRegistrationProvider, (prev, next) {
      if (next == null || _startupChecked) return;
      final regs = ref.read(registrationsProvider).value ?? [next];
      _maybeScheduleStartupCheck(regs);
    });

    if (regs.isEmpty) {
      if (regsAsync.hasValue || regsAsync.hasError) _startupChecked = true;
      return widget.child;
    }

    final applies = installedAsync.hasValue
        ? tailscaleGuardApplies(
            isAndroid: true,
            isTvVariant: isTv,
            tailscaleInstalled: installedAsync.value ?? false,
            registeredHosts: [for (final r in regs) r.host],
          )
        : null;

    if (applies == false) {
      _startupChecked = true;
      _gateActive = false;
      return widget.child;
    }

    if (applies == true && !_startupChecked && !_dismissedForSession) {
      _gateActive = true;
      _maybeScheduleStartupCheck(regs);
    } else if (applies == null &&
        isTv &&
        !_startupChecked &&
        !_dismissedForSession) {
      // TV cold boot: hold the shell while applicability is
      // still resolving, so no screen starts a fetch before
      // the VPN question is settled (the check lands within a
      // frame or two; without Tailscale the gate releases
      // immediately after).
      _gateActive = true;
    }

    if (_gateActive) {
      if (_dialogOpen) {
        return const Scaffold(body: SizedBox.shrink());
      }
      return _buildStartupGate();
    }
    return widget.child;
  }
}

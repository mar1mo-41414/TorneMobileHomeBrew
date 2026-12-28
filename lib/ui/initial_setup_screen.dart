/// Initial setup (plan 230): viewing-area selection, the
/// terrestrial channel scan with progress and cancel, and
/// the completion write — the flow the unit's own Web UI
/// (nasneHOME) drives, brought into the app so a unit
/// whose setup never finished (`finishSetUpFlag` false)
/// can be set up without leaving for a browser.
///
/// The scan is terrestrial only, exactly like the Web UI:
/// BS/CS are never scanned (the satellite bands ride on a
/// fixed channel list and no satellite scan is measured),
/// and the screen says so instead of offering a band
/// choice that cannot be honoured.
///
/// A unit that already finished setup reaches the same
/// flow as 地域変更・チャンネル再スキャン, behind a
/// confirmation dialog: rebuilding the channel list of a
/// working unit is a deliberate act, not setup.
///
/// Safety shape (mirroring the speed test's gate): a run
/// refuses to start while the unit is recording, is about
/// to record, or has viewers connected, and a gate check
/// that itself fails also refuses (fail-closed). The
/// completion write (`finishSetup`) is sent only after
/// the scan reports 100% — never on failure or cancel.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../app/state.dart';
import '../core/core.dart';
import 'error_messages.dart';
import 'format.dart';
import 'tv_focus.dart';
import 'widgets.dart';

enum _Stage {
  /// Loading the unit's current setup state.
  loading,

  /// The setup state could not be read.
  loadFailed,

  /// Area selection; ready to start.
  choose,

  /// The do-not-interrupt gate, the area write, and the
  /// scan Start are in flight.
  starting,

  /// The scan is running; progress is being polled.
  scanning,

  /// The scan reached 100%; the completion write is in
  /// flight.
  finishing,

  /// Scan complete and setup marked finished.
  done,

  /// The scan reached 100% but the completion write
  /// failed; only that write needs a retry.
  finishFailed,

  /// The scan failed (never began, ended below 100%, or
  /// progress could not be read). No completion write.
  failed,

  /// The user cancelled the scan. No completion write.
  cancelled,
}

class InitialSetupScreen extends ConsumerStatefulWidget {
  const InitialSetupScreen({super.key, required this.reg});

  final RegisteredNasne reg;

  @override
  ConsumerState<InitialSetupScreen> createState() =>
      _InitialSetupScreenState();
}

class _InitialSetupScreenState extends ConsumerState<InitialSetupScreen> {
  _Stage _stage = _Stage.loading;
  DeviceInfo? _entryInfo;
  AreaOption? _selected;
  int _percent = 0;
  String? _message;
  bool _cancelRequested = false;
  bool _cancelInFlight = false;
  bool _leaveDialogOpen = false;

  /// Generation of the current run; bumping it stops the
  /// polling loop of a run the user walked away from.
  int _runSeq = 0;
  Completer<void>? _pollWake;
  ChannelScanTracker? _tracker;
  Stopwatch? _scanClock;

  bool get _isInitialSetup => _entryInfo?.finishSetup == false;

  bool get _busy =>
      _stage == _Stage.starting ||
      _stage == _Stage.scanning ||
      _stage == _Stage.finishing;

  DiagLog get _diag => ref.read(diagLogProvider);

  @override
  void initState() {
    super.initState();
    _loadEntry();
  }

  @override
  void dispose() {
    _runSeq++;
    _wakePoll();
    super.dispose();
  }

  /// The poll loop's one-second sleep, wakeable so a
  /// cancel or a departure does not leave it sleeping
  /// (the timer is cancelled, not just raced).
  Future<void> _sleep() {
    final wake = Completer<void>();
    _pollWake = wake;
    final timer = Timer(const Duration(seconds: 1), () {
      if (!wake.isCompleted) wake.complete();
    });
    return wake.future.whenComplete(() {
      timer.cancel();
      if (identical(_pollWake, wake)) _pollWake = null;
    });
  }

  void _wakePoll() {
    final wake = _pollWake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  Future<void> _loadEntry() async {
    setState(() {
      _stage = _Stage.loading;
      _message = null;
    });
    try {
      final info = await ref.read(deviceInfoProvider(widget.reg).future);
      if (!mounted) return;
      setState(() {
        _entryInfo = info;
        _selected = areaOptionForPair(
          int.tryParse(info.areaIdentifierCode ?? ''),
          int.tryParse(info.pref ?? ''),
        );
        _stage = _Stage.choose;
      });
      _diag(
        DiagCategory.initialSetup,
        'setup screen opened: host=${widget.reg.host} '
        'finishSetup=${info.finishSetup} '
        'area=${info.areaIdentifierCode}/${info.pref}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.loadFailed;
        _message = userMessageForError(e);
      });
    }
  }

  Future<void> _pickArea() async {
    final picked = await Navigator.push<AreaOption>(
      context,
      MaterialPageRoute(
        builder: (_) => _AreaPickerScreen(selected: _selected),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _selected = picked);
  }

  Future<void> _start() async {
    final area = _selected;
    if (area == null || _busy) return;
    if (!_isInitialSetup) {
      // A configured unit: rebuilding its channel list is
      // deliberate, so confirm first (the dialog's TV
      // focus starts on cancel, as confirmations do).
      final ok = await confirmDialog(
        context,
        title: '地域変更・チャンネル再スキャン',
        message:
            '地域を「${area.name}」に設定し、地上デジタル放送の'
            'チャンネル一覧を作り直します。\n'
            '録画中・視聴中は実行できません。よろしいですか？',
        confirmLabel: '実行する',
      );
      if (!ok || !mounted) return;
    }
    final seq = ++_runSeq;
    setState(() {
      _stage = _Stage.starting;
      _message = null;
      _percent = 0;
      _cancelRequested = false;
    });
    final services = ref.read(deviceServicesProvider(widget.reg));
    try {
      final blocked = await _blockReason(services);
      if (!mounted || seq != _runSeq) return;
      if (blocked != null) {
        _diag(
          DiagCategory.initialSetup,
          'start refused by gate: $blocked',
        );
        setState(() {
          _stage = _Stage.choose;
          _message = blocked;
        });
        return;
      }
      await services.settings.setArea(
        areaIdentifierCode: area.areaIdentifierCode,
        pref: area.pref,
      );
      _diag(
        DiagCategory.initialSetup,
        'area set: code=${area.areaIdentifierCode} pref=${area.pref} '
        'name=${area.name}',
      );
      if (!mounted || seq != _runSeq) return;
      await services.settings.startTerrestrialChannelScan();
      _diag(DiagCategory.initialSetup, 'terrestrial scan started');
    } catch (e) {
      _diag(DiagCategory.initialSetup, 'start failed: $e');
      if (!mounted || seq != _runSeq) return;
      setState(() {
        _stage = _Stage.choose;
        _message = userMessageForError(e);
      });
      return;
    }
    if (!mounted || seq != _runSeq) return;
    _tracker = ChannelScanTracker();
    _scanClock = Stopwatch()..start();
    setState(() => _stage = _Stage.scanning);
    unawaited(_pollLoop(seq));
  }

  /// The do-not-interrupt gate, in the speed test's
  /// fail-closed shape: recording now, recording within
  /// two minutes, or a connected DTCP-IP viewer each
  /// refuse the run, and a gate check that itself fails
  /// propagates as a refusal in [_start].
  Future<String?> _blockReason(DeviceServices services) async {
    final now = DateTime.now();
    final schedules = await services.schedules.listSchedules(
      requestedCount: 100,
    );
    var recordingNow = false;
    Duration? untilNext;
    for (final schedule in schedules) {
      if (!schedule.start.isAfter(now) && schedule.end.isAfter(now)) {
        recordingNow = true;
      } else if (schedule.start.isAfter(now)) {
        final until = schedule.start.difference(now);
        if (untilNext == null || until < untilNext) untilNext = until;
      }
    }
    final clients = await services.deviceInfo.countDtcpClients();
    return initialSetupBlockReason(
      recordingNow: recordingNow,
      untilNextRecording: untilNext,
      dtcpClientCount: clients,
    );
  }

  /// Polls progress once a second (the Web UI's interval)
  /// until the tracker judges the scan complete or failed,
  /// the user cancels, or the screen is left.
  Future<void> _pollLoop(int seq) async {
    final services = ref.read(deviceServicesProvider(widget.reg));
    var consecutiveErrors = 0;
    var lastLoggedPercent = -1;
    while (mounted && seq == _runSeq && !_cancelRequested) {
      ChannelScanProgress progress;
      try {
        progress = await services.settings
            .getTerrestrialChannelScanProgress();
        consecutiveErrors = 0;
      } catch (e) {
        consecutiveErrors++;
        _diag(
          DiagCategory.initialSetup,
          'progress read failed ($consecutiveErrors): $e',
        );
        if (consecutiveErrors >= 3) {
          if (!mounted || seq != _runSeq || _cancelRequested) return;
          setState(() {
            _stage = _Stage.failed;
            _message =
                'スキャンの進み具合を確認できなくなったため、'
                '初期設定を完了できませんでした。'
                'nasne の状態を確認して、もう一度お試しください。';
          });
          return;
        }
        await _sleep();
        continue;
      }
      if (!mounted || seq != _runSeq || _cancelRequested) return;
      final percent = progress.completePercent.clamp(0, 100);
      if (percent != lastLoggedPercent) {
        lastLoggedPercent = percent;
        _diag(
          DiagCategory.initialSetup,
          'scan progress: status=${progress.status} '
          'percent=${progress.completePercent} '
          'elapsed=${_scanClock?.elapsed.inSeconds}s',
        );
      }
      final phase = _tracker!.observe(
        status: progress.status,
        completePercent: progress.completePercent,
        elapsed: _scanClock!.elapsed,
      );
      setState(() => _percent = percent);
      switch (phase) {
        case ChannelScanPhase.complete:
          _diag(
            DiagCategory.initialSetup,
            'scan complete in ${_scanClock!.elapsed.inSeconds}s',
          );
          await _finish(seq);
          return;
        case ChannelScanPhase.failed:
          _diag(
            DiagCategory.initialSetup,
            'scan failed: status=${progress.status} '
            'percent=${progress.completePercent} '
            'sawProgress=${_tracker!.sawProgress} '
            'elapsed=${_scanClock!.elapsed.inSeconds}s',
          );
          setState(() {
            _stage = _Stage.failed;
            _message =
                'チャンネルスキャンが完了しませんでした。'
                'アンテナの接続を確認して、もう一度お試しください。';
          });
          return;
        case ChannelScanPhase.waiting:
        case ChannelScanPhase.scanning:
          await _sleep();
      }
    }
  }

  /// Sends the completion write after a 100% scan, then
  /// reloads the unit's data so the channel list, guide,
  /// and setup flag everywhere reflect the new state.
  Future<void> _finish(int seq) async {
    setState(() {
      _stage = _Stage.finishing;
      _percent = 100;
    });
    try {
      await ref.read(deviceServicesProvider(widget.reg)).settings.finishSetup();
      _diag(DiagCategory.initialSetup, 'finishSetup sent');
    } catch (e) {
      _diag(DiagCategory.initialSetup, 'finishSetup failed: $e');
      if (!mounted || seq != _runSeq) return;
      setState(() {
        _stage = _Stage.finishFailed;
        _message =
            'スキャンは完了しましたが、初期設定の完了を'
            'nasne に伝えられませんでした。${userMessageForError(e)}';
      });
      return;
    }
    if (!mounted) return;
    invalidateDeviceData(ref, widget.reg);
    setState(() {
      _stage = _Stage.done;
      _message = null;
    });
  }

  Future<void> _cancelScan() async {
    if (_cancelInFlight || _stage != _Stage.scanning) return;
    setState(() {
      _cancelRequested = true;
      _cancelInFlight = true;
    });
    _wakePoll();
    try {
      await ref
          .read(deviceServicesProvider(widget.reg))
          .settings
          .cancelTerrestrialChannelScan();
      _diag(DiagCategory.initialSetup, 'scan cancelled by user');
      if (!mounted) return;
      setState(() {
        _stage = _Stage.cancelled;
        _message = 'チャンネルスキャンを中止しました。初期設定は完了していません。';
      });
    } catch (e) {
      _diag(DiagCategory.initialSetup, 'scan cancel failed: $e');
      if (!mounted) return;
      // The cancel did not land, so the scan may still be
      // running: resume watching it rather than claiming
      // it stopped.
      setState(() {
        _cancelRequested = false;
        _message =
            '中止を伝えられませんでした。スキャンが続いている可能性があります。'
            '${userMessageForError(e)}';
      });
      unawaited(_pollLoop(_runSeq));
    } finally {
      if (mounted) setState(() => _cancelInFlight = false);
    }
  }

  Future<void> _confirmLeave() async {
    if (_leaveDialogOpen) return;
    _leaveDialogOpen = true;
    try {
      final ok = await confirmDialog(
        context,
        title: 'スキャン中です',
        message:
            '画面を離れると、スキャンが終わっても初期設定の'
            '完了処理が行われません。離れますか？',
        confirmLabel: '離れる',
      );
      if (!ok || !mounted) return;
      _runSeq++;
      _wakePoll();
      Navigator.of(context).pop();
    } finally {
      _leaveDialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isInitialSetup ? '初期設定' : '地域変更・チャンネル再スキャン';
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _busy) unawaited(_confirmLeave());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(
          scrollCacheExtent: tvScrollCacheExtent(context),
          padding: const EdgeInsets.all(16),
          children: [
            // TV: the explanation holds focus so the
            // controls below stay reachable by remote.
            TvFocusAnchor(child: Text(_explanation())),
            const SizedBox(height: 16),
            ..._stageWidgets(context),
          ],
        ),
      ),
    );
  }

  String _explanation() {
    if (_isInitialSetup) {
      return 'この nasne は初期設定が完了していません。'
          'お住まいの地域を選んで、地上デジタル放送のチャンネルスキャンを'
          '行ってください。スキャンが終わると初期設定が完了します。\n'
          'BS / CS はスキャン対象ではありません'
          '（衛星放送のチャンネルは固定の一覧を使います）。';
    }
    return '地域を変更して、地上デジタル放送のチャンネルスキャンを'
        'やり直します。\n'
        'BS / CS はスキャン対象ではありません'
        '（衛星放送のチャンネルは固定の一覧を使います）。';
  }

  List<Widget> _stageWidgets(BuildContext context) {
    switch (_stage) {
      case _Stage.loading:
        return const [
          Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        ];
      case _Stage.loadFailed:
        return [
          Text(_message ?? 'nasne の状態を確認できませんでした。'),
          const SizedBox(height: 16),
          FilledButton(
            autofocus: isTvVariant(context),
            onPressed: () {
              ref.invalidate(deviceInfoProvider(widget.reg));
              _loadEntry();
            },
            child: const Text('もう一度確認する'),
          ),
        ];
      case _Stage.choose:
      case _Stage.failed:
      case _Stage.cancelled:
        return [
          if (_message != null) ...[
            Text(_message!),
            const SizedBox(height: 16),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.place_outlined),
            title: const Text('地域'),
            subtitle: Text(_selected?.name ?? '未選択'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickArea,
          ),
          const SizedBox(height: 16),
          FilledButton(
            autofocus: isTvVariant(context),
            onPressed: _selected == null ? null : _start,
            child: Text(
              _isInitialSetup ? '地域を設定してスキャンを開始' : '地域変更・再スキャンを開始',
            ),
          ),
          if (_selected == null) ...[
            const SizedBox(height: 8),
            const Text('地域を選んでください。'),
          ],
        ];
      case _Stage.starting:
        return const [
          LinearProgressIndicator(),
          SizedBox(height: 8),
          Text('録画・視聴の状態を確認して、スキャンを開始しています…'),
        ];
      case _Stage.scanning:
      case _Stage.finishing:
        return [
          LinearProgressIndicator(value: _percent / 100),
          const SizedBox(height: 8),
          Text(
            _stage == _Stage.finishing
                ? 'スキャンが完了しました。初期設定を完了しています…'
                : '地上デジタル放送をスキャンしています… $_percent%',
          ),
          if (_message != null) ...[
            const SizedBox(height: 8),
            Text(_message!),
          ],
          if (_stage == _Stage.scanning) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              autofocus: isTvVariant(context),
              onPressed: _cancelInFlight ? null : _cancelScan,
              child: Text(_cancelInFlight ? '中止しています…' : 'スキャンを中止'),
            ),
          ],
        ];
      case _Stage.finishFailed:
        return [
          Text(_message ?? '初期設定の完了を伝えられませんでした。'),
          const SizedBox(height: 16),
          FilledButton(
            autofocus: isTvVariant(context),
            onPressed: () => _finish(_runSeq),
            child: const Text('完了処理をもう一度試す'),
          ),
        ];
      case _Stage.done:
        return [
          const Row(
            children: [
              Icon(Icons.check_circle_outline),
              SizedBox(width: 8),
              Expanded(child: Text('初期設定が完了しました。')),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '地域「${_selected?.name ?? ''}」の地上デジタル放送の'
            'チャンネル一覧を読み込み直しました。',
          ),
          const SizedBox(height: 16),
          FilledButton(
            autofocus: isTvVariant(context),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('閉じる'),
          ),
        ];
    }
  }
}

/// The official area list as a full-screen picker: 56
/// rows the remote can walk, the current choice checked.
/// Tapping a row returns it immediately.
class _AreaPickerScreen extends StatelessWidget {
  const _AreaPickerScreen({required this.selected});

  final AreaOption? selected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('地域を選ぶ')),
      body: ListView(
        scrollCacheExtent: tvScrollCacheExtent(context),
        children: [
          for (final option in areaOptions)
            ListTile(
              // TV: focus starts on the current choice so
              // the remote lands where the list left off.
              autofocus:
                  isTvVariant(context) &&
                  option.areaIdentifierCode ==
                      selected?.areaIdentifierCode &&
                  option.pref == selected?.pref,
              leading: Icon(
                option.areaIdentifierCode == selected?.areaIdentifierCode &&
                        option.pref == selected?.pref
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(option.name),
              onTap: () => Navigator.of(context).pop(option),
            ),
        ],
      ),
    );
  }
}

/// Prominent entry shown wherever a unit whose initial
/// setup never finished is listed (settings registration
/// list, home device card): the setup flow is one tap
/// away instead of hidden in a menu. Renders nothing
/// while the flag is unknown or already finished.
class InitialSetupBanner extends ConsumerWidget {
  const InitialSetupBanner({
    super.key,
    required this.reg,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 12),
  });

  final RegisteredNasne reg;

  /// Outer padding; the home card already pads its
  /// content, so it passes a tighter value.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finishSetup = ref.watch(deviceInfoProvider(reg)).value?.finishSetup;
    if (finishSetup != false) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Material(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          leading: Icon(
            Icons.warning_amber_outlined,
            color: scheme.onErrorContainer,
          ),
          title: Text(
            '初期設定が完了していません',
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          subtitle: Text(
            '地域設定と地上デジタル放送のチャンネルスキャンが必要です',
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          trailing: FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => InitialSetupScreen(reg: reg),
              ),
            ),
            child: const Text('初期設定'),
          ),
        ),
      ),
    );
  }
}

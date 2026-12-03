/// The antenna signal level screen (adopted from
/// nullpon19's fork): pick a band and a physical channel,
/// and the unit's antenna level and BER read out live,
/// with a scrolling graph of the last minute.
///
/// The measurement runs through AntennaMeasurementSession
/// (antenna_session.dart): Start opens a session that
/// holds the tuner, so leaving the screen, switching the
/// band or the channel, and the five-minute limit all
/// close it. While a session is open the tuner is busy —
/// the screen says so, because viewing and recording can
/// contend with the measurement.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app/providers.dart';
import '../core/core.dart';
import 'antenna_session.dart';
import 'error_messages.dart';

/// How long one measurement may run before it stops
/// itself: the session holds the tuner, and an open-ended
/// measurement would block viewing and recording.
const antennaMonitorAutoStop = Duration(minutes: 5);

/// Samples kept for the graph: about a minute at the
/// one-second polling interval.
const antennaMonitorHistorySize = 60;

class AntennaMonitorScreen extends ConsumerStatefulWidget {
  const AntennaMonitorScreen({super.key, required this.reg});

  final RegisteredNasne reg;

  @override
  ConsumerState<AntennaMonitorScreen> createState() =>
      _AntennaMonitorScreenState();
}

class _AntennaMonitorScreenState extends ConsumerState<AntennaMonitorScreen> {
  int _band = 2;
  List<Channel>? _channels;
  String? _loadError;
  Channel? _selected;
  AntennaMeasurementSession? _session;
  Timer? _timer;
  bool _measuring = false;
  bool _sampling = false;
  int _elapsedSeconds = 0;
  AntennaSignalSample? _latest;
  final List<AntennaSignalSample> _history = [];

  DeviceInfoService get _info =>
      ref.read(deviceServicesProvider(widget.reg)).deviceInfo;

  @override
  void initState() {
    super.initState();
    unawaited(_loadBand(_band));
  }

  @override
  void dispose() {
    _timer?.cancel();
    final session = _session;
    _session = null;
    if (session != null) unawaited(session.stop());
    super.dispose();
  }

  Future<void> _loadBand(int band) async {
    await _stopMeasurement();
    if (!mounted) return;
    setState(() {
      _band = band;
      _channels = null;
      _loadError = null;
      _selected = null;
      _latest = null;
      _history.clear();
    });
    try {
      final channels = groupPhysicalAntennaChannels(
        await _info.listChannels(band),
      );
      if (!mounted) return;
      setState(() {
        _channels = channels;
        _selected = channels.isEmpty ? null : channels.first;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = userMessageForError(e));
    }
  }

  Future<void> _startMeasurement() async {
    final channel = _selected;
    if (channel == null || _measuring) return;
    final session = AntennaMeasurementSession(_info);
    setState(() {
      _measuring = true;
      _history.clear();
      _latest = null;
      _elapsedSeconds = 0;
    });
    try {
      await session.start(channel);
    } catch (e) {
      if (!mounted) return;
      setState(() => _measuring = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessageForError(e))));
      return;
    }
    _session = session;
    // The reading settles before the first sample means
    // anything (the session discipline in
    // antenna_session.dart); then one sample a second.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted || _session != session) return;
    await _takeSample();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _elapsedSeconds++;
      if (_elapsedSeconds >= antennaMonitorAutoStop.inSeconds) {
        unawaited(_stopMeasurement());
        return;
      }
      unawaited(_takeSample());
    });
  }

  Future<void> _takeSample() async {
    final session = _session;
    if (session == null || _sampling) return;
    _sampling = true;
    try {
      final sample = await session.sample();
      if (!mounted || _session != session) return;
      setState(() {
        _latest = sample;
        _history.add(sample);
        if (_history.length > antennaMonitorHistorySize) {
          _history.removeAt(0);
        }
      });
    } catch (_) {
      // One unread sample does not end the measurement;
      // the next tick reads again.
    } finally {
      _sampling = false;
    }
  }

  /// Stops the measurement and closes the session.
  /// Serialized by [_session]: a second call while one is
  /// in flight finds nothing to do.
  Future<void> _stopMeasurement() async {
    _timer?.cancel();
    _timer = null;
    final session = _session;
    _session = null;
    if (mounted && _measuring) setState(() => _measuring = false);
    if (session != null) await session.stop();
  }

  @override
  Widget build(BuildContext context) {
    final maxScale = antennaLevelMaxScale(_band);
    final level = _latest?.antennaLevel;
    return Scaffold(
      appBar: AppBar(title: const Text('アンテナ受信レベル')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 2, label: Text('地デジ')),
              ButtonSegment(value: 3, label: Text('BS')),
              ButtonSegment(value: 4, label: Text('CS')),
            ],
            selected: {_band},
            onSelectionChanged: (selection) =>
                unawaited(_loadBand(selection.first)),
          ),
          const SizedBox(height: 16),
          if (_loadError != null)
            Text(_loadError!)
          else if (_channels == null)
            const Center(child: CircularProgressIndicator())
          else if (_channels!.isEmpty)
            const Text('測定できるチャンネルがありません')
          else ...[
            DropdownButton<Channel>(
              value: _selected,
              isExpanded: true,
              items: [
                for (final channel in _channels!)
                  DropdownMenuItem(
                    value: channel,
                    child: Text(
                      '${formatPhysicalChannelLabel(channel)} '
                      '${channel.serviceName}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _measuring
                  ? null
                  : (channel) => setState(() {
                      _selected = channel;
                      _latest = null;
                      _history.clear();
                    }),
            ),
            const SizedBox(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  level == null ? '—' : '$level',
                  style: Theme.of(context).textTheme.displayMedium,
                ),
                const SizedBox(width: 8),
                Text('/ $maxScale'),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: level == null ? null : (level / maxScale).clamp(0, 1),
              minHeight: 12,
            ),
            const SizedBox(height: 8),
            Text(
              _latest?.ber == null
                  ? 'BER: —'
                  : 'BER: ${_latest!.ber!.toStringAsExponential(2)}',
            ),
            if (_latest?.strength != null) Text('強度: ${_latest!.strength}'),
            const SizedBox(height: 16),
            SizedBox(
              height: 120,
              child: CustomPaint(
                painter: _AntennaGraphPainter(
                  levels: [for (final sample in _history) sample.antennaLevel],
                  maxScale: maxScale,
                  lineColor: Theme.of(context).colorScheme.primary,
                  gridColor: Theme.of(context).dividerColor,
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _selected == null
                  ? null
                  : _measuring
                  ? () => unawaited(_stopMeasurement())
                  : () => unawaited(_startMeasurement()),
              child: Text(_measuring ? '測定を停止' : '測定を開始'),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            '測定中はチューナーを使うため、視聴や録画と競合する場合があります。'
            '測定は5分で自動的に停止します。',
          ),
        ],
      ),
    );
  }
}

/// The scrolling level graph: the last
/// [antennaMonitorHistorySize] samples as a polyline
/// against the band's scale, newest at the right edge.
/// Samples without a level break the line instead of
/// inventing a value.
class _AntennaGraphPainter extends CustomPainter {
  const _AntennaGraphPainter({
    required this.levels,
    required this.maxScale,
    required this.lineColor,
    required this.gridColor,
  });

  final List<int?> levels;
  final int maxScale;
  final Color lineColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final fraction in [0.25, 0.5, 0.75, 1.0]) {
      final y = size.height * (1 - fraction);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (levels.length < 2) return;
    final stepX = size.width / (antennaMonitorHistorySize - 1);
    final startX = size.width - stepX * (levels.length - 1);
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path();
    var penDown = false;
    for (var i = 0; i < levels.length; i++) {
      final level = levels[i];
      if (level == null) {
        penDown = false;
        continue;
      }
      final x = startX + stepX * i;
      final y = size.height * (1 - (level / maxScale).clamp(0, 1));
      if (!penDown) {
        path.moveTo(x, y);
        penDown = true;
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(_AntennaGraphPainter oldDelegate) =>
      oldDelegate.levels != levels || oldDelegate.maxScale != maxScale;
}

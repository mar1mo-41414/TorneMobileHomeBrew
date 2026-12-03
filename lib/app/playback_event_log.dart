/// Always-on playback event ring log (fork import): a compact
/// record of playback session events, kept even while the debug
/// mode of plan 28 is off, so a field playback problem still has
/// its recent history attached when the viewer sends the logs.
///
/// The ring lives in a single file,
/// `<store>/debug_logs/playback_events.log`, inside the same
/// directory as the debug-mode logs: the existing collection
/// paths — the share sheet (plan 46), the desktop log folder
/// (plan 71) and the TV Downloads export (plan 142) — pick it up
/// with no new plumbing, because they all gather
/// `debug_logs/*.log`.
///
/// The ring holds at most [PlaybackEventRingLog.maxLines] lines
/// and [PlaybackEventRingLog.maxBytes] bytes; older lines are
/// dropped from the head. The whole file is rewritten on each
/// record through a temporary file and a rename, so a crash
/// mid-write cannot tear the log the way an append could
/// (the store's data-preservation rule).
///
/// HARD RULE, the same as core/diagnostics.dart: records carry
/// stage names, outcomes, error classifications, byte counts and
/// durations ONLY. No content URLs, no host addresses, no
/// programme titles, and never any credential material or
/// session keys. Call sites pass an event name plus a small map
/// of numeric / boolean / enum-name fields; values are flattened
/// to a single line here so a stray newline cannot forge extra
/// log lines.
library;

import 'dart:io';

import 'bootstrap.dart';

/// The file name of the playback event ring inside the debug
/// logs directory.
const String playbackEventsFileName = 'playback_events.log';

/// Records playback events into the ring file, serialized and
/// best-effort: a logging failure never breaks the playback
/// being logged (the same contract as [FileDebugLogSink]).
class PlaybackEventRingLog {
  PlaybackEventRingLog(
    this._storeDirectory, {
    this.maxLines = 400,
    this.maxBytes = 64 * 1024,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Directory _storeDirectory;
  final int maxLines;
  final int maxBytes;
  final DateTime Function() _now;

  /// The ring file the events are kept in.
  File get logFile => File(
    '${_storeDirectory.path}/$debugLogsDirectoryName/'
    '$playbackEventsFileName',
  );

  Future<void> _chain = Future<void>.value();

  /// Records one event. [fields] values are rendered with
  /// their `toString()`; null values are skipped. Callers pass
  /// only safe facts (see the library comment).
  void record(String event, [Map<String, Object?> fields = const {}]) {
    final buffer = StringBuffer('${_now().toIso8601String()} [$event]');
    for (final entry in fields.entries) {
      final value = entry.value;
      if (value == null) continue;
      buffer.write(' ${entry.key}=${_flatten('$value')}');
    }
    final line = buffer.toString();
    _chain = _chain.then((_) => _append(line)).catchError((_) {});
  }

  /// Waits until all queued records are on disk (tests).
  Future<void> flush() => _chain;

  static String _flatten(String value) =>
      value.replaceAll(RegExp(r'[\r\n]+'), ' ');

  Future<void> _append(String line) async {
    final file = logFile;
    await file.parent.create(recursive: true);
    var lines = <String>[];
    if (await file.exists()) {
      final existing = await file.readAsString();
      if (existing.isNotEmpty) {
        lines = existing
            .split('\n')
            .where((l) => l.isNotEmpty)
            .toList(growable: true);
      }
    }
    lines.add(line);
    lines = trimPlaybackEventLines(
      lines,
      maxLines: maxLines,
      maxBytes: maxBytes,
    );
    // Atomic replacement: write the new ring beside the old one
    // and rename it over, so a reader (the share collection) and
    // a crash both always see one whole generation of the file.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString('${lines.join('\n')}\n', flush: true);
    await temp.rename(file.path);
  }
}

/// Trims [lines] to the ring's bounds: at most [maxLines] lines
/// and at most [maxBytes] bytes once joined with newlines and a
/// trailing newline. The newest lines are kept; the oldest go
/// first. A single line longer than [maxBytes] is kept whole —
/// the alternative would be an empty log, and event lines are
/// short by construction.
List<String> trimPlaybackEventLines(
  List<String> lines, {
  required int maxLines,
  required int maxBytes,
}) {
  var result = lines;
  if (result.length > maxLines) {
    result = result.sublist(result.length - maxLines);
  }
  while (result.length > 1 && _joinedBytes(result) > maxBytes) {
    // Drop in small batches so a burst of long lines does not
    // cost one pass per line.
    final drop = result.length > 20 ? 10 : 1;
    result = result.sublist(drop);
  }
  return result;
}

int _joinedBytes(List<String> lines) =>
    lines.fold(0, (sum, line) => sum + line.length + 1);

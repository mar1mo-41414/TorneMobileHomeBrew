/// Seek-bar thumbnail preview (plan 220): while the viewer
/// drags the seek bar of a recording, a small card above the
/// bar shows the frame nearest the drag position and the
/// position itself.
///
/// The frames are the unit's own thumbnails (plan 97 / 99):
/// `thumbnailMapGet` positions one entry roughly every
/// 15 seconds and `recordedContentThumbnailGet` serves the
/// frame behind an entry index. Measured on stock units
/// (plan 220): the map values are absolute stream positions
/// in 512/90000-second units modulo 2^24, entry 0 sits at
/// the head of the recording, an entry fetch answers in
/// tens of milliseconds on the LAN, and an out-of-range
/// entry is an HTTP 500 with an empty body. The parsing of
/// the map lives with the thumbnail payload code
/// (core/parsing/thumbnail.dart); this file owns the
/// per-title cache and the overlay that follows the drag.
///
/// The stock controls expose no drag callback, so the
/// overlay observes pointer events through a translucent
/// listener — the chapter ticks' arrangement (plan 112) —
/// and locates the bar from the same theme values the
/// controls lay it out with. It never takes a gesture:
/// the drag underneath proceeds exactly as before, and
/// the card is decoration that may lag or be absent.
/// Live viewing gets no overlay at all (there is no
/// recording to take frames from).
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/core.dart';
import 'player_chapter_policy.dart';
import 'format.dart';

/// Where one title's seek-preview frames come from: the
/// position map (fetched once per title) and one frame by
/// entry index. Both answer empty / null on any failure —
/// a missing preview must never disturb playback.
class SeekThumbnailSource {
  const SeekThumbnailSource({required this.loadMap, required this.loadEntry});

  /// The title's thumbnail entry positions, in recording
  /// time (see parseThumbnailMap).
  final Future<List<Duration>> Function() loadMap;

  /// The decoded image bytes of entry [entry], or null.
  final Future<Uint8List?> Function(int entry) loadEntry;
}

/// One title's preview state: the map, fetched once, and a
/// bounded cache of decoded frames.
///
/// Entry fetches run one at a time with the newest request
/// winning: a fast scrub crosses an entry every few
/// pixels, and queueing every crossed entry would keep
/// the unit busy long after the thumb moved on. A request
/// superseded while waiting answers null; the overlay
/// also drops answers whose entry is no longer the one
/// under the thumb, so a late frame never replaces a
/// newer position's card.
class SeekPreviewController {
  SeekPreviewController(this._source, [this._diag = const DiagLog.none()]);

  final SeekThumbnailSource _source;
  final DiagLog _diag;

  /// Decoded frames kept per title. One BMP is about
  /// 260 KB, so the cap bounds the cache near 6 MB while
  /// still covering a back-and-forth scrub over several
  /// minutes of programme.
  static const int cacheCap = 24;

  Future<List<Duration>>? _mapFuture;
  List<Duration>? _positions;
  bool _mapFailed = false;

  /// Entry index to image bytes, insertion-ordered; a hit
  /// re-inserts so eviction drops the least recently used.
  final Map<int, Uint8List> _cache = {};

  int? _fetchingEntry;
  int? _pendingEntry;
  Completer<Uint8List?>? _pendingCompleter;

  /// The entry positions once the map has landed, else
  /// null. Synchronous so a drag can pick its entry
  /// without waiting on a future it already resolved.
  List<Duration>? get positions => _positions;

  /// Fetches the map if it has not landed yet. A failure
  /// is remembered only until the next call, so a
  /// transient error at the open does not disable the
  /// preview for the whole viewing; a success is fetched
  /// exactly once per title.
  Future<List<Duration>> ensureMap() {
    final landed = _positions;
    if (landed != null) return Future.value(landed);
    if (_mapFailed) {
      _mapFailed = false;
      _mapFuture = null;
    }
    return _mapFuture ??= _loadMap();
  }

  Future<List<Duration>> _loadMap() async {
    final watch = Stopwatch()..start();
    try {
      final positions = await _source.loadMap();
      _positions = positions;
      _diag(
        DiagCategory.seekPreview,
        'seek preview: map loaded, ${positions.length} entries'
        '${positions.isEmpty ? '' : ', last at ${positions.last.inSeconds}s'}'
        ' in ${watch.elapsedMilliseconds}ms (plan 220)',
      );
      return positions;
    } catch (e) {
      _mapFailed = true;
      _diag(
        DiagCategory.seekPreview,
        'seek preview: map load failed: $e (plan 220)',
      );
      return const [];
    }
  }

  /// The entry nearest [target], or null while the map is
  /// still in flight (or empty).
  int? entryFor(Duration target) {
    final positions = _positions;
    if (positions == null || positions.isEmpty) return null;
    return thumbnailEntryForPosition(positions, target);
  }

  /// The cached frame for [entry], or null. A hit counts
  /// as use for the eviction order.
  Uint8List? cachedEntry(int entry) {
    final bytes = _cache.remove(entry);
    if (bytes == null) return null;
    _cache[entry] = bytes;
    return bytes;
  }

  /// The frame for [entry]: from the cache when present,
  /// else fetched (one at a time, newest request wins —
  /// see the class comment). Null on any failure.
  Future<Uint8List?> entryImage(int entry) {
    final cached = cachedEntry(entry);
    if (cached != null) return Future.value(cached);
    if (_fetchingEntry == entry) {
      // Already in flight; join it through the pending
      // slot so the caller still gets the frame.
      if (_pendingEntry == entry && _pendingCompleter != null) {
        return _pendingCompleter!.future;
      }
      final completer = Completer<Uint8List?>();
      _pendingEntry = entry;
      _pendingCompleter = completer;
      return completer.future;
    }
    if (_fetchingEntry != null) {
      // Supersede whatever was waiting: only the newest
      // position's frame is worth fetching next.
      _pendingCompleter?.complete(null);
      final completer = Completer<Uint8List?>();
      _pendingEntry = entry;
      _pendingCompleter = completer;
      return completer.future;
    }
    return _fetch(entry);
  }

  Future<Uint8List?> _fetch(int entry) async {
    _fetchingEntry = entry;
    final watch = Stopwatch()..start();
    Uint8List? bytes;
    try {
      bytes = await _source.loadEntry(entry);
    } catch (e) {
      _diag(
        DiagCategory.seekPreview,
        'seek preview: entry $entry fetch failed: $e (plan 220)',
      );
    }
    _fetchingEntry = null;
    if (bytes != null) {
      _cache[entry] = bytes;
      while (_cache.length > cacheCap) {
        _cache.remove(_cache.keys.first);
      }
      _diag(
        DiagCategory.seekPreview,
        'seek preview: entry $entry fetched, ${bytes.length} bytes'
        ' in ${watch.elapsedMilliseconds}ms (plan 220)',
      );
    } else {
      _diag(
        DiagCategory.seekPreview,
        'seek preview: entry $entry unavailable'
        ' in ${watch.elapsedMilliseconds}ms (plan 220)',
      );
    }
    // The waiting request, if any, goes next — unless it
    // asked for the entry that just landed.
    final pending = _pendingEntry;
    final completer = _pendingCompleter;
    _pendingEntry = null;
    _pendingCompleter = null;
    if (pending != null && completer != null && !completer.isCompleted) {
      if (pending == entry) {
        completer.complete(bytes);
      } else {
        unawaited(_fetch(pending).then(completer.complete));
      }
    }
    return bytes;
  }
}

/// The preview card: the frame (16:9 — the unit's
/// 360x240 grid holds squeezed widescreen, plan 99) over
/// the drag position's time. A null [image] shows the
/// time alone on the same plate, so the card does not
/// change size when the frame lands.
class SeekPreviewCard extends StatelessWidget {
  const SeekPreviewCard({
    super.key,
    required this.image,
    required this.position,
  });

  final Uint8List? image;
  final Duration position;

  static const double width = 160;
  static const double imageHeight = width * 9 / 16;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('seek-preview-card'),
      width: width,
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: width,
            height: imageHeight,
            child: image == null
                ? const ColoredBox(color: Colors.black54)
                : Image.memory(image!, fit: BoxFit.fill, gaplessPlayback: true),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              formatPlaybackPosition(position),
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the card's left edge sits for a thumb at [thumbX]
/// inside an area [areaWidth] wide: centred on the thumb,
/// kept inside the area with a small margin.
double seekPreviewCardLeft({
  required double thumbX,
  required double areaWidth,
  double cardWidth = SeekPreviewCard.width,
}) {
  final maxLeft = math.max(8.0, areaWidth - cardWidth - 8);
  return (thumbX - cardWidth / 2).clamp(8.0, maxLeft).toDouble();
}

/// The drag position a pointer at [x] on a bar spanning
/// [left]..[right] names, for a recording [duration] long.
/// Null when the bar has no extent or the duration is not
/// known yet.
Duration? seekPreviewTarget({
  required double x,
  required double left,
  required double right,
  required Duration duration,
}) {
  if (right <= left || duration <= Duration.zero) return null;
  final fraction = ((x - left) / (right - left)).clamp(0.0, 1.0).toDouble();
  return Duration(milliseconds: (duration.inMilliseconds * fraction).round());
}

/// The preview overlay for the stock (media_kit) controls:
/// watches pointer events translucently, and while a
/// pointer that came down on the seek bar is held, shows
/// the card above the thumb. See the library comment for
/// why this is an overlay rather than a controls slot.
class SeekPreviewOverlay extends StatefulWidget {
  const SeekPreviewOverlay({
    super.key,
    required this.player,
    required this.controller,
    required this.seekable,
  });

  final Player player;
  final SeekPreviewController controller;

  /// The screen's seekable signal: no preview while the
  /// stream cannot seek (the bar itself is inert then).
  final ValueNotifier<bool> seekable;

  @override
  State<SeekPreviewOverlay> createState() => _SeekPreviewOverlayState();
}

class _SeekPreviewOverlayState extends State<SeekPreviewOverlay> {
  StreamSubscription<Duration>? _durationSubscription;
  Duration _duration = Duration.zero;

  /// The pointer currently dragging the bar, if any, and
  /// where it names. Only the first pointer to land on
  /// the bar owns the preview.
  int? _pointer;
  bool _mapRetried = false;
  Duration? _target;
  double _thumbX = 0;
  int? _shownEntry;
  Uint8List? _image;

  @override
  void initState() {
    super.initState();
    _duration = widget.player.state.duration;
    _durationSubscription = widget.player.stream.duration.listen((duration) {
      if (mounted && duration != _duration) {
        setState(() => _duration = duration);
      }
    });
    // The map is small and the first drag should not wait
    // for it; fetch it beside the open (plan 220).
    unawaited(widget.controller.ensureMap());
  }

  @override
  void didUpdateWidget(SeekPreviewOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      // The title changed under the player (next episode,
      // playlist, chase follow): the old title's frames
      // must not show for the new one.
      _endDrag();
      unawaited(widget.controller.ensureMap());
    }
  }

  @override
  void dispose() {
    _durationSubscription?.cancel();
    super.dispose();
  }

  void _endDrag() {
    _pointer = null;
    _mapRetried = false;
    _target = null;
    _shownEntry = null;
    _image = null;
  }

  /// Follows the drag to [target]: the time updates at
  /// once, the frame follows when it lands (the previous
  /// frame stays up meanwhile, so the card never blinks
  /// empty mid-scrub).
  void _follow(Duration target) {
    setState(() => _target = target);
    final controller = widget.controller;
    final entry = controller.entryFor(target);
    if (entry == null) {
      // No entry to show: the map is still in flight, or
      // it landed empty, or its fetch failed. Time only;
      // one retry per drag heals a failed open-time fetch
      // without turning a persistently empty map into a
      // request loop.
      if (controller.positions == null && !_mapRetried) {
        _mapRetried = true;
        unawaited(
          controller.ensureMap().then((_) {
            if (mounted && _pointer != null) _follow(_target ?? target);
          }),
        );
      }
      return;
    }
    if (entry == _shownEntry) return;
    _shownEntry = entry;
    final cached = controller.cachedEntry(entry);
    if (cached != null) {
      setState(() => _image = cached);
      return;
    }
    unawaited(
      controller.entryImage(entry).then((bytes) {
        if (!mounted || bytes == null) return;
        // A newer position has taken over the card.
        if (_shownEntry != entry || _pointer == null) return;
        setState(() => _image = bytes);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final fullscreen = isFullscreen(context);
    final themePadding = fullscreen
        ? MediaQuery.of(context).padding
        : EdgeInsets.zero;
    ({double left, double right, double centerY})? lineFor(Size area) {
      if (platform == TargetPlatform.android ||
          platform == TargetPlatform.iOS) {
        final themeWidget = MaterialVideoControlsTheme.maybeOf(context);
        final data = fullscreen
            ? (themeWidget?.fullscreen ??
                  kDefaultMaterialVideoControlsThemeDataFullscreen)
            : (themeWidget?.normal ?? kDefaultMaterialVideoControlsThemeData);
        return materialChapterSeekBarLine(
          areaWidth: area.width,
          areaHeight: area.height,
          columnPadding: data.padding ?? themePadding,
          seekBarMargin: data.seekBarMargin,
          seekBarHeight: data.seekBarHeight,
        );
      }
      if (platform == TargetPlatform.macOS ||
          platform == TargetPlatform.windows ||
          platform == TargetPlatform.linux) {
        final themeWidget = MaterialDesktopVideoControlsTheme.maybeOf(context);
        final data = fullscreen
            ? (themeWidget?.fullscreen ??
                  kDefaultMaterialDesktopVideoControlsThemeDataFullscreen)
            : (themeWidget?.normal ??
                  kDefaultMaterialDesktopVideoControlsThemeData);
        return desktopChapterSeekBarLine(
          areaWidth: area.width,
          areaHeight: area.height,
          columnPadding: data.padding ?? themePadding,
          seekBarMargin: data.seekBarMargin,
          seekBarContainerHeight: data.seekBarContainerHeight,
          buttonBarExtent:
              data.buttonBarHeight +
              data.bottomButtonBarMargin.top +
              data.bottomButtonBarMargin.bottom,
          seekBarTranslate: data.bottomButtonBar.isNotEmpty
              ? desktopSeekBarTranslateWithButtonBar
              : 0,
        );
      }
      return null;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final area = Size(constraints.maxWidth, constraints.maxHeight);
        final line = lineFor(area);
        if (line == null) return const SizedBox.expand();
        // The bar's touch band: the container the controls
        // give it is 48 tall around the line (the screen's
        // seekBarTouchHeight), so a press within half of
        // that of the line counts as landing on the bar.
        const touchHalfHeight = 24.0;
        bool onBar(Offset local) =>
            (local.dy - line.centerY).abs() <= touchHalfHeight &&
            local.dx >= line.left - touchHalfHeight &&
            local.dx <= line.right + touchHalfHeight;
        Duration? targetAt(Offset local) => seekPreviewTarget(
          x: local.dx,
          left: line.left,
          right: line.right,
          duration: _duration,
        );
        final target = _target;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (_pointer != null || !widget.seekable.value) return;
            if (!onBar(event.localPosition)) return;
            final named = targetAt(event.localPosition);
            if (named == null) return;
            _pointer = event.pointer;
            _thumbX = event.localPosition.dx.clamp(line.left, line.right);
            _follow(named);
          },
          onPointerMove: (event) {
            if (event.pointer != _pointer) return;
            final named = targetAt(event.localPosition);
            if (named == null) return;
            _thumbX = event.localPosition.dx.clamp(line.left, line.right);
            _follow(named);
          },
          onPointerUp: (event) {
            if (event.pointer != _pointer) return;
            setState(_endDrag);
          },
          onPointerCancel: (event) {
            if (event.pointer != _pointer) return;
            setState(_endDrag);
          },
          child: IgnorePointer(
            child: target == null
                ? const SizedBox.expand()
                : Stack(
                    children: [
                      Positioned(
                        left: seekPreviewCardLeft(
                          thumbX: _thumbX,
                          areaWidth: area.width,
                        ),
                        bottom: area.height - line.centerY + 28,
                        child: SeekPreviewCard(image: _image, position: target),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

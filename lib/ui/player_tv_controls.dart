/// Player controls for the TV variant (plan 147).
///
/// The stock media_kit Material controls — what
/// AdaptiveVideoControls selects on Android — show and hide
/// from pointer events only: their visibility toggles in a
/// pointer-down listener, they hold no key handling at all
/// (the keyboard shortcuts live in the desktop controls
/// only), and the seek bar and button bars exist in the
/// tree only while the controls are mounted as visible. A
/// remote control produces nothing but key events, so on a
/// TV the transport UI never appears and focus can never
/// reach it — the Fire TV field report behind this plan:
/// no seek bar, no ±10 s skip buttons, no fullscreen
/// button, and §140's adb key events could not raise the
/// bar either, for the same reason.
///
/// The TV variant therefore builds its own controls here,
/// remote-first:
///
///  * While hidden, a hardware key handler (the same shape
///    as the player screen's zap handler) watches for
///    remote keys and brings the controls up; what each key
///    means is player_tv_controls_policy's decision.
///  * The bar that comes up is a focus scope of ordinary
///    buttons: the play/pause button takes focus first
///    (the primary action, as dialogs do on TV — plan 134),
///    the D-pad walks the row, and the seek bar, when
///    focused, seeks with left / right. A parking focus
///    node holds focus while the controls are hidden, so
///    focus never wanders onto the app bar behind them.
///  * The controls hide again after [tvControlsHideDelay]
///    with no key press, or at once on the back key; the
///    hide returns focus to the parking node. A system back
///    that arrives as a pop instead of a key event is
///    caught by the [PopScope] guard and hides the
///    controls first, the way TV players treat back.
///  * Media keys (play / pause / fast-forward / rewind)
///    act directly, with the controls coming up alongside.
///  * The subtitle toggle joins the bar's right end when
///    the stream carries a caption track. Its standard-
///    variant home is an app-bar action, but the parking
///    node and the bar's focus scope deliberately keep the
///    remote off the app bar — so on TV the app-bar button
///    can never be reached, and the toggle has to live
///    inside the bar (the Google TV Streamer field report
///    behind this). Plan 222 carried the same reasoning
///    through every remaining app-bar action — playback
///    speed, audio track, the Jikkyo toggle and its
///    adjustment, the mini guide, the live catch-up
///    toggle and channel movement — each joining the bar
///    under the same condition that shows it in the app
///    bar, and staying out entirely when the condition
///    does not hold.
///
/// The standard variant never builds this widget: it keeps
/// the stock adaptive controls exactly as before.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'player_seek_policy.dart';
import 'player_speed_policy.dart';
import 'player_track_policy.dart';
import 'player_tv_controls_policy.dart';

/// The video controls the TV variant shows over the video:
/// a bottom transport bar raised and driven by the remote
/// (see the library comment). Everything playback-shaped is
/// handed in as streams and callbacks by the player screen,
/// so the widget itself holds only presentation state —
/// visibility, the hide timer, and the latest stream
/// values it displays.
class TvVideoControls extends StatefulWidget {
  const TvVideoControls({
    super.key,
    required this.playingStream,
    required this.positionStream,
    required this.durationStream,
    required this.initialPlaying,
    required this.initialPosition,
    required this.initialDuration,
    required this.seekable,
    required this.live,
    required this.chapters,
    required this.onTogglePlayPause,
    required this.onPlay,
    required this.onPause,
    required this.onSkip,
    required this.onChapterSeek,
    required this.onSeek,
    required this.onToggleFullscreen,
    required this.isFullscreen,
    this.subtitlesOn = false,
    this.onToggleSubtitles,
    this.onZapPrevious,
    this.onZapNext,
    this.playbackRate,
    this.onSelectPlaybackRate,
    this.audioTrackCount = 0,
    this.selectedAudioIndex = 0,
    this.onSelectAudioTrack,
    this.jikkyoOn = false,
    this.onToggleJikkyo,
    this.onOpenJikkyoSettings,
    this.onToggleMiniGuide,
    this.catchUpLabel,
    this.catchUpOn = false,
    this.onToggleCatchUp,
    this.suspended = false,
  });

  /// The player's playing / position / duration streams,
  /// with the matching state values at build time (the
  /// streams report changes, not a starting value).
  final Stream<bool> playingStream;
  final Stream<Duration> positionStream;
  final Stream<Duration> durationStream;
  final bool initialPlaying;
  final Duration initialPosition;
  final Duration initialDuration;

  /// The seekable signal the skip buttons and the seek bar
  /// follow, exactly as the stock rows' buttons do: while
  /// it is false they stay disabled.
  final ValueListenable<bool> seekable;

  /// Live viewing: no seek bar, no skip or chapter buttons,
  /// and the up / down keys stay with channel zapping while
  /// the controls are hidden (see the policy).
  final bool live;

  /// The recording's chapter points: the chapter buttons
  /// join the row and the seek bar draws a tick per point.
  /// Empty keeps both out.
  final List<Duration> chapters;

  /// Play/pause toggle for the centre button and the
  /// play/pause media key.
  final VoidCallback onTogglePlayPause;

  /// The play and pause media keys.
  final VoidCallback onPlay;
  final VoidCallback onPause;

  /// A ±10 s skip (the buttons and the fast-forward /
  /// rewind media keys), by offset from the position.
  final void Function(Duration offset) onSkip;

  /// A chapter skip, forward or back.
  final void Function(bool forward) onChapterSeek;

  /// An absolute seek (the seek bar's left / right steps,
  /// already clamped by player_seek_policy).
  final void Function(Duration target) onSeek;

  /// The fullscreen button.
  final VoidCallback onToggleFullscreen;

  /// Whether the video is currently fullscreen, read at
  /// build time for the fullscreen button's icon.
  final bool Function() isFullscreen;

  /// The caption toggle's current state, for its icon.
  final bool subtitlesOn;

  /// The subtitle toggle, or null while the stream carries
  /// no caption track — the button then stays out of the
  /// row entirely, as the app-bar button does in the
  /// standard variant.
  final VoidCallback? onToggleSubtitles;

  /// Channel movement for live viewing, or null when the
  /// viewing offers none. The standard variant puts the
  /// previous / next channel in the app-bar title's sides
  /// and on the up / down keys; the keys keep working
  /// while the bar is hidden, and the buttons give the
  /// same move a place inside the bar (plan 222).
  final VoidCallback? onZapPrevious;
  final VoidCallback? onZapNext;

  /// The playback speed in effect and its selector, or
  /// null while the speed control is not offered (live
  /// and chase viewing — the app bar's own condition).
  final double? playbackRate;
  final void Function(double rate)? onSelectPlaybackRate;

  /// The audio tracks on offer: the switcher joins the
  /// bar only while [canSwitchAudio] holds for the count,
  /// as in the app bar.
  final int audioTrackCount;
  final int selectedAudioIndex;
  final void Function(int index)? onSelectAudioTrack;

  /// The Jikkyo overlay's toggle and adjustment, or null
  /// while the viewing cannot offer the overlay. The
  /// adjustment rides on a running overlay, so its
  /// callback is null while the overlay is off — the app
  /// bar's arrangement.
  final bool jikkyoOn;
  final VoidCallback? onToggleJikkyo;
  final VoidCallback? onOpenJikkyoSettings;

  /// The mini guide strip's toggle, or null while the
  /// viewing offers no mini guide.
  final VoidCallback? onToggleMiniGuide;

  /// The live catch-up toggle's label (the lag, and the
  /// catch-up rate while one runs), or null while the
  /// toggle is not offered — the app bar shows it only
  /// once the viewer is behind the live edge.
  final String? catchUpLabel;
  final bool catchUpOn;
  final VoidCallback? onToggleCatchUp;

  /// Another surface over the picture (the mini guide
  /// strip) owns the remote for now: the bar stays down,
  /// its key handler passes every key, and the parking
  /// node does not hold focus, so traversal belongs to
  /// that surface. Clearing it brings the bar back up
  /// with focus on play/pause, where the remote left it.
  final bool suspended;

  @override
  State<TvVideoControls> createState() => _TvVideoControlsState();
}

class _TvVideoControlsState extends State<TvVideoControls> {
  bool _visible = false;
  Timer? _hideTimer;
  late bool _playing = widget.initialPlaying;
  late Duration _position = widget.initialPosition;
  late Duration _duration = widget.initialDuration;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Where focus rests while the controls are hidden: an
  /// inert node that only holds the place, skipped by
  /// traversal, so the D-pad cannot wander from it onto
  /// the app bar behind the video.
  final FocusNode _parkingFocusNode = FocusNode(
    debugLabel: 'TvControlsParking',
    skipTraversal: true,
  );

  /// The play/pause button's node: showing the controls
  /// asks it for focus, putting the remote on the primary
  /// action (plan 134's dialog rule, applied to the bar).
  final FocusNode _playFocusNode = FocusNode(debugLabel: 'TvControlsPlay');

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _subscriptions.add(
      widget.playingStream.listen((playing) {
        if (mounted && playing != _playing) {
          setState(() => _playing = playing);
        }
      }),
    );
    _subscriptions.add(
      widget.positionStream.listen((position) {
        if (mounted) setState(() => _position = position);
      }),
    );
    _subscriptions.add(
      widget.durationStream.listen((duration) {
        if (mounted) setState(() => _duration = duration);
      }),
    );
  }

  @override
  void didUpdateWidget(TvVideoControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.suspended && !oldWidget.suspended) {
      // The surface taking the remote (the mini guide
      // strip) asks for focus itself; the bar only has
      // to get out of the way and stop claiming keys.
      _hideTimer?.cancel();
      if (_visible) setState(() => _visible = false);
    } else if (!widget.suspended && oldWidget.suspended) {
      _show();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _hideTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _parkingFocusNode.dispose();
    _playFocusNode.dispose();
    super.dispose();
  }

  /// The remote's keys while this screen is the current
  /// route. The decision is the policy's; this handler
  /// only carries it out and reports whether the key was
  /// claimed (see tvRemoteKeyActionClaims).
  bool _onKeyEvent(KeyEvent event) {
    if (widget.suspended) return false;
    if (event is! KeyDownEvent) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final action = tvRemoteKeyAction(
      controlsVisible: _visible,
      live: widget.live,
      key: event.logicalKey,
    );
    switch (action) {
      case TvRemoteKeyAction.showControls:
        _show();
      case TvRemoteKeyAction.hideControls:
        _hide();
      case TvRemoteKeyAction.togglePlayPause:
        widget.onTogglePlayPause();
        _showOrPoke();
      case TvRemoteKeyAction.play:
        widget.onPlay();
        _showOrPoke();
      case TvRemoteKeyAction.pause:
        widget.onPause();
        _showOrPoke();
      case TvRemoteKeyAction.skipForward:
        widget.onSkip(skipSeekStep);
        _showOrPoke();
      case TvRemoteKeyAction.skipBackward:
        widget.onSkip(-skipSeekStep);
        _showOrPoke();
      case TvRemoteKeyAction.poke:
        _restartHideTimer();
      case TvRemoteKeyAction.pass:
        break;
    }
    return tvRemoteKeyActionClaims(action);
  }

  /// Brings the controls up and puts the remote on the
  /// play/pause button once the bar has mounted.
  void _show() {
    _restartHideTimer();
    if (_visible) return;
    setState(() => _visible = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visible) _playFocusNode.requestFocus();
    });
  }

  /// A media key acted while the controls were up or down:
  /// up stays up with a fresh timer, down comes up.
  void _showOrPoke() {
    if (_visible) {
      _restartHideTimer();
    } else {
      _show();
    }
  }

  /// Puts the controls away and returns focus to the
  /// parking node once the bar has unmounted.
  void _hide() {
    _hideTimer?.cancel();
    if (!_visible) return;
    setState(() => _visible = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_visible) _parkingFocusNode.requestFocus();
    });
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(tvControlsHideDelay, () {
      if (!mounted) return;
      // A menu or dialog the bar opened sits over this
      // route: hiding now would unmount the bar under it
      // and drop the focus the menu returns to. Wait
      // another round instead; the timer settles the bar
      // once the route on top is gone (plan 222).
      if (!(ModalRoute.of(context)?.isCurrent ?? false)) {
        _restartHideTimer();
        return;
      }
      _hide();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.suspended || !_visible,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _hide();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The parking place for focus while the controls
          // are hidden (see _parkingFocusNode). It draws
          // nothing and takes no pointer input; the remote
          // reaches the controls through the key handler.
          Focus(
            focusNode: _parkingFocusNode,
            autofocus: true,
            canRequestFocus: !widget.suspended,
            child: const SizedBox.expand(),
          ),
          if (_visible)
            Positioned(left: 0, right: 0, bottom: 0, child: _buildBar()),
        ],
      ),
    );
  }

  /// The transport bar: the seek row over the button row,
  /// on a scrim that fades into the video. A focus scope
  /// keeps D-pad traversal inside the bar while it is up.
  Widget _buildBar() {
    return FocusScope(
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Colors.black87, Colors.transparent],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 36, 32, 20),
          child: ValueListenableBuilder<bool>(
            valueListenable: widget.seekable,
            builder: (context, seekable, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!widget.live) _buildSeekRow(seekable),
                _buildButtonRow(seekable),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Position, the seek bar, and the duration. The bar is
  /// focusable only while the stream is seekable and its
  /// length is known; otherwise it still draws the
  /// position, like the disabled skip buttons draw theirs.
  Widget _buildSeekRow(bool seekable) {
    const textStyle = TextStyle(color: Colors.white, fontSize: 14);
    return Row(
      children: [
        Text(_clock(_position), style: textStyle),
        const SizedBox(width: 12),
        Expanded(
          child: _TvSeekBar(
            position: _position,
            duration: _duration,
            enabled: seekable && _duration > Duration.zero,
            chapters: widget.chapters,
            onSeek: widget.onSeek,
          ),
        ),
        const SizedBox(width: 12),
        Text(_clock(_duration), style: textStyle),
      ],
    );
  }

  /// The button row: chapter and ±10 s skips flanking
  /// play/pause for recordings (the stock Material row's
  /// arrangement), channel movement flanking it for live,
  /// and at the right end the app-bar actions that apply
  /// to this viewing (plan 222: catch-up, speed, audio,
  /// subtitles, Jikkyo and its adjustment, the mini
  /// guide) ahead of the fullscreen button. Skips follow
  /// the seekable signal, disabled and dimmed while the
  /// stream is not seekable.
  Widget _buildButtonRow(bool seekable) {
    return Row(
      children: [
        if (!widget.live && widget.chapters.isNotEmpty)
          IconButton(
            tooltip: '前のチャプター',
            iconSize: 36,
            color: Colors.white,
            onPressed: seekable ? () => widget.onChapterSeek(false) : null,
            icon: const Icon(Icons.fast_rewind),
          ),
        if (!widget.live)
          IconButton(
            tooltip: '10秒戻し',
            iconSize: 36,
            color: Colors.white,
            onPressed: seekable ? () => widget.onSkip(-skipSeekStep) : null,
            icon: const Icon(Icons.replay_10),
          ),
        if (widget.live && widget.onZapPrevious != null)
          IconButton(
            tooltip: '前のチャンネル',
            iconSize: 36,
            color: Colors.white,
            onPressed: widget.onZapPrevious,
            icon: const Icon(Icons.skip_previous),
          ),
        IconButton(
          focusNode: _playFocusNode,
          tooltip: _playing ? '一時停止' : '再生',
          iconSize: 40,
          color: Colors.white,
          onPressed: widget.onTogglePlayPause,
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
        ),
        if (widget.live && widget.onZapNext != null)
          IconButton(
            tooltip: '次のチャンネル',
            iconSize: 36,
            color: Colors.white,
            onPressed: widget.onZapNext,
            icon: const Icon(Icons.skip_next),
          ),
        if (!widget.live)
          IconButton(
            tooltip: '10秒スキップ',
            iconSize: 36,
            color: Colors.white,
            onPressed: seekable ? () => widget.onSkip(skipSeekStep) : null,
            icon: const Icon(Icons.forward_10),
          ),
        if (!widget.live && widget.chapters.isNotEmpty)
          IconButton(
            tooltip: '次のチャプター',
            iconSize: 36,
            color: Colors.white,
            onPressed: seekable ? () => widget.onChapterSeek(true) : null,
            icon: const Icon(Icons.fast_forward),
          ),
        const Spacer(),
        if (widget.catchUpLabel != null && widget.onToggleCatchUp != null)
          TextButton.icon(
            onPressed: widget.onToggleCatchUp,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            icon: Icon(widget.catchUpOn ? Icons.fast_forward : Icons.schedule),
            label: Text(widget.catchUpLabel!),
          ),
        if (widget.playbackRate != null && widget.onSelectPlaybackRate != null)
          PopupMenuButton<double>(
            tooltip: '再生速度',
            initialValue: widget.playbackRate,
            onSelected: widget.onSelectPlaybackRate,
            itemBuilder: (context) => [
              for (final rate in playbackSpeeds)
                CheckedPopupMenuItem<double>(
                  value: rate,
                  checked: rate == widget.playbackRate,
                  child: Text(playbackSpeedLabel(rate)),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.speed, color: Colors.white, size: 32),
                  if (widget.playbackRate != 1.0) ...[
                    const SizedBox(width: 4),
                    Text(
                      playbackSpeedLabel(widget.playbackRate!),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (canSwitchAudio(widget.audioTrackCount) &&
            widget.onSelectAudioTrack != null)
          PopupMenuButton<int>(
            tooltip: '音声',
            icon: const Icon(Icons.audiotrack, color: Colors.white, size: 32),
            initialValue: widget.selectedAudioIndex,
            onSelected: widget.onSelectAudioTrack,
            itemBuilder: (context) => [
              for (var i = 0; i < widget.audioTrackCount; i++)
                CheckedPopupMenuItem<int>(
                  value: i,
                  checked: i == widget.selectedAudioIndex,
                  child: Text(audioTrackLabel(i)),
                ),
            ],
          ),
        if (widget.onToggleSubtitles != null)
          IconButton(
            tooltip: '字幕',
            iconSize: 32,
            color: Colors.white,
            onPressed: widget.onToggleSubtitles,
            icon: Icon(
              widget.subtitlesOn
                  ? Icons.closed_caption
                  : Icons.closed_caption_off,
            ),
          ),
        if (widget.onToggleJikkyo != null)
          IconButton(
            tooltip: 'ニコニコ実況',
            iconSize: 32,
            color: Colors.white,
            onPressed: widget.onToggleJikkyo,
            icon: Icon(widget.jikkyoOn ? Icons.forum : Icons.forum_outlined),
          ),
        if (widget.onOpenJikkyoSettings != null)
          IconButton(
            tooltip: '実況調整',
            iconSize: 32,
            color: Colors.white,
            onPressed: widget.onOpenJikkyoSettings,
            icon: const Icon(Icons.tune),
          ),
        if (widget.onToggleMiniGuide != null)
          IconButton(
            tooltip: 'ミニ番組表',
            iconSize: 32,
            color: Colors.white,
            onPressed: widget.onToggleMiniGuide,
            icon: const Icon(Icons.view_list),
          ),
        IconButton(
          tooltip: widget.isFullscreen() ? '全画面を終了' : '全画面',
          iconSize: 32,
          color: Colors.white,
          onPressed: widget.onToggleFullscreen,
          icon: Icon(
            widget.isFullscreen() ? Icons.fullscreen_exit : Icons.fullscreen,
          ),
        ),
      ],
    );
  }
}

/// The TV seek bar: a progress line with a thumb and one
/// tick per chapter point, drawn over the same dimensions
/// the stock bar uses (a 48 px tall target, a 4 px line, a
/// 16 px thumb — see the player screen's seek bar
/// dimensions). Pointer input is not its way: while it
/// holds focus, left / right seek by the skip step from
/// the current position (holding the key repeats, so a
/// hold scrubs), and focus shows as a thicker line in the
/// theme's primary colour with a larger thumb.
class _TvSeekBar extends StatefulWidget {
  const _TvSeekBar({
    required this.position,
    required this.duration,
    required this.enabled,
    required this.chapters,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;

  /// Focusable and key-driven only while true (the stream
  /// is seekable and its length is known).
  final bool enabled;

  /// Chapter points, drawn as ticks at their fractions.
  final List<Duration> chapters;

  /// An absolute seek to an already-clamped target.
  final void Function(Duration target) onSeek;

  @override
  State<_TvSeekBar> createState() => _TvSeekBarState();
}

class _TvSeekBarState extends State<_TvSeekBar> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'TvSeekBar');
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted && _focusNode.hasFocus != _focused) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _step(-skipSeekStep);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _step(skipSeekStep);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _step(Duration offset) {
    widget.onSeek(
      skipSeekTarget(
        position: widget.position,
        offset: offset,
        duration: widget.duration,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fraction = widget.duration > Duration.zero
        ? (widget.position.inMicroseconds / widget.duration.inMicroseconds)
              .clamp(0.0, 1.0)
        : 0.0;
    final lineHeight = _focused ? 6.0 : 4.0;
    final thumbSize = _focused ? 20.0 : 16.0;
    final activeColor = _focused
        ? Theme.of(context).colorScheme.primary
        : Colors.white;
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: widget.enabled,
      skipTraversal: !widget.enabled,
      onKeyEvent: _onKeyEvent,
      child: SizedBox(
        height: 48,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: (48 - lineHeight) / 2,
                  child: Container(
                    height: lineHeight,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(lineHeight / 2),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: (48 - lineHeight) / 2,
                  child: Container(
                    width: width * fraction,
                    height: lineHeight,
                    decoration: BoxDecoration(
                      color: activeColor,
                      borderRadius: BorderRadius.circular(lineHeight / 2),
                    ),
                  ),
                ),
                if (widget.duration > Duration.zero)
                  for (final chapter in widget.chapters)
                    Positioned(
                      left:
                          width *
                              (chapter.inMicroseconds /
                                  widget.duration.inMicroseconds) -
                          1,
                      top: (48 - 12) / 2,
                      child: Container(
                        width: 2,
                        height: 12,
                        color: Colors.white70,
                      ),
                    ),
                Positioned(
                  left: (width * fraction - thumbSize / 2).clamp(
                    0.0,
                    width - thumbSize,
                  ),
                  top: (48 - thumbSize) / 2,
                  child: Container(
                    width: thumbSize,
                    height: thumbSize,
                    decoration: BoxDecoration(
                      color: activeColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A position or duration as `m:ss`, or `h:mm:ss` past an
/// hour — the shape the stock controls' position indicator
/// uses.
String _clock(Duration value) {
  final total = value.isNegative ? Duration.zero : value;
  final hours = total.inHours;
  final minutes = total.inMinutes.remainder(60);
  final seconds = total.inSeconds.remainder(60);
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$ss';
  }
  return '$minutes:$ss';
}

/// Playback speed policy (plan 86, plan 85 item 7): the rates
/// the player screen offers for recorded playback, and how
/// they are labelled.
///
/// The official torne mobile offers fast playback with audio
/// at 1.5–2x (plan 85.4, sourced); this app had no speed
/// control at all. mpv changes speed through its rate setting
/// (media_kit's setRate) and pitch-corrects the audio, so no
/// stream-side work is needed: the proxy serves the same
/// bytes and the demuxer simply consumes them faster.
///
/// The offered rates are 1.0 / 1.25 / 1.5 / 2.0: 1.5 and 2.0
/// cover the official range, 1.25 is the small step viewers
/// use for speech-heavy programmes, and 1.0 is the way back.
/// Rates above 2.0 trade away the audio's intelligibility
/// and are not offered.
///
/// Live viewing gets no manual speed control: with nothing
/// banked, a rate above 1.0 only makes mpv chase the live
/// edge and stall against the proxy. The manual control is
/// a recorded-playback feature, like the official one.
/// What live gained instead (plan 175) is an automatic
/// catch-up: while the viewer pauses, the proxy banks the
/// stream, and that bank is a reservoir after all — the
/// player drains it at the stepped rates of
/// player_live_timeshift_policy, without a menu.
library;

/// The playback rates the player screen offers, ascending.
/// Always contains 1.0 (normal speed).
const List<double> playbackSpeeds = [1.0, 1.25, 1.5, 2.0];

/// Whether the speed control is offered at all: recorded
/// playback only. A live stream cannot be fast-forwarded
/// (see the library comment). Chase playback is excluded for
/// the same reason (fork import): the stream is the recording
/// as it is being written, with no reservoir ahead of the
/// write head to catch up from.
bool canChangePlaybackSpeed({required bool live, bool chase = false}) =>
    !live && !chase;

/// The user-facing label for [rate]: '1倍', '1.25倍',
/// '1.5倍', '2倍'. Trailing zeros are dropped so the menu
/// reads the way a viewer expects.
String playbackSpeedLabel(double rate) {
  var text = rate.toStringAsFixed(2);
  if (text.contains('.')) {
    text = text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }
  return '$text倍';
}

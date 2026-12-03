/// Pure decisions for the Niconico Jikkyo overlay in the
/// player (plan 176): how the live comment delay is composed,
/// and the wording of the player's Jikkyo status line. Kept
/// out of the player screen so both are testable without a
/// player.
library;

import '../core/jikkyo/jikkyo_channel_mapper.dart';

/// The total delay live comments are held back by, in
/// seconds: the viewer's own live-delay setting plus the
/// playback buffer in force for the viewing.
///
/// The picture a live viewing shows already lags the
/// broadcast edge — the DTCP proxy and mpv pipeline cost a
/// few seconds (what the delay setting answers), and the
/// viewer's playback buffer choice (plan 126) banks content
/// ahead of the play position, which for a live stream is
/// the same amount of lag behind the edge. Comments are
/// keyed to the broadcast clock, so they are held back by
/// the sum, or they would run ahead of the picture they
/// belong to. The standard buffer value (0) adds nothing.
int jikkyoLiveDelaySeconds({
  required int baseDelaySeconds,
  required int playbackBufferSeconds,
}) {
  final buffer = playbackBufferSeconds < 0 ? 0 : playbackBufferSeconds;
  return baseDelaySeconds + buffer;
}

String _offsetSuffix(int offsetSeconds) => offsetSeconds == 0
    ? ''
    : ' / 補正 ${offsetSeconds > 0 ? '+$offsetSeconds' : '$offsetSeconds'}秒';

String _matchChannelLabel(JikkyoChannelMatch match) =>
    match.channelDef?.displayLabel ?? match.jkId ?? '';

/// The status line's text when the match itself is the
/// whole story (no channel, or the channel is disabled).
/// Null when a channel matched and the caller should go on
/// to the live / recorded wording.
String? jikkyoUnmatchedStatusText(JikkyoChannelMatch match) {
  if (match.isDisabled) {
    return '実況: このチャンネルは無効 (「実況調整」から変更できます)';
  }
  if (!match.hasChannel) {
    return '実況: 対応チャンネルが未割当です (「実況調整」から選べます)';
  }
  return null;
}

/// The live status line: which Jikkyo channel the comments
/// come from, the programme NX-Jikkyo names for it when that
/// has arrived, and the connection state otherwise.
String jikkyoLiveStatusText({
  required JikkyoChannelMatch match,
  required bool connected,
  required String? jikkyoProgramTitle,
  required int offsetSeconds,
}) {
  final unmatched = jikkyoUnmatchedStatusText(match);
  if (unmatched != null) return unmatched;
  final label = _matchChannelLabel(match);
  final suffix = _offsetSuffix(offsetSeconds);
  if (jikkyoProgramTitle != null && jikkyoProgramTitle.isNotEmpty) {
    return '実況: $label「$jikkyoProgramTitle」$suffix';
  }
  return connected ? '実況: $label (接続中)$suffix' : '実況: $label (接続待ち…)$suffix';
}

/// The recorded status line: the channel, and whether the
/// Kakolog archive for the recording's window has landed.
String jikkyoRecordedStatusText({
  required JikkyoChannelMatch match,
  required bool loadedAny,
  required int totalCommentCount,
  required int offsetSeconds,
}) {
  final unmatched = jikkyoUnmatchedStatusText(match);
  if (unmatched != null) return unmatched;
  final label = _matchChannelLabel(match);
  final suffix = _offsetSuffix(offsetSeconds);
  return loadedAny
      ? '実況: $label (過去ログ $totalCommentCount件)$suffix'
      : '実況: $label (過去ログ取得中…)$suffix';
}

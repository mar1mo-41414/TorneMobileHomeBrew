/// The viewer's reserved-programme display style for the
/// programme guide: how the tile of an event that already
/// has a recording reservation is marked (adopted from
/// nullpon19's fork, where the choice is between a red fill
/// and a red frame with a dot; the frame-only form this app
/// has used since plan 120 stays available and remains the
/// default, so an install that never touches the setting
/// looks exactly as before).
///
/// The styles:
///
///  * [EpgReservedStyle.frame]: the red frame of plan 120,
///    painted over the tile's edge; the genre tint inside
///    stays fully visible.
///  * [EpgReservedStyle.fill]: the whole tile is painted
///    in the reserved red and its text turns white. The
///    strongest marking of the three — the genre tint is
///    given up while the style is in force.
///  * [EpgReservedStyle.frameDot]: the red frame plus a
///    red dot at the tile's top-right corner, for viewers
///    who want the frame's restraint with a second cue.
///
/// The stored form is the value's [name]; nothing stored —
/// and any name this build does not know — reads as
/// [EpgReservedStyle.frame].
library;

/// How a reserved event's tile is marked in the programme
/// guide (see the library comment). The stored form is the
/// value's [name].
enum EpgReservedStyle {
  frame,
  fill,
  frameDot;

  /// The short label the settings screen shows for this
  /// style.
  String get shortLabel => switch (this) {
    EpgReservedStyle.frame => '赤枠',
    EpgReservedStyle.fill => '赤塗り',
    EpgReservedStyle.frameDot => '赤枠 + ドット',
  };

  /// What this style looks like, in viewer terms: the
  /// settings screen's explanation and the picker dialog's
  /// per-style subtitle.
  String get description => switch (this) {
    EpgReservedStyle.frame => 'タイルの縁を赤い枠で囲みます。ジャンルの色はそのまま残ります。',
    EpgReservedStyle.fill => 'タイル全体を赤く塗り、文字を白にします。一番目立つ表示です。',
    EpgReservedStyle.frameDot => '赤い枠に加えて、タイルの右上に赤いドットを表示します。',
  };
}

/// Parses the stored form of the setting (the style's
/// name, as written by the settings notifier). Null, and
/// any name this build does not know — a newer build's
/// style, or corruption — read as [EpgReservedStyle.frame],
/// the marking the guide has always had.
EpgReservedStyle parseEpgReservedStyle(String? raw) {
  for (final style in EpgReservedStyle.values) {
    if (style.name == raw) return style;
  }
  return EpgReservedStyle.frame;
}

/// The programme guide's display style (plan 225): the
/// honke-style (本家風) grid adopted from nullpon19's fork
/// v1.5.0-mod.17, re-implemented as drawing parameters of
/// the one guide grid this app has always had — not as a
/// second grid implementation. The fork's concrete values
/// (chrome height, black channel tabs, rainbow time
/// rulers, minute boxes, the three tinted genres, the
/// reserved fill by time band) live here so the screen
/// only switches parameters.
///
/// The style is mobile-only: on desktop and on the TV
/// edition the guide always renders the classic style,
/// whatever is stored. The stored form is the value's
/// [name]; nothing stored — and any name this build does
/// not know — reads as [EpgGuideStyle.honke], the new
/// default on mobile.
library;

import 'package:material_ui/material_ui.dart';

/// Which face the programme guide wears (see the library
/// comment). The stored form is the value's [name].
enum EpgGuideStyle {
  honke,
  classic;

  /// The short label the settings screen shows.
  String get shortLabel => switch (this) {
    EpgGuideStyle.honke => '本家風',
    EpgGuideStyle.classic => '従来',
  };

  /// What this style looks like, in viewer terms.
  String get description => switch (this) {
    EpgGuideStyle.honke =>
      '本家 torne 風の番組表です。黒い局タブ、虹色の時刻軸、'
          '3列の高密度表示で、予約済みは時間帯の色で塗ります。'
          'スマホ・タブレットでのみ有効です。',
    EpgGuideStyle.classic => 'これまでの番組表です。ジャンルごとの色分けと、予約済みの印の表示スタイル選択が使えます。',
  };
}

/// Parses the stored form of the setting. Null, and any
/// name this build does not know, read as
/// [EpgGuideStyle.honke] — the mobile default.
EpgGuideStyle parseEpgGuideStyle(String? raw) {
  for (final style in EpgGuideStyle.values) {
    if (style.name == raw) return style;
  }
  return EpgGuideStyle.honke;
}

/// Whether the honke style actually renders: chosen, on a
/// mobile platform (iOS / Android), and not the TV
/// edition. Desktop and TV keep the classic grid
/// regardless of the stored choice.
bool epgHonkeEffective({
  required EpgGuideStyle style,
  required bool isMobilePlatform,
  required bool isTv,
}) => style == EpgGuideStyle.honke && isMobilePlatform && !isTv;

/// Font families bundled for the honke guide only
/// (assets/fonts/, licences alongside): LogoTypeGothic
/// (ロゴたいぷゴシック) for titles, station names and the
/// minute digits; KosugiMaru (小杉丸ゴシック) for the
/// description excerpt and the chrome's date.
const String epgHonkeTitleFont = 'LogoTypeGothic';
const String epgHonkeBodyFont = 'KosugiMaru';

/// The honke chrome's height: one 36dp row holding the
/// now button, the date and band dropdowns, search and
/// refresh.
const double epgHonkeChromeHeight = 36;

/// Where the honke chrome's controls sit, as fractions
/// of the chrome's width (plan 227): the now button on
/// the left, the date at the screen's centre, the band
/// right of centre, and search / refresh at the right
/// edge. Fractions, not fixed offsets, so the layout
/// keeps its proportions in landscape too.
const double epgHonkeChromeNowFraction = 0.16;
const double epgHonkeChromeDateFraction = 0.5;
const double epgHonkeChromeBandFraction = 0.72;

/// The honke channel header's height: the 24dp black tab.
const double epgHonkeChannelHeaderHeight = 24;

/// Each honke time ruler's width (left and right).
const double epgHonkeRulerWidth = 16;

/// The honke chrome's pale grey gradient and its gold
/// bottom edge.
const List<Color> epgHonkeChromeGradient = [
  Color(0xFFF7F7F8),
  Color(0xFFE7E8EB),
];
const Color epgHonkeGold = Color(0xFFB5A66C);

/// The channel tab's glossy black gradient, top to
/// bottom; subchannels wear the grey one.
const List<Color> epgHonkeTabGradient = [
  Color(0xFF63656B),
  Color(0xFF494B50),
  Color(0xFF35373C),
  Color(0xFF25272B),
];
const List<Color> epgHonkeSubTabGradient = [
  Color(0xFFC8CACF),
  Color(0xFF83868F),
];

/// The rainbow time ruler: one colour per three-hour
/// band, 0-2 / 3-5 / ... / 21-23.
const List<Color> epgHonkeRulerColors = [
  Color(0xFF368014),
  Color(0xFF4D9898),
  Color(0xFF32C8EA),
  Color(0xFF68E62E),
  Color(0xFFEE9734),
  Color(0xFFE66030),
  Color(0xFF5040DC),
  Color(0xFF941090),
];

/// The minute box's high-contrast colour per three-hour
/// band (same banding as the ruler).
const List<Color> epgHonkeMinuteBoxColors = [
  Color(0xFF1F7508),
  Color(0xFF1B7D86),
  Color(0xFF0098DA),
  Color(0xFF3BA308),
  Color(0xFFE86A00),
  Color(0xFFF42A04),
  Color(0xFF4A24BA),
  Color(0xFF8E0072),
];

/// The minute box of an ended event.
const Color epgHonkeMinuteBoxEnded = Color(0xFFC2C4C8);

/// The cell's bottom edge.
const Color epgHonkeCellEdge = Color(0xFFD7D9DF);

/// An ended event's sunk background and text.
const Color epgHonkeEndedBackground = Color(0xFFF3F3F5);
const Color epgHonkeEndedText = Color(0xFFA6A8AE);

/// The attribute badge's orange square outline.
const Color epgHonkeBadgeOrange = Color(0xFFED8F27);

/// The three-hour band index (0-7) of a JST [hour].
int epgHonkeBandIndex(int hour) => (hour % 24) ~/ 3;

/// The ruler / reserved-fill colour of the three-hour
/// band [hour] (JST) belongs to.
Color epgHonkeBandColor(int hour) =>
    epgHonkeRulerColors[epgHonkeBandIndex(hour)];

/// The minute box colour for an event starting at JST
/// [hour]; ended events sink to grey.
Color epgHonkeMinuteBoxColor(int hour, {required bool ended}) => ended
    ? epgHonkeMinuteBoxEnded
    : epgHonkeMinuteBoxColors[epgHonkeBandIndex(hour)];

/// The honke cell's pale gradient for the three tinted
/// genres — drama (3) sky, movie (6) green, anime (7)
/// pink — or null for every other genre (white ground).
List<Color>? epgHonkeGenreGradient(int? genreLevel1) => switch (genreLevel1) {
  3 => const [Color(0xFF9FE8F7), Color(0xFFC6F2FC)],
  6 => const [Color(0xFFA1F5C0), Color(0xFFC6FCD9)],
  7 => const [Color(0xFFFFC5E5), Color(0xFFFFDCF0)],
  _ => null,
};

/// The description excerpt a honke cell shows under its
/// title: the short-event text first, the programme
/// description when there is none. Null when neither
/// carries text.
String? epgHonkeExcerpt({String? shortText, String? description}) {
  for (final text in [shortText, description]) {
    final trimmed = text?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
  }
  return null;
}

/// How a honke cell's height splits between title lines
/// and description lines. The title takes the lines it
/// needs ([titleLinesNeeded], measured by the caller),
/// capped so at least the title's first line always
/// shows; the description takes what remains. A cell too
/// short for one title line plus anything still shows
/// one clipped title line and no description.
({int titleLines, int descriptionLines}) epgHonkeCellTextPlan({
  required double height,
  required double titleLineHeightPx,
  required double descriptionLineHeightPx,
  required int titleLinesNeeded,
  required bool hasExcerpt,
}) {
  if (titleLineHeightPx <= 0) {
    return (titleLines: 1, descriptionLines: 0);
  }
  final fitTitle = (height / titleLineHeightPx).floor();
  if (fitTitle < 1) return (titleLines: 1, descriptionLines: 0);
  final titleLines = titleLinesNeeded.clamp(1, fitTitle);
  if (!hasExcerpt || descriptionLineHeightPx <= 0) {
    return (titleLines: titleLines, descriptionLines: 0);
  }
  final rest = height - titleLines * titleLineHeightPx;
  final descriptionLines = (rest / descriptionLineHeightPx).floor();
  return (
    titleLines: titleLines,
    descriptionLines: descriptionLines < 0 ? 0 : descriptionLines,
  );
}

/// Pinch zoom of the programme guide grid (adopted from
/// nullpon19's fork): the geometry the grid renders at a
/// zoom scale, and the scroll anchoring that keeps the
/// pinched point still while the scale changes.
///
/// The zoom scales the grid's two units — the channel
/// column's width and the pixels per broadcast minute —
/// and the text sizes that sit on them, each clamped so
/// the grid stays legible at both ends. The drag (free
/// pan) is untouched by the zoom: it drives the same two
/// scroll positions at any scale, through the same
/// recogniser (see _GuideGridScroll in epg_screen.dart).
library;

/// The zoom scale's range: below 0.65 the columns crowd
/// past legibility, above 1.65 a single column outgrows
/// phone viewports.
const double epgMinZoomScale = 0.65;
const double epgMaxZoomScale = 1.65;

/// The grid's base geometry at zoom scale 1.0 — the sizes
/// the guide has always rendered at.
const double epgBasePxPerMinute = 2.4;
const double epgBaseChannelWidth = 172;

/// The honke style's base density (plan 225, adopted
/// from nullpon19's fork mod.17): one hour is 64dp and
/// three channel columns fill the grid viewport. The
/// pinch zoom scales from these bases exactly as it
/// scales the classic ones; no optical (FittedBox)
/// shrinking is involved.
const double epgHonkePxPerMinute = 64 / 60;
const double epgHonkeColumns = 3;

/// The grid's geometry at one zoom scale.
class EpgZoomMetrics {
  const EpgZoomMetrics({
    required this.pxPerMinute,
    required this.channelWidth,
    required this.timeFontSize,
    required this.titleFontSize,
    required this.headerFontSize,
    required this.titleLineHeightPx,
    required this.descriptionFontSize,
    required this.minuteBoxSize,
  });

  /// Vertical scale: pixels per broadcast minute.
  final double pxPerMinute;

  /// Horizontal scale: one channel column's width.
  final double channelWidth;

  /// The time ruler's and the tile time line's font size.
  final double timeFontSize;

  /// The tile title's font size.
  final double titleFontSize;

  /// The channel header's font size.
  final double headerFontSize;

  /// One title line's height at [titleFontSize]: the
  /// tile's line budget is computed from it.
  final double titleLineHeightPx;

  /// The honke cell's description excerpt font size
  /// (unused by the classic tile).
  final double descriptionFontSize;

  /// The honke cell's minute box edge (unused by the
  /// classic tile).
  final double minuteBoxSize;
}

/// The metrics for [zoomScale] (clamped to the zoom
/// range): both units scale linearly, the column width
/// and the font sizes are clamped to stay usable.
EpgZoomMetrics computeEpgZoomMetrics(
  double zoomScale, {
  bool honke = false,
  double gridViewportWidth = 0,
}) {
  final zoom = zoomScale.clamp(epgMinZoomScale, epgMaxZoomScale);
  if (honke) {
    // Three columns fill the grid viewport at scale 1.0;
    // without a measured viewport (the zoom anchor before
    // first layout) a phone-like width stands in, and the
    // anchor's old/new pair uses the same stand-in, so
    // the ratio it computes stays right.
    final baseColumn = gridViewportWidth > 0
        ? gridViewportWidth / epgHonkeColumns
        : 120.0;
    final titleFontSize = (9.7 * zoom).clamp(8, 16).toDouble();
    return EpgZoomMetrics(
      pxPerMinute: epgHonkePxPerMinute * zoom,
      channelWidth: (baseColumn * zoom).clamp(64, 340).toDouble(),
      timeFontSize: (10 * zoom).clamp(8, 15).toDouble(),
      titleFontSize: titleFontSize,
      headerFontSize: (9.5 * zoom).clamp(8, 14).toDouble(),
      titleLineHeightPx: titleFontSize * 1.25,
      descriptionFontSize: (8.1 * zoom).clamp(7, 13).toDouble(),
      minuteBoxSize: (12 * zoom).clamp(10, 18).toDouble(),
    );
  }
  final titleFontSize = (12 * zoom).clamp(9.5, 16.5).toDouble();
  return EpgZoomMetrics(
    pxPerMinute: epgBasePxPerMinute * zoom,
    channelWidth: (epgBaseChannelWidth * zoom).clamp(96, 340).toDouble(),
    timeFontSize: (11 * zoom).clamp(9, 15).toDouble(),
    titleFontSize: titleFontSize,
    headerFontSize: (12 * zoom).clamp(9.5, 15).toDouble(),
    titleLineHeightPx: titleFontSize * 1.42,
    descriptionFontSize: (titleFontSize * 0.85).clamp(7, 14).toDouble(),
    minuteBoxSize: 12,
  );
}

/// The scroll offset after a zoom change that keeps the
/// content point under [focalCoord] (a viewport
/// coordinate along one axis) at the same viewport place:
/// the content coordinate of the focal point under the
/// old unit size is re-expressed under the new one, and
/// the result is clamped to the scrollable range. [unit]
/// is the axis's pixels-per-content-unit at each scale
/// (the column width horizontally, pxPerMinute
/// vertically).
double computeZoomAnchoredOffset({
  required double currentOffset,
  required double focalCoord,
  double? focalCoordAtStart,
  required double oldUnit,
  required double newUnit,
  required double maxScrollExtent,
}) {
  if (oldUnit <= 0 || newUnit <= 0) return currentOffset;
  final startFocal = focalCoordAtStart ?? focalCoord;
  final target = (currentOffset + startFocal) * newUnit / oldUnit - focalCoord;
  return target.clamp(0, maxScrollExtent).toDouble();
}

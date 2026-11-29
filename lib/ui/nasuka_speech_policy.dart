/// Nasuka's speech suffix (plan 166): the ending carried by
/// every line the Home assistant speaks. The fork this was
/// ported from hard-coded the ending; here it is a viewer
/// setting, substituted into the line templates in
/// home_assistant_overlay.dart.
///
/// The setting is free text: whatever the viewer enters is
/// used verbatim as the ending. An empty (or whitespace-only)
/// value is not a way to silence the endings — it falls back
/// to the default, so a line never ends mid-phrase.
library;

/// The default speech suffix: the fork's original ending.
const String nasukaDefaultSpeechSuffix = 'でゲス';

/// Normalizes a stored / entered suffix: surrounding
/// whitespace is dropped, and an empty result falls back to
/// [nasukaDefaultSpeechSuffix].
String normalizeNasukaSpeechSuffix(String? raw) {
  final trimmed = (raw ?? '').trim();
  return trimmed.isEmpty ? nasukaDefaultSpeechSuffix : trimmed;
}

/// Reads a stored suffix value (null when never set).
String parseNasukaSpeechSuffix(String? stored) =>
    normalizeNasukaSpeechSuffix(stored);

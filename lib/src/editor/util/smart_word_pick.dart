import 'dart:ui' show TextRange;

/// PREVON PATCH 25: which word a double tap / hold means.
///
/// The text engine's word boundary answers "the run of characters around this
/// spot", which is a poor answer for a finger: a tap that lands in a gap
/// between two words (or on a comma, or a long run of spaces) selected just the
/// blank, so the person saw a sliver of highlight and had to try again. A
/// finger is wide: the blank next to a word means that word.
///
/// [raw] is the engine's boundary for the tapped spot; the result is the word
/// the person meant, or [raw] when it already is one.
TextRange smartWordRange(String text, int offset, TextRange raw) {
  if (text.isEmpty) return raw;
  final at = offset.clamp(0, text.length);
  final range = raw.isValid && !raw.isCollapsed ? raw : null;
  if (range != null && _holdsWordChar(text, range)) return range;

  // The tap fell on a blank or on punctuation: take the nearest word.
  final left = _wordEndingBefore(text, at);
  final right = _wordStartingAfter(text, at);
  if (left == null && right == null) return raw;
  if (left == null) return right!;
  if (right == null) return left;
  // Nearer wins; a tie goes to the word before (what you just typed or read).
  final toLeft = at - left.end;
  final toRight = right.start - at;
  return toRight < toLeft ? right : left;
}

bool _isWordChar(int unit) {
  // Letters, digits, underscore, and anything outside ASCII that is not
  // space or punctuation (covers every other script and the object
  // placeholder of an inline picture or mention).
  if (unit >= 0x30 && unit <= 0x39) return true; // 0-9
  if (unit >= 0x41 && unit <= 0x5A) return true; // A-Z
  if (unit >= 0x61 && unit <= 0x7A) return true; // a-z
  if (unit == 0x5F) return true; // _
  if (unit < 0x80) return false;
  // Non-ASCII spaces and common typographic punctuation are not word chars.
  if (unit == 0xA0 || unit == 0x2007 || unit == 0x202F || unit == 0x3000) {
    return false;
  }
  if (unit >= 0x2000 && unit <= 0x206F) return unit == 0x2060;
  if (unit >= 0x3001 && unit <= 0x303F) {
    return unit >= 0x3005 && unit <= 0x3007; // CJK punctuation, but 々 〆 〇 are letters
  }
  return !_isPunctuation(unit);
}

/// Punctuation outside ASCII that people type all the time: Latin-1 (¿ ¡ « » §), Hebrew and Arabic marks, and the full-width forms
/// Chinese, Japanese and Korean keyboards produce (，？！：；（）). Treating those as letters made a tap on a comma select the comma.
bool _isPunctuation(int u) =>
    u == 0xA1 ||
    u == 0xA7 ||
    u == 0xA9 || // ©
    u == 0xAB ||
    u == 0xB0 || // °
    u == 0xB6 ||
    u == 0xB7 ||
    u == 0xBB ||
    u == 0xBF ||
    u == 0xD7 || // ×
    u == 0xF7 || // ÷
    u == 0x5BE ||
    u == 0x5C3 ||
    u == 0x5F3 ||
    u == 0x5F4 ||
    u == 0x60C ||
    u == 0x61B ||
    u == 0x61F ||
    u == 0x6D4 ||
    (u >= 0xFF01 && u <= 0xFF0F) ||
    (u >= 0xFF1A && u <= 0xFF20) ||
    (u >= 0xFF3B && u <= 0xFF40 && u != 0xFF3F) ||
    (u >= 0xFF5B && u <= 0xFF65);

bool _holdsWordChar(String text, TextRange r) {
  for (var i = r.start; i < r.end && i < text.length; i++) {
    if (_isWordChar(text.codeUnitAt(i))) return true;
  }
  return false;
}

/// The word that ends at or before [at] (skipping blanks and punctuation).
TextRange? _wordEndingBefore(String text, int at) {
  var end = at;
  while (end > 0 && !_isWordChar(text.codeUnitAt(end - 1))) {
    end--;
  }
  if (end == 0) return null;
  var start = end;
  while (start > 0 && _isWordChar(text.codeUnitAt(start - 1))) {
    start--;
  }
  return TextRange(start: start, end: end);
}

/// The word that starts at or after [at] (skipping blanks and punctuation).
TextRange? _wordStartingAfter(String text, int at) {
  var start = at;
  while (start < text.length && !_isWordChar(text.codeUnitAt(start))) {
    start++;
  }
  if (start >= text.length) return null;
  var end = start;
  while (end < text.length && _isWordChar(text.codeUnitAt(end))) {
    end++;
  }
  return TextRange(start: start, end: end);
}

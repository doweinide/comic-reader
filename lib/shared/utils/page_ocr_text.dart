import 'opencc_t2s_data.dart';

final _space = RegExp(r'\s+');
const _eastAsian =
    r'[\u3000-\u30ff\u3400-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]';
final _asianSpace = RegExp('(?<=$_eastAsian) (?=$_eastAsian)', unicode: true);

/// Joins OCR lines in East Asian scripts while preserving Latin word boundaries
/// and the original script for result excerpts.
String pageOcrDisplayText(String text) => text
    .replaceAll('\u0000', '')
    .replaceAll(_space, ' ')
    .trim()
    .replaceAll(_asianSpace, '');

String normalizePageOcrText(String text) => _simplify(pageOcrDisplayText(text));

/// A context-independent key for substring searches. In a phrase like 乾坤
/// the natural simplified form keeps 乾, while isolated 乾 converts to 干.
/// Store the natural result separately so excerpts retain their spelling.
String pageOcrSearchKey(
  String simplifiedText, {
  bool preservePunctuationWidth = false,
}) {
  final result = StringBuffer();
  for (final rune in simplifiedText.runes) {
    final folded = switch (rune) {
      0x8457 => 0x7740, // 著 / 着
      0x77ad => 0x4e86, // 瞭 / 了
      0x59b3 => 0x4f60, // 妳 / 你
      0xff01 || 0xff1f when !preservePunctuationWidth => rune - 0xfee0, // ！？
      _ => _characters[rune] ?? rune,
    };
    result.writeCharCode(folded);
  }
  return result.toString();
}

RegExp pageOcrMatchPattern(String normalizedQuery) => RegExp(
  RegExp.escape(pageOcrSearchKey(normalizedQuery)),
  caseSensitive: false,
  unicode: true,
);

Map<int, int> _characterMap(String pairs) {
  final result = <int, int>{};
  final runes = pairs.runes.iterator;
  while (runes.moveNext()) {
    final traditional = runes.current;
    runes.moveNext();
    result[traditional] = runes.current;
  }
  return result;
}

final _characters = _characterMap(openCcTraditionalPairs);
final _compatibility = _characterMap(openCcCompatibilityPairs);
final _compatibilityPattern = RegExp(
  r'[\uf900-\ufaff\u{2f800}-\u{2fa1f}]',
  unicode: true,
);

// Apply the Taiwan 著 rule after t2s so both 顯著 and 显著 are protected.
// Include common publication credits alongside the dictionary exceptions.
final _taiwanZhe = RegExp('$openCcTaiwanZheExceptions|原著|专著|编著|译著|论著|所著|遗著|著');

/// A longer phrase takes priority over both a shorter prefix and a character
/// mapping (e.g. 乾坤 retains 乾, while 乾杯 becomes 干杯).
final _phrasesByInitial = () {
  final groups = <int, List<(String, String)>>{};
  for (final line in openCcTraditionalPhrases.trim().split('\n')) {
    final pair = line.split(' ');
    (groups[pair.first.runes.first] ??= []).add((pair.first, pair.last));
  }
  for (final phrases in groups.values) {
    phrases.sort((a, b) => b.$1.length.compareTo(a.$1.length));
  }
  return groups;
}();

String _simplify(String text) {
  if (text.isEmpty) return text;
  final input = text.replaceAllMapped(_compatibilityPattern, (match) {
    final glyph = match.group(0)!;
    final standard = _compatibility[glyph.runes.first];
    return standard == null ? glyph : String.fromCharCode(standard);
  });
  final result = StringBuffer();
  final runes = input.runes.iterator;
  while (runes.moveNext()) {
    final phrases = _phrasesByInitial[runes.current];
    if (phrases != null) {
      final index = runes.rawIndex;
      final match = phrases
          .where((p) => input.startsWith(p.$1, index))
          .firstOrNull;
      if (match != null) {
        result.write(match.$2);
        runes.reset(index + match.$1.length);
        continue;
      }
    }
    result.writeCharCode(_characters[runes.current] ?? runes.current);
  }
  final simplified = result.toString();
  if (!simplified.contains('著')) return simplified;
  return simplified.replaceAllMapped(_taiwanZhe, (match) {
    final word = match.group(0)!;
    return word == '著' ? '着' : word;
  });
}

({int start, int end})? findPageOcrMatch(
  String displayText,
  RegExp normalizedPattern, {
  String? simplifiedText,
}) => findPageOcrMatches(
  displayText,
  normalizedPattern,
  simplifiedText: simplifiedText,
).firstOrNull;

/// Maps folded search matches back to UTF-16 ranges of the displayed glyphs.
/// [simplifiedText] can be supplied for already whitespace-cleaned excerpts.
Iterable<({int start, int end})> findPageOcrMatches(
  String displayText,
  RegExp normalizedPattern, {
  String? simplifiedText,
}) sync* {
  final cleaned = simplifiedText == null
      ? pageOcrDisplayText(displayText)
      : displayText;
  final key = pageOcrSearchKey(simplifiedText ?? _simplify(cleaned));
  final matches = normalizedPattern
      .allMatches(key)
      .where((match) => match.start != match.end);
  if (key == displayText) {
    for (final match in matches) {
      yield (start: match.start, end: match.end);
    }
    return;
  }

  final ranges = matches.iterator;
  if (!ranges.moveNext()) return;
  final original = displayText.runes.iterator;
  final cleanedRunes = cleaned == displayText ? null : cleaned.runes.iterator;
  final folded = key.runes.iterator;
  var start = 0;
  while (folded.moveNext() && original.moveNext()) {
    if (cleanedRunes != null) {
      if (!cleanedRunes.moveNext()) return;
      final expected = cleanedRunes.current;
      // Raw hover text retains OCR line breaks. Skip the characters that
      // whitespace cleanup removed before OpenCC's one-to-one conversion.
      while (original.current != expected &&
          !(expected == 0x20 &&
              _space.hasMatch(String.fromCharCode(original.current)))) {
        if (!original.moveNext()) return;
      }
    }
    final match = ranges.current;
    if (folded.rawIndex == match.start) start = original.rawIndex;
    if (folded.rawIndex + folded.currentSize == match.end) {
      yield (start: start, end: original.rawIndex + original.currentSize);
      if (!ranges.moveNext()) return;
    }
  }
}

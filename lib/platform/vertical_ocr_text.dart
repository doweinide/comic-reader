import 'dart:math' as math;
import 'dart:ui';

/// Coordinates are fractions of the upright page, measured from its top left.
class OcrPageLine {
  const OcrPageLine(this.text, this.bounds);

  final String text;
  final Rect? bounds;
}

/// One successfully recognized column, with ink rectangles in the source page.
class VerticalOcrReading {
  const VerticalOcrReading(this.text, this.glyphs);

  final String text;
  final List<Rect> glyphs;
}

/// Keeps the native order outside corrected bubbles. Within a bubble the
/// caller supplies columns in reading order, including repeated dialogue.
String mergeVerticalOcrText(
  List<OcrPageLine> originals,
  List<List<VerticalOcrReading>> groups,
) {
  final removed = <int>{};
  final replacements = <({int slot, String text})>[];
  for (final group in groups) {
    final columns = group.where(
      (c) => c.glyphs.isNotEmpty && c.text.isNotEmpty,
    );
    final glyphs = [for (final column in columns) ...column.glyphs];
    if (glyphs.isEmpty) continue;

    final bubble = glyphs.reduce((a, b) => a.expandToInclude(b));
    final coveredLines = <OcrPageLine>[];
    int? firstReplaced;
    int? firstFollowing;
    for (var i = 0; i < originals.length; i++) {
      final line = originals[i];
      final bounds = line.bounds;
      if (bounds == null || bounds.isEmpty) continue;
      if (firstFollowing == null && _followsBubble(bounds, bubble)) {
        firstFollowing = i;
      }
      if (bubble.overlaps(bounds) && _coversLine(glyphs, line, bounds)) {
        firstReplaced ??= i;
        removed.add(i);
        coveredLines.add(line);
      }
    }
    replacements.add((
      slot: firstReplaced ?? firstFollowing ?? originals.length,
      text: columns.map((c) => _columnText(c, coveredLines)).join('\n'),
    ));
  }

  // Engines sometimes enumerate the bubbles in reverse order. Preserve the
  // supplied bubble order even when their first native fragments arrive late.
  var slot = originals.length;
  final insertions = <int, List<String>>{};
  for (final replacement in replacements.reversed) {
    slot = math.min(slot, replacement.slot);
    (insertions[slot] ??= []).add(replacement.text);
  }
  return [
    for (var i = 0; i <= originals.length; i++) ...[
      ...?insertions[i]?.reversed,
      if (i < originals.length && !removed.contains(i)) originals[i].text,
    ],
  ].join('\n');
}

bool _followsBubble(Rect line, Rect bubble) =>
    line.top >= bubble.bottom ||
    (line.top >= bubble.top && line.right <= bubble.left);

final _eastAsianLetter = RegExp(
  r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]',
  unicode: true,
);

String _columnText(VerticalOcrReading reading, List<OcrPageLine> coveredLines) {
  final glyphs = reading.glyphs;
  if (_eastAsianLetter.allMatches(reading.text).length < glyphs.length) {
    // The second pass can miss a glyph the whole-page pass read correctly.
    // Trust a complete native transcription only at this exact column.
    for (final line in coveredLines) {
      final bounds = line.bounds!;
      if (bounds.contains(glyphs.first.center) &&
          bounds.contains(glyphs.last.center) &&
          _eastAsianLetter.allMatches(line.text).length == glyphs.length &&
          _coversLine(glyphs, line, bounds)) {
        return line.text;
      }
    }
  }
  return reading.text;
}

bool _coversLine(List<Rect> glyphs, OcrPageLine line, Rect bounds) {
  Rect? ink;
  final covered = <Rect>[];
  var totalWidth = 0.0;
  var totalHeight = 0.0;
  for (final glyph in glyphs) {
    final overlap = glyph.intersect(bounds);
    // A broken native line can stop midway through the next vertical glyph.
    // The area outside the matching ink is still checked on all four edges.
    if (overlap.width < 0.5 * math.min(glyph.width, bounds.width) ||
        overlap.height < 0.4 * math.min(glyph.height, bounds.height)) {
      continue;
    }
    ink = ink?.expandToInclude(glyph) ?? glyph;
    covered.add(glyph);
    totalWidth += glyph.width;
    totalHeight += glyph.height;
  }
  if (ink == null) return false;

  // Native line rectangles include some whitespace. Compare on each axis
  // using a fraction of a glyph, so padding also works on very tall pages.
  final width = totalWidth / covered.length;
  final height = totalHeight / covered.length;
  if (bounds.left < ink.left - .4 * width ||
      bounds.right > ink.right + .4 * width ||
      bounds.top < ink.top - .4 * height ||
      bounds.bottom > ink.bottom + .4 * height) {
    return false;
  }
  if (_eastAsianLetter.allMatches(line.text).length <= covered.length) {
    return true;
  }
  // OCR can split one upright glyph into several spurious characters. Keep
  // extra native text if there is room in its box for an uncorrected glyph.
  return !_hasGlyphSizedGap(covered, width, horizontal: true) &&
      !_hasGlyphSizedGap(covered, height, horizontal: false);
}

bool _hasGlyphSizedGap(
  List<Rect> boxes,
  double size, {
  required bool horizontal,
}) {
  double start(Rect box) => horizontal ? box.left : box.top;
  double end(Rect box) => horizontal ? box.right : box.bottom;
  boxes.sort((a, b) => start(a).compareTo(start(b)));
  var edge = end(boxes.first);
  for (final box in boxes.skip(1)) {
    if (start(box) - edge >= .9 * size) return true;
    edge = math.max(edge, end(box));
  }
  return false;
}

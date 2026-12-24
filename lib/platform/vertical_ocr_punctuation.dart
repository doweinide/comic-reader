import 'dart:math' as math;
import 'dart:typed_data';

import 'vertical_ocr_layout.dart';

/// Two upright exclamation marks typeset together in one vertical text cell.
/// Requires two separate ink columns, each with a long stem above a dot.
bool hasPairedExclamationMarks(
  Uint8List rgba,
  int width,
  int height,
  VerticalOcrBox box,
) {
  final w = box.width, h = box.height;
  if (w < 5 ||
      h < 8 ||
      h > 256 ||
      w < h * .25 ||
      w > h * 1.4 ||
      box.left < 0 ||
      box.top < 0 ||
      box.right > width ||
      box.bottom > height ||
      rgba.length != width * height * 4) {
    return false;
  }
  final ink = Uint8List(w * h);
  var darkest = 0;
  for (var y = 0; y < h; y++) {
    var i = ((box.top + y) * width + box.left) * 4;
    for (var x = 0; x < w; x++, i += 4) {
      final luma = (rgba[i] + 2 * rgba[i + 1] + rgba[i + 2]) ~/ 4;
      final value = (255 - luma) * rgba[i + 3] ~/ 255;
      ink[y * w + x] = value;
      darkest = math.max(darkest, value);
    }
  }
  if (darkest < 100) return false;
  // In small printed type the antialiased edge of the dot can touch the stem.
  for (final fraction in [.60, .73, .82]) {
    final threshold = (fraction * darkest).round();
    final projection = List.filled(w, false);
    for (var i = 0; i < ink.length; i++) {
      if (ink[i] >= threshold) projection[i % w] = true;
    }
    final bands = _runs(projection);
    if (bands.length != 2) continue;
    final left = bands.first, right = bands.last;
    if (math.min(left.size, right.size) <
            .6 * math.max(left.size, right.size) ||
        right.start - left.end > 2.6 * math.max(left.size, right.size)) {
      continue;
    }
    final a = _stemAndDot(ink, w, h, threshold, left);
    final b = _stemAndDot(ink, w, h, threshold, right);
    if (a == null || b == null) continue;
    final tolerance = math.max(1, h * .09);
    if ((a.stem.start - b.stem.start).abs() <= tolerance &&
        (a.stem.end - b.stem.end).abs() <= tolerance &&
        (a.dot.start - b.dot.start).abs() <= tolerance &&
        (a.dot.end - b.dot.end).abs() <= tolerance) {
      return true;
    }
  }
  return false;
}

typedef _Span = ({int start, int end});

extension on _Span {
  int get size => end - start;
}

List<_Span> _runs(List<bool> projection) {
  final result = <_Span>[];
  var start = -1;
  for (var i = 0; i <= projection.length; i++) {
    if (i < projection.length && projection[i]) {
      if (start < 0) start = i;
    } else if (start >= 0) {
      result.add((start: start, end: i));
      start = -1;
    }
  }
  return result;
}

({_Span stem, _Span dot})? _stemAndDot(
  Uint8List ink,
  int w,
  int h,
  int threshold,
  _Span band,
) {
  final rows = List.filled(h, false);
  final centers = List.filled(h, 0.0);
  for (var y = 0; y < h; y++) {
    var first = -1, last = -1;
    for (var x = band.start; x < band.end; x++) {
      if (ink[y * w + x] < threshold) continue;
      if (last >= 0 && x > last + 1) return null; // Hollow or branched stroke.
      if (first < 0) first = x;
      last = x;
    }
    if (first >= 0) {
      rows[y] = true;
      centers[y] = (first + last) / 2;
    }
  }
  final runs = _runs(rows);
  if (runs.length != 2) return null;
  final stem = runs.first, dot = runs.last;
  if (stem.size < h * .53 ||
      stem.size < 2.2 * band.size ||
      dot.size > h * .30 ||
      dot.size > band.size * 1.65 ||
      dot.size < band.size * .30 ||
      dot.start - stem.end > h * .27 ||
      dot.end - stem.start < h * .75) {
    return null;
  }
  final center = (band.start + band.end - 1) / 2;
  for (var y = stem.start; y < dot.end; y++) {
    if (rows[y] &&
        (centers[y] - center).abs() > math.max(.65, band.size * .24)) {
      return null;
    }
  }
  return (stem: stem, dot: dot);
}

final _ambiguousEnding = RegExp(r'[\s1１lI|!！]{1,4}$');
final _cjkBeforeMark = RegExp(
  r'[\u3041-\u30fa\u3400-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]$',
  unicode: true,
);
final _spaces = RegExp(r'\s+');

/// Only call after confirming the shape of the final cell. The preceding
/// transcription must account for the other cells, ending with CJK text.
String restorePairedExclamationMarks(String text, int glyphCount) {
  final value = text.trimRight();
  final suffix = _ambiguousEnding.firstMatch(value);
  final prefix = (suffix == null ? value : value.substring(0, suffix.start))
      .trimRight();
  final marks = suffix?.group(0)?.replaceAll(_spaces, '') ?? '';
  if (!_cjkBeforeMark.hasMatch(prefix) ||
      prefix.replaceAll(_spaces, '').runes.length != glyphCount - 1 ||
      marks.length > 2) {
    return text;
  }
  if (marks == '!!' || marks == '！！' || marks == '！!' || marks == '!！') {
    return prefix + marks;
  }
  return '$prefix!!';
}

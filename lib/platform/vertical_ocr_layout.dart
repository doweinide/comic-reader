import 'dart:math' as math;
import 'dart:typed_data';

/// Pixel bounds in the analysis image. Right and bottom are exclusive.
class VerticalOcrBox {
  const VerticalOcrBox(this.left, this.top, this.right, this.bottom);
  final int left, top, right, bottom;
  int get width => right - left;
  int get height => bottom - top;
  int get _centerX => (left + right) ~/ 2;

  VerticalOcrBox _union(VerticalOcrBox other) => VerticalOcrBox(
    math.min(left, other.left),
    math.min(top, other.top),
    math.max(right, other.right),
    math.max(bottom, other.bottom),
  );
}

typedef _Column = ({VerticalOcrBox box, List<VerticalOcrBox> glyphs});

/// Returns local groups in page order, columns right to left within a group,
/// and upright glyphs top to bottom within a column.
List<List<List<VerticalOcrBox>>> detectVerticalOcrColumns(
  Uint8List rgba,
  int width,
  int height,
) {
  if (width < 6 || height < 18 || rgba.length != width * height * 4) return [];
  final ink = _InkMap(rgba, width, height);
  final columns = <_Column>[];
  // At each scale a cell spans a few strokes. Bridging further along Y than X
  // connects consecutive glyphs without rotating their upright letterforms.
  for (final cell in [2, 4, 7, 11]) {
    for (final region in ink.columnRegions(cell)) {
      for (final glyphs in ink.readColumns(region)) {
        columns.add((box: _bounds(glyphs), glyphs: glyphs));
        if (columns.length > 1024) return [];
      }
    }
  }
  // Scales can rediscover the same column or just one of its radicals. Keep
  // the most complete crop, then discard overlapping alternatives.
  columns.sort((a, b) {
    final length = b.glyphs.length.compareTo(a.glyphs.length);
    return length != 0 ? length : b.box.width.compareTo(a.box.width);
  });
  final accepted = <_Column>[];
  for (final column in columns) {
    final box = column.box;
    if (accepted.any((other) {
      final existing = other.box;
      final overlapX =
          math.min(box.right, existing.right) -
          math.max(box.left, existing.left);
      final overlapY =
          math.min(box.bottom, existing.bottom) -
          math.max(box.top, existing.top);
      return overlapX >= math.min(box.width, existing.width) * .5 &&
          overlapY >= math.min(box.height, existing.height) * .5;
    })) {
      continue;
    }
    accepted.add(column);
    // A dense regular texture can mimic hundreds of columns. Keep the
    // normal recognition in this case and bound the grouping work.
    if (accepted.length > 256) return [];
  }
  return _groupColumns(accepted);
}

VerticalOcrBox _bounds(List<VerticalOcrBox> boxes) =>
    boxes.reduce((a, b) => a._union(b));

class _InkMap {
  _InkMap(Uint8List rgba, this.width, this.height)
    : stride = width + 1,
      sums = Uint32List((width + 1) * (height + 1)) {
    // Summed-area table lets layout sampling and glyph projections share one
    // pass over RGBA, including when several print sizes coexist on a page.
    var offset = 0;
    for (var y = 1; y <= height; y++) {
      var row = 0;
      var i = y * stride + 1;
      for (var x = 0; x < width; x++, i++, offset += 4) {
        final luma =
            (rgba[offset] + 2 * rgba[offset + 1] + rgba[offset + 2]) ~/ 4;
        if (rgba[offset + 3] * (255 - luma) > 255 * 85) row++;
        sums[i] = sums[i - stride] + row;
      }
    }
  }

  final int width, height, stride;
  final Uint32List sums;

  int count(int l, int t, int r, int b) =>
      sums[b * stride + r] -
      sums[t * stride + r] -
      sums[b * stride + l] +
      sums[t * stride + l];

  Iterable<VerticalOcrBox> columnRegions(int cell) sync* {
    final w = (width + cell - 1) ~/ cell, h = (height + cell - 1) ~/ cell;
    final pitch = w + 2;
    // Zero border avoids boundary branches during component traversal.
    final mask = Uint8List(pitch * (h + 2));
    for (var y = 1; y <= h; y++) {
      final top = (y - 1) * cell, bottom = math.min(top + cell, height);
      for (var x = 1; x <= w; x++) {
        final left = (x - 1) * cell, right = math.min(left + cell, width);
        if (count(left, top, right, bottom) * 12 >=
            (right - left) * (bottom - top)) {
          mask[y * pitch + x] = 1;
        }
      }
    }

    final pending = Int32List(mask.length);
    // Remove connected artwork larger than a glyph at this scale before
    // bridging. Otherwise a balloon outline close to the first letter can
    // swallow the entire dialogue during vertical gap filling.
    final clean = Uint8List(mask.length);
    for (final component in _components(mask, pitch, pending)) {
      final box = component.box;
      // Small bold letters may already be touching in one narrow column.
      final joinedGlyphs =
          box.width >= 3 &&
          box.height >= 2.5 * box.width &&
          box.height <= 24 * box.width;
      if (box.width <= 24 && (box.height <= 24 || joinedGlyphs)) {
        for (var i = 0; i < component.length; i++) {
          clean[pending[i]] = 1;
        }
      }
    }
    for (var y = 1; y <= h; y++) {
      for (var x = 2; x < w; x++) {
        final i = y * pitch + x;
        if (clean[i - 1] != 0 && clean[i + 1] != 0) clean[i] = 1;
      }
    }
    for (var x = 1; x <= w; x++) {
      var last = 0;
      for (var y = 1; y <= h; y++) {
        if (clean[y * pitch + x] == 0) continue;
        if (last > 0 && y - last <= 5) {
          for (var j = last + 1; j < y; j++) {
            clean[j * pitch + x] = 1;
          }
        }
        last = y;
      }
    }
    for (final component in _components(clean, pitch, pending)) {
      final box = component.box;
      if (box.width < 3 || box.width > 24 || box.height < 1.7 * box.width) {
        continue;
      }
      yield VerticalOcrBox(
        (box.left - 1) * cell,
        (box.top - 1) * cell,
        math.min(width, (box.right - 1) * cell),
        math.min(height, (box.bottom - 1) * cell),
      );
    }
  }

  // Each yielded component occupies pending[0:length] until iteration resumes.
  Iterable<({VerticalOcrBox box, int length})> _components(
    Uint8List mask,
    int stride,
    Int32List pending,
  ) sync* {
    final neighbours = [
      -stride - 1,
      -stride,
      -stride + 1,
      -1,
      1,
      stride - 1,
      stride,
      stride + 1,
    ];
    for (var seed = stride + 1; seed < mask.length - stride; seed++) {
      if (mask[seed] == 0) continue;
      pending[0] = seed;
      mask[seed] = 0;
      var tail = 1;
      var minX = seed % stride, maxX = minX;
      var minY = seed ~/ stride, maxY = minY;
      for (var head = 0; head < tail; head++) {
        final i = pending[head], x = i % stride, y = i ~/ stride;
        minX = math.min(minX, x);
        maxX = math.max(maxX, x);
        minY = math.min(minY, y);
        maxY = math.max(maxY, y);
        for (final delta in neighbours) {
          final next = i + delta;
          if (mask[next] == 0) continue;
          mask[next] = 0;
          pending[tail++] = next;
        }
      }
      yield (box: VerticalOcrBox(minX, minY, maxX + 1, maxY + 1), length: tail);
    }
  }

  Iterable<List<VerticalOcrBox>> readColumns(VerticalOcrBox region) sync* {
    final single = splitColumn(region);
    if (single != null) {
      yield single;
      return;
    }
    // Coarse sampling can bridge the narrow white gutter between two
    // parallel columns. Split only if both sides form plausible columns.
    final candidates = <List<VerticalOcrBox>>[];
    var x = region.left;
    while (x < region.right) {
      if (count(x, region.top, x + 1, region.bottom) == 0) {
        x++;
        continue;
      }
      final start = x++;
      while (x < region.right &&
          count(x, region.top, x + 1, region.bottom) > 0) {
        x++;
      }
      if (x - start < 6 || x - start > region.width * .8) continue;
      final column = splitColumn(
        VerticalOcrBox(start, region.top, x, region.bottom),
      );
      if (column != null) candidates.add(column);
    }
    if (candidates.length >= 2) {
      yield* candidates;
      return;
    }
    // At small print sizes even the gutter can contain a few antialiased
    // strokes. A low-ink seam and two dissimilar-length columns distinguish
    // the staggered dialogue from a rectangular block of horizontal lines.
    if (region.width < 12) return;
    final inset = (region.width * .34).round();
    var seam = region.left + inset;
    var minimum = count(seam, region.top, seam + 1, region.bottom);
    for (var i = seam + 1; i <= region.right - inset; i++) {
      final ink = count(i, region.top, i + 1, region.bottom);
      if (ink < minimum) {
        minimum = ink;
        seam = i;
      }
    }
    if (minimum > region.height * .1) return;
    final first = splitColumn(
      VerticalOcrBox(region.left, region.top, seam, region.bottom),
      innerRight: true,
    );
    final second = splitColumn(
      VerticalOcrBox(seam, region.top, region.right, region.bottom),
      innerLeft: true,
    );
    if (first != null &&
        second != null &&
        (first.length - second.length).abs() >= 2) {
      yield first;
      yield second;
    }
  }

  Iterable<int> _cutsInRun(int left, int right, int top, int bottom) sync* {
    final size = right - left, height = bottom - top;
    if (height > size * 1.4) {
      final cells = (height / size).round();
      final pitch = height / cells;
      final cuts = <int>[];
      // Bold upright glyphs can touch across a few strokes. Around every
      // expected type-cell boundary look for a valley in the ink projection.
      for (var i = 1; i < cells; i++) {
        final boundary = top + pitch * i;
        var best = boundary.round();
        var ink = count(left, best, right, best + 1);
        for (
          var y = (boundary - pitch * .18).ceil();
          y <= (boundary + pitch * .18).floor();
          y++
        ) {
          final value = count(left, y, right, y + 1);
          if (value < ink ||
              (value == ink &&
                  (y - boundary).abs() < (best - boundary).abs())) {
            best = y;
            ink = value;
          }
        }
        final radius = (pitch * .3).round().clamp(1, size);
        final localInk = count(left, best - radius, right, best + radius);
        if (ink > (size * .4).ceil() || ink * (2 * radius) > localInk * .76) {
          break;
        }
        cuts.add(best);
      }
      if (cuts.length == cells - 1) yield* cuts;
    }
    yield bottom;
  }

  List<VerticalOcrBox>? splitColumn(
    VerticalOcrBox region, {
    bool innerLeft = false,
    bool innerRight = false,
  }) {
    int l = region.left, r = region.right;
    final t = region.top, b = region.bottom;
    while (l < r && count(l, t, l + 1, b) == 0) {
      l++;
    }
    while (r > l && count(r - 1, t, r, b) == 0) {
      r--;
    }
    final size = r - l;
    if (size < 6) return null;
    final glyphs = <VerticalOcrBox>[];
    var y = t;
    while (y < b) {
      if (count(l, y, r, y + 1) == 0) {
        y++;
        continue;
      }
      final top = y++;
      while (y < b && count(l, y, r, y + 1) != 0) {
        y++;
      }
      var partTop = top;
      for (final bottom in _cutsInRun(l, r, top, y)) {
        var left = l, right = r;
        while (count(left, partTop, left + 1, bottom) == 0) {
          left++;
        }
        while (count(right - 1, partTop, right, bottom) == 0) {
          right--;
        }
        var next = VerticalOcrBox(left, partTop, right, bottom);
        // Gaps inside glyphs such as 三 and 星 divide the ink into several
        // row runs. Join only within a single type body.
        if (glyphs.isNotEmpty) {
          final previous = glyphs.last;
          if (next.top - previous.bottom <= size * .26 &&
              next.bottom - previous.top <= size * 1.07) {
            next = glyphs.removeLast()._union(next);
          }
        }
        glyphs.add(next);
        partTop = bottom;
      }
    }
    // A neighbouring glyph can protrude through a soft gutter by a pixel.
    // Ignore only tiny fragments on that known inner edge.
    if (innerLeft || innerRight) {
      final fringe = math.max(1, (size * .1).round());
      glyphs.removeWhere(
        (g) =>
            g.height < size * .35 &&
            ((innerLeft && g.right <= l + fringe) ||
                (innerRight && g.left >= r - fringe)),
      );
    }
    if (glyphs.length < 2) return null;
    final pitches = <int>[];
    var fullSize = 0;
    for (var i = 0; i < glyphs.length; i++) {
      final g = glyphs[i];
      if (g.height > size * 1.4 || g.width < 1) return null;
      if (g.height >= size * .62 && g.width >= size * .65) fullSize++;
      if (i > 0) {
        final previous = glyphs[i - 1];
        pitches.add((g.top + g.bottom - previous.top - previous.bottom) ~/ 2);
      }
    }
    if (fullSize < 2 || fullSize * 2 < glyphs.length) return null;
    pitches.sort();
    final pitch = pitches[pitches.length ~/ 2];
    if (pitch < size * .79 ||
        pitch > size * 1.9 ||
        pitches.first < pitch * .57 ||
        pitches.last > pitch * 1.55) {
      return null;
    }

    // A column sliced through the middle of horizontal lettering has nearby
    // ink on its sides. Also reject solid rails and repetitive panel borders.
    final margin = math.max(2, (size * .22).round());
    var isolated = 0;
    for (final g in glyphs) {
      final sideInk =
          (innerLeft ? 0 : count(math.max(0, l - margin), g.top, l, g.bottom)) +
          (innerRight
              ? 0
              : count(r, g.top, math.min(width, r + margin), g.bottom));
      if (sideInk <= margin * g.height * .12) isolated++;
    }
    final density = count(l, t, r, b) / (size * (b - t));
    if (isolated < glyphs.length * .7 ||
        density < .04 ||
        density > (size <= 16 ? .78 : .69)) {
      return null;
    }
    // A balloon outline can touch the first or last glyph in the coarse
    // mask. Recover isolated end glyphs on the established type grid using
    // the original pixels. Require white margins to avoid cropping artwork.
    VerticalOcrBox? adjacent(VerticalOcrBox anchor, int step) {
      final center = (anchor.top + anchor.bottom) ~/ 2 + step;
      final half = pitch ~/ 2;
      var top = center - half, bottom = center + half;
      if (top < 0 || bottom > height) return null;
      final left = math.max(0, l - margin ~/ 2);
      final right = math.min(width, r + margin ~/ 2);
      while (top < center && count(left, top, right, top + 1) != 0) {
        top++;
      }
      while (bottom > center && count(left, bottom - 1, right, bottom) != 0) {
        bottom--;
      }
      if (top >= center ||
          bottom <= center ||
          count(left, top, right, bottom) == 0) {
        return null;
      }
      var x0 = left, x1 = right, y0 = top, y1 = bottom;
      while (count(left, y0, right, y0 + 1) == 0) {
        y0++;
      }
      while (count(left, y1 - 1, right, y1) == 0) {
        y1--;
      }
      while (count(x0, y0, x0 + 1, y1) == 0) {
        x0++;
      }
      while (count(x1 - 1, y0, x1, y1) == 0) {
        x1--;
      }
      final candidate = VerticalOcrBox(x0, y0, x1, y1);
      if (x0 == left ||
          x1 == right ||
          candidate.width < size * .5 ||
          candidate.width > size * 1.2 ||
          candidate.height < size * .5 ||
          candidate.height > size * 1.2 ||
          ((y0 + y1) ~/ 2 - center).abs() > pitch * .15 ||
          count(x0, y0, x1, y1) > candidate.width * candidate.height * .72) {
        return null;
      }
      return candidate;
    }

    final before = adjacent(glyphs.first, -pitch);
    if (before != null) glyphs.insert(0, before);
    final after = adjacent(glyphs.last, pitch);
    if (after != null) glyphs.add(after);
    return glyphs;
  }
}

List<List<List<VerticalOcrBox>>> _groupColumns(List<_Column> columns) {
  final groups = <List<_Column>>[];
  for (final column in columns) {
    final box = column.box;
    bool neighbour(_Column other) {
      final b = other.box;
      final size = math.max(box.width, b.width);
      final gap = math.max(box.left, b.left) - math.min(box.right, b.right);
      final overlap = math.min(box.bottom, b.bottom) - math.max(box.top, b.top);
      return gap >= -size * .25 &&
          gap <= size * 1.5 &&
          overlap >= math.min(box.height, b.height) * .45 &&
          math.min(box.width, b.width) >= size * .55;
    }

    // A two-glyph pair on its own is ambiguous (two horizontal lines can
    // have the same geometry). Accept it alongside an established column.
    if (column.glyphs.length == 2 && !groups.any((g) => g.any(neighbour))) {
      continue;
    }
    final group = <_Column>[column];
    for (var i = groups.length - 1; i >= 0; i--) {
      if (groups[i].any(neighbour)) group.addAll(groups.removeAt(i));
    }
    groups.add(group);
  }
  for (final group in groups) {
    group.sort((a, b) => b.box._centerX.compareTo(a.box._centerX));
  }
  VerticalOcrBox groupBox(List<_Column> g) =>
      _bounds(g.map((c) => c.box).toList());
  groups.sort((a, b) {
    final left = groupBox(a), right = groupBox(b);
    final top = left.top.compareTo(right.top);
    return top != 0 ? top : right.right.compareTo(left.right);
  });
  return [
    for (final group in groups) [for (final column in group) column.glyphs],
  ];
}

import 'dart:math' as math;
import 'dart:typed_data';

class BookmarkImageSwatch {
  const BookmarkImageSwatch({required this.rgb, required this.fraction});

  /// The sampled sRGB color, encoded as 0xRRGGBB.
  final int rgb;

  /// Share of the visible sample covered by this color, weighted by opacity.
  final double fraction;
}

class BookmarkImagePalette {
  BookmarkImagePalette(List<BookmarkImageSwatch> swatches)
    : swatches = List.unmodifiable(swatches);

  final List<BookmarkImageSwatch> swatches;
  late final _tones = swatches.map((s) => Oklab.fromRgb(s.rgb)).toList();

  /// Extracts up to eight representative colors from a small straight-RGBA crop.
  factory BookmarkImagePalette.fromRgba(Uint8List pixels) {
    if (pixels.length % 4 != 0) {
      throw ArgumentError('Expected whole RGBA pixels');
    }
    final histogram = <int, _ColorBin>{};
    var totalWeight = 0;
    for (var i = 0; i < pixels.length; i += 4) {
      final alpha = pixels[i + 3];
      if (alpha == 0) continue;
      final red = pixels[i];
      final green = pixels[i + 1];
      final blue = pixels[i + 2];
      final key = ((red >> 5) << 6) | ((green >> 5) << 3) | (blue >> 5);
      final bin = histogram.putIfAbsent(key, _ColorBin.new);
      bin.add(red, green, blue, alpha);
      totalWeight += alpha;
    }

    final bins = histogram.values.toList()..sort(_byCoverage);
    final clusters = <({Oklab seed, _ColorBin sum})>[];
    for (final bin in bins) {
      final tone = Oklab.fromRgb(bin.rgb);
      // Merge nearby shades across histogram boundaries. Compare to the
      // original seed so a gradual ramp cannot consume a whole color family.
      var nearestSquared = 0.065 * 0.065;
      _ColorBin? nearest;
      for (final cluster in clusters) {
        final distance = tone.squaredDistance(cluster.seed);
        if (distance < nearestSquared) {
          nearestSquared = distance;
          nearest = cluster.sum;
        }
      }
      if (nearest == null) {
        clusters.add((seed: tone, sum: bin));
      } else {
        nearest.merge(bin);
      }
    }
    final colors = clusters.map((c) => c.sum).toList()..sort(_byCoverage);
    return BookmarkImagePalette([
      for (final (index, color) in colors.take(8).indexed)
        if (index == 0 || color.weight >= totalWeight * 0.015)
          BookmarkImageSwatch(
            rgb: color.rgb,
            fraction: color.weight / totalWeight,
          ),
    ]);
  }

  double? matchScore(int rgb, {double accuracy = 0.6}) =>
      BookmarkImageColorQuery(rgb, accuracy: accuracy).score(this);
}

/// A single drag position is compared against many palettes.
class BookmarkImageColorQuery {
  BookmarkImageColorQuery(int rgb, {required double accuracy})
    : _target = Oklab.fromRgb(rgb),
      _radius = 0.22 - 0.20 * accuracy.clamp(0.0, 1.0);

  final Oklab _target;
  final double _radius;
  Oklab get target => _target;
  double get radius => _radius;
  double colorScore(double squaredDistance) =>
      0.85 * (1 - math.sqrt(squaredDistance) / 0.22);
  double bestPossible(double squaredDistance) =>
      colorScore(squaredDistance) + 0.15;

  /// Lower distance bounds for the 3D cells intersecting this query sphere.
  /// Even exact black/white live in this same coordinate space.
  List<({int bucket, double squaredDistance})> get cells {
    const scale = 16;
    final result = <({int bucket, double squaredDistance})>[];
    double gap(double v, int n) =>
        math.max(0, math.max(n / scale - v, v - (n + 1) / scale));
    for (
      var l = ((_target.lightness - _radius) * scale).floor();
      l <= ((_target.lightness + _radius) * scale).floor();
      l++
    ) {
      final dl = gap(_target.lightness, l);
      for (
        var a = ((_target.a - _radius) * scale).floor();
        a <= ((_target.a + _radius) * scale).floor();
        a++
      ) {
        final da = gap(_target.a, a);
        for (
          var b = ((_target.b - _radius) * scale).floor();
          b <= ((_target.b + _radius) * scale).floor();
          b++
        ) {
          final db = gap(_target.b, b);
          final d = dl * dl + da * da + db * db;
          if (d <= _radius * _radius) {
            result.add((bucket: Oklab.bucketAt(l, a, b), squaredDistance: d));
          }
        }
      }
    }
    return result
      ..sort((a, b) => a.squaredDistance.compareTo(b.squaredDistance));
  }

  List<int> get buckets => cells.map((cell) => cell.bucket).toList();

  double? score(BookmarkImagePalette palette) {
    double? best;
    for (var i = 0; i < palette.swatches.length; i++) {
      final squared = _target.squaredDistance(palette._tones[i]);
      if (squared > _radius * _radius) continue;
      final score = colorScore(squared) + 0.15 * palette.swatches[i].fraction;
      if (best == null || score > best) best = score;
    }
    return best;
  }
}

int _byCoverage(_ColorBin a, _ColorBin b) {
  final order = b.weight.compareTo(a.weight);
  return order == 0 ? a.rgb.compareTo(b.rgb) : order;
}

class _ColorBin {
  int redSum = 0, greenSum = 0, blueSum = 0, weight = 0;

  void add(int red, int green, int blue, int alpha) {
    redSum += red * alpha;
    greenSum += green * alpha;
    blueSum += blue * alpha;
    weight += alpha;
  }

  void merge(_ColorBin other) {
    redSum += other.redSum;
    greenSum += other.greenSum;
    blueSum += other.blueSum;
    weight += other.weight;
  }

  int get rgb =>
      ((redSum / weight).round() << 16) |
      ((greenSum / weight).round() << 8) |
      (blueSum / weight).round();
}

/// Oklab from linear sRGB (D65). Euclidean distance accounts for lightness
/// even for monochrome covers and for chroma differences in colored artwork.
class Oklab {
  const Oklab(this.lightness, this.a, this.b);
  final double lightness, a, b;
  static int bucketAt(int l, int a, int b) => ((l * 32 + a + 16) * 32 + b + 16);
  int get bucket =>
      bucketAt((lightness * 16).floor(), (a * 16).floor(), (b * 16).floor());

  static final _linear = List<double>.generate(256, (i) {
    final s = i / 255;
    return s <= 0.04045
        ? s / 12.92
        : math.pow((s + 0.055) / 1.055, 2.4).toDouble();
  });

  factory Oklab.fromRgb(int rgb) {
    final r = _linear[(rgb >> 16) & 255];
    final g = _linear[(rgb >> 8) & 255];
    final b = _linear[rgb & 255];
    final l = math
        .pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1 / 3)
        .toDouble();
    final m = math
        .pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1 / 3)
        .toDouble();
    final s = math
        .pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1 / 3)
        .toDouble();
    return Oklab(
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    );
  }

  double squaredDistance(Oklab other) {
    final dl = lightness - other.lightness;
    final da = a - other.a;
    final db = b - other.b;
    return dl * dl + da * da + db * db;
  }
}

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../domain/character_inference.dart';

/// A face box in source-image pixels, before the identity crop is expanded.
class AnimeFaceBox {
  const AnimeFaceBox(this.left, this.top, this.right, this.bottom, this.score);

  final double left;
  final double top;
  final double right;
  final double bottom;
  final double score;

  double get width => right - left;
  double get height => bottom - top;
}

const ccipFeatureSize = 768;
const ccipInputSize = 384;
const animeDetectorSize = 640;
const ccipMatchThreshold = 0.17847511429108218;

typedef AnimeAnalysisTile = ({int x, int y, int width, int height});

/// Long strips are analyzed in overlapping windows so small faces remain
/// visible to the detector. The original page and coordinate system stay intact.
List<AnimeAnalysisTile> animeAnalysisTiles(int width, int height) {
  if (width <= 0 || height <= 0) {
    throw const CharacterPageException('无效的图片尺寸');
  }
  final vertical = height > width;
  final shorter = math.min(width, height);
  final longer = math.max(width, height);
  if (longer <= shorter * 2) {
    return [(x: 0, y: 0, width: width, height: height)];
  }
  final extent = math.max(1, (shorter * 1.5).round());
  final step = math.max(1, (extent * 0.8).floor());
  final tiles = <AnimeAnalysisTile>[];
  var offset = 0;
  while (true) {
    final start = math.min(offset, longer - extent);
    tiles.add((
      x: vertical ? 0 : start,
      y: vertical ? start : 0,
      width: vertical ? width : extent,
      height: vertical ? extent : height,
    ));
    if (tiles.length > 128) {
      throw const CharacterPageException('条漫过长，请分段后分析');
    }
    if (start + extent >= longer) break;
    offset += step;
  }
  return tiles;
}

/// Decode a single frame and reject oversized images before allocating pixels.
img.Image decodeAnalysisImage(Uint8List bytes) {
  if (bytes.length < 16) {
    throw const CharacterPageException('无法读取此页图片');
  }
  if (bytes.length > 48 * 1024 * 1024) {
    throw const CharacterPageException('图片超过角色分析的 48 MB 单页限制');
  }
  try {
    final decoder = img.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (info == null || info.width <= 0 || info.height <= 0) {
      throw const CharacterPageException('无法读取此页图片');
    }
    if (info.width * info.height > 32 * 1024 * 1024) {
      throw const CharacterPageException('此页像素过大，暂不支持角色分析');
    }
    final decoded = decoder!.decodeFrame(0);
    if (decoded == null) throw const CharacterPageException('此页图片解码失败');
    final orientation = decoded.exif.imageIfd.orientation;
    return orientation != null && orientation != 1
        ? img.bakeOrientation(decoded)
        : decoded;
  } on CharacterPageException {
    rethrow;
  } on Exception {
    // Image parsers report corrupt/unsupported data as decoding exceptions.
    throw const CharacterPageException('此页图片解码失败');
  } on ArgumentError {
    // Truncated headers can also produce range errors inside the decoder.
    // Other Error types (including resource failures) remain task failures.
    throw const CharacterPageException('此页图片解码失败');
  }
}

/// RGB CHW floats. CCIP uses CLIP normalization after a bilinear square resize;
/// YOLO uses RGB / 255. Both follow the published DeepGHS preprocessing.
Float32List animeImageTensor(
  img.Image source, {
  required bool ccip,
  AnimeAnalysisTile? tile,
  Float32List? target,
}) {
  final size = ccip ? ccipInputSize : animeDetectorSize;
  final plane = size * size;
  final tensor = target ?? Float32List(3 * plane);
  if (tensor.length != 3 * plane) throw ArgumentError('Invalid tensor size');
  final region =
      tile ?? (x: 0, y: 0, width: source.width, height: source.height);
  if (source.format == img.Format.uint8 &&
      !source.hasPalette &&
      source.numChannels >= 1 &&
      source.numChannels <= 4) {
    // Read the tile in place. Preserve image.copyResize's sample coordinates,
    // bilinear interpolation and byte truncation before normalization.
    final bytes = source.toUint8List();
    final stride = source.rowStride;
    final channels = source.numChannels;
    final dx = region.width / size;
    final dy = region.height / size;
    final scales = ccip ? _ccipChannels : _detectorChannels;
    for (var y = 0; y < size; y++) {
      final fy = y * dy;
      final iy = fy.toInt();
      final ky = fy - iy;
      final row = (region.y + iy) * stride + region.x * channels;
      final next = iy + 1 < region.height ? row + stride : row;
      for (var x = 0; x < size; x++) {
        final fx = x * dx;
        final ix = fx.toInt();
        final kx = fx - ix;
        final column = ix * channels;
        final right = ix + 1 < region.width ? column + channels : column;
        final grayscale = channels <= 2;
        for (var c = 0; c < (grayscale ? 1 : 3); c++) {
          final a = bytes[row + column + c];
          final b = bytes[row + right + c];
          final d = bytes[next + column + c];
          final e = bytes[next + right + c];
          final value = a + kx * (b - a + ky * (a + e - d - b)) + ky * (d - a);
          final byte = value.toInt();
          final index = y * size + x;
          tensor[c * plane + index] = scales[c][byte];
          if (grayscale) {
            tensor[plane + index] = scales[1][byte];
            tensor[2 * plane + index] = scales[2][byte];
          }
        }
      }
    }
    return tensor;
  }
  // Keep the codec's channel and bit-depth conversions for other formats.
  final crop =
      tile == null ||
          (region.width == source.width && region.height == source.height)
      ? source
      : img.copyCrop(
          source,
          x: region.x,
          y: region.y,
          width: region.width,
          height: region.height,
        );
  final rgb = crop.numChannels == 3 && !crop.hasPalette
      ? crop
      : crop.convert(numChannels: 3, alpha: 255);
  final resized = img.copyResize(
    rgb,
    width: size,
    height: size,
    interpolation: img.Interpolation.linear,
  );
  for (final pixel in resized) {
    final index = pixel.y * size + pixel.x;
    final red = pixel.rNormalized.toDouble();
    final green = pixel.gNormalized.toDouble();
    final blue = pixel.bNormalized.toDouble();
    tensor[index] = ccip ? (red - _means[0]) / _deviations[0] : red;
    tensor[plane + index] = ccip ? (green - _means[1]) / _deviations[1] : green;
    tensor[2 * plane + index] = ccip
        ? (blue - _means[2]) / _deviations[2]
        : blue;
  }
  return tensor;
}

const _means = [0.48145466, 0.4578275, 0.40821073];
const _deviations = [0.26862954, 0.26130258, 0.27577711];
final _ccipChannels = List.generate(
  3,
  (c) => Float32List.fromList(
    List.generate(256, (v) => (v / 255 - _means[c]) / _deviations[c]),
  ),
);
final _detectorChannels = List.filled(
  3,
  Float32List.fromList(List.generate(256, (v) => v / 255)),
);

/// Decode the pinned YOLOv8 single-class output [1, 5, proposals].
/// The model input is stretched to a square, matching imgutils' fixed-size mode.
List<AnimeFaceBox> decodeAnimeFaceBoxes(
  Object? output, {
  required int width,
  required int height,
  double confidence = 0.4,
}) {
  if (output is! List || output.length != 1) {
    throw const FormatException('角色检测模型输出维度不匹配');
  }
  final channels = output.single;
  if (channels is! List || channels.length != 5 || channels.first is! List) {
    throw const FormatException('角色检测模型应返回 5 个通道');
  }
  final count = (channels.first as List).length;
  if (channels.any((row) => row is! List || row.length != count)) {
    throw const FormatException('角色检测模型输出不完整');
  }
  final boxes = <AnimeFaceBox>[];
  for (var i = 0; i < count; i++) {
    final score = (channels[4][i] as num).toDouble();
    if (!score.isFinite || score < confidence || score > 1) continue;
    final cx = (channels[0][i] as num).toDouble();
    final cy = (channels[1][i] as num).toDouble();
    final bw = (channels[2][i] as num).toDouble();
    final bh = (channels[3][i] as num).toDouble();
    if (!cx.isFinite ||
        !cy.isFinite ||
        !bw.isFinite ||
        !bh.isFinite ||
        bw <= 0 ||
        bh <= 0) {
      continue;
    }
    final left = ((cx - bw / 2) / animeDetectorSize * width).clamp(
      0.0,
      width.toDouble(),
    );
    final right = ((cx + bw / 2) / animeDetectorSize * width).clamp(
      0.0,
      width.toDouble(),
    );
    final top = ((cy - bh / 2) / animeDetectorSize * height).clamp(
      0.0,
      height.toDouble(),
    );
    final bottom = ((cy + bh / 2) / animeDetectorSize * height).clamp(
      0.0,
      height.toDouble(),
    );
    if (right - left < 12 || bottom - top < 12) continue;
    boxes.add(AnimeFaceBox(left, top, right, bottom, score));
  }
  return suppressAnimeFaceBoxes(boxes);
}

List<AnimeFaceBox> suppressAnimeFaceBoxes(
  List<AnimeFaceBox> boxes, {
  double iouThreshold = 0.5,
}) {
  final sorted = [...boxes]..sort((a, b) => b.score.compareTo(a.score));
  final kept = <AnimeFaceBox>[];
  for (final box in sorted) {
    if (kept.every(
      (other) => _intersectionOverUnion(box, other) <= iouThreshold,
    )) {
      kept.add(box);
    }
  }
  return kept;
}

double _intersectionOverUnion(AnimeFaceBox a, AnimeFaceBox b) {
  final width = math.max(
    0.0,
    math.min(a.right, b.right) - math.max(a.left, b.left),
  );
  final height = math.max(
    0.0,
    math.min(a.bottom, b.bottom) - math.max(a.top, b.top),
  );
  final overlap = width * height;
  final union = a.width * a.height + b.width * b.height - overlap;
  return union > 0 ? overlap / union : 0;
}

/// Preserve hair around the face for identity features; remain inside the page.
AnimeFaceBox expandedAnimeHead(AnimeFaceBox face, int width, int height) =>
    AnimeFaceBox(
      math.max(0, face.left - face.width * 0.22),
      math.max(0, face.top - face.height * 0.45),
      math.min(width.toDouble(), face.right + face.width * 0.22),
      math.min(height.toDouble(), face.bottom + face.height * 0.15),
      face.score,
    );

img.Image cropAnimeHead(img.Image page, AnimeFaceBox box) {
  final x = box.left.floor().clamp(0, page.width - 1);
  final y = box.top.floor().clamp(0, page.height - 1);
  return img.copyCrop(
    page,
    x: x,
    y: y,
    width: (box.right.ceil() - x).clamp(1, page.width - x),
    height: (box.bottom.ceil() - y).clamp(1, page.height - y),
  );
}

Float32List decodeCcipEmbedding(Object? output) {
  if (output is! List || output.length != 1 || output.single is! List) {
    throw const FormatException('角色特征模型输出维度不匹配');
  }
  final values = (output.single as List).cast<num>();
  if (values.length != ccipFeatureSize || values.any((v) => !v.isFinite)) {
    throw const FormatException('角色特征模型输出无效');
  }
  return Float32List.fromList(values.map((v) => v.toDouble()).toList());
}

List<Float32List> decodeCcipDistanceRows(
  Object? output,
  int queryCount,
  int referenceCount,
) {
  final count = queryCount + referenceCount;
  if (output is! List || output.length != count) {
    throw const FormatException('角色相似度模型输出维度不匹配');
  }
  return List.generate(queryCount, (i) {
    final row = output[i];
    if (row is! List || row.length != count) {
      throw const FormatException('角色相似度模型输出不完整');
    }
    final distances = Float32List(referenceCount);
    for (var j = 0; j < referenceCount; j++) {
      final value = row[queryCount + j];
      if (value is! num || !value.isFinite || value < -0.00001) {
        throw const FormatException('角色相似度模型输出无效');
      }
      distances[j] = math.max(0.0, value.toDouble());
    }
    return distances;
  });
}

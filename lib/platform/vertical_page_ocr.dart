import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../shared/utils/page_ocr_text.dart';
import 'vertical_ocr_layout.dart';
import 'vertical_ocr_punctuation.dart';
import 'vertical_ocr_text.dart';

/// Present upright vertical lettering to the local recognizer in horizontal
/// rows. Keep page coordinates separately so the text returns to its bubble.
Future<String> recognizeVerticalPageText(
  Uint8List bytes,
  List<OcrPageLine> originals,
  Future<List<OcrPageLine>> Function(Uint8List sheetPng) recognizeLines,
) async {
  final originalText = originals.map((line) => line.text).join('\n');
  _OcrSheet? sheet;
  try {
    sheet = await _makeSheet(bytes);
  } on Exception {
    // Some formats supported by the native recognizer have no Flutter codec.
    return originalText;
  }
  if (sheet == null) return originalText;
  // A text-only runner cannot map a multi-row response to source columns.
  // Recognize known rows separately, including when the original was blank.
  final textOnly = _lacksBounds(originals);
  final groups = await sheet.recognize(recognizeLines, textOnly: textOnly);
  if (textOnly) {
    var remaining = pageOcrDisplayText(originalText);
    groups.removeWhere((group) {
      final text = pageOcrDisplayText(group.map((c) => c.text).join(' '));
      final index = remaining.indexOf(text);
      if (index < 0) return false;
      // Each native occurrence accounts for at most one repeated bubble.
      remaining = remaining.replaceRange(index, index + text.length, '\u0000');
      return true;
    });
  }
  return mergeVerticalOcrText(
    originals.where((line) => line.text.isNotEmpty).toList(),
    groups,
  );
}

bool _lacksBounds(List<OcrPageLine> lines) =>
    lines.isNotEmpty && lines.every((line) => line.bounds == null);

const _standardCell = 40;
const _smallPrintCell = 56;
const _margin = 12;
final _cjk = RegExp(
  r'[\u3041-\u30fa\u3400-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]',
  unicode: true,
);
final _whitespace = RegExp(r'\s+');
typedef _Column = ({
  int group,
  List<ui.Rect> glyphs,
  bool tight,
  bool pairedMarks,
});

class _OcrSheet {
  const _OcrSheet(this.png, this.columns, this.widths);

  final Uint8List png;
  final List<_Column> columns;
  final List<int> widths;

  Future<List<List<VerticalOcrReading>>> recognize(
    Future<List<OcrPageLine>> Function(Uint8List) recognizeLines, {
    required bool textOnly,
  }) async {
    final accepted = List<VerticalOcrReading?>.filled(columns.length, null);
    final lines = textOnly ? null : await recognizeLines(png);
    late final List<int> isolatedRows;
    if (lines == null || _lacksBounds(lines)) {
      // A single-row sheet already has an unambiguous location.
      if (lines != null && columns.length == 1) {
        accepted[0] = _reading(0, lines);
        isolatedRows = [];
      } else {
        isolatedRows = List.generate(columns.length, (i) => i);
      }
    } else {
      final rows = List.generate(columns.length, (_) => <OcrPageLine>[]);
      for (final line in lines) {
        final box = line.bounds;
        if (box == null) continue;
        final row = (box.center.dy * rows.length).floor();
        if (row < 0 || row >= rows.length || box.height * rows.length > 1.15) {
          continue;
        }
        rows[row].add(line);
      }
      for (var i = 0; i < rows.length; i++) {
        accepted[i] = _reading(i, rows[i]);
      }
      isolatedRows = _retryRows(accepted);
    }
    if (isolatedRows.isNotEmpty) {
      await _readRows(isolatedRows, recognizeLines, accepted);
    }
    final groups = <int, List<VerticalOcrReading>>{};
    for (var i = 0; i < accepted.length; i++) {
      if (accepted[i] case final reading?) {
        (groups[columns[i].group] ??= []).add(reading);
      }
    }
    return groups.values.toList();
  }

  List<int> _retryRows(List<VerticalOcrReading?> accepted) {
    if (columns.length == 1 || accepted.every((row) => row != null)) return [];
    final byGroup = <int, List<int>>{};
    for (var i = 0; i < columns.length; i++) {
      (byGroup[columns[i].group] ??= []).add(i);
    }
    final candidates = <({int row, bool confirmed, double height})>[];
    for (final group in byGroup.values) {
      if (group.length < 2) continue;
      final confirmed = group.any((i) => accepted[i] != null);
      final first = columns[group.first].glyphs.first;
      // Without a recognized neighbour, require a compact block of parallel
      // type with aligned tops. Isolated artwork doesn't trigger extra OCR.
      final alignedType =
          group.length <= 4 &&
          group.every((i) {
            final c = columns[i];
            final head = c.glyphs.first;
            return c.tight &&
                head.height >= first.height * .65 &&
                head.height <= first.height * 1.5 &&
                (head.top - first.top).abs() <= first.height;
          });
      if (!confirmed && !alignedType) continue;
      for (final i in group) {
        if (accepted[i] == null) {
          candidates.add((row: i, confirmed: confirmed, height: first.height));
        }
      }
    }
    // Recover missing neighbours first, followed by the most legible complete
    // groups. Cap native calls on illustrated pages with noisy candidates.
    candidates.sort((a, b) {
      if (a.confirmed != b.confirmed) return a.confirmed ? -1 : 1;
      final size = b.height.compareTo(a.height);
      return size != 0 ? size : a.row.compareTo(b.row);
    });
    return candidates.take(6).map((c) => c.row).toList();
  }

  Future<void> _readRows(
    List<int> rows,
    Future<List<OcrPageLine>> Function(Uint8List) recognize,
    List<VerticalOcrReading?> accepted,
  ) async {
    if (columns.length == 1) {
      accepted[0] = _reading(0, await recognize(png));
      return;
    }
    final codec = await ui.instantiateImageCodec(png);
    ui.Image? atlas;
    try {
      atlas = (await codec.getNextFrame()).image;
      final height = atlas.height ~/ columns.length;
      for (final row in rows) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawImage(
          atlas,
          ui.Offset(0, -row * height.toDouble()),
          ui.Paint(),
        );
        final picture = recorder.endRecording();
        ui.Image? crop;
        late final Uint8List bytes;
        try {
          crop = await picture.toImage(widths[row], height);
          final data = await crop.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('无法读取竖排文字行');
          bytes = Uint8List.sublistView(data);
        } finally {
          crop?.dispose();
          picture.dispose();
        }
        accepted[row] = _reading(row, await recognize(bytes));
      }
    } finally {
      atlas?.dispose();
      codec.dispose();
    }
  }

  VerticalOcrReading? _reading(int i, List<OcrPageLine> fragments) {
    final column = columns[i];
    final glyphs = column.glyphs;
    final ordered =
        fragments.length > 1 && fragments.every((l) => l.bounds != null)
        ? (fragments.toList()
            ..sort((a, b) => a.bounds!.left.compareTo(b.bounds!.left)))
        : fragments;
    final recognized = pageOcrDisplayText(ordered.map((l) => l.text).join(' '));
    final text = column.pairedMarks
        ? restorePairedExclamationMarks(recognized, glyphs.length)
        : recognized;
    final symbols = glyphs.length + (column.pairedMarks ? 1 : 0);
    final length = text.replaceAll(_whitespace, '').runes.length;
    // Art and panel details can also line up in columns. Require actual CJK
    // text and enough recognized characters to account for the source ink.
    if (length < symbols * .8 ||
        length > symbols * 1.25 ||
        _cjk.allMatches(text).length < math.max(2, (length / 2).ceil())) {
      return null;
    }
    return VerticalOcrReading(text, glyphs);
  }
}

Future<_OcrSheet?> _makeSheet(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Image? sample;
  ui.Image? detail;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width, h = descriptor.height;
    if (w * h > 32 * 1024 * 1024 || math.min(w, h) < 8) return null;
    final scale = math.min(
      1.0,
      math.min(math.sqrt(1500000 / (w * h)), 8192 / math.max(w, h)),
    );
    sample = await _decode(descriptor, scale);
    final pixels = await sample.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (pixels == null) return null;
    final sw = sample.width, sh = sample.height;
    final columns = await compute(_detect, (
      rgba: Uint8List.sublistView(pixels),
      width: sw,
      height: sh,
    ), debugLabel: 'Vertical OCR layout');
    if (columns.isEmpty) return null;
    final detailScale = math.min(
      1.0,
      math.min(math.sqrt(8000000 / (w * h)), 16384 / math.max(w, h)),
    );
    // Recover small strokes from a larger decode only on pages needing it.
    if (detailScale > scale * 1.2 &&
        columns.any((c) => c.glyphs.any((g) => g.height * sh < 32))) {
      detail = await _decode(descriptor, detailScale);
    }
    return await _paintSheet(
      detail ?? sample,
      columns,
      refineEndings: detail != null,
    );
  } finally {
    detail?.dispose();
    sample?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

List<_Column> _detect(({Uint8List rgba, int width, int height}) sample) {
  final (:rgba, :width, :height) = sample;
  final groups = detectVerticalOcrColumns(rgba, width, height);
  final columns = <_Column>[];
  for (var i = 0; i < groups.length; i++) {
    for (final glyphs in groups[i]) {
      if (columns.length == 64) return columns;
      if (glyphs.length < 2 || glyphs.length > 64) continue;
      final em = glyphs
          .map((g) => math.max(g.width, g.height))
          .reduce(math.max);
      final pitch = (glyphs.last.top - glyphs.first.top) / (glyphs.length - 1);
      columns.add((
        group: i,
        tight: em <= 36 && pitch <= 1.35 * em,
        pairedMarks: hasPairedExclamationMarks(
          rgba,
          width,
          height,
          glyphs.last,
        ),
        glyphs: [
          for (final g in glyphs)
            ui.Rect.fromLTRB(
              g.left / width,
              g.top / height,
              g.right / width,
              g.bottom / height,
            ),
        ],
      ));
    }
  }
  return columns;
}

Future<ui.Image> _decode(ui.ImageDescriptor descriptor, double scale) async {
  final codec = await descriptor.instantiateCodec(
    targetWidth: math.max(1, (descriptor.width * scale).round()),
    targetHeight: math.max(1, (descriptor.height * scale).round()),
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<_OcrSheet?> _paintSheet(
  ui.Image image,
  List<_Column> columns, {
  required bool refineEndings,
}) async {
  // Give small, tightly set characters enough pixels for their inner strokes.
  // Keep short rows at normal scale and bound the atlas on dense pages.
  final enlarge =
      columns.length * columns.map((c) => c.glyphs.length).reduce(math.max) <=
      2048;
  int cellWidth(_Column c) => enlarge && c.tight && c.glyphs.length > 2
      ? _smallPrintCell
      : _standardCell;
  final rowHeight = columns.map(cellWidth).reduce(math.max) + 24;
  final widths = [
    for (final c in columns) _margin * 2 + cellWidth(c) * c.glyphs.length,
  ];
  final width = widths.reduce(math.max);
  final height = columns.length * rowHeight;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  final paint = ui.Paint();
  final endBoxes = <int, ui.Rect>{};
  final frame = ui.Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );
  for (var row = 0; row < columns.length; row++) {
    final column = columns[row];
    final cell = cellWidth(column);
    paint.filterQuality = column.tight
        ? ui.FilterQuality.high
        : ui.FilterQuality.medium;
    // A halo on close-set type includes strokes from the character above or below.
    final halo = column.tight ? 0.0 : 1.0;
    final rects = [
      for (final g in columns[row].glyphs)
        ui.Rect.fromLTRB(
          g.left * frame.width,
          g.top * frame.height,
          g.right * frame.width,
          g.bottom * frame.height,
        ).inflate(halo).intersect(frame),
    ];
    final em = rects.map((r) => r.longestSide).reduce(math.max);
    for (var i = 0; i < rects.length; i++) {
      final src = rects[i];
      final dst = ui.Rect.fromCenter(
        center: ui.Offset(_margin + (i + .5) * cell, (row + .5) * rowHeight),
        width: src.width * (cell - 2) / em,
        height: src.height * (cell - 2) / em,
      );
      canvas.drawImageRect(image, src, dst, paint);
      if (refineEndings &&
          column.tight &&
          !column.pairedMarks &&
          i == rects.length - 1 &&
          src.width < src.height) {
        endBoxes[row] = dst;
      }
    }
  }
  final picture = recorder.endRecording();
  try {
    final sheet = await picture.toImage(width, height);
    try {
      final png = await sheet.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return null;
      if (endBoxes.isNotEmpty) {
        await _checkDetailedEndings(sheet, endBoxes, columns);
      }
      return _OcrSheet(Uint8List.sublistView(png), columns, widths);
    } finally {
      sheet.dispose();
    }
  } finally {
    picture.dispose();
  }
}

// The dots of !! can disappear in the layout thumbnail. Inspect the final
// glyphs at OCR resolution, copying only those small patches back to Dart.
Future<void> _checkDetailedEndings(
  ui.Image sheet,
  Map<int, ui.Rect> boxes,
  List<_Column> columns,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final paint = ui.Paint()..filterQuality = ui.FilterQuality.none;
  final samples = <int, VerticalOcrBox>{};
  var top = 0, width = 0;
  for (final entry in boxes.entries) {
    final r = entry.value;
    final left = r.left.floor(), y = r.top.floor();
    final w = r.right.ceil() - left, h = r.bottom.ceil() - y;
    final src =
        ui.Offset(left.toDouble(), y.toDouble()) &
        ui.Size(w.toDouble(), h.toDouble());
    final dst = ui.Offset(0, top.toDouble()) & src.size;
    canvas.drawImageRect(sheet, src, dst, paint);
    samples[entry.key] = VerticalOcrBox(0, top, w, top + h);
    top += h;
    width = math.max(width, w);
  }
  final picture = recorder.endRecording();
  try {
    final strip = await picture.toImage(width, top);
    try {
      final pixels = await strip.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (pixels == null) return;
      final rgba = Uint8List.sublistView(pixels);
      for (final entry in samples.entries) {
        if (hasPairedExclamationMarks(rgba, width, top, entry.value)) {
          final c = columns[entry.key];
          columns[entry.key] = (
            group: c.group,
            glyphs: c.glyphs,
            tight: c.tight,
            pairedMarks: true,
          );
        }
      }
    } finally {
      strip.dispose();
    }
  } finally {
    picture.dispose();
  }
}

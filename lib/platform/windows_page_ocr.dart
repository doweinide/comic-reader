import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../shared/utils/page_ocr_text.dart';

typedef _Engine = ({String executable, String languages});
_Engine? _cachedEngine;

Future<String> recognizeWindowsPageText(Uint8List bytes) async =>
    (await _recognize(bytes, withBounds: false)).trim();

Future<List<Map<String, Object>>> recognizeWindowsPageLines(
  Uint8List bytes,
) async => parseTesseractPageLines(await _recognize(bytes, withBounds: true));

Future<String> _recognize(Uint8List bytes, {required bool withBounds}) async {
  final engine = _cachedEngine ??= await _findEngine();
  final image = await _pagePng(bytes);
  try {
    final output = await _runTesseract(engine.executable, [
      'stdin',
      'stdout',
      '-l',
      engine.languages,
      '--psm',
      '11',
      if (withBounds) ...['-c', 'tessedit_create_tsv=1'],
    ], input: image);
    if (output.exitCode != 0) {
      if (output.stderr.contains('Failed loading language') ||
          output.stderr.contains("couldn't load any languages")) {
        _cachedEngine = null;
        throw _missingLanguages();
      }
      throw PlatformException(code: 'OCR_PAGE', message: 'Tesseract 无法识别此页');
    }
    return output.stdout;
  } on ProcessException {
    _cachedEngine = null;
    throw _missingExecutable();
  } on TimeoutException {
    throw PlatformException(code: 'OCR_PAGE', message: '此页文字识别超时');
  }
}

const _cjkLetter = r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]';
final _cjkPunctuationGap = RegExp(
  '(?<=$_cjkLetter)\t(?=\\p{P})|(?<=\\p{P})\t(?=$_cjkLetter)',
  unicode: true,
);

/// Collect the level-5 words under each level-4 line in engine reading order.
/// Level 1 describes the bitmap actually passed to Tesseract, after downscaling.
List<Map<String, Object>> parseTesseractPageLines(String tsv) {
  final lines = <Map<String, Object>>[];
  final words = <String>[];
  var pageWidth = 0, pageHeight = 0;
  ({double x, double y, double w, double h})? bounds;
  PlatformException invalidOutput() =>
      PlatformException(code: 'OCR_PAGE', message: 'Tesseract 返回的文字坐标无效');

  void finishLine() {
    if (words.isEmpty) return;
    final box = bounds;
    if (box == null) throw invalidOutput();
    lines.add({
      // Tabs mark TSV word boundaries, so spacing within a word is preserved.
      'text': pageOcrDisplayText(
        words.join('\t').replaceAll(_cjkPunctuationGap, ''),
      ),
      'x': box.x,
      'y': box.y,
      'w': box.w,
      'h': box.h,
    });
    words.clear();
  }

  for (final row in const LineSplitter().convert(tsv)) {
    final fields = row.split('\t');
    switch (fields.first) {
      case '1':
        if (fields.length < 10 || pageWidth != 0) throw invalidOutput();
        pageWidth = int.tryParse(fields[8]) ?? 0;
        pageHeight = int.tryParse(fields[9]) ?? 0;
        if (pageWidth <= 0 || pageHeight <= 0) throw invalidOutput();
      case '4':
        finishLine();
        if (fields.length < 10 || pageWidth <= 0) throw invalidOutput();
        final left = int.tryParse(fields[6]);
        final top = int.tryParse(fields[7]);
        final width = int.tryParse(fields[8]);
        final height = int.tryParse(fields[9]);
        if (left == null ||
            top == null ||
            width == null ||
            height == null ||
            left < 0 ||
            top < 0 ||
            width < 1 ||
            height < 1 ||
            left + width > pageWidth ||
            top + height > pageHeight) {
          throw invalidOutput();
        }
        bounds = (
          x: left / pageWidth,
          y: top / pageHeight,
          w: width / pageWidth,
          h: height / pageHeight,
        );
      case '5':
        if (fields.length < 12) throw invalidOutput();
        final word = fields.skip(11).join(' ').trim();
        if (word.isNotEmpty) words.add(word);
    }
  }
  if (pageWidth <= 0) throw invalidOutput();
  finishLine();
  return lines;
}

PlatformException _missingExecutable() => PlatformException(
  code: 'OCR_UNAVAILABLE',
  message: '请安装本机 Tesseract OCR 5 并勾选所需语言。自定义安装目录需加入 PATH 后重启阅读器。',
);

PlatformException _missingLanguages() => PlatformException(
  code: 'OCR_UNAVAILABLE',
  message: 'Tesseract 缺少可用文字模型。请在 tessdata 中安装漫画语言，例如简体中文 chi_sim，然后重试。',
);

Future<_Engine> _findEngine() async {
  final env = Platform.environment;
  final folders = {
    if (env['ProgramFiles'] case final root?) '$root/Tesseract-OCR',
    if (env['ProgramFiles(x86)'] case final root?) '$root/Tesseract-OCR',
    if (env['LOCALAPPDATA'] case final root?) '$root/Programs/Tesseract-OCR',
    ...?env['PATH']
        ?.split(';')
        .map((entry) => entry.trim().replaceAll('"', '')),
  };
  for (final folder in folders) {
    // Use an absolute, installed executable. Never run from the comic directory.
    if (folder.isEmpty || !Directory(folder).isAbsolute) continue;
    final exe = File('$folder/tesseract.exe');
    if (!await exe.exists()) continue;
    try {
      final output = await _runTesseract(exe.path, ['--list-langs']);
      if (output.exitCode != 0) throw _missingLanguages();
      final installed = const LineSplitter()
          .convert(output.stdout)
          .map((line) => line.trim())
          .where((line) => RegExp(r'^[a-z]{3}(_[a-z]+)?$').hasMatch(line))
          .where((line) => line != 'osd' && line != 'equ')
          .toSet();
      if (installed.isEmpty) throw _missingLanguages();
      final preferred = [
        'chi_sim',
        'chi_tra',
        'jpn',
        'eng',
      ].where(installed.contains);
      return (
        executable: exe.path,
        languages: preferred.isEmpty ? installed.first : preferred.join('+'),
      );
    } on ProcessException {
      continue;
    } on TimeoutException {
      throw PlatformException(
        code: 'OCR_UNAVAILABLE',
        message: '本机 Tesseract 未响应，请检查安装后重试',
      );
    }
  }
  throw _missingExecutable();
}

// Normalize one bounded frame. The CLI also accepts text files containing
// filenames; only a decoded image may be sent to its standard input.
Future<Uint8List> _pagePng(Uint8List bytes) async {
  if (bytes.isEmpty || bytes.length > 48 * 1024 * 1024) {
    throw PlatformException(code: 'OCR_PAGE', message: '页面为空或超过文字识别的大小限制');
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final pixels = descriptor.width * descriptor.height;
    if (pixels < 1 ||
        pixels > 32 * 1024 * 1024 ||
        math.max(descriptor.width, descriptor.height) > 32767) {
      throw PlatformException(code: 'OCR_PAGE', message: '此页超过文字识别的像素限制');
    }
    final scale = math.min(1.0, math.sqrt((8 * 1024 * 1024) / pixels));
    codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (descriptor.width * scale).round()),
      targetHeight: math.max(1, (descriptor.height * scale).round()),
    );
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png != null) return Uint8List.sublistView(png);
    throw StateError('图像转换失败');
  } on PlatformException {
    rethrow;
  } catch (_) {
    throw PlatformException(code: 'OCR_PAGE', message: '无法解码漫画页');
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

Future<({int exitCode, String stdout, String stderr})> _runTesseract(
  String executable,
  List<String> arguments, {
  Uint8List? input,
}) async {
  final process = await Process.start(executable, arguments);
  const decoder = Utf8Decoder(allowMalformed: true);
  Future<void> writeInput() async {
    try {
      if (input != null) process.stdin.add(input);
      await process.stdin.close();
    } on IOException {
      // A failing engine may close its input early. Read its exit status.
    }
  }

  try {
    final result = await (
      process.exitCode,
      process.stdout.transform(decoder).join(),
      process.stderr.transform(decoder).join(),
      writeInput(),
    ).wait.timeout(Duration(seconds: input == null ? 10 : 90));
    return (exitCode: result.$1, stdout: result.$2, stderr: result.$3);
  } on TimeoutException {
    process.kill();
    rethrow;
  }
}

import 'dart:io';
import 'dart:typed_data';

import '../../../../platform/image_file_save.dart';
import '../../domain/contracts/page_exporter.dart';
import '../../domain/contracts/reader_engine.dart';

typedef PageSaveDialog =
    Future<String?> Function({
      required String name,
      required String extension,
      required Uint8List bytes,
    });

class PageExporterImpl implements PageExporter {
  PageExporterImpl({
    required this._engine,
    required this._shareDirectory,
    PageSaveDialog? saveDialog,
    DateTime Function()? clock,
  }) : _saveDialog = saveDialog ?? _save,
       _clock = clock ?? DateTime.now;

  final ReaderEngine _engine;
  final Directory _shareDirectory;
  final PageSaveDialog _saveDialog;
  final DateTime Function() _clock;

  static Future<String?> _save({
    required String name,
    required String extension,
    required Uint8List bytes,
  }) => saveImageFile(
    dialogTitle: '导出页面原图',
    name: name,
    extension: extension,
    bytes: bytes,
  );

  Future<({Uint8List bytes, String name, String extension, String mime})> _read(
    PageExportRequest request,
  ) async {
    final source = _engine.sourceFor(request.chapterPath);
    final pages = await source.getPages(request.chapterPath);
    if (request.pageIndex < 0 || request.pageIndex >= pages.length) {
      throw const FormatException('该页面已不存在，请重新打开章节');
    }
    final bytes = await source.readPage(request.chapterPath, request.pageIndex);
    final type = _imageType(bytes);
    final name =
        '${safeImageFileTitle(request.title)}-p${(request.pageIndex + 1).toString().padLeft(4, '0')}.${type.$1}';
    return (bytes: bytes, name: name, extension: type.$1, mime: type.$2);
  }

  @override
  Future<bool> save(PageExportRequest request) async {
    final page = await _read(request);
    return await _saveDialog(
          name: page.name,
          extension: page.extension,
          bytes: page.bytes,
        ) !=
        null;
  }

  @override
  Future<SharedPageFile> prepareShare(PageExportRequest request) async {
    final page = await _read(request);
    await _shareDirectory.create(recursive: true);
    // Only our expired staging folders are removed. A share target may still
    // be reading a file after its sheet closes, so no immediate deletion.
    final cutoff = _clock().subtract(const Duration(hours: 24));
    await for (final entry in _shareDirectory.list(followLinks: false)) {
      if (entry is! Directory ||
          !entry.path.split(Platform.pathSeparator).last.startsWith('page-')) {
        continue;
      }
      try {
        if ((await entry.stat()).modified.isBefore(cutoff)) {
          await entry.delete(recursive: true);
        }
      } on FileSystemException catch (_) {
        // Cleanup cannot invalidate the newly requested page export.
      }
    }
    final folder = await _shareDirectory.createTemp('page-');
    try {
      final file = File('${folder.path}/${page.name}');
      await file.writeAsBytes(page.bytes, flush: true);
      return SharedPageFile(file.path, page.mime);
    } catch (_) {
      await folder.delete(recursive: true);
      rethrow;
    }
  }

  static (String, String) _imageType(Uint8List bytes) {
    bool at(int offset, List<int> signature) =>
        bytes.length >= offset + signature.length &&
        Iterable<int>.generate(
          signature.length,
        ).every((i) => bytes[offset + i] == signature[i]);
    if (at(0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
      return ('png', 'image/png');
    }
    if (at(0, [0xff, 0xd8, 0xff])) return ('jpg', 'image/jpeg');
    if (at(0, [0x47, 0x49, 0x46, 0x38]) &&
        (at(4, [0x37, 0x61]) || at(4, [0x39, 0x61]))) {
      return ('gif', 'image/gif');
    }
    if (at(0, [0x52, 0x49, 0x46, 0x46]) && at(8, [0x57, 0x45, 0x42, 0x50])) {
      return ('webp', 'image/webp');
    }
    if (at(0, [0x42, 0x4d])) return ('bmp', 'image/bmp');
    if (at(4, [0x66, 0x74, 0x79, 0x70])) {
      final header = String.fromCharCodes(bytes.take(64));
      if (header.contains('avif') || header.contains('avis')) {
        return ('avif', 'image/avif');
      }
    }
    throw const FormatException('无法识别页面图片格式，请重试或跳过损坏页面');
  }
}

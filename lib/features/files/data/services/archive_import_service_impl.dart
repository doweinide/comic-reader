import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';

import '../../../../platform/pdf_renderer.dart';
import '../../domain/contracts/archive_import_service.dart';
import '../../domain/contracts/file_system_service.dart';
import '../../domain/utils/comic_file_rules.dart';
import '../archive/comic_archive.dart';

class ArchiveImportServiceImpl implements ArchiveImportService {
  ArchiveImportServiceImpl({
    required FileSystemService fileSystem,
    required Directory storageDirectory,
  }) : _fs = fileSystem,
       _storage = storageDirectory;

  final FileSystemService _fs;
  final Directory _storage;

  @override
  Future<List<String>> pickArchives() async {
    // Android's MIME map can hide valid files such as CB7 or CBR.
    final extensions = Platform.isAndroid
        ? null
        : ComicFileRules.pickerExtensions;
    final selection = await FilePicker.pickFiles(
      dialogTitle: '打开漫画文件',
      type: extensions == null ? FileType.any : FileType.custom,
      allowedExtensions: extensions,
      withData: false,
      allowMultiple: true,
    );
    return selection?.paths.whereType<String>().toList() ?? const [];
  }

  @override
  Future<ImportedArchive> importArchive(
    String path, {
    Uint8List? accessBookmark,
  }) async {
    var accessing = false;
    try {
      if (accessBookmark?.isNotEmpty == true) {
        accessing = await DesktopDrop.instance
            .startAccessingSecurityScopedResource(bookmark: accessBookmark!);
      }
      return await _copyArchive(path);
    } finally {
      if (accessing) {
        await DesktopDrop.instance.stopAccessingSecurityScopedResource(
          bookmark: accessBookmark!,
        );
      }
    }
  }

  Future<ImportedArchive> _copyArchive(String path) async {
    final entry = await _fs.stat(path);
    if (entry == null) throw const FormatException('文件不存在或没有访问权限');
    if (!ComicFileRules.isArchiveEntry(entry)) {
      throw const FormatException(
        '请选择 PDF、EPUB、ZIP/CBZ、RAR/CBR、7Z/CB7、TAR/CBT 或压缩 TAR 漫画',
      );
    }

    // Refresh SAF snapshots from current bytes: equal size/mtime metadata does
    // not prove that a document provider's cached content is still current.
    final fs = _fs;
    if (path.startsWith('content://') && fs is FileContentHashing) {
      await (fs as FileContentHashing).contentSha256(path);
    }
    // SAF URIs are localized by the platform service, never passed to File.
    final localPath = await _fs.cacheFile(path);
    await _storage.create(recursive: true);
    if (await FileSystemEntity.type(_storage.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FormatException('书库导入目录无效');
    }
    final stage = await _storage.createTemp('.import-');
    try {
      final extension = ComicFileRules.managedArchiveExtension(entry.name);
      final staged = File('${stage.path}/archive.$extension');
      await File(localPath).openRead().pipe(staged.openWrite());
      // Count pages without decoding or extracting the book.
      final pageCount = await validateComicArchive(staged.path);
      final digest = await sha256.bind(staged.openRead()).first;
      final directory = Directory('${_storage.path}/$digest');
      await directory.create(recursive: true);
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const FormatException('书库文件夹无效');
      }
      // SyncKeys uses the source basename as the cross-device book identity.
      // Keep it content-specific as well as stable across source renames.
      final target = File('${directory.path}/$digest.$extension');
      final type = await FileSystemEntity.type(target.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        await staged.rename(target.path);
      } else if (type != FileSystemEntityType.file ||
          await sha256.bind(target.openRead()).first != digest) {
        throw const FormatException('书库中已有损坏或无效的漫画副本');
      }
      final stat = await target.stat();
      return ImportedArchive(
        path: target.path,
        title: ComicFileRules.stripArchiveExtension(entry.name),
        pageCount: pageCount,
        size: stat.size,
        modifiedAt: stat.modified,
        contentHash: digest.toString(),
      );
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }
}

Future<int> validateComicArchive(
  String path, {
  bool verifyContents = false,
  String? sourceName,
}) async {
  // A folder import may stage a standalone book as an extensionless payload.
  if (ComicFileRules.isPdfPath(sourceName ?? path)) {
    return PdfRenderer.pageCount(path, verify: verifyContents);
  }
  final count = await Isolate.run(
    () => _countPages(path, verifyContents, sourceName),
  );
  if (count == 0) throw const FormatException('压缩包中没有可阅读的图片');
  return count;
}

int _countPages(String path, bool verifyContents, String? sourceName) {
  final pages = indexComicArchive(
    path,
    sourceName: sourceName,
    verifyNative: verifyContents,
  ).where((entry) => entry.isPage);
  if (verifyContents) {
    for (final page in pages) {
      if (page.nativeFormat == null) readComicArchiveEntry(path, page);
    }
  }
  return pages.length;
}

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../../platform/pdf_renderer.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../../core/utils/logger.dart';
import '../../../../shared/widgets/image_region_decoder.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../reader/data/datasources/archive_comic_source.dart';
import '../../../reader/data/datasources/folder_comic_source.dart';
import '../../../reader/domain/contracts/comic_source.dart';
import '../../domain/contracts/thumbnail_service.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';

typedef ComicThumbnail = ({String path, DateTime modified, int size});

/// 读取本机缓存文件及其版本，用于刷新同路径封面。
Future<ComicThumbnail?> statThumbnail(ThumbnailService service, int id) async {
  final path = await service.pathFor(id);
  final stat = await File(path).stat();
  if (stat.type != FileSystemEntityType.file) return null;
  return (path: path, modified: stat.modified, size: stat.size);
}

/// 从记录的原封面或首章首页生成 PNG 缩略图。
class ThumbnailServiceImpl implements ThumbnailService {
  ThumbnailServiceImpl({FileSystemService? fileSystem, required this.directory})
    : _fileSystem = fileSystem ?? const FileSystemServiceImpl();

  final FileSystemService _fileSystem;
  final Directory directory;
  final _generating = <int, Future<bool>>{};

  static const int thumbnailWidth = ThumbnailService.thumbnailWidth;
  static const _cacheVersion = 2;
  static const _maxHeight = 4096.0;

  File _currentFile(int id) =>
      File('${directory.path}/$id.v$_cacheVersion.png');

  File _legacyFile(int id) => File('${directory.path}/$id.png');

  @override
  Future<String> pathFor(int comicId) async {
    final current = _currentFile(comicId);
    final legacy = _legacyFile(comicId);
    if (await legacy.exists() && !await current.exists()) return legacy.path;
    return current.path;
  }

  @override
  Future<bool> exists(int comicId) async => _currentFile(comicId).exists();

  @override
  Future<bool> generate(
    Comic comic,
    Chapter? firstChapter, {
    bool force = false,
  }) async {
    final id = comic.id;
    final pending = _generating[id];
    if (!force && pending != null) return pending;
    final generation = () async {
      // A source change detected during a backfill must publish the newer
      // rendition after the in-flight one.
      if (pending != null) await pending;
      return _generate(comic, firstChapter, force: force);
    }();
    _generating[id] = generation;
    try {
      return await generation;
    } finally {
      if (identical(_generating[id], generation)) _generating.remove(id);
    }
  }

  Future<bool> _generate(
    Comic comic,
    Chapter? firstChapter, {
    required bool force,
  }) async {
    try {
      final file = _currentFile(comic.id);
      if (!force && await file.exists()) return true;

      final thumbnail = await _loadThumbnail(comic, firstChapter);
      if (thumbnail == null) return false;
      // A managed library already exists. An in-flight thumbnail from an old
      // session must not recreate its root after that library is renamed.
      await directory.create();
      final stage = await directory.createTemp('.cover-');
      try {
        final stagedFile = File('${stage.path}/cover.png');
        await stagedFile.writeAsBytes(thumbnail);
        await stagedFile.rename(file.path);
      } finally {
        try {
          await stage.delete(recursive: true);
        } on FileSystemException {
          // The cache may have been cleared or moved while generating.
        }
      }
      await FileImage(file).evict();
      final legacy = _legacyFile(comic.id);
      try {
        if (await legacy.exists()) await legacy.delete();
      } on FileSystemException {
        // Failure to remove an obsolete cache must not hide the new cover.
      }
      return true;
    } catch (e, s) {
      AppLogger.w('缩略图生成失败：${comic.title}', e, s);
      return false;
    }
  }

  Future<Uint8List?> _loadThumbnail(Comic comic, Chapter? firstChapter) async {
    // 优先：扫描记录的封面原图（SAF 路径走 fileSystem 读取）
    final coverPath = comic.coverPath;
    if (coverPath != null && coverPath.isNotEmpty) {
      try {
        if (await _fileSystem.exists(coverPath)) {
          return await _resize(await _fileSystem.readFile(coverPath));
        }
      } catch (_) {
        // 落回首章节首页
      }
    }
    // 回退：首章节第一页
    if (firstChapter == null) return null;
    try {
      if (ComicFileRules.isPdfPath(firstChapter.path)) {
        final local = await _fileSystem.cacheFile(firstChapter.path);
        // Already a bounded PNG. Avoid decoding and encoding a second time.
        return await PdfRenderer.render(local, 0, maxEdge: 512);
      }
      final ComicSource source;
      if (ComicFileRules.isArchivePath(firstChapter.path)) {
        source = ArchiveComicSource(localize: _fileSystem.cacheFile);
      } else {
        source = FolderComicSource(_fileSystem);
      }
      final pages = await source.getPages(firstChapter.path);
      if (pages.isEmpty) return null;
      return await _resize(await source.readPage(firstChapter.path, 0));
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _resize(Uint8List bytes) async {
    final image = await decodeImageRegion(
      pages: [bytes],
      axis: Axis.vertical,
      crop: const Rect.fromLTRB(0, 0, 1, 1),
      targetPixels: Size(thumbnailWidth.toDouble(), _maxHeight),
    );
    if (image == null) return null;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  /// 删除全部缩略图缓存（设置入口）
  @override
  Future<void> clearAll() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }

  /// 后台批量生成（扫描完成后调用）
  ///
  /// 逐本串行，避免解码洪峰；失败跳过不阻塞。
  @override
  Future<int> generateForLibrary(
    List<Comic> comics,
    Map<int, Chapter> firstChapters,
  ) async {
    var generated = 0;
    for (final comic in comics) {
      if (await exists(comic.id)) continue;
      if (await generate(comic, firstChapters[comic.id])) {
        generated++;
      }
    }
    return generated;
  }
}

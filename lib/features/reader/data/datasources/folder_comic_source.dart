import 'dart:typed_data';

import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/shared/utils/natural_sort.dart';

import '../../domain/contracts/comic_source.dart';

/// 文件夹漫画数据源（Phase 4）
///
/// 章节是一个包含图片的目录：列出图片（过滤非图片 / 隐藏 / 临时文件），
/// 自然排序后按索引读取字节（Android SAF 经由 [FileSystemService]）。
/// 压缩包章节（ZIP / CBZ）由 Phase 6 的 ArchiveSource 实现。
class FolderComicSource implements ComicSource {
  FolderComicSource(this._fileSystem);

  final FileSystemService _fileSystem;
  static const int _maxCachedChapters = 8;
  static final _pageCache = <String, List<PageEntry>>{};
  static final _pendingPages = <String, Future<List<PageEntry>>>{};

  static void invalidate(String path) {
    _pageCache.remove(path);
    _pendingPages.remove(path);
  }

  static void closeAll() {
    _pageCache.clear();
    _pendingPages.clear();
  }

  @override
  Future<List<PageEntry>> getPages(String chapterPath) {
    final cached = _pageCache.remove(chapterPath);
    if (cached != null) {
      _pageCache[chapterPath] = cached;
      return Future.value(cached);
    }
    final pending = _pendingPages[chapterPath];
    if (pending != null) return pending;

    late final Future<List<PageEntry>> request;
    request = _readDirectoryPages(chapterPath)
        .then((pages) {
          // A relisted chapter may have a newer request after invalidation.
          if (identical(_pendingPages[chapterPath], request)) {
            _pageCache[chapterPath] = pages;
            if (_pageCache.length > _maxCachedChapters) {
              _pageCache.remove(_pageCache.keys.first);
            }
          }
          return pages;
        })
        .whenComplete(() {
          if (identical(_pendingPages[chapterPath], request)) {
            _pendingPages.remove(chapterPath);
          }
        });
    _pendingPages[chapterPath] = request;
    return request;
  }

  Future<List<PageEntry>> _readDirectoryPages(String chapterPath) async {
    final entries = await _fileSystem.listDirectory(
      chapterPath,
      includeMetadata: false,
    );
    final images =
        entries
            .where(
              (e) =>
                  e.type != FileEntryType.directory &&
                  !_isIgnored(e.name) &&
                  _isImage(e.name),
            )
            .toList()
          ..sort((a, b) => naturalCompare(a.name, b.name));

    return List<PageEntry>.unmodifiable([
      for (final (index, image) in images.indexed)
        PageEntry(
          index: index,
          name: image.name,
          size: image.size,
          filePath: image.path,
        ),
    ]);
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    final pages = await getPages(chapterPath);
    if (pageIndex < 0 || pageIndex >= pages.length) {
      throw RangeError('页码越界：$pageIndex / ${pages.length}');
    }
    final pagePath =
        pages[pageIndex].filePath ??
        _joinPath(chapterPath, pages[pageIndex].name);
    return _fileSystem.readFile(pagePath);
  }

  @override
  Future<void> dispose() async {}

  // ---------------- 过滤策略（与扫描器一致） ----------------

  static const Set<String> _imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'avif',
  };

  bool _isIgnored(String name) =>
      name.startsWith('.') ||
      name.startsWith('__MACOSX') ||
      name.endsWith('~') ||
      name.endsWith('.tmp') ||
      name.endsWith('.part');

  bool _isImage(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return false;
    return _imageExtensions.contains(name.substring(dot + 1).toLowerCase());
  }

  String _joinPath(String dir, String name) =>
      dir.endsWith('/') ? '$dir$name' : '$dir/$name';
}

import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import '../../../../platform/pdf_renderer_stub.dart'
    if (dart.library.ui) '../../../../platform/pdf_renderer.dart';
import '../../../files/data/archive/comic_archive.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../domain/contracts/comic_source.dart';

class _ArchiveIndex {
  _ArchiveIndex(this.revision, this.pages, this.read, {this.pdfPath});

  final String? pdfPath;

  final String revision;
  final List<PageEntry> pages;
  final Future<Uint8List> Function(int index) read;

  static Future<_ArchiveIndex> load(
    String path,
    String revision, {
    required String sourceName,
  }) async {
    if (ComicFileRules.isPdfPath(sourceName)) {
      final count = await PdfRenderer.pageCount(path);
      return _ArchiveIndex(
        revision,
        List.unmodifiable([
          for (var i = 0; i < count; i++)
            PageEntry(index: i, name: '${i + 1}.png', sourceKey: 'pdf:$i'),
        ]),
        (i) => PdfRenderer.render(path, i),
        pdfPath: path,
      );
    }
    final entries = await _buildPageIndexInBackground(path, sourceName);
    return _ArchiveIndex(
      revision,
      List.unmodifiable([
        for (final (i, file) in entries.indexed)
          PageEntry(
            index: i,
            name: file.basename,
            sourceKey: file.name,
            size: file.size,
          ),
      ]),
      (i) => _readArchiveEntryInBackground(path, entries[i]),
    );
  }
}

typedef _PageKey = ({int index, DocumentPreview? preview});

class _ArchiveSession {
  _ArchiveSession({required this.index});

  final _ArchiveIndex index;
  final Map<_PageKey, Uint8List> _pageBytesCache = {};
  final Map<_PageKey, Future<Uint8List>> pending = {};

  Uint8List? getCachedPage(_PageKey key) {
    final cached = _pageBytesCache.remove(key);
    if (cached != null) _pageBytesCache[key] = cached;
    return cached;
  }

  void cachePage(_PageKey key, Uint8List bytes) {
    if (bytes.length > ArchiveComicSource._byteCacheLimit) return;
    _pageBytesCache[key] = bytes;
    // Keep a screenful of thumbnails without evicting the neighboring reading
    // pages. Both renditions still share the global byte budget.
    final limit = key.preview == DocumentPreview.thumbnail ? 48 : 8;
    final peers = _pageBytesCache.keys.where((k) => k.preview == key.preview);
    if (peers.length > limit) _pageBytesCache.remove(peers.first);
    ArchiveComicSource._trimBytes();
  }

  int get byteSize =>
      _pageBytesCache.values.fold(0, (sum, bytes) => sum + bytes.length);
  void evictOldest() {
    if (_pageBytesCache.isNotEmpty) {
      _pageBytesCache.remove(_pageBytesCache.keys.first);
    }
  }
}

/// 单文件漫画共用版本索引、并发请求合并与热点页缓存。
/// 归档在后台 isolate 按需读条目，PDF 在平台后台线程按物理页渲染。
/// - Android SAF：[localize] 把 content:// 物化为本地缓存文件再随机读
class ArchiveComicSource implements DocumentPageSource {
  ArchiveComicSource({Future<String> Function(String path)? localize})
    : _localize = localize ?? _identityLocalize;

  /// 路径物化：非本地路径（SAF content://）→ 本地缓存文件
  final Future<String> Function(String path) _localize;

  static Future<String> _identityLocalize(String path) async => path;

  static const int _maxIndexedArchives = 6;

  /// archivePath → session（包含索引与热点页缓存）
  static final List<(String, _ArchiveSession)> _archiveSessions = [];
  static final Map<String, Future<_ArchiveSession>> _pendingSessions = {};
  static int _cacheGeneration = 0;
  static int _byteCacheLimit = 16 * 1024 * 1024;

  static int get cachedByteSize =>
      _archiveSessions.fold(0, (sum, entry) => sum + entry.$2.byteSize);

  static void configureByteCache(int bytes) {
    _byteCacheLimit = bytes.clamp(0, 1 << 40);
    _trimBytes();
  }

  static void clearByteCache() {
    _cacheGeneration++;
    for (final entry in _archiveSessions) {
      entry.$2._pageBytesCache.clear();
    }
  }

  static void _trimBytes() {
    while (cachedByteSize > _byteCacheLimit) {
      final session = _archiveSessions
          .where((entry) => entry.$2.byteSize > 0)
          .firstOrNull;
      if (session == null) break;
      session.$2.evictOldest();
    }
  }

  static void invalidate(String path) {
    _archiveSessions.removeWhere((entry) => entry.$1 == path);
    _pendingSessions.remove(path);
  }

  Future<_ArchiveSession> _sessionOf(String archivePath) {
    final pending = _pendingSessions[archivePath];
    if (pending != null) return pending;
    // Register before localizing SAF or stat'ing the file. Invalidating this
    // path must also detach a request that has not started building its index.
    final generation = _cacheGeneration;
    late Future<_ArchiveSession> result;
    bool current() =>
        generation == _cacheGeneration &&
        identical(_pendingSessions[archivePath], result);
    result = _resolveSession(archivePath, current).whenComplete(() {
      if (identical(_pendingSessions[archivePath], result)) {
        _pendingSessions.remove(archivePath);
      }
    });
    _pendingSessions[archivePath] = result;
    return result;
  }

  Future<_ArchiveSession> _resolveSession(
    String archivePath,
    bool Function() isCurrent,
  ) async {
    final localPath = await _localize(archivePath);
    final stat = await File(localPath).stat();
    final revision =
        '${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}';
    if (isCurrent()) {
      final cached = _archiveSessions
          .where((entry) => entry.$1 == archivePath)
          .firstOrNull;
      if (cached != null) {
        _archiveSessions.remove(cached);
        if (cached.$2.index.revision == revision) {
          _archiveSessions.add(cached);
          return cached.$2;
        }
      }
    }
    return _loadSession(archivePath, localPath, revision, isCurrent);
  }

  Future<_ArchiveSession> _loadSession(
    String archivePath,
    String localPath,
    String revision,
    bool Function() isCurrent,
  ) async {
    final index = await _ArchiveIndex.load(
      localPath,
      revision,
      sourceName: archivePath,
    );
    final session = _ArchiveSession(index: index);

    if (!isCurrent()) return session;
    _archiveSessions.add((archivePath, session));
    while (_archiveSessions.length > _maxIndexedArchives) {
      _archiveSessions.removeAt(0);
    }
    return session;
  }

  /// Zip Path Traversal 防护：拒绝绝对路径与 `..` 上跳 entry
  static bool isSafeEntryName(String name) => isSafeComicArchiveName(name);

  @override
  Future<List<PageEntry>> getPages(String archivePath) async =>
      (await _sessionOf(archivePath)).index.pages;

  @override
  Future<({int width, int height})?> pagePixelSize(
    String path,
    int index,
  ) async {
    if (!ComicFileRules.isPdfPath(path)) return null;
    final session = await _sessionOf(path);
    RangeError.checkValidIndex(index, session.index.pages);
    return PdfRenderer.pageSize(session.index.pdfPath!, index);
  }

  @override
  Future<Uint8List> readPreview(
    String path,
    int index, {
    DocumentPreview size = DocumentPreview.thumbnail,
  }) => _read(path, index, preview: size);

  @override
  Future<Uint8List> readPage(String path, int index) => _read(path, index);

  Future<Uint8List> _read(
    String archivePath,
    int pageIndex, {
    DocumentPreview? preview,
  }) async {
    final session = await _sessionOf(archivePath);
    final index = session.index;
    if (pageIndex < 0 || pageIndex >= index.pages.length) {
      throw RangeError('页码越界：$pageIndex / ${index.pages.length}');
    }
    final pdf = index.pdfPath;
    final key = (index: pageIndex, preview: pdf == null ? null : preview);
    final cached = session.getCachedPage(key);
    if (cached != null) return cached;

    final pending = session.pending[key];
    if (pending != null) return pending;
    final generation = _cacheGeneration;
    late Future<Uint8List> result;
    final read = preview != null && pdf != null
        ? PdfRenderer.render(
            pdf,
            pageIndex,
            maxEdge: preview.maxEdge,
            preview: true,
          )
        : index.read(pageIndex);
    result = read
        .then((bytes) {
          if (generation == _cacheGeneration &&
              _archiveSessions.any((entry) => identical(entry.$2, session))) {
            session.cachePage(key, bytes);
          }
          return bytes;
        })
        .whenComplete(() {
          if (identical(session.pending[key], result)) {
            session.pending.remove(key);
          }
        });
    session.pending[key] = result;
    return result;
  }

  @override
  Future<void> dispose() async {
    // 索引为静态缓存（跨实例复用），不在此清空
  }

  /// 关闭全部索引缓存（阅读器退出 / 测试清理）
  static void closeAll() {
    _cacheGeneration++;
    _pendingSessions.clear();
    _archiveSessions.clear();
  }
}

Future<List<ComicArchiveEntry>> _buildPageIndexInBackground(
  String path,
  String sourceName,
) => Isolate.run(
  () => indexComicArchive(
    path,
    sourceName: sourceName,
  ).where((entry) => entry.isPage).toList(),
);

Future<Uint8List> _readArchiveEntryInBackground(
  String localPath,
  ComicArchiveEntry entry,
) => Isolate.run(() => readComicArchiveEntry(localPath, entry));

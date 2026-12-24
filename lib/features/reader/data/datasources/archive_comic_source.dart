import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import '../../../files/data/archive/comic_archive.dart';
import '../../domain/contracts/comic_source.dart';

class _ArchiveIndex {
  _ArchiveIndex({
    required this.localPath,
    required this.entries,
    required this.revision,
  });

  final String localPath;
  final List<ComicArchiveEntry> entries;
  final String revision;

  // Warm lookups also run for per-page cache keys. Share one projection per
  // index revision so a single page request never rebuilds the chapter list.
  late final pages = List<PageEntry>.unmodifiable([
    for (final (pageIndex, file) in entries.indexed)
      PageEntry(
        index: pageIndex,
        name: file.basename,
        sourceKey: file.name,
        size: file.size,
      ),
  ]);
}

class _ArchiveSession {
  _ArchiveSession({required this.index});

  final _ArchiveIndex index;
  final Map<int, Uint8List> _pageBytesCache = {};
  final List<int> _lruPages = [];
  final Map<int, Future<Uint8List>> pending = {};

  static const int _maxCachedPages = 8;

  Uint8List? getCachedPage(int pageIndex) {
    final cached = _pageBytesCache[pageIndex];
    if (cached == null) return null;
    _lruPages.remove(pageIndex);
    _lruPages.add(pageIndex);
    return cached;
  }

  void cachePage(int pageIndex, Uint8List bytes) {
    if (bytes.length > ArchiveComicSource._byteCacheLimit) return;
    _pageBytesCache[pageIndex] = bytes;
    _lruPages.remove(pageIndex);
    _lruPages.add(pageIndex);
    while (_lruPages.length > _maxCachedPages) {
      final evicted = _lruPages.removeAt(0);
      _pageBytesCache.remove(evicted);
    }
    ArchiveComicSource._trimBytes();
  }

  int get byteSize =>
      _pageBytesCache.values.fold(0, (sum, bytes) => sum + bytes.length);
  void evictOldest() {
    if (_lruPages.isNotEmpty) _pageBytesCache.remove(_lruPages.removeAt(0));
  }
}

/// ZIP / CBZ 漫画数据源（Phase 6）
///
/// - 目录扫描：后台 isolate 解析 Central Directory，避免超大 ZIP 阻塞 UI 线程
/// - 单页读取：后台 isolate 读取目标 entry，避免 6500+ 页大包首开卡死
/// - 安全：Zip Path Traversal（`../`）entry 直接拒绝
/// - 索引缓存：最近 [_maxIndexedArchives] 个压缩包缓存页目录
/// - Android SAF：[localize] 把 content:// 物化为本地缓存文件再随机读
class ArchiveComicSource implements ComicSource {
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
      entry.$2._lruPages.clear();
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
    final entries = await _buildPageIndexInBackground(localPath);
    final index = _ArchiveIndex(
      localPath: localPath,
      revision: revision,
      entries: entries,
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
  Future<Uint8List> readPage(String archivePath, int pageIndex) async {
    final session = await _sessionOf(archivePath);
    final index = session.index;
    if (pageIndex < 0 || pageIndex >= index.entries.length) {
      throw RangeError('页码越界：$pageIndex / ${index.entries.length}');
    }
    final cached = session.getCachedPage(pageIndex);
    if (cached != null) return cached;

    final pending = session.pending[pageIndex];
    if (pending != null) return pending;
    final generation = _cacheGeneration;
    late Future<Uint8List> result;
    result =
        _readArchiveEntryInBackground(index.localPath, index.entries[pageIndex])
            .then((bytes) {
              if (generation == _cacheGeneration &&
                  _archiveSessions.any(
                    (entry) => identical(entry.$2, session),
                  )) {
                session.cachePage(pageIndex, bytes);
              }
              return bytes;
            })
            .whenComplete(() {
              if (identical(session.pending[pageIndex], result)) {
                session.pending.remove(pageIndex);
              }
            });
    session.pending[pageIndex] = result;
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

Future<List<ComicArchiveEntry>> _buildPageIndexInBackground(String path) =>
    Isolate.run(
      () => indexComicArchive(path).where((entry) => entry.isPage).toList(),
    );

Future<Uint8List> _readArchiveEntryInBackground(
  String localPath,
  ComicArchiveEntry entry,
) => Isolate.run(() => readComicArchiveEntry(localPath, entry));

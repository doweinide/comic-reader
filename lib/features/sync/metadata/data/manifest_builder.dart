import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../../core/database/app_database.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../data/local/sync_comic_index.dart';
import '../../domain/entities/manifest.dart';
import '../../domain/sync_exception.dart';
import '../../domain/sync_keys.dart';

/// File manifests use source basenames across devices. A private source hides
/// its key. Identical public archives can supply a file from a representative.
class ManifestLibraryIndex {
  ManifestLibraryIndex(Iterable<ComicRow> comics) {
    for (final comic in comics) {
      final key = SyncKeys.comicSyncKey(comic.sourcePath);
      entries.putIfAbsent(key, () => comic);
      if (comic.isPrivate) {
        if (hidden.add(key)) entries[key] = comic;
      } else if (!visible.add(key)) {
        ambiguous.add(key);
        _duplicates.putIfAbsent(key, () => [entries[key]!]).add(comic);
      }
    }
    ambiguous.removeAll(hidden);
    visible.removeAll(hidden);
    visible.removeAll(ambiguous);
  }

  final entries = <String, ComicRow>{};
  final visible = <String>{};
  final hidden = <String>{};
  final ambiguous = <String>{};
  final _duplicates = <String, List<ComicRow>>{};
  final identicalArchiveSamples = <String, String>{};

  bool hasSameSources(ManifestLibraryIndex other, String key) {
    final first = _duplicates[key] ?? [?entries[key]];
    final second = other._duplicates[key] ?? [?other.entries[key]];
    if (first.length != second.length) return false;
    final paths = {for (final copy in first) copy.id: copy.sourcePath};
    return second.every((copy) => paths[copy.id] == copy.sourcePath);
  }

  ComicRow? resolve(String key) {
    if (ambiguous.contains(key)) {
      throw SyncHttpException('多本公开漫画的来源同名「$key」，请先区分来源名称再同步', 409);
    }
    return entries[key];
  }
}

/// Manifest 构建器（Phase 10）
///
/// 从漫画库索引（comics / chapters）构建文件清单：
/// - 文件夹章节 → 图片文件列表
/// - 压缩包章节 → 单文件（zip / cbz）
/// ref = base64url("chapterId\0fileName")，下载端点据此定位文件
/// （拒绝任意路径，防路径穿越）。
///
/// 文件访问统一走 [FileSystemService]：Android 端章节路径是 SAF 文档 Uri
/// （content://），dart:io 的 Directory / File 无法访问，
/// 直接用会在 Manifest 里产出空文件列表（同步误判"已是最新"）。
class ManifestBuilder {
  ManifestBuilder(this._db, [this._fs = const FileSystemServiceImpl()]);

  final AppDatabase _db;
  final FileSystemService _fs;

  static const imageExtensions = ComicFileRules.imageExtensions;

  static const archiveExtensions = ComicFileRules.archiveExtensions;

  static bool isArchivePath(String path) =>
      archiveExtensions.contains(_extensionOf(path));

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  // ---------------- 文件引用编解码 ----------------

  static String encodeFileRef(int chapterId, String fileName) =>
      base64Url.encode(utf8.encode('$chapterId\x00$fileName'));

  /// 解码文件引用；非法格式返回 null
  static (int, String)? decodeFileRef(String ref) {
    try {
      final decoded = utf8.decode(base64Url.decode(ref));
      final sep = decoded.indexOf('\x00');
      if (sep <= 0 || sep == decoded.length - 1) return null;
      final chapterId = int.tryParse(decoded.substring(0, sep));
      final fileName = decoded.substring(sep + 1);
      if (chapterId == null || !_isSafeSegment(fileName)) return null;
      return (chapterId, fileName);
    } catch (_) {
      return null;
    }
  }

  /// 文件名安全校验（拒绝路径分隔符与上跳）
  static bool _isSafeSegment(String name) =>
      name.isNotEmpty &&
      !name.contains('/') &&
      !name.contains('\\') &&
      name != '.' &&
      name != '..';

  /// 按 syncKey 查找漫画（sourcePath 基名匹配）
  Future<ComicRow?> findComicBySyncKey(
    String syncKey, {
    bool forWrite = false,
  }) async {
    if (forWrite) {
      // Reading identical copies is safe. Replacing one of two independent
      // sources would select a destination that the user never chose.
      return ManifestLibraryIndex(
        await SyncComicIndex.sources(_db, syncKey),
      ).resolve(syncKey);
    }
    return (await libraryIndex(onlyKey: syncKey)).resolve(syncKey);
  }

  Future<ManifestLibraryIndex> libraryIndex({
    String? onlyKey,
    void Function()? check,
  }) async {
    final index = await _readSources(onlyKey);
    final verified = <String, String>{};
    for (final entry in index._duplicates.entries) {
      final key = entry.key;
      if (!index.ambiguous.contains(key)) continue;
      check?.call();
      final digest = await _identicalArchiveSample(entry.value);
      if (digest != null) verified[key] = digest;
    }
    if (verified.isEmpty) return index;
    index.identicalArchiveSamples.addAll(verified);
    return refreshLibraryIndex(index, onlyKey: onlyKey);
  }

  Future<ManifestLibraryIndex> _readSources(String? onlyKey) async =>
      ManifestLibraryIndex(
        onlyKey == null
            ? await _db.comicDao.getAll()
            : await SyncComicIndex.sources(_db, onlyKey),
      );

  /// A completed request may be polled after a book is removed, hidden or
  /// renamed. Publish current rows and reuse proof only for the same sources.
  Future<ManifestLibraryIndex> refreshLibraryIndex(
    ManifestLibraryIndex index, {
    String? onlyKey,
  }) async {
    final current = await _readSources(onlyKey);
    for (final entry in index.identicalArchiveSamples.entries) {
      final key = entry.key;
      final copies = current._duplicates[key];
      if (copies == null || !current.ambiguous.contains(key)) continue;
      if (!index.hasSameSources(current, key)) continue;
      current.identicalArchiveSamples[key] = entry.value;
      current.ambiguous.remove(key);
      current.visible.add(key);
      current.entries[key] = copies.reduce((a, b) => a.id < b.id ? a : b);
    }
    return current;
  }

  /// Compare bounded samples only for same-key archives. Folder books, absent
  /// sources and competing editions stay ambiguous, including stale hash rows.
  Future<String?> _identicalArchiveSample(List<ComicRow> copies) async {
    final sources = <String, ({int size, DateTime? mtime})>{};
    final ids = copies.map((comic) => comic.id).toSet();
    final chapters = _db.select(_db.chapters)
      ..where((c) => c.comicId.isIn(ids));
    final paths = <int, String>{};
    int? size;
    try {
      for (final chapter in await chapters.get()) {
        if (paths.containsKey(chapter.comicId) ||
            !isArchivePath(chapter.path)) {
          return null;
        }
        paths[chapter.comicId] = chapter.path;
        final info = await _fs.stat(chapter.path);
        if (info == null ||
            info.size <= 0 ||
            (size != null && info.size != size)) {
          return null;
        }
        size = info.size;
        sources[chapter.path] = (size: info.size, mtime: info.modifiedAt);
      }
      if (paths.length != copies.length) return null;
      String? common;
      for (final path in sources.keys) {
        final digest = (await sampleHashPath(path)).hash;
        if (common != null && digest != common) return null;
        common = digest;
      }
      // A source may change while other candidates are being sampled.
      for (final entry in sources.entries) {
        final now = await _fs.stat(entry.key);
        if (now == null ||
            (size: now.size, mtime: now.modifiedAt) != entry.value) {
          return null;
        }
      }
      final current = await chapters.get();
      return current.length == paths.length &&
              current.every((chapter) => paths[chapter.comicId] == chapter.path)
          ? common
          : null;
    } on SyncHttpException catch (error) {
      if (error.statusCode != 409) rethrow;
      return null;
    } on Exception {
      return null;
    }
  }

  /// 构建漫画 Manifest（含下载 ref）；漫画不存在返回 null
  Future<ComicManifest?> manifestBySyncKey(String syncKey) async {
    final comic = await findComicBySyncKey(syncKey);
    if (comic == null) return null;
    return manifestForComic(comic);
  }

  /// 本地 Manifest（无 ref，比对用）
  Future<ComicManifest?> localManifest(String syncKey) async {
    final comic = await findComicBySyncKey(syncKey);
    if (comic == null) return null;
    return manifestForComic(comic, withRefs: false);
  }

  /// 按指定名称读取完整内容摘要。
  ///
  /// 不复用章节 MD5 或名称/大小/mtime 摘要；不跨次缓存内容摘要，避免
  /// 等长且保留 mtime 的外部修改漏检。每章只列目录一次，文件依次流式读取。
  Future<Map<String, String>> chapterFileHashes(
    String syncKey,
    String chapterSortKey,
    Set<String> fileNames, {
    void Function()? check,
  }) async {
    if (fileNames.isEmpty) return const {};
    final comic = await findComicBySyncKey(syncKey);
    if (comic == null) throw StateError('本地漫画已不存在');
    final chapters = await _db.chapterDao.getByComic(comic.id);
    final chapter = chapters
        .where((chapter) => chapter.sortKey == chapterSortKey)
        .firstOrNull;
    if (chapter == null) throw StateError('本地章节已不存在');

    final paths = <String, String>{};
    if (isArchivePath(chapter.path)) {
      final stat = await _fs.stat(chapter.path);
      if (stat != null && fileNames.contains(stat.name)) {
        paths[stat.name] = chapter.path;
      }
    } else {
      for (final entry in await _fs.listDirectory(
        chapter.path,
        includeMetadata: false,
      )) {
        if (fileNames.contains(entry.name)) paths[entry.name] = entry.path;
      }
    }
    final hashes = <String, String>{};
    for (final name in fileNames) {
      check?.call();
      final path = paths[name];
      if (path == null) throw StateError('待比对的本地文件已不存在：$name');
      final before = await _fs.stat(path);
      hashes[name] = await hashPath(path);
      final after = await _fs.stat(path);
      if (before == null ||
          after == null ||
          before.size != after.size ||
          before.modifiedAt != after.modifiedAt) {
        throw StateError('文件在内容比对期间发生变化：$name');
      }
    }
    return hashes;
  }

  /// 校验文件系统当前内容。SAF 走原生读取并刷新快照，普通路径流式读。
  Future<String> hashPath(String path) async {
    final fileSystem = _fs;
    if (fileSystem is FileContentHashing) {
      return (fileSystem as FileContentHashing).contentSha256(path);
    }
    return hashFile(File(await fileSystem.cacheFile(path)));
  }

  /// 对压缩包抽取头部、中部和尾部数据，避免比对时读取整个大文件。
  Future<ContentSampleHash> sampleHashPath(String path) async {
    final fileSystem = _fs;
    if (path.startsWith('content://')) {
      if (fileSystem is FileContentSampleHashing) {
        try {
          return await (fileSystem as FileContentSampleHashing)
              .contentSampleSha256(path);
        } on UnsupportedError {
          throw SyncHttpException('此来源无法抽样核对压缩包', 409);
        }
      }
      throw SyncHttpException('此来源无法抽样核对压缩包', 409);
    }
    return sampleHashFile(File(await fileSystem.cacheFile(path)));
  }

  static const _sampleBlockBytes = 64 * 1024;

  static Future<ContentSampleHash> sampleHashFile(
    File file, {
    void Function()? check,
  }) async {
    final input = await file.open();
    try {
      final size = await input.length();
      final lastOffset = math.max(0, size - _sampleBlockBytes);
      final offsets = <int>{
        0,
        math.max(0, (size - _sampleBlockBytes) ~/ 2),
        lastOffset,
      }.toList()..sort();
      final bytes = BytesBuilder(copy: false)
        ..add(utf8.encode('comic-reader-sample-v1:$size|'));
      for (final offset in offsets) {
        check?.call();
        final length = math.min(_sampleBlockBytes, size - offset);
        await input.setPosition(offset);
        final chunk = await input.read(length);
        if (chunk.length != length) {
          throw StateError('压缩包在抽样比对期间发生变化');
        }
        bytes
          ..add(utf8.encode('$offset:$length|'))
          ..add(chunk);
      }
      return (
        hash: sha256.convert(bytes.takeBytes()).toString(),
        sampled: true,
      );
    } finally {
      await input.close();
    }
  }

  Future<ComicManifest> manifestForComic(
    ComicRow comic, {
    bool withRefs = true,
  }) async {
    final chapters = await _db.chapterDao.getByComic(comic.id);
    return ComicManifest(
      syncKey: SyncKeys.comicSyncKey(comic.sourcePath),
      title: comic.title,
      chapters: [
        for (final chapter in chapters)
          await _chapterEntry(
            chapter,
            withRefs: withRefs,
            singlePublicArchive: !comic.isPrivate && chapters.length == 1,
          ),
      ],
    );
  }

  Future<ChapterManifestEntry> _chapterEntry(
    ChapterRow chapter, {
    required bool withRefs,
    required bool singlePublicArchive,
  }) async {
    if (isArchivePath(chapter.path)) {
      final stat = await _fs.stat(chapter.path);
      String? indexedDigest;
      if (singlePublicArchive &&
          stat != null &&
          chapter.fileSize == stat.size) {
        final refs = await _db.fileReferenceDao.getByChapter(chapter.id);
        final revisions = refs
            .where((r) => r.path == chapter.path)
            .map((r) => r.fileHash)
            .toSet();
        final revision = revisions.singleOrNull;
        if (revision != null &&
            RegExp(r'^sha256-file:[a-f0-9]{64}$').hasMatch(revision)) {
          indexedDigest = revision.substring('sha256-file:'.length);
        }
      }
      return ChapterManifestEntry(
        sortKey: chapter.sortKey,
        title: chapter.title,
        isDirectory: false,
        files: [
          if (stat != null)
            FileManifestEntry(
              name: stat.name,
              supportsArchiveSample: true,
              indexedArchiveDigest: indexedDigest,
              size: stat.size,
              modifiedAtMs: stat.modifiedAt?.millisecondsSinceEpoch ?? 0,
              // ref 编码显示名（stat.name）：SAF Uri 末段是 URL 编码串
              // （%5Bmogg%5D%20...），若编码它，resolveFileRef 用显示名
              // 比对会恒不相等，下载必 404。
              ref: withRefs ? encodeFileRef(chapter.id, stat.name) : null,
            ),
        ],
      );
    }

    // 文件夹章节：列出图片文件（SAF 下返回完整文档 Uri）
    final files = <FileManifestEntry>[];
    try {
      final entries = await _fs.listDirectory(chapter.path);
      entries.sort((a, b) => a.name.compareTo(b.name));
      final metadata = entries
          .where(ComicFileRules.isComicInfoEntry)
          .singleOrNull;
      for (final entry in entries) {
        if (ComicFileRules.isIgnoredEntry(entry.name)) continue;
        if (!ComicFileRules.isImageEntry(entry) && entry != metadata) continue;
        files.add(
          FileManifestEntry(
            name: entry.name,
            size: entry.size,
            modifiedAtMs: entry.modifiedAt?.millisecondsSinceEpoch ?? 0,
            ref: withRefs ? encodeFileRef(chapter.id, entry.name) : null,
          ),
        );
      }
    } catch (_) {
      // 目录不可访问（如授权被收回）：产出空列表，由 diff 层处理
    }
    return ChapterManifestEntry(
      sortKey: chapter.sortKey,
      title: chapter.title,
      isDirectory: true,
      files: files,
    );
  }

  /// 按 ref 解析本地文件绝对路径（下载端点安全校验入口）
  ///
  /// 文件夹章节需列目录定位文件：SAF 下子文件 Uri 无法由父 Uri 字符串
  /// 拼接得出（需 DocumentsContract 构建），必须列目录取完整 Uri。
  Future<String?> resolveFileRef(String ref) async {
    final decoded = decodeFileRef(ref);
    if (decoded == null) return null;
    final (chapterId, fileName) = decoded;

    final rows = await (_db.select(
      _db.chapters,
    )..where((t) => t.id.equals(chapterId))).get();
    if (rows.isEmpty) return null;
    final chapter = rows.first;

    if (isArchivePath(chapter.path)) {
      // SAF Uri 末段是 URL 编码串（中文 / 空格被编码），
      // 与 stat 返回的显示名不可直接比对
      final stat = await _fs.stat(chapter.path);
      if (stat == null) return null;
      return stat.name == fileName ? chapter.path : null;
    }
    try {
      final metadata = ComicFileRules.isComicInfoName(fileName);
      final entries = await _fs.listDirectory(
        chapter.path,
        includeMetadata: metadata,
      );
      if (metadata) {
        final entry = entries
            .where(ComicFileRules.isComicInfoEntry)
            .singleOrNull;
        return entry?.name == fileName ? entry?.path : null;
      }
      for (final entry in entries) {
        if (entry.name == fileName &&
            !ComicFileRules.isIgnoredEntry(entry.name) &&
            ComicFileRules.isImageEntry(entry)) {
          return entry.path;
        }
      }
    } catch (_) {}
    return null;
  }

  /// 文件 sha256（流式计算；传输完整性校验统一使用 sha256）
  static Future<String> hashFile(File file, {void Function()? check}) async {
    final sink = _DigestCollector();
    final input = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      check?.call();
      input.add(chunk);
    }
    input.close();
    return sink.digest?.toString() ?? '';
  }
}

/// sha256 分块结果收集器
class _DigestCollector implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}

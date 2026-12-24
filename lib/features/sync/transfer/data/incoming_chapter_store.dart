import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../../../core/utils/uuid.dart';
import '../../../../platform/platform_file_bridge.dart' show setSyncedFileTime;
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../library/domain/contracts/library_index_identity.dart';
import '../../../library/domain/entities/chapter.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../../data/local/private_transfer_registry.dart';
import '../../domain/entities/sync_task.dart';
import '../../metadata/data/manifest_builder.dart';
import 'incoming_archive_page_counts.dart';
import 'transfer_task_local_data_source.dart';

/// 登记完成后按章节重放阅读数据，首章还可触发封面生成。
typedef ChapterRegisteredCallback =
    Future<void> Function(
      int comicId,
      String comicSyncKey,
      String chapterSortKey,
      bool isFirstChapter,
    );

/// 管理下载目录与书库索引之间的映射。清理时只移除已核实可还原的覆盖副本。
class IncomingChapterStore {
  IncomingChapterStore(
    this._db,
    this._taskStore,
    this._manifestBuilder,
    this._incomingBase,
    this._fileSystem, {
    this._chapterIdentity,
    this._onChapterRegistered,
  });

  final AppDatabase _db;
  final TransferTaskLocalDataSource _taskStore;
  final ManifestBuilder _manifestBuilder;
  final Directory _incomingBase;
  final FileSystemService _fileSystem;
  final LibraryIndexIdentity? _chapterIdentity;
  final ChapterRegisteredCallback? _onChapterRegistered;
  final _merging = <(String, String)>{};

  /// 调用者须先取消规划和传输，并等待队列退出。
  Future<void> clearDownloads() async {
    // Only recorded downloads and successfully restored overlays are disposable.
    // Completed tasks may already have been cleared, and an indexed incoming
    // chapter can be the user's only copy of a book.
    final disposable = <String>{
      for (final task in await _taskStore.getAll())
        if (task.direction == TransferDirection.download &&
            _isIncomingPath(task.targetPath))
          _cleanPath(task.targetPath),
    };
    final books = {
      for (final book in await _db.comicDao.getAll()) book.id: book,
    };
    final keep = <String>{};
    for (final chapter in await _db.select(_db.chapters).get()) {
      if (!_isIncomingPath(chapter.path)) continue;
      final book = books[chapter.comicId];
      if (book != null && await _restoreOriginalChapter(book, chapter)) {
        disposable.add(_cleanPath(chapter.path));
      } else {
        keep.add(_cleanPath(chapter.path));
      }
    }
    final bookSources = <String>{};
    for (final book in await _db.comicDao.getAll()) {
      if (_isIncomingPath(book.sourcePath)) {
        bookSources.add(_cleanPath(book.sourcePath));
      }
      final cover = book.coverPath;
      if (cover != null && _isIncomingPath(cover)) keep.add(_cleanPath(cover));
    }

    Future<bool> cleanDirectory(
      Directory dir,
      bool discard,
      bool retained,
    ) async {
      var hasContents = false;
      await for (final entry in dir.list(followLinks: false)) {
        final path = _cleanPath(entry.path);
        final protected = retained || keep.contains(path);
        final remove = discard || disposable.contains(path);
        if (entry is Directory) {
          if (await cleanDirectory(entry, remove, protected) ||
              bookSources.contains(path) ||
              protected) {
            hasContents = true;
          } else {
            await entry.delete();
          }
        } else if (!keep.contains(path) &&
            !bookSources.contains(path) &&
            (path.endsWith('.part') || (remove && !protected))) {
          await entry.delete();
        } else {
          hasContents = true;
        }
      }
      return hasContents;
    }

    if (await _incomingBase.exists()) {
      await cleanDirectory(_incomingBase, false, false);
    }
  }

  Future<bool> _restoreOriginalChapter(
    ComicRow comic,
    ChapterRow chapter,
  ) async {
    final key = SyncStorageKeys.chapterOrigin(chapter.id);
    final origin = await _db.appSettingDao.get(key);
    if (origin == null) return false;
    final value = jsonDecode(origin) as Map<String, dynamic>;
    final originalPath = value['path'] as String;
    if (_isIncomingPath(originalPath) ||
        !await _fileSystem.exists(originalPath)) {
      return false;
    }
    // A reachable original directory may still lack pages supplied by the peer.
    // Keep the merged edition if reverting it would discard any of those pages.
    if (await _fileSystem.isDirectory(chapter.path)) {
      if (!await _fileSystem.isDirectory(originalPath)) return false;
      final originals = (await _fileSystem.listDirectory(originalPath))
          .where(
            (entry) =>
                (ComicFileRules.isImageEntry(entry) ||
                    ComicFileRules.isComicInfoEntry(entry)) &&
                entry.size > 0,
          )
          .map((entry) => entry.name)
          .toSet();
      if (originals.isEmpty) return false;
      for (final entry in await _fileSystem.listDirectory(chapter.path)) {
        if ((ComicFileRules.isImageEntry(entry) ||
                ComicFileRules.isComicInfoEntry(entry)) &&
            !originals.contains(entry.name)) {
          return false;
        }
      }
    } else {
      final original = await _fileSystem.stat(originalPath);
      if (original == null ||
          !ComicFileRules.isArchiveEntry(original) ||
          original.size <= 0) {
        return false;
      }
    }
    await _db.transaction(() async {
      await _registerChapter(
        comic.id,
        chapter,
        chapterSortKey: chapter.sortKey,
        title: chapter.title,
        path: originalPath,
        pageCount: value['pageCount'] as int,
        fileSize: value['fileSize'] as int,
        modifiedAt: DateTime.fromMillisecondsSinceEpoch(
          value['modifiedAt'] as int,
        ),
      );
      await _db.appSettingDao.remove(key);
      final cover = comic.coverPath;
      if (cover != null &&
          (cover == chapter.path || cover.startsWith('${chapter.path}/'))) {
        await (_db.update(
          _db.comics,
        )..where((row) => row.id.equals(comic.id))).write(
          ComicsCompanion(coverPath: Value(value['coverPath'] as String?)),
        );
      }
    });
    return true;
  }

  String _cleanPath(String path) => path.replaceAll('\\', '/');

  bool _isIncomingPath(String path) {
    final base = _cleanPath(_incomingBase.path);
    final candidate = _cleanPath(path);
    return candidate == base || candidate.startsWith('$base/');
  }

  // ---------------- 完成后登记入库 ----------------

  /// 章节全部文件就绪 → 登记 comic + chapter + file_reference
  ///
  /// 过程中任务置 [SyncTaskState.merging]，UI 可见「合并中」；
  /// 成功回到 completed，失败标记 failed 并保留已下载文件。
  Future<void> finalizeIfComplete(
    String comicSyncKey,
    String chapterSortKey,
  ) async {
    if (chapterSortKey.isEmpty) return;
    final mergeKey = (comicSyncKey, chapterSortKey);
    if (_merging.contains(mergeKey)) return;
    var claimed = false;
    try {
      // 同一事务内检查齐套并切换状态，避免并发规划插入尚未下载的页面。
      final tasks = await _db.transaction(() async {
        final ready = await _taskStore.readyChapter(
          comicSyncKey,
          chapterSortKey,
        );
        if (ready.isEmpty || !_merging.add(mergeKey)) return const <SyncTask>[];
        claimed = true;
        for (final task in ready) {
          if (task.state != SyncTaskState.merging) {
            await _taskStore.update(
              task.copyWith(state: SyncTaskState.merging),
            );
          }
        }
        return ready;
      });
      if (tasks.isNotEmpty) {
        await _mergeChapter(comicSyncKey, chapterSortKey, tasks);
      }
    } finally {
      if (claimed) _merging.remove(mergeKey);
    }
  }

  Future<void> _mergeChapter(
    String comicSyncKey,
    String chapterSortKey,
    List<SyncTask> tasks,
  ) async {
    try {
      // 并发完成的章节必须共享同一本漫画及其同步根目录。
      final comicRow = await _db.transaction(
        () => _ensureComicRow(comicSyncKey, tasks.first.comicTitle),
      );
      final chapters = await _db.chapterDao.getByComic(comicRow.id);
      final existingChapter = chapters
          .where((chapter) => chapter.sortKey == chapterSortKey)
          .firstOrNull;

      final chapterDir = Directory(
        '${_incomingBase.path}/$comicSyncKey/$chapterSortKey',
      );
      if (await chapterDir.exists()) {
        // 文件夹章节
        // 本地原有章节可能在用户授权目录/SAF。先把未下载的原页复制到
        // 托管目录，再原子更新章节路径；保留源文件和章节 ID/书签/进度。
        if (existingChapter != null &&
            existingChapter.path != chapterDir.path &&
            !ManifestBuilder.isArchivePath(existingChapter.path)) {
          await _preserveChapterFiles(
            existingChapter.path,
            chapterDir,
            tasks.map((task) => task.fileName).toSet(),
          );
        }
        final files = await chapterDir
            .list(followLinks: false)
            .where((entry) => entry is File && _isImageFileName(entry.path))
            .cast<File>()
            .toList();
        if (files.isEmpty) {
          throw StateError('合并后的章节没有漫画页');
        }
        files.sort((a, b) => a.path.compareTo(b.path));
        var totalSize = 0;
        var latestModified = DateTime.fromMillisecondsSinceEpoch(0);
        for (final file in files) {
          final stat = await file.stat();
          totalSize += stat.size;
          if (stat.modified.isAfter(latestModified)) {
            latestModified = stat.modified;
          }
        }
        await _registerChapter(
          comicRow.id,
          existingChapter,
          chapterSortKey: chapterSortKey,
          title: _chapterTitleOf(tasks.first.chapterTitle, chapterSortKey),
          path: chapterDir.path,
          pageCount: files.length,
          fileSize: totalSize,
          modifiedAt: latestModified,
        );
        // 封面：优先第一张图片文件（按文件名排序后取首个图片后缀）
        if (files.isNotEmpty &&
            (comicRow.coverPath == null ||
                (existingChapter != null &&
                    comicRow.coverPath!.startsWith(
                      '${existingChapter.path}/',
                    )))) {
          await (_db.update(_db.comics)..where((t) => t.id.equals(comicRow.id)))
              .write(ComicsCompanion(coverPath: Value(files.first.path)));
        }
        await _onChapterRegistered?.call(
          comicRow.id,
          comicSyncKey,
          chapterSortKey,
          chapters.isEmpty,
        );
        AppLogger.i('章节同步完成并已入库：$comicSyncKey/$chapterSortKey');
        await _markMergeFinished(tasks, error: null);
        return;
      }

      // 压缩包章节：单文件
      final archiveTask = tasks.first;
      final file = File(archiveTask.targetPath);
      if (!await file.exists()) {
        await _markMergeFinished(tasks, error: '合并失败：文件不存在');
        return;
      }
      final stat = await file.stat();
      await _registerChapter(
        comicRow.id,
        existingChapter,
        chapterSortKey: chapterSortKey,
        title: _chapterTitleOf(archiveTask.chapterTitle, archiveTask.fileName),
        path: archiveTask.targetPath,
        pageCount: await readIncomingArchivePageCount(archiveTask.targetPath),
        fileSize: stat.size,
        modifiedAt: stat.modified,
      );
      // 压缩包章节没有本地 coverPath，封面靠缩略图服务从首页解压
      await _onChapterRegistered?.call(
        comicRow.id,
        comicSyncKey,
        chapterSortKey,
        chapters.isEmpty,
      );
      AppLogger.i('章节同步完成并已入库：$comicSyncKey/$chapterSortKey');
      await _markMergeFinished(tasks, error: null);
    } catch (e, s) {
      AppLogger.w('章节入库失败（$comicSyncKey/$chapterSortKey）', e, s);
      await _markMergeFinished(tasks, error: '合并入库失败');
    }
  }

  Future<void> _preserveChapterFiles(
    String sourcePath,
    Directory target,
    Set<String> downloadedNames,
  ) async {
    for (final entry in await _fileSystem.listDirectory(sourcePath)) {
      if (entry.name.startsWith('.') ||
          (!_isImageFileName(entry.name) &&
              !ComicFileRules.isComicInfoEntry(entry)) ||
          downloadedNames.contains(entry.name)) {
        continue;
      }
      if (entry.name.contains('/') || entry.name.contains('\\')) {
        throw StateError('本地文件名不安全');
      }
      final localPath = await _fileSystem.cacheFile(entry.path);
      final temporary = File('${target.path}/.${generateUuidV4()}.copy');
      try {
        await File(localPath).openRead().pipe(temporary.openWrite());
        if (entry.modifiedAt case final modified?) {
          await setSyncedFileTime(temporary, modified);
        }
        await temporary.rename('${target.path}/${entry.name}');
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    }
  }

  /// 更新索引而非删除重建，保留章节 ID 及依赖它的阅读进度/喜欢页。
  Future<void> _registerChapter(
    int comicId,
    ChapterRow? existing, {
    required String chapterSortKey,
    required String title,
    required String path,
    required int pageCount,
    required int fileSize,
    required DateTime modifiedAt,
  }) async {
    // Hash the finished local edition, including older pages retained during a
    // partial transfer. Raw per-file transfer hashes do not identify its order.
    final identity = _chapterIdentity;
    final revision = await identity?.fingerprintPath(path);
    await _db.transaction(() async {
      final chapterId =
          existing?.id ??
          await _db
              .into(_db.chapters)
              .insert(
                ChaptersCompanion.insert(
                  comicId: comicId,
                  title: title,
                  path: path,
                  sortKey: chapterSortKey,
                  pageCount: Value(pageCount),
                  fileSize: Value(fileSize),
                  fileModifiedAt: Value(modifiedAt),
                ),
              );
      if (existing != null) {
        if (existing.path != path && !_isIncomingPath(existing.path)) {
          final originKey = SyncStorageKeys.chapterOrigin(chapterId);
          final savedOrigin =
              await (_db.select(_db.appSettings)
                    ..where((setting) => setting.key.equals(originKey)))
                  .getSingleOrNull();
          if (savedOrigin == null) {
            final comic = await _db.comicDao.getById(comicId);
            await _db
                .into(_db.appSettings)
                .insert(
                  AppSettingsCompanion.insert(
                    key: originKey,
                    value: jsonEncode({
                      'path': existing.path,
                      'pageCount': existing.pageCount,
                      'fileSize': existing.fileSize,
                      'modifiedAt':
                          existing.fileModifiedAt?.millisecondsSinceEpoch ?? 0,
                      'coverPath': comic?.coverPath,
                    }),
                  ),
                );
          }
        }
        await (_db.update(
          _db.chapters,
        )..where((chapter) => chapter.id.equals(chapterId))).write(
          ChaptersCompanion(
            path: Value(path),
            pageCount: Value(pageCount),
            fileSize: Value(fileSize),
            fileModifiedAt: Value(modifiedAt),
          ),
        );
        await _db.fileReferenceDao.removeByChapter(chapterId);
      }
      await _db.fileReferenceDao.upsert(
        FileReferencesCompanion.insert(
          chapterId: chapterId,
          path: path,
          fileSize: Value(fileSize),
          modifiedAt: Value(modifiedAt),
        ),
      );
      if (identity != null && revision != null) {
        await identity.saveFingerprint(
          Chapter(
            id: chapterId,
            comicId: comicId,
            title: title,
            sortKey: chapterSortKey,
            path: path,
          ),
          revision,
        );
      }
    });
  }

  /// 入库与阅读数据均已处理才完成；失败保留已下载文件并允许重试。
  Future<void> _markMergeFinished(
    List<SyncTask> tasks, {
    required String? error,
  }) async {
    for (final t in tasks) {
      final latest = await _taskStore.getById(t.id);
      if (latest == null || latest.state != SyncTaskState.merging) continue;
      await _taskStore.update(
        latest.copyWith(
          state: error == null ? SyncTaskState.completed : SyncTaskState.failed,
          clearError: error == null,
          error: error,
        ),
      );
    }
  }

  /// 确保漫画行存在（含 incoming 根目录登记）
  Future<ComicRow> _ensureComicRow(String comicSyncKey, String title) async {
    final existing = await _manifestBuilder.findComicBySyncKey(
      comicSyncKey,
      forWrite: true,
    );
    final private = await PrivateTransferRegistry(_db).isPrivate(comicSyncKey);
    if (existing != null) {
      if (private && !existing.isPrivate) {
        await (_db.update(_db.comics)
              ..where((comic) => comic.id.equals(existing.id)))
            .write(const ComicsCompanion(isPrivate: Value(true)));
        return existing.copyWith(isPrivate: true);
      }
      return existing;
    }

    // incoming 目录登记为漫画库根（"同步漫画"）
    await _incomingBase.create(recursive: true);
    final roots = await _db.libraryRootDao.getAll();
    final rootRow =
        roots.where((r) => r.path == _incomingBase.path).firstOrNull ??
        await _db
            .into(_db.libraryRoots)
            .insertReturning(
              LibraryRootsCompanion.insert(
                path: _incomingBase.path,
                name: '同步漫画',
              ),
            );

    // 标题缺失时从 syncKey 推断：ZIP / CBZ 单文件漫画的
    // syncKey 是压缩包文件名，去掉扩展名即漫画名（如 "xxx.zip" → "xxx"）
    final fallbackTitle = stripArchiveExtension(
      title.isEmpty ? comicSyncKey : title,
    );

    return _db
        .into(_db.comics)
        .insertReturning(
          ComicsCompanion.insert(
            title: fallbackTitle,
            sortKey: fallbackTitle,
            sourcePath: '${_incomingBase.path}/$comicSyncKey',
            libraryRootId: Value(rootRow.id),
            isPrivate: Value(private),
          ),
        );
  }

  /// 章节标题缺失时从排序键 / 文件名推断（去压缩包扩展名）
  static String _chapterTitleOf(String title, String fallbackName) {
    if (title.isNotEmpty) return title;
    return stripArchiveExtension(fallbackName);
  }

  static bool _isImageFileName(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.avif');
  }

  /// 去掉压缩包扩展名（.zip / .cbz），非压缩包名原样返回
  static String stripArchiveExtension(String name) {
    final lower = name.toLowerCase();
    for (final ext in ComicFileRules.archiveExtensions.map(
      (extension) => '.$extension',
    )) {
      if (lower.endsWith(ext)) {
        return name.substring(0, name.length - ext.length);
      }
    }
    return name;
  }
}

import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/domain/utils/comic_file_rules.dart';
import 'package:flutter_starter/shared/utils/natural_sort.dart';

import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/library_root.dart';
import '../../domain/contracts/library_index_identity.dart';
import '../../domain/repositories/chapter_repository.dart';
import '../../domain/repositories/comic_repository.dart';
import '../../domain/repositories/library_root_repository.dart';
import '../models/scan_models.dart';
import '../services/comic_directory_discovery.dart';

/// 漫画库扫描器（Phase 2 核心）
///
/// 两阶段流程：
/// ```text
/// ① Walking：遍历 LibraryRoot，识别漫画 / 章节（纯读，可随时取消）
/// ② Indexing：与数据库 diff，增量写入索引（Comic / Chapter / FileReference）
/// ```
///
/// 漫画识别规则：
/// ```text
/// root/
/// ├── ComicA/001.jpg ...          → 单章节文件夹漫画（章节 = ComicA）
/// ├── ComicB/Vol.01/、Vol.02.cbz  → 多章节漫画（子目录 / 压缩包 = 章节）
/// └── OneShot.cbz                 → 单章节压缩包漫画（标题 = 文件名）
/// ```
///
/// 取消信号在读取及单书更新边界检查，重关联在事务中保持既有身份。
/// 新索引写入失败会上报，已写入部分可在下次扫描补齐；不删除用户记录。
class LibraryScanner {
  LibraryScanner({
    required FileSystemService fileSystem,
    required ComicRepository comicRepository,
    required ChapterRepository chapterRepository,
    required LibraryRootRepository libraryRootRepository,
    this._identity,
    this.syncIncomingPath,
    this.importsPath,
    this.privacyPath,
    this.migratedPath,
    this.repairIndexedCopies,
  }) : _fs = fileSystem,
       _comics = comicRepository,
       _chapters = chapterRepository,
       _roots = libraryRootRepository;

  final FileSystemService _fs;
  final ComicRepository _comics;
  final ChapterRepository _chapters;
  final LibraryRootRepository _roots;
  final LibraryIndexIdentity? _identity;
  final String? syncIncomingPath;
  final String? importsPath;
  final String? privacyPath;
  final String? migratedPath;
  final Future<void> Function(int comicId)? repairIndexedCopies;
  bool _cancelRequested = false;

  /// Stop after the current read or atomic comic update. The controller serializes scans.
  void cancel() => _cancelRequested = true;
  void _checkCanceled() {
    if (_cancelRequested) throw const _ScanCanceled();
  }

  // ---------------- 格式识别策略 ----------------

  /// 支持的图片扩展名（小写）
  static const imageExtensions = ComicFileRules.imageExtensions;

  /// 支持的压缩包扩展名（CBZ 本质是 ZIP；CBR/RAR Phase 6+ 再议）
  static const archiveExtensions = ComicFileRules.archiveExtensions;

  /// 无效 / 临时文件后缀（下载未完成等）
  static const temporaryExtensions = ComicFileRules.temporaryExtensions;

  /// 忽略的名称（隐藏文件 / 系统目录）
  static bool isIgnoredEntry(String name) =>
      ComicFileRules.isIgnoredEntry(name);

  static bool isImageEntry(FileEntry entry) =>
      ComicFileRules.isImageEntry(entry);

  static bool isArchiveEntry(FileEntry entry) =>
      ComicFileRules.isArchiveEntry(entry);

  static int? _storedTimestamp(DateTime? value) =>
      value == null ? null : value.millisecondsSinceEpoch ~/ 1000;

  static bool _inside(String path, String? directory) {
    if (directory == null) return false;
    final candidate = path.replaceAll('\\', '/');
    final root = directory
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'/+$'), '');
    return candidate == root || candidate.startsWith('$root/');
  }

  // Managed imports, transfers, migrations and privacy moves commit their own
  // indexes. A filesystem scan must leave their registered editions intact.
  bool ownsIndexFor(String path) =>
      _inside(path, syncIncomingPath) ||
      _inside(path, privacyPath) ||
      _inside(path, importsPath) ||
      _inside(path, migratedPath);

  static String stripExtension(String name) =>
      ComicDirectoryDiscovery.stripExtension(name);

  static String directoryTitle(String name) =>
      ComicDirectoryDiscovery.directoryTitle(name);

  // ---------------- 扫描入口 ----------------

  /// 扫描指定根目录，推送进度，结束时以 [ScanPhase.completed] 收尾。
  Stream<ScanProgress> scan(LibraryRoot root) async* {
    _cancelRequested = false;
    final stopwatch = Stopwatch()..start();
    var progress = ScanProgress(phase: ScanPhase.walking, rootPath: root.path);

    // ---- 阶段 1：遍历文件系统 ----
    yield progress;

    final List<ScannedComic> discovered;
    try {
      discovered = await _walkRoot(root, (p) => progress = p);
    } on _ScanCanceled {
      yield progress.copyWith(phase: ScanPhase.canceled);
      return;
    } catch (e) {
      yield progress.copyWith(phase: ScanPhase.failed, error: '目录无法访问：$e');
      return;
    }
    // ---- 阶段 2：diff 并写入索引 ----
    yield progress = progress.copyWith(
      phase: ScanPhase.indexing,
      comicsFound: discovered.length,
      chaptersFound: discovered.fold<int>(
        0,
        (sum, c) => sum + c.chapters.length,
      ),
    );

    final (int, int, int, int, int, int, int, int) result;
    try {
      result = await _persistDiscovered(root, discovered);
    } on _ScanCanceled {
      yield progress.copyWith(phase: ScanPhase.canceled);
      return;
    } catch (e) {
      yield progress.copyWith(phase: ScanPhase.failed, error: '索引更新失败：$e');
      return;
    }

    await _roots.markScanned(root.id);
    stopwatch.stop();

    yield progress.copyWith(
      phase: ScanPhase.completed,
      comicsFound: discovered.length,
      chaptersFound: discovered.fold<int>(
        0,
        (sum, c) => sum + c.chapters.length,
      ),
      result: ScanResult(
        comicsScanned: discovered.length,
        chaptersScanned: discovered.fold<int>(
          0,
          (sum, c) => sum + c.chapters.length,
        ),
        comicsAdded: result.$1,
        comicsUpdated: result.$2,
        comicsRemoved: result.$3,
        chaptersAdded: result.$4,
        chaptersUpdated: result.$5,
        chaptersRemoved: result.$6,
        comicsMissing: result.$7,
        chaptersMissing: result.$8,
        elapsed: stopwatch.elapsed,
      ),
    );
  }

  Future<List<ScannedComic>> _walkRoot(
    LibraryRoot root,
    void Function(ScanProgress) update,
  ) => ComicDirectoryDiscovery(_fs).findBooks(
    root.path,
    skip: ownsIndexFor,
    checkCanceled: _checkCanceled,
    onBook: (comic, count) => update(
      ScanProgress(
        phase: ScanPhase.walking,
        rootPath: root.path,
        comicsFound: count,
        currentPath: comic.sourcePath,
      ),
    ),
  );

  // ---------------- 阶段 2：Indexing（diff & persist）----------------

  /// Missing sources retain their IDs and user data; only an explicit action
  /// removes an index. Reconnection requires a unique strong content identity.
  Future<(int, int, int, int, int, int, int, int)> _persistDiscovered(
    LibraryRoot root,
    List<ScannedComic> discovered,
  ) async {
    if (ownsIndexFor(root.path)) return (0, 0, 0, 0, 0, 0, 0, 0);
    var comicsAdded = 0, comicsUpdated = 0;
    var chaptersAdded = 0, chaptersUpdated = 0;
    var comicsMissing = 0, chaptersMissing = 0;
    final allResult = await _comics.getComics();
    if (allResult.isFailure) {
      throw StateError('读取现有书库失败');
    }
    final all = allResult.dataOrNull!;
    final byPath = {for (final comic in all) comic.sourcePath: comic};
    _checkCanceled();
    final beforeByComic = await _readChapterIndex(all);
    final missingComics =
        await _identity?.watchMissingComics().first ?? <int>{};
    final missingChapters =
        await _identity?.watchMissingChapters().first ?? <int>{};
    final oldBySignature = <String, List<Comic>>{};
    for (final comic in all) {
      _checkCanceled();
      final chapters = beforeByComic[comic.id] ?? const <IndexedChapter>[];
      final hashes = [
        for (final entry in chapters)
          if (entry.fingerprint case final String fingerprint) fingerprint,
      ];
      if (hashes.isNotEmpty && hashes.length == chapters.length) {
        oldBySignature.putIfAbsent(_signature(hashes), () => []).add(comic);
      }
    }

    final fresh = <String, String>{};
    final incomingBySignature = <String, List<ScannedComic>>{};
    for (final comic in discovered) {
      _checkCanceled();
      final hashes = <String>[];
      for (final chapter in comic.chapters) {
        _checkCanceled();
        final hash = await _identity?.fingerprintPath(chapter.path);
        if (hash != null) {
          fresh[chapter.path] = hash;
          hashes.add(hash);
        }
      }
      if (hashes.isNotEmpty && hashes.length == comic.chapters.length) {
        incomingBySignature
            .putIfAbsent(_signature(hashes), () => [])
            .add(comic);
      }
    }
    final seen = <int>{};
    final possibleDuplicates = <int>{};
    for (final scanned in discovered) {
      _checkCanceled();
      var old = byPath[scanned.sourcePath];
      if (old == null && _identity != null) {
        final hashes = [
          for (final chapter in scanned.chapters) fresh[chapter.path],
        ];
        if (hashes.every((hash) => hash != null)) {
          final signature = _signature(hashes.cast<String>());
          final candidates = oldBySignature[signature] ?? const <Comic>[];
          final privateCandidates = candidates.where(
            (comic) => comic.isPrivate,
          );
          final compare = privateCandidates.isNotEmpty
              ? privateCandidates
              : (candidates.length == 1 ? candidates : const <Comic>[]);
          var duplicate = false;
          for (final other in compare) {
            final previous = beforeByComic[other.id]!;
            if ((other.libraryRootId == root.id && !other.isPrivate) ||
                previous.length != scanned.chapters.length) {
              continue;
            }
            final reachable = await _fs.exists(other.sourcePath);
            // A single missing source goes through the existing reconnection
            // flow below, preserving its IDs and its privacy. Never publish a
            // new row if several missing private copies own this exact digest.
            if (!reachable) {
              if (other.isPrivate &&
                  (candidates.length > 1 ||
                      incomingBySignature[signature]?.length != 1)) {
                duplicate = true;
              }
              continue;
            }
            if (other.libraryRootId == root.id &&
                await _missingOrSameSource(
                  other.sourcePath,
                  scanned.sourcePath,
                )) {
              continue;
            }
            var matches = true;
            for (var i = 0; i < previous.length; i++) {
              _checkCanceled();
              if (previous[i].fingerprint != hashes[i]) {
                matches = false;
                break;
              }
              final live = await _identity.fingerprintPath(
                previous[i].chapter.path,
              );
              if (live != hashes[i]) {
                // The saved private revision still matches the discovered
                // bytes. An unreadable primary cannot authorize publication.
                if (live == null && other.isPrivate) duplicate = true;
                matches = false;
                break;
              }
            }
            if (!matches) continue;
            _checkCanceled();
            await _identity.rememberAlternateSource(
              owner: other,
              verifiedChapters: previous,
              rootId: root.id,
              sourcePath: scanned.sourcePath,
              coverPath: scanned.coverPath,
              chapterSortKeys: {
                for (var i = 0; i < previous.length; i++)
                  previous[i].chapter.id: scanned.chapters[i].sortKey,
              },
              chapterPaths: {
                for (var i = 0; i < previous.length; i++)
                  previous[i].chapter.id: scanned.chapters[i].path,
              },
            );
            duplicate = true;
            break;
          }
          if (duplicate) continue;
          if (candidates.length == 1 &&
              incomingBySignature[signature]?.length == 1 &&
              !seen.contains(candidates.single.id) &&
              await _missingOrSameSource(
                candidates.single.sourcePath,
                scanned.sourcePath,
              )) {
            old = candidates.single;
          }
        }
      }
      _checkCanceled();
      Comic comic;
      var comicChanged = false;
      if (old == null) {
        final saved = await _comics.saveComic(
          Comic(
            id: 0,
            title: scanned.title,
            sortKey: naturalSortKey(scanned.title),
            sourcePath: scanned.sourcePath,
            coverPath: scanned.coverPath,
            libraryRootId: root.id,
          ),
        );
        if (saved.isFailure) {
          throw StateError('建立漫画索引失败');
        }
        comic = saved.dataOrNull!;
        comicsAdded++;
      } else {
        comic = Comic(
          id: old.id,
          title: old.title.toLowerCase() == scanned.title.toLowerCase()
              ? old.title
              : scanned.title,
          sortKey: naturalSortKey(scanned.title),
          sourcePath: scanned.sourcePath,
          coverPath: scanned.coverPath,
          libraryRootId: root.id,
          author: old.author,
          favorite: old.favorite,
          isPrivate: old.isPrivate,
          lastReadAt: old.lastReadAt,
          createdAt: old.createdAt,
          updatedAt: old.updatedAt,
        );
        comicChanged =
            old.sourcePath != comic.sourcePath ||
            old.title != comic.title ||
            old.sortKey != comic.sortKey ||
            old.coverPath != comic.coverPath ||
            old.libraryRootId != root.id;
        if (comicChanged) comicsUpdated++;
      }
      seen.add(comic.id);
      final scannedHashes = scanned.chapters
          .map((ch) => fresh[ch.path])
          .whereType<String>();
      if (repairIndexedCopies != null &&
          scannedHashes.length == scanned.chapters.length &&
          (oldBySignature[_signature(scannedHashes)] ?? []).any(
            (other) =>
                other.id != comic.id &&
                other.libraryRootId != comic.libraryRootId,
          )) {
        possibleDuplicates.add(comic.id);
      }
      final before = beforeByComic[comic.id] ?? const <IndexedChapter>[];
      final oldByPath = {
        for (final entry in before) entry.chapter.path: entry.chapter,
      };
      final oldById = {for (final entry in before) entry.chapter.id: entry};
      final oldByHash = <String, List<Chapter>>{};
      for (final (:chapter, :fingerprint) in before) {
        if (fingerprint != null) {
          oldByHash.putIfAbsent(fingerprint, () => []).add(chapter);
        }
      }
      final newCounts = <String, int>{};
      for (final chapter in scanned.chapters) {
        final hash = fresh[chapter.path];
        if (hash != null) newCounts[hash] = (newCounts[hash] ?? 0) + 1;
      }
      final incomingPaths = scanned.chapters
          .map((chapter) => chapter.path)
          .toSet();
      final matched = <Chapter>[];
      final newChapters = <Chapter>[];
      final unchanged = <Chapter>[];
      final usedChapterIds = <int>{};
      for (final chapter in scanned.chapters) {
        var previous = oldByPath[chapter.path];
        if (previous == null) {
          final managed = before.where(
            (entry) =>
                entry.chapter.sortKey == chapter.sortKey &&
                _inside(entry.chapter.path, syncIncomingPath),
          );
          if (managed.length == 1) {
            final registered = managed.single.chapter;
            if (await _fs.exists(registered.path)) {
              usedChapterIds.add(registered.id);
              if (missingChapters.remove(registered.id)) {
                await _identity?.markChapterMissing(registered.id, false);
              }
              continue;
            }
            previous = registered;
          }
        }
        final hash = fresh[chapter.path];
        if (previous == null && hash != null && newCounts[hash] == 1) {
          final candidates = oldByHash[hash] ?? const <Chapter>[];
          if (candidates.length == 1 &&
              !usedChapterIds.contains(candidates.single.id) &&
              !incomingPaths.contains(candidates.single.path) &&
              await _missingOrSameSource(
                candidates.single.path,
                chapter.path,
              )) {
            previous = candidates.single;
          }
        }
        final updated = Chapter(
          id: previous?.id ?? 0,
          comicId: comic.id,
          title: chapter.title,
          path: chapter.path,
          sortKey: chapter.sortKey,
          // Archive discovery does not know the number of pages. Keep a
          // previously read count when the strong content identity is unchanged.
          pageCount:
              chapter.pageCount == 0 &&
                  hash != null &&
                  previous != null &&
                  oldById[previous.id]?.fingerprint == hash
              ? previous.pageCount
              : chapter.pageCount,
          fileSize: chapter.fileSize,
          fileModifiedAt: chapter.modifiedAt,
        );
        if (previous == null) {
          newChapters.add(updated);
        } else {
          usedChapterIds.add(previous.id);
          if (previous.path == updated.path &&
              previous.title == updated.title &&
              previous.sortKey == updated.sortKey &&
              previous.pageCount == updated.pageCount &&
              previous.fileSize == updated.fileSize &&
              // Drift stores dates in seconds. Compare at the stored precision
              // only for metadata; content is still verified independently.
              _storedTimestamp(previous.fileModifiedAt) ==
                  _storedTimestamp(updated.fileModifiedAt)) {
            unchanged.add(updated);
          } else {
            matched.add(updated);
          }
        }
      }
      final identity = _identity;
      if (old != null && identity != null) {
        if (comicChanged || matched.isNotEmpty) {
          await identity.reconnect(comic, matched);
        }
      } else {
        if (old != null && comicChanged) {
          final saved = await _comics.saveComic(comic);
          if (saved.isFailure) {
            throw StateError('更新漫画索引失败');
          }
        }
        for (final chapter in matched) {
          final saved = await _chapters.saveChapter(chapter);
          if (saved.isFailure) throw StateError('更新章节失败');
        }
      }
      if (missingComics.remove(comic.id)) {
        await identity?.markComicMissing(comic.id, false);
      }
      chaptersUpdated += matched.length;
      final indexed = <Chapter>[...matched, ...unchanged];
      for (final chapter in newChapters) {
        final saved = await _chapters.saveChapter(chapter);
        if (saved.isFailure) throw StateError('建立章节索引失败');
        indexed.add(saved.dataOrNull!);
        chaptersAdded++;
      }
      for (final chapter in indexed) {
        if (missingChapters.remove(chapter.id)) {
          await identity?.markChapterMissing(chapter.id, false);
        }
        final hash = fresh[chapter.path];
        final old = oldById[chapter.id];
        if (old != null &&
            old.chapter.path == chapter.path &&
            old.fingerprint != null &&
            old.fingerprint == hash) {
          continue;
        }
        if (hash == null) {
          if (old != null) await identity?.clearFingerprint(chapter);
        } else {
          await identity?.saveFingerprint(chapter, hash);
        }
      }
      for (final entry in before) {
        if (usedChapterIds.contains(entry.chapter.id)) continue;
        if (ownsIndexFor(entry.chapter.path) &&
            await _fs.exists(entry.chapter.path)) {
          if (missingChapters.remove(entry.chapter.id)) {
            await identity?.markChapterMissing(entry.chapter.id, false);
          }
          continue;
        }
        chaptersMissing++;
        if (missingChapters.add(entry.chapter.id)) {
          await identity?.markChapterMissing(entry.chapter.id, true);
        }
      }
    }
    _checkCanceled();
    for (final comic in all.where(
      (comic) => comic.libraryRootId == root.id && !seen.contains(comic.id),
    )) {
      // Logical folder membership can change independently of managed files.
      final retained =
          ownsIndexFor(comic.sourcePath) && await _fs.exists(comic.sourcePath);
      if (!retained) comicsMissing++;
      if (missingComics.contains(comic.id) == retained) {
        await _identity?.markComicMissing(comic.id, !retained);
      }
      for (final entry in beforeByComic[comic.id] ?? const <IndexedChapter>[]) {
        final missing = !retained || !await _fs.exists(entry.chapter.path);
        if (missing) chaptersMissing++;
        if (missingChapters.contains(entry.chapter.id) != missing) {
          await _identity?.markChapterMissing(entry.chapter.id, missing);
        }
      }
    }
    for (final id in possibleDuplicates) {
      _checkCanceled();
      await repairIndexedCopies!(id);
    }
    return (
      comicsAdded,
      comicsUpdated,
      0,
      chaptersAdded,
      chaptersUpdated,
      0,
      comicsMissing,
      chaptersMissing,
    );
  }

  Future<Map<int, List<IndexedChapter>>> _readChapterIndex(
    List<Comic> comics,
  ) async {
    final identity = _identity;
    if (identity != null) return identity.readChapterIndex();

    final byComic = <int, List<IndexedChapter>>{};
    for (final comic in comics) {
      _checkCanceled();
      final result = await _chapters.getChapters(comic.id);
      if (result.isFailure) throw StateError('读取现有章节失败');
      byComic[comic.id] = [
        for (final chapter in result.dataOrNull!)
          (chapter: chapter, fingerprint: null),
      ];
    }
    return byComic;
  }

  static String _signature(Iterable<String> hashes) {
    final sorted = hashes.toList()..sort();
    return sorted.join('|');
  }

  Future<bool> _missingOrSameSource(String previous, String current) async {
    if (!await _fs.exists(previous)) return true;
    final fs = _fs;
    return fs is FileIdentityComparison &&
        await (fs as FileIdentityComparison).samePhysicalFile(
          previous,
          current,
        );
  }
}

class _ScanCanceled implements Exception {
  const _ScanCanceled();
}

import 'dart:typed_data';

import '../../../../core/error/failures.dart';
import '../../../../core/result/result.dart';
import '../../../../core/utils/logger.dart';
import '../../../../shared/utils/natural_sort.dart';
import '../../../files/domain/contracts/archive_import_service.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';
import '../../domain/contracts/library_index_identity.dart';
import '../../domain/repositories/chapter_repository.dart';
import '../../domain/repositories/comic_repository.dart';

typedef RemoveImportedArchiveSource =
    Future<void> Function(
      String path,
      Comic comic,
      ImportedArchive archive,
      Uint8List? accessBookmark,
    );

/// Import one archive and return its library identity for normal reader routing.
class OpenComicFile {
  OpenComicFile({
    required this.imports,
    required this.comics,
    required this.chapters,
    this.identity,
    this.isManagedPath,
    this.onSourceRebound,
    this.removeOriginal,
    this.runOperation,
  });

  final ArchiveImportService imports;
  final ComicRepository comics;
  final ChapterRepository chapters;
  final LibraryIndexIdentity? identity;
  final bool Function(String)? isManagedPath;
  final Future<void> Function(String from, String to, Map<String, String> keys)?
  onSourceRebound;
  final RemoveImportedArchiveSource? removeOriginal;
  final Future<T> Function<T>(Future<T> Function())? runOperation;

  // Serializing prevents a double click or a mixed drop from creating duplicate
  // identities while an earlier import is still being copied/indexed.
  Future<void> _pending = Future.value();

  Future<Result<Comic>> call(
    String path, {
    Uint8List? accessBookmark,
    String? originalPath,
    bool managedImport = false,
    bool deleteOriginal = false,
  }) {
    Future<Result<Comic>> open() => _open(
      path,
      accessBookmark,
      originalPath,
      managedImport || deleteOriginal,
      deleteOriginal,
    );
    final run = runOperation;
    final operation = run == null ? _pending.then((_) => open()) : run(open);
    final result = operation.onError(
      (error, stack) => Result.failure(
        UnknownFailure(message: '打开漫画失败：$error', stackTrace: stack),
      ),
    );
    _pending = result.then<void>((_) {});
    return result;
  }

  Future<Result<Comic>> _open(
    String path,
    Uint8List? accessBookmark,
    String? originalPath,
    bool managedImport,
    bool deleteOriginal,
  ) async {
    try {
      final books = await comics.getComics();
      if (books.isFailure) return Result.failure(books.failureOrNull!);
      final existing = books.dataOrNull!;
      // System document events are not a privacy unlock. Protect both a private
      // comic's root and chapters that may live under a separate managed copy.
      for (final comic in existing.where((comic) => comic.isPrivate)) {
        if (_inside(path, comic.sourcePath) ||
            (originalPath != null && _inside(originalPath, comic.sourcePath))) {
          return _privateFile();
        }
        final privateChapters = await chapters.getChapters(comic.id);
        if (privateChapters.isFailure) {
          return Result.failure(privateChapters.failureOrNull!);
        }
        if (privateChapters.dataOrNull!.any(
          (chapter) =>
              _inside(path, chapter.path) ||
              (originalPath != null && _inside(originalPath, chapter.path)),
        )) {
          return _privateFile();
        }
      }
      // Reopening an already indexed source uses the same book and progress.
      final direct = existing
          .where((comic) => comic.sourcePath == path)
          .firstOrNull;
      if (direct != null &&
          (!managedImport || isManagedPath?.call(direct.sourcePath) == true)) {
        return Result.success(direct);
      }
      if (deleteOriginal && (removeOriginal == null || originalPath != null)) {
        throw const FormatException('无法删除此导入来源的原素材');
      }

      final archive = await imports.importArchive(
        path,
        accessBookmark: accessBookmark,
      );
      final duplicate = existing.where(
        (comic) => comic.sourcePath == archive.path,
      );
      if (duplicate.isNotEmpty) {
        if (duplicate.first.isPrivate) return _privateFile();
        final entries = (await chapters.getChapters(
          duplicate.first.id,
        )).dataOrNull;
        final chapter = entries
            ?.where((chapter) => chapter.path == archive.path)
            .firstOrNull;
        if (chapter != null) {
          await _rememberFingerprint(chapter, archive.contentHash);
        }
        return _finish(
          path,
          duplicate.first,
          archive,
          accessBookmark,
          deleteOriginal,
        );
      }

      final index = identity;
      final digest = archive.contentHash;
      if (index != null && digest != null) {
        final fingerprint = 'sha256-file:$digest';
        final entries = await index.readChapterIndex();
        (Comic, Chapter)? match;
        for (final comic in existing) {
          final indexed = entries[comic.id];
          if (indexed == null ||
              indexed.length != 1 ||
              indexed.single.fingerprint != fingerprint) {
            continue;
          }
          // An external source can change after its last scan. Confirm the
          // currently readable edition before reusing its book and bookmarks.
          if (await index.fingerprintPath(indexed.single.chapter.path) !=
              fingerprint) {
            continue;
          }
          if (comic.isPrivate) return _privateFile();
          match ??= (comic, indexed.single.chapter);
        }
        if (direct != null && match == null && managedImport) {
          final directChapters = (await chapters.getChapters(
            direct.id,
          )).dataOrNull;
          if (directChapters?.length == 1 &&
              await index.fingerprintPath(directChapters!.single.path) ==
                  fingerprint) {
            match = (direct, directChapters.single);
          }
        }
        if (match case (final comic, final chapter)) {
          if (!managedImport) return Result.success(comic);
          var imported = comic;
          if (isManagedPath?.call(chapter.path) != true) {
            imported = await _rebind(comic, chapter, archive);
          }
          return _finish(
            path,
            imported,
            archive,
            accessBookmark,
            deleteOriginal,
          );
        }
      }

      if (direct != null && managedImport) {
        throw const FormatException('原书的章节已变化，请先重新扫描');
      }
      final saved = await comics.saveComic(
        Comic(
          id: 0,
          title: archive.title,
          sortKey: naturalSortKey(archive.title),
          sourcePath: archive.path,
        ),
      );
      if (saved.isFailure) return Result.failure(saved.failureOrNull!);
      final comic = saved.dataOrNull!;
      final chapter = await chapters.saveChapter(
        Chapter(
          id: 0,
          comicId: comic.id,
          title: archive.title,
          path: archive.path,
          // A single-file book has one logical chapter. Its identity must not
          // change when the same bytes are imported under another filename.
          sortKey: '0',
          pageCount: archive.pageCount,
          fileSize: archive.size,
          fileModifiedAt: archive.modifiedAt,
        ),
      );
      if (chapter.isFailure) {
        // A book without a chapter must not appear as a successful import.
        await comics.deleteComic(comic.id);
        return Result.failure(chapter.failureOrNull!);
      }
      await _rememberFingerprint(chapter.dataOrNull!, archive.contentHash);
      return _finish(path, comic, archive, accessBookmark, deleteOriginal);
    } on FormatException catch (error) {
      return Result.failure(UnknownFailure(message: error.message));
    } catch (error, stack) {
      return Result.failure(
        UnknownFailure(message: '打开漫画失败：$error', stackTrace: stack),
      );
    }
  }

  Future<Comic> _rebind(
    Comic comic,
    Chapter previous,
    ImportedArchive archive,
  ) async {
    final imported = Comic(
      id: comic.id,
      title: comic.title,
      sortKey: comic.sortKey,
      sourcePath: archive.path,
      author: comic.author,
      favorite: comic.favorite,
      lastReadAt: comic.lastReadAt,
      createdAt: comic.createdAt,
    );
    final chapter = Chapter(
      id: previous.id,
      comicId: comic.id,
      title: previous.title,
      path: archive.path,
      sortKey: previous.sortKey,
      pageCount: archive.pageCount,
      fileSize: archive.size,
      fileModifiedAt: archive.modifiedAt,
    );
    await identity!.reconnect(imported, [chapter]);
    await _rememberFingerprint(chapter, archive.contentHash);
    try {
      await onSourceRebound?.call(comic.sourcePath, imported.sourcePath, {
        previous.sortKey: chapter.sortKey,
      });
    } catch (error, stack) {
      AppLogger.w('已导入漫画，原同步记录暂未重关联', error, stack);
    }
    return imported;
  }

  Future<Result<Comic>> _finish(
    String path,
    Comic comic,
    ImportedArchive archive,
    Uint8List? accessBookmark,
    bool deleteOriginal,
  ) async {
    if (deleteOriginal) {
      try {
        await removeOriginal!(path, comic, archive, accessBookmark);
      } catch (error) {
        return Result.failure(UnknownFailure(message: '漫画已导入，原素材保留：$error'));
      }
    }
    return Result.success(comic);
  }

  Future<void> _rememberFingerprint(Chapter chapter, String? hash) async {
    if (identity == null ||
        hash == null ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      return;
    }
    try {
      await identity!.saveFingerprint(chapter, 'sha256-file:$hash');
    } catch (error, stack) {
      // The readable book is already durably imported. A missing optional cache
      // revision must not turn that successful import into a false failure.
      AppLogger.w('导入内容指纹暂未持久化', error, stack);
    }
  }

  Result<Comic> _privateFile() =>
      Result.failure(const UnknownFailure(message: '此文件属于隐私书库，请从隐私文件夹解锁后阅读'));

  bool _inside(String path, String directory) {
    String normalized(String value) {
      final uri = Uri.tryParse(value);
      if (uri?.scheme == 'file') value = uri!.toFilePath();
      try {
        value = Uri.decodeComponent(value);
      } catch (_) {}
      if (value.startsWith('content://') && value.contains('/document/')) {
        final document = value.indexOf('/document/');
        final authorityEnd = value.indexOf('/', 'content://'.length);
        value = value.substring(0, authorityEnd) + value.substring(document);
      }
      if (!value.startsWith('content://')) {
        value = Uri(path: value.replaceAll('\\', '/')).normalizePath().path;
      }
      return value
          .replaceAll('\\', '/')
          .replaceFirst(RegExp(r'/+$'), '')
          .toLowerCase();
    }

    final candidate = normalized(path);
    final parent = normalized(directory);
    return parent.isNotEmpty &&
        (candidate == parent || candidate.startsWith('$parent/'));
  }
}

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../data/local/keys/library_storage_keys.dart';
import '../../data/services/comic_hash_service.dart';
import '../../domain/contracts/library_index_identity.dart';

/// 书库负责判断来源完整性和补齐旧索引。调用方根据完整的章节序列判断书籍身份。
class LibrarySourceRevisions {
  LibrarySourceRevisions(this._db, this._fs);

  final AppDatabase _db;
  final FileSystemService _fs;
  late final _hashes = ComicHashService(_db, fileSystem: _fs);

  /// 标记缺失的漫画或章节仍保留在书库中，但不能用于匹配。
  Future<Map<int, List<IndexedChapter>>> availableChapters({
    int? comicId,
  }) async {
    final chapters = await _hashes.readChapterIndex(comicId: comicId);
    if (chapters.isEmpty) return {};
    final settings = _db.appSettings;
    final blocked =
        await (_db.selectOnly(settings)
              ..addColumns([settings.key])
              ..where(
                settings.key.isBetweenValues(
                      LibraryStorageKeys.missingComicSourcePrefix,
                      '${LibraryStorageKeys.missingComicSourcePrefix}9\u007f',
                    ) |
                    settings.key.isBetweenValues(
                      LibraryStorageKeys.missingChapterSourcePrefix,
                      '${LibraryStorageKeys.missingChapterSourcePrefix}9\u007f',
                    ),
              ))
            .get();
    final missing = {for (final row in blocked) row.read(settings.key)};
    return {
      for (final book in chapters.entries)
        if (!missing.contains(
              '${LibraryStorageKeys.missingComicSourcePrefix}${book.key}',
            ) &&
            !book.value.any(
              (entry) => missing.contains(
                '${LibraryStorageKeys.missingChapterSourcePrefix}${entry.chapter.id}',
              ),
            ))
          book.key: book.value,
    };
  }

  /// 在事务外读取文件，只在来源仍属于该书时登记摘要和旧库缺失的文件引用。
  Future<void> recoverMissing(int id) async {
    final chapters = (await _hashes.readChapterIndex(comicId: id))[id] ?? [];
    for (final entry in chapters) {
      if (entry.fingerprint != null) continue;
      final chapter = entry.chapter;
      final before = await _fs.stat(chapter.path);
      if (before == null) continue;
      final revision = await _hashes.fingerprintPath(chapter.path);
      final after = await _fs.stat(chapter.path);
      if (revision == null ||
          after == null ||
          before.size != after.size ||
          before.modifiedAt != after.modifiedAt) {
        continue;
      }
      await _db.transaction(() async {
        final current = await (_db.select(
          _db.chapters,
        )..where((row) => row.id.equals(chapter.id))).getSingleOrNull();
        if (current?.path != chapter.path || current?.comicId != id) return;
        final refs = await _db.fileReferenceDao.getByChapter(chapter.id);
        if (!refs.any((ref) => ref.path == chapter.path)) {
          await _db.fileReferenceDao.upsert(
            FileReferencesCompanion.insert(
              chapterId: chapter.id,
              path: chapter.path,
              fileSize: Value(chapter.fileSize),
              modifiedAt: Value(after.modifiedAt),
            ),
          );
        }
        await _hashes.saveFingerprint(chapter.id, chapter.path, revision);
      });
    }
  }
}

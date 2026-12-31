import 'dart:io';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../../files/data/services/archive_import_service_impl.dart';
import '../../../files/domain/utils/comic_file_rules.dart';

Future<int> readIncomingArchivePageCount(String path) async {
  try {
    return await validateComicArchive(path);
  } catch (error, stack) {
    AppLogger.w('无法读取接收文件的漫画页数', error, stack);
    return 0;
  }
}

/// Older transfers indexed ZIP/CBZ chapters without counting their pages.
/// Only open archives whose page count is needed for a saved reading position.
Stream<void> repairIncomingArchivePageCounts(
  AppDatabase db,
  Directory incoming, {
  required bool Function() isDisposed,
}) async* {
  final chapters = db.chapters;
  final progress = db.readingProgresses;
  final prefix = '${incoming.path}/';
  final pending =
      db.select(chapters).join([
        innerJoin(
          progress,
          progress.chapterId.equalsExp(chapters.id) &
              progress.comicId.equalsExp(chapters.comicId),
          useColumns: false,
        ),
      ])..where(
        chapters.pageCount.equals(0) &
            chapters.path.substr(1, prefix.runes.length).equals(prefix) &
            ComicFileRules.archiveExtensions
                .map((ext) => chapters.path.lower().like('%.$ext'))
                .reduce((a, b) => a | b),
      );

  final attempted = <ChapterRow>{};
  await for (final rows in pending.watch()) {
    final candidates = rows.map((row) => row.readTable(chapters)).toSet();
    attempted.retainAll(candidates);
    for (final chapter in candidates) {
      if (isDisposed()) return;
      if (!attempted.add(chapter)) continue;
      final count = await readIncomingArchivePageCount(chapter.path);
      if (isDisposed()) return;
      if (count == 0) continue;

      // A transfer or source rebind may have changed this chapter during IO.
      await (db.update(chapters)..where(
            (row) =>
                row.id.equals(chapter.id) &
                row.pageCount.equals(0) &
                row.path.equals(chapter.path) &
                row.fileSize.equals(chapter.fileSize) &
                row.fileModifiedAt.equalsNullable(chapter.fileModifiedAt),
          ))
          .write(ChaptersCompanion(pageCount: Value(count)));
    }
    yield null;
  }
}

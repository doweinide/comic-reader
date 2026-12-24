import '../../../../core/database/app_database.dart';
import '../../domain/entities/chapter.dart';

extension ChapterRowMapping on ChapterRow {
  Chapter toChapter() => Chapter(
    id: id,
    comicId: comicId,
    title: title,
    path: path,
    sortKey: sortKey,
    pageCount: pageCount,
    fileSize: fileSize,
    fileModifiedAt: fileModifiedAt,
  );
}

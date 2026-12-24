import '../../../../core/database/app_database.dart';
import '../../domain/entities/comic.dart';

extension ComicRowMapping on ComicRow {
  Comic toComic() => Comic(
    id: id,
    title: title,
    sortKey: sortKey,
    sourcePath: sourcePath,
    author: author,
    coverPath: coverPath,
    libraryRootId: libraryRootId,
    favorite: favorite,
    isPrivate: isPrivate,
    lastReadAt: lastReadAt,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/image_file_save.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/repositories/comic_repository.dart';
import '../bookmark_cover_image.dart';
import 'library_providers.dart';

final bookmarkCoverExporterProvider = Provider(
  (ref) => BookmarkCoverExporter(ref.watch(comicRepositoryProvider)),
);

class BookmarkCoverExporter {
  BookmarkCoverExporter(this._comics, [this._saveFile = saveImageFile]);

  final ComicRepository _comics;
  final ImageFileSave _saveFile;
  bool _saving = false;

  Future<bool> save(
    Bookmark bookmark, {
    required Future<Uint8List> Function(int page) readPage,
    required bool Function() isCancelled,
  }) async {
    if (_saving) return false;
    _saving = true;
    try {
      final bytes = await encodeBookmarkCover(
        bookmark,
        readPage: readPage,
        isCancelled: isCancelled,
      );
      if (isCancelled()) return false;
      if (bytes == null) {
        throw const FormatException('封面图片不可用，请检查原漫画文件。');
      }

      final result = await _comics.getComic(bookmark.comicId);
      if (isCancelled()) return false;
      final comic = result.dataOrNull;
      if (comic == null || comic.isPrivate) {
        throw const FormatException('此书籍已移除或不可公开访问。');
      }
      final title = safeImageFileTitle(comic.title);
      return await _saveFile(
            dialogTitle: '导出书签封面',
            name: '$title-书签-P${bookmark.page + 1}-${bookmark.id}.png',
            extension: 'png',
            bytes: bytes,
          ) !=
          null;
    } finally {
      _saving = false;
    }
  }
}

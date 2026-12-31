import '../../../../shared/utils/natural_sort.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/entities/file_entry.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../models/scan_models.dart';

/// Recognizes local comic layouts before a scan indexes or an import copies them.
class ComicDirectoryDiscovery {
  const ComicDirectoryDiscovery(this._files);

  final FileSystemService _files;

  Future<List<ScannedComic>> findBooks(
    String path, {
    bool Function(String path)? skip,
    void Function()? checkCanceled,
    void Function(ScannedComic comic, int count)? onBook,
    bool importSelectedFolder = false,
  }) async {
    if (skip?.call(path) == true) return [];
    if (!await _files.exists(path)) {
      throw StateError('路径不存在：$path');
    }

    final entries = await _visibleEntries(path, skip);
    final books = <ScannedComic>[];
    if (importSelectedFolder && entries.any(ComicFileRules.isImageEntry)) {
      final folder = await _files.stat(path);
      if (folder == null) throw StateError('路径不存在：$path');
      books.add(_imageBook(folder, entries));
    }

    for (final entry in entries) {
      checkCanceled?.call();
      final ScannedComic? book;
      if (ComicFileRules.isArchiveEntry(entry)) {
        final title = stripExtension(entry.name);
        book = ScannedComic(
          title: title,
          sourcePath: entry.path,
          chapters: [
            ScannedChapter(
              title: title,
              path: entry.path,
              sortKey: naturalSortKey(entry.name),
              fileSize: entry.size,
              modifiedAt: entry.modifiedAt,
            ),
          ],
        );
      } else if (entry.type == FileEntryType.directory) {
        book = await _bookDirectory(entry, skip, checkCanceled);
      } else {
        continue;
      }
      if (book == null) continue;
      books.add(book);
      onBook?.call(book, books.length);
    }
    return books;
  }

  Future<List<FileEntry>> _visibleEntries(
    String path,
    bool Function(String path)? skip,
  ) async => (await _files.listDirectory(path))
      .where(
        (entry) =>
            !ComicFileRules.isIgnoredEntry(entry.name) &&
            skip?.call(entry.path) != true,
      )
      .toList();

  static ScannedComic _imageBook(FileEntry directory, List<FileEntry> entries) {
    final images = entries.where(ComicFileRules.isImageEntry).toList()
      ..sort((a, b) => naturalCompare(a.name, b.name));
    final title = directoryTitle(directory.name);
    return ScannedComic(
      title: title,
      sourcePath: directory.path,
      coverPath: images.first.path,
      chapters: [
        ScannedChapter(
          title: title,
          path: directory.path,
          sortKey: naturalSortKey(directory.name),
          pageCount: images.length,
          fileSize: images.fold<int>(0, (size, image) => size + image.size),
          modifiedAt: directory.modifiedAt,
        ),
      ],
    );
  }

  Future<ScannedComic?> _bookDirectory(
    FileEntry directory,
    bool Function(String path)? skip,
    void Function()? checkCanceled,
  ) async {
    final entries = await _visibleEntries(directory.path, skip);
    final chapterCandidates =
        entries
            .where(
              (entry) =>
                  entry.type == FileEntryType.directory ||
                  ComicFileRules.isArchiveEntry(entry),
            )
            .toList()
          ..sort((a, b) => naturalCompare(a.name, b.name));

    if (chapterCandidates.isEmpty) {
      return entries.any(ComicFileRules.isImageEntry)
          ? _imageBook(directory, entries)
          : null;
    }

    final chapters = <ScannedChapter>[];
    String? coverPath;
    for (final candidate in chapterCandidates) {
      checkCanceled?.call();
      if (candidate.type == FileEntryType.directory) {
        final pages =
            (await _visibleEntries(
                candidate.path,
                skip,
              )).where(ComicFileRules.isImageEntry).toList()
              ..sort((a, b) => naturalCompare(a.name, b.name));
        if (pages.isEmpty) continue;
        // Archive covers come from the first archive page, not a later chapter.
        if (chapters.isEmpty) coverPath = pages.first.path;
        chapters.add(
          ScannedChapter(
            title: candidate.name,
            path: candidate.path,
            sortKey: naturalSortKey(candidate.name),
            pageCount: pages.length,
            fileSize: pages.fold<int>(0, (size, image) => size + image.size),
            modifiedAt: candidate.modifiedAt,
          ),
        );
      } else {
        chapters.add(
          ScannedChapter(
            title: stripExtension(candidate.name),
            path: candidate.path,
            sortKey: naturalSortKey(candidate.name),
            fileSize: candidate.size,
            modifiedAt: candidate.modifiedAt,
          ),
        );
      }
    }

    if (chapters.isEmpty) return null;
    return ScannedComic(
      title: directoryTitle(directory.name),
      sourcePath: directory.path,
      coverPath: coverPath,
      chapters: chapters,
    );
  }

  static String stripExtension(String name) {
    if (ComicFileRules.isArchivePath(name)) {
      return ComicFileRules.stripArchiveExtension(name);
    }
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static String directoryTitle(String name) {
    return ComicFileRules.stripArchiveExtension(name);
  }
}

import '../entities/chapter.dart';
import '../entities/comic.dart';

typedef IndexedChapter = ({Chapter chapter, String? fingerprint});

typedef IndexedComic = ({
  Comic comic,
  String? coverFingerprint,
  List<IndexedChapter> chapters,
});

/// Content identities used only to reconnect a uniquely matching local source.
/// A missing source remains indexed until the user explicitly removes it.
abstract class LibraryIndexIdentity {
  Future<Map<int, List<IndexedChapter>>> readChapterIndex();
  Future<String?> fingerprintPath(String path);
  Future<String?> savedFingerprint(Chapter chapter);
  Future<void> saveFingerprint(Chapter chapter, String fingerprint);
  Future<void> clearFingerprint(Chapter chapter);
  Future<List<IndexedComic>> maintenanceBatchAfter(
    int comicId, {
    int limit = 64,
  });
  Future<void> fillMissingFingerprint(
    Chapter chapter, {
    required bool Function() isCancelled,
  });
  Future<String?> savedCoverFingerprint(int comicId);
  Future<void> saveCoverFingerprint(
    Comic comic,
    Chapter first,
    String fingerprint,
  );

  /// A second authorized root contains the same chapters in reading order.
  Future<void> rememberAlternateSource({
    required Comic owner,
    required List<IndexedChapter> verifiedChapters,
    required int rootId,
    required String sourcePath,
    required String? coverPath,
    required Map<int, String> chapterPaths,
    required Map<int, String> chapterSortKeys,
  });
  Future<void> reconnect(Comic comic, List<Chapter> chapters);
  Stream<String?> watchSourceRevision(String path);
  Future<void> markComicMissing(int comicId, bool missing);
  Future<void> markChapterMissing(int chapterId, bool missing);
  Stream<Set<int>> watchMissingComics();
  Stream<Set<int>> watchMissingChapters();
  Future<void> forgetComic(int comicId);
}

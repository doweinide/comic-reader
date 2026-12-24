import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart'
    show FileReferencesCompanion;
import '../../../../core/database/database_providers.dart';
import '../../data/local/public_chapter_catalog.dart';
import '../../domain/entities/chapter.dart';
import 'library_providers.dart';

typedef ChapterVersioner =
    Future<void> Function(Chapter chapter, bool Function() cancelled);

final publicChapterVersionerProvider = Provider<ChapterVersioner>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final store = PublicChapterCatalog(db);
  final identity = ref.watch(libraryIndexIdentityProvider);
  final hashes = ref.watch(comicHashServiceProvider);
  Future<void> identify(Chapter chapter, bool Function() cancelled) async {
    if (cancelled() || !await store.isStillUnversioned(chapter)) return;
    final hash = await hashes.fingerprintPathCancellable(
      chapter.path,
      isCancelled: cancelled,
    );
    if (cancelled()) return;
    if (hash == null) throw StateError('无法校验章节内容');
    await db.transaction(() async {
      if (!cancelled() &&
          await store.isStillUnversioned(chapter) &&
          !cancelled()) {
        final references = await db.fileReferenceDao.getByChapter(chapter.id);
        if (cancelled()) return;
        if (!references.any((entry) => entry.path == chapter.path)) {
          await db.fileReferenceDao.upsert(
            FileReferencesCompanion.insert(
              chapterId: chapter.id,
              path: chapter.path,
            ),
          );
        }
        await identity.saveFingerprint(chapter, hash);
      }
    });
  }

  // Both page indexes can discover the same legacy chapter. Wait for its
  // pending fingerprint, then recheck the database in case that task paused.
  final inFlight = <int, Future<void>>{};
  return (chapter, cancelled) async {
    final previous = inFlight[chapter.id];
    Future<void> identifyAfterPrevious() async {
      if (previous != null) {
        try {
          await previous;
        } catch (_) {
          // The previous worker may have been reading an older source.
        }
      }
      await identify(chapter, cancelled);
    }

    final result = identifyAfterPrevious();
    inFlight[chapter.id] = result;
    try {
      await result;
    } finally {
      if (identical(inFlight[chapter.id], result)) inFlight.remove(chapter.id);
    }
  };
});

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/chapter.dart';
import '../../../../core/database/public_chapter_query.dart';

/// The current, accessible sources shared by local page indexes.
class PublicChapterCatalog {
  PublicChapterCatalog(this.db);
  final AppDatabase db;

  Set<String> get catalogTables => {
    db.chapters.actualTableName,
    db.comics.actualTableName,
    db.fileReferences.actualTableName,
    db.appSettings.actualTableName,
  };
  Stream<void> watchCatalog() => watchTableChanges(catalogTables);
  Stream<void> watchTableChanges(Set<String> tables) => db
      .tableUpdates()
      .where((changes) => changes.any((event) => tables.contains(event.table)))
      .map((_) {});

  static const sql = PublicChapterQuery.sql;
  static const strongRevision = '''
 ((substr(revision,1,12)='sha256-file:' AND length(revision)=76 AND substr(revision,13) NOT GLOB '*[^a-f0-9]*')
 OR (substr(revision,1,13)='sha256-pages:' AND length(revision)=77 AND substr(revision,14) NOT GLOB '*[^a-f0-9]*'))''';

  /// File registration and later verification both update file references.
  /// Read visible editions after the transaction settles. OCR imports touch
  /// separate tables and cannot send their results back around this listener.
  Stream<void> watchNewPublicEditions() async* {
    final revisions = db
        .customSelect(
          'SELECT DISTINCT revision FROM ($sql) WHERE $strongRevision',
          readsFrom: {db.fileReferences},
        )
        .watch();
    var previous = <String>{};
    await for (final rows in revisions) {
      final current = {for (final r in rows) r.read<String>('revision')};
      final added = current.any((revision) => !previous.contains(revision));
      previous = current;
      if (added) yield null;
    }
  }

  Future<List<Chapter>> unversionedChaptersAfter(
    int afterId, {
    int limit = 64,
  }) async {
    final rows = await db
        .customSelect(
          'SELECT * FROM ($sql) WHERE id>? AND NOT COALESCE($strongRevision,0) ORDER BY id LIMIT ?',
          variables: [
            Variable.withInt(afterId),
            Variable.withInt(limit.clamp(1, 512)),
          ],
        )
        .get();
    return [
      for (final r in rows)
        Chapter(
          id: r.read('id'),
          comicId: r.read('comic_id'),
          path: r.read('path'),
          title: r.read('chapter_title'),
          sortKey: r.read('sort_key'),
          pageCount: r.read('page_count'),
          fileSize: r.read('file_size'),
          fileModifiedAt: r.readNullable<DateTime>('file_modified_at'),
        ),
    ];
  }

  Future<bool> isStillUnversioned(Chapter c) async {
    final row = await db
        .customSelect(
          'SELECT * FROM ($sql) WHERE id=? AND NOT COALESCE($strongRevision,0)',
          variables: [Variable.withInt(c.id)],
        )
        .getSingleOrNull();
    return row != null &&
        row.read<int>('comic_id') == c.comicId &&
        row.read<String>('path') == c.path &&
        row.read<int>('file_size') == c.fileSize &&
        row.readNullable<DateTime>('file_modified_at') == c.fileModifiedAt;
  }
}

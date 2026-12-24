import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../sync/domain/sync_keys.dart';
import '../../../sync/metadata/domain/sync_event_sink.dart';
import '../../domain/entities/comic.dart';
import '../local/keys/library_storage_keys.dart';

/// Classify public titles in small transactions, including books restored or
/// received directly into the database. No archive or page access is needed.
class ComicTitleTags {
  ComicTitleTags(this.db, this.events);

  final AppDatabase db;
  final SyncEventSink events;

  static final _group = RegExp(r'【([^【】\[\]\r\n]+)】|\[([^【】\[\]\r\n]+)\]');

  static Iterable<String> names(String title) sync* {
    final seen = <String>{};
    for (final match in _group.allMatches(Comic.displayName(title))) {
      final name = (match[1] ?? match[2]!).trim();
      if (name.isNotEmpty && seen.add(SyncKeys.normalizeName(name))) yield name;
    }
  }

  Selectable<QueryRow> _pending(int after, int limit) => db.customSelect(
    '''
    SELECT c.id, c.title FROM comics c
    LEFT JOIN app_settings s ON s.key = ? || c.id
    WHERE c.id > ? AND c.is_private = 0
      AND (instr(c.title, '[') > 0 OR instr(c.title, '【') > 0)
      AND (s.value IS NULL OR s.value != c.title)
    ORDER BY c.id LIMIT ?
    ''',
    variables: [
      Variable.withString(LibraryStorageKeys.titleTagsPrefix),
      Variable.withInt(after),
      Variable.withInt(limit),
    ],
    readsFrom: {db.comics},
  );

  Stream<void> watch() => _pending(0, 1).watch().asyncMap((pending) async {
    if (pending.isNotEmpty) await classifyPending();
  });

  Future<void> classifyPending() async {
    var after = 0;
    while (true) {
      final last = await db.transaction(() async {
        final books = await _pending(after, 32).get();
        if (books.isEmpty) return null;
        final tags = {
          for (final tag in await db.select(db.tags).get())
            SyncKeys.normalizeName(tag.name): tag,
        };
        for (final book in books) {
          final id = book.read<int>('id');
          final title = book.read<String>('title');
          for (final name in names(title)) {
            final key = SyncKeys.normalizeName(name);
            final existing = tags[key];
            if (!await events.recordTitleTag(id, existing?.name ?? name)) {
              continue;
            }
            final tag = tags[key] ??= await db
                .into(db.tags)
                .insertReturning(TagsCompanion.insert(name: name));
            await db
                .into(db.comicTags)
                .insert(
                  ComicTagsCompanion.insert(comicId: id, tagId: tag.id),
                  mode: InsertMode.insertOrIgnore,
                );
          }
          await db.appSettingDao.set(
            '${LibraryStorageKeys.titleTagsPrefix}$id',
            title,
          );
        }
        return books.last.read<int>('id');
      });
      if (last == null) return;
      after = last;
    }
  }
}

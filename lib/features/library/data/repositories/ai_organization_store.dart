import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../sync/domain/sync_keys.dart';
import '../../domain/ai_organization.dart';
import '../datasources/library_local_data_source.dart';

class AiOrganizationStore implements AiOrganizationCatalog {
  const AiOrganizationStore(this._db, this._local);

  final AppDatabase _db;
  final LibraryLocalDataSource _local;

  @override
  Future<List<AiOrganizationBook>> loadBooks(
    AiOrganizationMode mode, {
    List<int>? ids,
  }) async {
    final readGroups = mode != AiOrganizationMode.tagsOnly;
    final rows = await _db
        .customSelect(
          '''
      SELECT c.id, c.title${readGroups ? ', f.id AS group_id, f.name AS group_name' : ''}
      FROM comics c
      ${readGroups ? 'LEFT JOIN collection_comics m ON m.comic_id = c.id LEFT JOIN collections f ON f.id = m.collection_id' : ''}
      WHERE c.is_private = 0
        ${mode == AiOrganizationMode.ungrouped ? 'AND m.collection_id IS NULL' : ''}
        ${ids != null ? 'AND c.id IN (SELECT value FROM json_each(?))' : ''}
      ORDER BY c.sort_key, c.id
      ''',
          variables: [if (ids != null) Variable.withString(jsonEncode(ids))],
        )
        .get();
    final books = <int, AiOrganizationBook>{};
    for (final row in rows) {
      final id = row.read<int>('id');
      final book = books.putIfAbsent(
        id,
        () => AiOrganizationBook(id, row.read<String>('title'), {}),
      );
      final groupId = readGroups ? row.readNullable<int>('group_id') : null;
      if (groupId != null) {
        book.groups[groupId] = row.read<String>('group_name');
      }
    }
    return books.values.toList();
  }

  @override
  Future<AiOrganizationResult> apply(
    AiOrganizationMode mode,
    List<AiOrganizationChange> changes,
  ) => _db.transaction(() async {
    final current = {
      for (final book in await loadBooks(
        mode,
        ids: changes.map((change) => change.book.id).toList(),
      ))
        book.id: book,
    };
    final collections = <String, int>{};
    if (mode != AiOrganizationMode.tagsOnly) {
      final folders = await (_db.select(
        _db.collections,
      )..orderBy([(row) => OrderingTerm.asc(row.id)])).get();
      for (final folder in folders) {
        collections.putIfAbsent(
          SyncKeys.normalizeName(folder.name),
          () => folder.id,
        );
      }
    }
    final tags = {
      for (final tag in await _db.select(_db.tags).get())
        SyncKeys.normalizeName(tag.name): tag.id,
    };
    var grouped = 0;
    var tagged = 0;
    var skipped = 0;
    for (final change in changes) {
      final book = current[change.book.id];
      if (book == null || !change.book.matches(book)) {
        skipped++;
        continue;
      }
      final group = change.suggestion.group;
      if (mode != AiOrganizationMode.tagsOnly && group != null) {
        final key = SyncKeys.normalizeName(group);
        final target = collections[key] ??= (await _local.insertCollection(
          group,
        )).id;
        final removed = book.groups.keys.where((id) => id != target);
        if (!book.groups.containsKey(target) || removed.isNotEmpty) {
          if (!book.groups.containsKey(target)) {
            await _local.addComicToCollection(target, book.id);
          }
          for (final id in removed) {
            await _local.removeComicFromCollection(id, book.id);
          }
          grouped++;
        }
      }
      if (change.suggestion.tags.isNotEmpty) {
        final oldTags = await _local.getComicTags(book.id);
        final oldNames = oldTags
            .map((tag) => SyncKeys.normalizeName(tag.name))
            .toSet();
        final added = <int>{};
        for (final name in change.suggestion.tags) {
          final key = SyncKeys.normalizeName(name);
          if (oldNames.add(key)) {
            added.add(tags[key] ??= (await _local.insertTag(name)).id);
          }
        }
        if (added.isNotEmpty) {
          await _local.setComicTags(book.id, [
            ...oldTags.map((tag) => tag.id),
            ...added,
          ]);
          tagged++;
        }
      }
    }
    return (grouped: grouped, tagged: tagged, skipped: skipped);
  });
}

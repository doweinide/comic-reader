import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/sync_keys.dart';

/// 连接内的来源键索引。仅缓存路径推导的键，权限、内容版本均在事务内实时读取。
/// 临时表和触发器随连接释放，来源改动及其索引失效一起回滚。
abstract final class SyncComicIndex {
  static Future<void> _create(AppDatabase db) async {
    await db.customStatement(
      'CREATE TEMP TABLE sync_comic_keys (comic_id INTEGER PRIMARY KEY, sync_key TEXT)',
    );
    await db.customStatement(
      'CREATE INDEX temp.sync_comic_key ON sync_comic_keys(sync_key)',
    );
    await db.customStatement('''
      CREATE TEMP TRIGGER sync_comic_insert AFTER INSERT ON main.comics
      BEGIN
        INSERT OR REPLACE INTO sync_comic_keys(comic_id) VALUES (NEW.id);
      END''');
    await db.customStatement('''
      CREATE TEMP TRIGGER sync_comic_move AFTER UPDATE OF id, source_path ON main.comics
      WHEN OLD.id != NEW.id OR OLD.source_path != NEW.source_path
      BEGIN
        DELETE FROM sync_comic_keys WHERE comic_id=OLD.id;
        INSERT INTO sync_comic_keys(comic_id) VALUES (NEW.id);
      END''');
    await db.customStatement('''
      CREATE TEMP TRIGGER sync_comic_delete AFTER DELETE ON main.comics
      BEGIN DELETE FROM sync_comic_keys WHERE comic_id=OLD.id; END''');
    await db.customStatement(
      'CREATE TEMP TABLE sync_key_version AS SELECT data_version FROM pragma_data_version',
    );
    await _seed(db);
  }

  static Future<void> _seed(AppDatabase db) => db.customStatement(
    'INSERT INTO temp.sync_comic_keys(comic_id) SELECT id FROM comics',
  );

  /// 在调用方的事务内更新缺失项。路径解码和大小写规则与协议共用。
  static Future<void> prepare(AppDatabase db) async {
    final exists = await db
        .customSelect(
          "SELECT 1 FROM sqlite_temp_master WHERE type='table' AND name='sync_comic_keys'",
        )
        .getSingleOrNull();
    if (exists == null) {
      await _create(db);
    } else {
      // 其他连接无法触发本连接的 TEMP 触发器。外部提交后重新读取来源。
      final stale = await db
          .customSelect(
            'SELECT 1 FROM temp.sync_key_version WHERE data_version != (SELECT data_version FROM pragma_data_version)',
          )
          .getSingleOrNull();
      if (stale != null) {
        await db.customStatement('DELETE FROM temp.sync_comic_keys');
        await db.customStatement(
          'UPDATE temp.sync_key_version SET data_version=(SELECT data_version FROM pragma_data_version)',
        );
        await _seed(db);
      }
    }
    while (true) {
      final pending = await db.customSelect('''
        SELECT c.id, c.source_path FROM temp.sync_comic_keys k
        CROSS JOIN comics c ON c.id=k.comic_id
        WHERE k.sync_key IS NULL LIMIT 512''').get();
      if (pending.isEmpty) return;
      await db.batch((batch) {
        for (final row in pending) {
          batch.customStatement(
            'UPDATE temp.sync_comic_keys SET sync_key=? WHERE comic_id=?',
            [
              SyncKeys.comicSyncKey(row.read<String>('source_path')),
              row.read<int>('id'),
            ],
          );
        }
      });
      if (pending.length < 512) return;
    }
  }

  static Future<bool> hasPrivate(AppDatabase db, String key) async {
    await prepare(db);
    final match = await db
        .customSelect(
          '''
      SELECT 1 FROM temp.sync_comic_keys k
      CROSS JOIN comics c ON c.id=k.comic_id
      WHERE k.sync_key=? AND c.is_private=1 LIMIT 1''',
          variables: [Variable.withString(key)],
        )
        .getSingleOrNull();
    return match != null;
  }

  /// 文件清单必须区分缺失、同名多份和隐私来源，返回该键的全部候选。
  /// 仅在事务内查询，文件读取、取样和网络请求在事务外进行。
  static Future<List<ComicRow>> sources(AppDatabase db, String key) =>
      db.transaction(() async {
        await prepare(db);
        final rows = await db
            .customSelect(
              '''
          SELECT c.* FROM temp.sync_comic_keys k
          CROSS JOIN comics c ON c.id=k.comic_id
          WHERE k.sync_key=? ORDER BY c.sort_key, c.id
          ''',
              variables: [Variable.withString(key)],
            )
            .get();
        return rows
            .map((row) => db.comics.map(row.data))
            .toList(growable: false);
      });

  /// 保留旧事件的首个匹配项规则。书签、成员关系必须唯一匹配。
  static Future<ComicRow?> find(
    AppDatabase db,
    String key, {
    bool unique = false,
  }) async {
    await prepare(db);
    final rows = await db
        .customSelect(
          '''
      SELECT c.* FROM temp.sync_comic_keys k
      CROSS JOIN comics c ON c.id=k.comic_id
      WHERE k.sync_key=? AND NOT EXISTS (
        SELECT 1 FROM temp.sync_comic_keys other
        CROSS JOIN comics hidden ON hidden.id=other.comic_id
        WHERE other.sync_key=k.sync_key AND hidden.is_private=1
      ) ORDER BY k.comic_id LIMIT 2''',
          variables: [Variable.withString(key)],
        )
        .get();
    if (rows.isEmpty || (unique && rows.length != 1)) return null;
    final comic = db.comics.map(rows.first.data);
    return comic.isPrivate ? null : comic;
  }

  static Future<ChapterRow?> chapter(
    AppDatabase db,
    int comicId,
    String sortKey, {
    bool unique = false,
  }) async {
    final query = db.select(db.chapters)
      ..where(
        (row) => row.comicId.equals(comicId) & row.sortKey.equals(sortKey),
      )
      ..orderBy([(row) => OrderingTerm.asc(row.id)])
      ..limit(2);
    final rows = await query.get();
    return unique ? rows.singleOrNull : rows.firstOrNull;
  }
}

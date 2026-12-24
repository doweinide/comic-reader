/// 旧版测试库仅保留迁移建索引时需要的传输字段。
const legacyTransferSchema = '''
  CREATE TABLE transfer_tasks(comic_sync_key TEXT, chapter_sort_key TEXT, state TEXT);
''';

/// Character tables present from v10 through v14, before book-local numbers.
const legacyCharacterSchema =
    '''
  $legacyTransferSchema
  CREATE TABLE IF NOT EXISTS comics(id INTEGER PRIMARY KEY,is_private INTEGER DEFAULT 0,sort_key TEXT,created_at INTEGER,last_read_at INTEGER,library_root_id INTEGER);
  CREATE TABLE character_groups (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    comic_id INTEGER NOT NULL REFERENCES comics(id) ON DELETE CASCADE,
    name TEXT NOT NULL DEFAULT '',
    created_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP))
  );
  CREATE TABLE character_appearances (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    comic_id INTEGER NOT NULL REFERENCES comics(id) ON DELETE CASCADE,
    chapter_id INTEGER NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    group_id INTEGER REFERENCES character_groups(id) ON DELETE SET NULL,
    page INTEGER NOT NULL, source_key TEXT NOT NULL, source_revision TEXT NOT NULL,
    model_version TEXT NOT NULL, "left" REAL NOT NULL, "top" REAL NOT NULL,
    width REAL NOT NULL, height REAL NOT NULL, confidence REAL NOT NULL,
    embedding BLOB NOT NULL, thumbnail BLOB, manually_assigned INTEGER NOT NULL DEFAULT 0
  );
''';

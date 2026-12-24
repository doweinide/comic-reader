/// All entries are local derived data. Parent keys keep a chapter replacement
/// or deletion atomic across its coverage, page checkpoints and color postings.
const pageColorSchema = [
  '''CREATE TABLE page_color_chapters (
       chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
       revision TEXT NOT NULL, page_count INTEGER NOT NULL,
       next_page INTEGER NOT NULL DEFAULT 0,
       indexed_pages INTEGER NOT NULL DEFAULT 0, failed_pages INTEGER NOT NULL DEFAULT 0
     )''',
  '''CREATE TABLE page_color_pages (
       chapter_id INTEGER NOT NULL REFERENCES page_color_chapters(chapter_id) ON DELETE CASCADE,
       page INTEGER NOT NULL, failed INTEGER NOT NULL,
       PRIMARY KEY(chapter_id,page)
     ) WITHOUT ROWID''',
  '''CREATE TABLE page_color_tones (
       rgb INTEGER PRIMARY KEY, bucket INTEGER NOT NULL,
       l REAL NOT NULL,a REAL NOT NULL,b REAL NOT NULL
     )''',
  'CREATE INDEX idx_page_color_bucket ON page_color_tones(bucket)',
  '''CREATE TABLE page_color_swatches (
       chapter_id INTEGER NOT NULL, page INTEGER NOT NULL, ordinal INTEGER NOT NULL,
       rgb INTEGER NOT NULL, fraction REAL NOT NULL,
       PRIMARY KEY(chapter_id,page,ordinal),
       FOREIGN KEY(chapter_id,page) REFERENCES page_color_pages(chapter_id,page) ON DELETE CASCADE
     ) WITHOUT ROWID''',
  '''CREATE INDEX idx_page_color_postings ON page_color_swatches(rgb,fraction DESC,chapter_id,page)''',
  '''CREATE TRIGGER page_color_prune_tones AFTER DELETE ON page_color_swatches
       WHEN NOT EXISTS (SELECT 1 FROM page_color_swatches WHERE rgb=OLD.rgb)
       BEGIN DELETE FROM page_color_tones WHERE rgb=OLD.rgb; END''',
];

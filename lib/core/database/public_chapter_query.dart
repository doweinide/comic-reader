/// Current public chapters and the strong revision agreed by their file references.
abstract final class PublicChapterQuery {
  static const missingComicSourcePrefix = 'library_missing_comic_';
  static const missingChapterSourcePrefix = 'library_missing_chapter_';

  // A setting with an old fingerprint cannot revive an invalidated file ref.
  static const revisionForChapter = '''
(SELECT CASE WHEN COUNT(*)=COUNT(r.file_hash) AND MIN(r.file_hash)=MAX(r.file_hash)
 THEN MIN(r.file_hash) END FROM file_references r
 WHERE r.chapter_id=c.id AND r.path=c.path)
''';

  static const sql =
      '''
SELECT c.id, c.comic_id, c.path, c.title AS chapter_title, c.page_count, c.sort_key,
 c.file_size, c.file_modified_at, c.created_at, b.title AS comic_title, b.sort_key AS comic_sort_key,
 $revisionForChapter AS revision
FROM chapters c JOIN comics b ON b.id=c.comic_id
WHERE b.is_private=0 AND NOT EXISTS (
 SELECT 1 FROM app_settings m WHERE m.key IN
 ('$missingComicSourcePrefix' || c.comic_id,
  '$missingChapterSourcePrefix' || c.id))
''';
}

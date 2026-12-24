import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/utils/logger.dart';
import '../../../../shared/utils/natural_sort.dart';
import '../../../files/data/services/file_system_service_impl.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/entities/file_entry.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../domain/contracts/library_index_identity.dart';
import '../local/chapter_row_mapping.dart';
import '../local/keys/library_storage_keys.dart';

/// Streaming content SHA-256, independent of size and modification times.
/// Folder identities preserve the reading order of visible image contents.
class ComicHashService {
  ComicHashService(this._db, {FileSystemService? fileSystem})
    : _fs = fileSystem ?? const FileSystemServiceImpl();

  final AppDatabase _db;
  final FileSystemService _fs;

  static String identityKey(int chapterId) =>
      LibraryStorageKeys.chapterContentIdentity(chapterId);

  /// Loads the indexed chapters across roots for a scan's identity matching.
  Future<Map<int, List<IndexedChapter>>> readChapterIndex({
    int? comicId,
    List<int>? comicIds,
  }) async {
    final chapters = _db.chapters;
    final settings = _db.appSettings;
    final references = _db.fileReferences;
    final key =
        const Variable(LibraryStorageKeys.chapterContentIdentityPrefix) +
        chapters.id.dartCast<String>();
    final referenceHash = references.fileHash.min();
    // An absent, invalidated or divergent reference invalidates the saved hash.
    final referencesAgree =
        references.fileHash.count().equalsExp(references.id.count()) &
        referenceHash.equalsExp(references.fileHash.max());
    final query =
        _db.select(chapters).join([
            leftOuterJoin(
              settings,
              settings.key.equalsExp(key),
              useColumns: false,
            ),
            leftOuterJoin(
              references,
              references.chapterId.equalsExp(chapters.id) &
                  references.path.equalsExp(chapters.path),
              useColumns: false,
            ),
          ])
          ..addColumns([settings.value, referenceHash, referencesAgree])
          ..groupBy([chapters.id])
          ..orderBy([
            OrderingTerm.asc(chapters.comicId),
            OrderingTerm.asc(chapters.sortKey),
            OrderingTerm.asc(chapters.id),
          ]);

    if (comicId != null) query.where(chapters.comicId.equals(comicId));
    if (comicIds != null) query.where(chapters.comicId.isIn(comicIds));
    final byComic = <int, List<IndexedChapter>>{};
    for (final row in await query.get()) {
      final chapter = row.readTable(chapters).toChapter();
      final digest = _decodeFingerprint(row.read(settings.value), chapter.path);
      final fingerprint =
          row.read(referencesAgree) == true && row.read(referenceHash) == digest
          ? digest
          : null;
      byComic.putIfAbsent(chapter.comicId, () => []).add((
        chapter: chapter,
        fingerprint: fingerprint,
      ));
    }
    return byComic;
  }

  Future<String?> savedFingerprint(int chapterId, String path) async {
    final settings = _db.appSettings;
    final references = _db.fileReferences;
    final query = _db.selectOnly(settings)
      ..join([
        innerJoin(
          references,
          references.chapterId.equals(chapterId) & references.path.equals(path),
        ),
      ])
      ..addColumns([settings.value, references.fileHash])
      ..where(settings.key.equals(identityKey(chapterId)));
    final rows = await query.get();
    final digest = _decodeFingerprint(
      rows.firstOrNull?.read(settings.value),
      path,
    );
    // Writers such as file synchronization invalidate the file reference hash
    // before replacing content. An older AppSettings identity must not undo it.
    return digest != null &&
            rows.every((row) => row.read(references.fileHash) == digest)
        ? digest
        : null;
  }

  static String? _decodeFingerprint(String? raw, String path) {
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw);
      if (value is! Map || value['path'] != path) return null;
      final digest = value['digest'];
      return digest is String && isContentFingerprint(digest) ? digest : null;
    } on FormatException {
      return null;
    }
  }

  static bool isContentFingerprint(String value) =>
      RegExp(r'^sha256-(?:file|pages):[a-f0-9]{64}$').hasMatch(value);

  Future<void> saveFingerprint(
    int chapterId,
    String path,
    String digest,
  ) async {
    final chapter = await (_db.select(
      _db.chapters,
    )..where((t) => t.id.equals(chapterId))).getSingleOrNull();
    if (chapter == null || chapter.path != path) return;
    await _db.appSettingDao.set(
      identityKey(chapterId),
      jsonEncode({'path': path, 'digest': digest}),
    );
    await (_db.update(_db.fileReferences)..where(
          (t) =>
              t.chapterId.equals(chapterId) &
              t.path.equals(path) &
              t.fileHash.isNotValue(digest),
        ))
        .write(FileReferencesCompanion(fileHash: Value(digest)));
  }

  Future<String?> fingerprintPath(String path) =>
      fingerprintPathCancellable(path);

  Future<String?> fingerprintPathCancellable(
    String path, {
    bool Function()? isCancelled,
  }) async {
    try {
      if (isCancelled?.call() == true) return null;
      if (await _fs.isDirectory(path)) {
        final entries = await _fs.listDirectory(path, includeMetadata: false);
        final pages = entries.where((entry) {
          if (entry.type == FileEntryType.directory || _ignored(entry.name)) {
            return false;
          }
          final extension = entry.name.split('.').last.toLowerCase();
          return FileSystemServiceImpl.imageExtensions.contains(extension);
        }).toList()..sort((a, b) => naturalCompare(a.name, b.name));
        if (pages.isEmpty) return null;
        final digests = <String>[];
        for (final page in pages) {
          final digest = await _fileHash(page.path, isCancelled);
          if (digest == null) return null;
          digests.add(digest);
        }
        return 'sha256-pages:${sha256.convert(utf8.encode(jsonEncode(digests)))}';
      }
      final digest = await _fileHash(path, isCancelled);
      return digest == null ? null : 'sha256-file:$digest';
    } catch (e, s) {
      AppLogger.w('内容校验失败：$path', e, s);
      return null;
    }
  }

  Future<String?> _fileHash(String path, bool Function()? isCancelled) async {
    if (isCancelled?.call() == true) return null;
    final fs = _fs;
    if (fs is FileContentHashing) {
      final digest = await (fs as FileContentHashing).contentSha256(path);
      return isCancelled?.call() == true ? null : digest;
    }
    if (path.startsWith('content://')) {
      throw StateError('文件提供者没有实时内容校验能力');
    }
    final local = await fs.cacheFile(path);
    if (isCancelled?.call() == true) return null;
    if (isCancelled == null && ComicFileRules.isArchivePath(path)) {
      return await _hashArchiveOffThread(local);
    }
    final stream = File(local).openRead();
    var interrupted = false;
    final chunks = isCancelled == null
        ? stream
        : stream.takeWhile((_) {
            interrupted = isCancelled();
            return !interrupted;
          });
    final digest = await sha256.bind(chunks).first;
    return interrupted || isCancelled?.call() == true
        ? null
        : digest.toString();
  }

  static bool _ignored(String name) =>
      name.startsWith('.') || name.startsWith('__MACOSX') || name.endsWith('~');

  /// Compute and store a typed strong hash; legacy MD5 is never reused.
  Future<String?> ensureChapterHash(
    int chapterId,
    String path, {
    bool force = false,
  }) async {
    if (!force) {
      final saved = await savedFingerprint(chapterId, path);
      if (saved != null) return saved;
    }
    final digest = await fingerprintPath(path);
    if (digest != null) await saveFingerprint(chapterId, path, digest);
    return digest;
  }
}

Future<String> _hashArchiveOffThread(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).first).toString(),
);

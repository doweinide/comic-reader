import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'local/keys/online_keys.dart';
import 'online_library.dart';
import 'online_shelf.dart';

typedef OfflineChapter = ({
  OnlineBook book,
  OnlineChapter chapter,
  int order,
  int size,
  int done,
  int partialBytes,
  String? signature,
  String token,
});

Future<String> _digest(Uint8List bytes) async {
  if (bytes.length < 128 << 10) return sha256.convert(bytes).toString();
  final data = TransferableTypedData.fromList([bytes]);
  return Isolate.run(
    () => sha256.convert(data.materialize().asUint8List()).toString(),
  );
}

typedef PageProgress = void Function(int done, int total);

/// Each chapter is one application-owned, non-scannable file. The page table
/// stays separate from the small shelf entry. Only a committed chapter has
/// a positive byte count and may be opened by the reader.
class OfflineChapters {
  OfflineChapters(this.library, Directory base)
    : _root = Directory('${base.path}/.comic-offline-v1');

  final OnlineLibrary library;
  final Directory _root;
  OnlineDatabase get _db => library.database;
  static const _invalid = CacheException(message: '离线副本不完整，请移除后重新下载');

  String _key(String path) => OnlineKeys.offline + path;

  Future<File> _file(String path, String token) async {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(token)) throw _invalid;
    final type = await FileSystemEntity.type(_root.path, followLinks: false);
    if (type != FileSystemEntityType.directory &&
        type != FileSystemEntityType.notFound) {
      throw _invalid;
    }
    final id = sha256.convert(utf8.encode(path));
    final file = File('${_root.path}/$id-$token.pages');
    final target = await FileSystemEntity.type(file.path, followLinks: false);
    if (target != FileSystemEntityType.file &&
        target != FileSystemEntityType.notFound) {
      throw _invalid;
    }
    return file;
  }

  OfflineChapter _decode(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return (
      book: savedBook(data),
      chapter: (
        id: data['chapter'] as String,
        title: data['label'] as String,
        pages: data['pages'] as int,
      ),
      order: data['order'] as int,
      size: data['size'] as int,
      done: data['done'] as int? ?? 0,
      partialBytes: data['partialBytes'] as int? ?? 0,
      signature: data['signature'] as String?,
      token: data['token'] as String,
    );
  }

  Future<Map<String, OfflineChapter>> list() async {
    final rows =
        await (_db.select(_db.appSettings)..where(
              (s) => s.key.isBetweenValues(
                OnlineKeys.offline,
                '${OnlineKeys.offline}\u007f',
              ),
            ))
            .get();
    return {
      for (final row in rows)
        row.key.substring(OnlineKeys.offline.length): _decode(row.value),
    };
  }

  Future<OfflineChapter?> _lookup(String path) async {
    final raw = await _db.appSettingDao.get(_key(path));
    return raw == null ? null : _decode(raw);
  }

  final _writing = <String>{};

  // Keep the completed index format unchanged. Partial rows are small, so
  // checkpointing one page never rewrites the whole chapter.
  Future<void> _clearPartial(String token) async {
    final prefix = OnlineKeys.partialPages(token);
    await (_db.delete(
      _db.appSettings,
    )..where((s) => s.key.isBetweenValues(prefix, '$prefix~'))).go();
  }

  Future<List<List<Object>>> _restore(
    RandomAccessFile handle,
    OfflineChapter item,
    List<String> keys,
    void Function() check,
  ) async {
    final prefix = OnlineKeys.partialPages(item.token);
    final rows =
        await (_db.select(_db.appSettings)
              ..where((s) => s.key.isBetweenValues(prefix, '$prefix~'))
              ..orderBy([(s) => OrderingTerm.asc(s.key)]))
            .get();
    if (rows.length != item.done || rows.length > keys.length) throw _invalid;
    final index = <List<Object>>[];
    await handle.setPosition(0);
    var start = 0;
    for (final (i, row) in rows.indexed) {
      check();
      if (row.key != _partialKey(item.token, i)) throw _invalid;
      final page = jsonDecode(row.value) as List;
      final end = page[0] as int;
      final length = end - start;
      if (length <= 0 || length > 32 << 20) throw _invalid;
      final bytes = await handle.read(length);
      if (bytes.length != length || await _digest(bytes) != page[1]) {
        throw _invalid;
      }
      index.add([keys[i], end, page[1] as String]);
      start = end;
    }
    check();
    if (start != item.partialBytes) throw _invalid;
    // A kill between flushing the file and committing its checkpoint can
    // leave only an uncommitted tail. Never append beyond that tail.
    if (await handle.length() != start) await handle.truncate(start);
    await handle.setPosition(start);
    return index;
  }

  String _partialKey(String token, int page) =>
      '${OnlineKeys.partialPages(token)}${page.toString().padLeft(5, '0')}';

  Future<void> download(
    OnlineBook book,
    OnlineChapter chapter,
    int order,
    OnlineSource source, {
    required bool Function() cancelled,
    required PageProgress progress,
    bool Function()? paused,
  }) async {
    if (source.site != book.site) throw ArgumentError('来源不匹配');
    final path = onlineChapterPath(book, chapter);
    if (!_writing.add(path)) throw const CacheException(message: '此章正在下载');
    try {
      await _download(
        book,
        chapter,
        order,
        source,
        path,
        cancelled,
        progress,
        paused,
      );
    } finally {
      _writing.remove(path);
    }
  }

  Future<void> _download(
    OnlineBook book,
    OnlineChapter chapter,
    int order,
    OnlineSource source,
    String path,
    bool Function() cancelled,
    PageProgress progress,
    bool Function()? paused,
  ) async {
    void check() {
      if (cancelled()) throw const CacheException(message: '已取消下载');
    }

    final previous = await _lookup(path);
    if (previous != null && previous.size > 0) {
      throw const CacheException(message: '此章已有离线记录');
    }
    check();
    final pages = await source.pages(book.id, chapter.id);
    check();
    final count = pages.keys.length;
    if (chapter.pages != 0 && count != chapter.pages) {
      throw const ParseException(message: '页数发生变化，请刷新目录后重试');
    }
    final signature = OnlineLibrary.pageSignature(pages.keys);
    if (previous != null && previous.signature != signature) {
      throw const ParseException(message: '章节版本与下载记录不符。请核对目录，移除旧下载后再试');
    }
    await library.verifyPages(path, pages.keys, remember: false);
    check();
    final rng = Random.secure();
    final token =
        previous?.token ??
        List.generate(
          16,
          (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final file = await _file(path, token);
    String label({int size = 0, int done = 0, int partialBytes = 0}) =>
        jsonEncode({
          ...bookLabel(book),
          'chapter': chapter.id,
          'label': chapter.title,
          'pages': count,
          'order': order,
          'token': token,
          'size': size,
          if (size == 0) ...{
            'signature': signature,
            'done': done,
            'partialBytes': partialBytes,
          },
        });
    if (previous == null) {
      await _root.create(recursive: true);
      await _db.transaction(() async {
        if (await _lookup(path) != null) {
          throw const CacheException(message: '此章已有离线记录');
        }
        await _db.appSettingDao.set(_key(path), label());
      });
    }
    Future<void> verifyOwner() async {
      final current = await _lookup(path);
      if (current == null || current.token != token || current.size != 0) {
        throw _invalid;
      }
    }

    var done = previous?.done ?? 0;
    var size = previous?.partialBytes ?? 0;
    var ownsFile = previous != null;
    try {
      check();
      if (previous == null) {
        await file.create(exclusive: true);
        ownsFile = true;
      } else if (!await file.exists()) {
        throw _invalid;
      }
      final handle = await (await _file(
        path,
        token,
      )).open(mode: FileMode.append);
      final List<List<Object>> index;
      try {
        index = previous == null
            ? <List<Object>>[]
            : await _restore(handle, previous, pages.keys, check);
        progress(done, count);
        for (int i = done; i < count; i++) {
          check();
          final bytes = await pages.read(i);
          check();
          if (bytes.isEmpty || bytes.length > 32 << 20) throw _invalid;
          final digest = await _digest(bytes);
          check();
          await handle.writeFrom(bytes);
          await handle.flush();
          size += bytes.length;
          index.add([pages.keys[i], size, digest]);
          await _db.transaction(() async {
            await verifyOwner();
            await _db.appSettingDao.set(
              _partialKey(token, i),
              jsonEncode([size, digest]),
            );
            await _db.appSettingDao.set(
              _key(path),
              label(done: i + 1, partialBytes: size),
            );
          });
          done = i + 1;
          check();
          progress(done, count);
        }
      } finally {
        await handle.close();
      }
      if (await file.length() != size) throw _invalid;
      await _db.transaction(() async {
        await verifyOwner();
        await library.verifyPages(path, pages.keys);
        check();
        await _db.appSettingDao.set(
          OnlineKeys.pageIndex(path),
          jsonEncode(index),
        );
        await _clearPartial(token);
        await _db.appSettingDao.set(_key(path), label(size: size));
        check();
      });
    } catch (_) {
      if (done == 0 || cancelled() && paused?.call() != true) {
        await _db.transaction(() async {
          await verifyOwner();
          if (ownsFile) {
            final partial = await _file(path, token);
            if (await partial.exists()) await partial.delete();
          }
          await _clearPartial(token);
          await _db.appSettingDao.remove(_key(path));
        });
      }
      rethrow;
    }
  }

  Future<List<List>> _index(String path, OfflineChapter item) async {
    final file = await _file(path, item.token);
    final raw = await _db.appSettingDao.get(OnlineKeys.pageIndex(path));
    if (raw == null ||
        !await file.exists() ||
        await file.length() != item.size) {
      throw _invalid;
    }
    final rows = (jsonDecode(raw) as List).cast<List>();
    if (rows.isEmpty ||
        rows.length != item.chapter.pages ||
        rows.last[1] != item.size) {
      throw _invalid;
    }
    return rows;
  }

  /// Compare editions by the ordered content of the pages, never by URL or
  /// title. Require the same published copy that the user selected.
  Future<String> contentSignature(OfflineChapter item) async {
    final path = onlineChapterPath(item.book, item.chapter);
    if (item.size <= 0 || await _lookup(path) != item) throw _invalid;
    final rows = await _index(path, item);
    await library.verifyPages(path, [
      for (final row in rows) row[0] as String,
    ], remember: false);
    return OnlineLibrary.pageSignature([
      for (final row in rows) row[2] as String,
    ]);
  }

  Future<OnlinePages?> open(String path) async {
    final item = await _lookup(path);
    if (item == null || item.size == 0) return null;
    final rows = await _index(path, item);
    return OnlinePages(
      keys: rows.map((r) => r[0] as String),
      read: (i) async {
        final start = i == 0 ? 0 : rows[i - 1][1] as int;
        final length = (rows[i][1] as int) - start;
        if (start < 0 ||
            length <= 0 ||
            length > 32 << 20 ||
            start + length > item.size) {
          throw _invalid;
        }
        final handle = await (await _file(path, item.token)).open();
        try {
          await handle.setPosition(start);
          final Uint8List bytes = await handle.read(length);
          if (bytes.length != length || await _digest(bytes) != rows[i][2]) {
            throw _invalid;
          }
          return bytes;
        } finally {
          await handle.close();
        }
      },
    );
  }

  Future<void> remove(OfflineChapter item) async {
    final path = onlineChapterPath(item.book, item.chapter);
    if (_writing.contains(path)) throw const CacheException(message: '此章正在下载');
    await _db.transaction(() async {
      final current = await _lookup(path);
      if (current?.token != item.token || current?.size != item.size) return;
      final file = await _file(path, item.token);
      if (await file.exists()) await file.delete();
      await _clearPartial(item.token);
      await _db.appSettingDao.remove(OnlineKeys.pageIndex(path));
      await _db.appSettingDao.remove(_key(path));
    });
  }
}

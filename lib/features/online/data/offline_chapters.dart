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

  /// Reserve a private filename before starting. A process kill leaves a
  /// removable interrupted entry, never a published partial chapter.
  Future<void> download(
    OnlineBook book,
    OnlineChapter chapter,
    int order,
    OnlineSource source, {
    required bool Function() cancelled,
    required PageProgress progress,
  }) async {
    if (source.site != book.site) throw ArgumentError('来源不匹配');
    final path = onlineChapterPath(book, chapter);
    void check() {
      if (cancelled()) throw const CacheException(message: '已取消下载');
    }

    final pages = await source.pages(book.id, chapter.id);
    check();
    final count = pages.keys.length;
    if (chapter.pages != 0 && count != chapter.pages) {
      throw const ParseException(message: '页数发生变化，请刷新目录后重试');
    }
    // Reject a replaced chapter before transferring its images. Pin a new
    // version only in the final commit, so a failed transfer leaves no anchor.
    await library.verifyPages(path, pages.keys, remember: false);
    check();
    final rng = Random.secure();
    final token = List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final file = await _file(path, token);
    await _root.create(recursive: true);
    String label(int size) => jsonEncode({
      ...bookLabel(book),
      'chapter': chapter.id,
      'label': chapter.title,
      'pages': count,
      'order': order,
      'token': token,
      'size': size,
    });
    await _db.transaction(() async {
      if (await _lookup(path) != null) {
        throw const CacheException(message: '此章已有离线记录');
      }
      await _db.appSettingDao.set(_key(path), label(0));
    });
    var created = false;
    try {
      check();
      await file.create(exclusive: true);
      created = true;
      final handle = await file.open(mode: FileMode.writeOnly);
      final index = <List<Object>>[];
      int size = 0;
      try {
        progress(0, count);
        for (int i = 0; i < count; i++) {
          check();
          final bytes = await pages.read(i);
          check();
          if (bytes.isEmpty || bytes.length > 32 << 20) throw _invalid;
          await handle.writeFrom(bytes);
          size += bytes.length;
          index.add([pages.keys[i], size, await _digest(bytes)]);
          progress(i + 1, count);
        }
        await handle.flush();
      } finally {
        await handle.close();
      }
      if (await file.length() != size) throw _invalid;
      await _db.transaction(() async {
        if ((await _lookup(path))?.token != token) throw _invalid;
        await library.verifyPages(path, pages.keys);
        check();
        await _db.appSettingDao.set(
          OnlineKeys.pageIndex(path),
          jsonEncode(index),
        );
        await _db.appSettingDao.set(_key(path), label(size));
        check();
      });
    } catch (_) {
      if (created) {
        final partial = await _file(path, token);
        if (await partial.exists()) await partial.delete();
      }
      await _db.transaction(() async {
        if ((await _lookup(path))?.token == token) {
          await _db.appSettingDao.remove(_key(path));
        }
      });
      rethrow;
    }
  }

  Future<OnlinePages?> open(String path) async {
    final item = await _lookup(path);
    if (item == null || item.size == 0) return null;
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
    await _db.transaction(() async {
      if ((await _lookup(path))?.token != item.token) return;
      final file = await _file(path, item.token);
      if (await file.exists()) await file.delete();
      await _db.appSettingDao.remove(OnlineKeys.pageIndex(path));
      await _db.appSettingDao.remove(_key(path));
    });
  }
}

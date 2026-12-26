import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import '../../reader/domain/contracts/comic_source.dart';
import '../../reader/domain/contracts/reader_engine.dart';
import '../domain/online_source.dart';
import 'bt_catalog.dart';
import 'online_http.dart';
import 'online_library.dart';
import 'qbittorrent.dart';

/// A session may read only complete files of the selected image volume. The
/// original file list fixes physical page numbers even when pieces arrive late.
class BtImageReader implements ReaderEngine, ComicSource {
  BtImageReader._(this._client, this._task, this._volume);

  QBittorrent? _client;
  final BtTask _task;
  final BtVolume _volume;
  final _cancel = CancelToken();
  final _waiting = <int>{};
  Future<BtVolume>? _checking;
  int _pollFailures = 0;
  late final int comicId;
  late final String path;
  late final List<PageEntry> _entries;
  bool get closed => _client == null;
  bool get waiting => _waiting.isNotEmpty;

  static const _changed = ServerException(message: '下载任务或卷内容已变化，请返回下载列表重新选择');

  static Future<BtImageReader> open(
    QBittorrent client,
    BtTask task,
    BtVolume volume,
    OnlineLibrary library,
  ) async {
    if (!client.direct || !task.canRead || !volume.canStream) throw _changed;
    final reader = BtImageReader._(client, task, volume);
    final latest = await reader._current();
    if (!latest.canStream) throw _changed;
    final id = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              client.base.toString(),
              task.id,
              for (final file in volume.files)
                [file.index, file.path, file.size],
            ]),
          ),
        )
        .toString();
    final OnlineBook book = (
      site: OnlineSite.bt,
      id: id,
      title: task.name,
      subtitle: '',
      cover: null,
    );
    final chapter = (
      id: 'images',
      title: volume.path.split('/').last,
      pages: volume.files.length,
    );
    reader.path = onlineChapterPath(book, chapter);
    reader._entries = List.unmodifiable([
      for (final (page, file) in volume.files.indexed)
        PageEntry(
          index: page,
          name: file.name,
          size: file.size,
          sourceKey: '$id/${file.index}',
        ),
    ]);
    reader.comicId = (await library.open(book, [chapter], chapter)).comicId;
    return reader;
  }

  Future<BtVolume> _current() =>
      _checking ??= _checkVolume().whenComplete(() => _checking = null);

  Future<BtVolume> _checkVolume() async {
    final client = _client;
    if (client == null) throw _changed;
    final task = await client.current(_task);
    if (closed || !task.canRead) throw _changed;
    final catalog = await client.files(task);
    final volume = catalog.volumes
        .where((v) => v.key == _volume.key)
        .firstOrNull;
    if (closed ||
        volume == null ||
        !volume.images ||
        volume.files.length != _volume.files.length) {
      throw _changed;
    }
    for (final (index, file) in volume.files.indexed) {
      final old = _volume.files[index];
      if (!file.selected ||
          old.index != file.index ||
          old.path != file.path ||
          old.size != file.size) {
        throw _changed;
      }
    }
    return volume;
  }

  /// A failed connection must not leave pages polling forever. After a few
  /// failures let the normal page load surface a manual retry instead.
  Future<List<int>> pagesToRefresh() async {
    if (closed || !waiting) return const [];
    final BtVolume latest;
    try {
      latest = await _current();
      _pollFailures = 0;
    } on Exception {
      if (++_pollFailures < 3) return const [];
      _pollFailures = 0;
      final retry = _waiting.toList();
      _waiting.clear();
      return retry;
    }
    final ready = _waiting.where((i) => latest.files[i].progress == 1).toList();
    _waiting.removeAll(ready);
    return ready;
  }

  @override
  ComicSource sourceFor(String chapterPath) {
    if (chapterPath != path || closed) throw _changed;
    return this;
  }

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    sourceFor(chapterPath);
    return _entries;
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    sourceFor(chapterPath);
    RangeError.checkValidIndex(pageIndex, _entries);
    final file = (await _current()).files[pageIndex];
    if (closed) throw _changed;
    if (file.progress != 1) {
      _waiting.add(pageIndex);
      throw const PagePending();
    }
    _waiting.remove(pageIndex);
    final bytes = BytesBuilder(copy: false);
    final stream = await _client!.download(_task, file, _cancel);
    await for (final chunk in stream) {
      if (closed || bytes.length + chunk.length > file.size) throw _changed;
      bytes.add(chunk);
    }
    if (closed || bytes.length != file.size) throw _changed;
    return OnlineHttp.checkedImage(bytes.takeBytes());
  }

  @override
  Future<void> dispose() async {
    _client = null;
    _cancel.cancel();
    _waiting.clear();
  }
}

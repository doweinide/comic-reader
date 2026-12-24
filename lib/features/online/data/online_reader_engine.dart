import 'dart:typed_data';

import '../../../core/error/exceptions.dart';
import '../../reader/domain/contracts/comic_source.dart';
import '../../reader/domain/contracts/reader_engine.dart';
import '../domain/online_source.dart';

typedef _Index = ({OnlinePages manifest, List<PageEntry> entries});

/// One reader session. Page lists are shared between the chapter loader,
/// thumbnails and image requests. The existing reader LRU owns the bytes.
class OnlineReaderEngine implements ReaderEngine, ComicSource {
  OnlineReaderEngine(
    OnlineSource source, {
    required this.verifyPages,
    this.offlinePages,
  }) : site = source.site,
       _source = source;
  OnlineReaderEngine.offline(
    this.site, {
    required this.verifyPages,
    required this.offlinePages,
  }) : _source = null;
  final OnlineSite site;
  final Future<OnlinePages?> Function(String path)? offlinePages;
  final Future<void> Function(String path, List<String> keys) verifyPages;
  final OnlineSource? _source;
  final _indexes = <String, Future<_Index>>{};
  bool _closed = false;

  @override
  ComicSource sourceFor(String chapterPath) => this;

  Future<_Index> _index(String path) {
    if (_closed) throw StateError('阅读已结束');
    final cached = _indexes.remove(path);
    if (cached != null) return _indexes[path] = cached;
    if (_indexes.length >= 6) _indexes.remove(_indexes.keys.first);
    late final Future<_Index> request;
    request = _load(path).onError((Object error, StackTrace stack) {
      if (identical(_indexes[path], request)) _indexes.remove(path);
      Error.throwWithStackTrace(error, stack);
    });
    return _indexes[path] = request;
  }

  Future<_Index> _load(String path) async {
    final uri = Uri.parse(path);
    if (uri.scheme != 'online' ||
        uri.host != site.key ||
        uri.pathSegments.length != 2) {
      throw const FormatException('来源与章节不匹配');
    }
    final saved = await offlinePages?.call(path);
    final source = _source;
    if (saved == null && source == null) {
      throw const CacheException(message: '此章没有离线副本');
    }
    final manifest =
        saved ?? await source!.pages(uri.pathSegments[0], uri.pathSegments[1]);
    if (_closed) throw StateError('阅读已结束');
    await verifyPages(path, manifest.keys);
    return (
      manifest: manifest,
      entries: List<PageEntry>.unmodifiable([
        for (final (index, key) in manifest.keys.indexed)
          PageEntry(
            index: index,
            name: '第 ${index + 1} 页',
            sourceKey: key,
            versioned: true,
          ),
      ]),
    );
  }

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async =>
      (await _index(chapterPath)).entries;

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    final index = await _index(chapterPath);
    RangeError.checkValidIndex(pageIndex, index.entries);
    return index.manifest.read(pageIndex);
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    _indexes.clear();
    _source?.close();
  }
}

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'online_http.dart';
import 'remote_library.dart';

const _invalid = ParseException(message: '无法读取 Komga 书库，请核对服务地址和接口版本');
final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,160}$');

String _id(Object? value) {
  if (value is! String || !_idPattern.hasMatch(value)) throw _invalid;
  return value;
}

String _title(Json row) {
  final meta = row['metadata'];
  final title = meta is Json ? meta['title'] : null;
  final name = title is String && title.trim().isNotEmpty ? title : row['name'];
  if (name is! String || name.trim().isEmpty) throw _invalid;
  return name;
}

class KomgaSource implements OnlineSource {
  KomgaSource(this.library, this.http);
  final RemoteLibrary library;
  final OnlineHttp http;
  @override
  OnlineSite get site => library.site;
  Uri _uri(String path) => library.base.resolve('api/v1/$path');

  Future<({List<Json> rows, int? next})> _list(
    String path,
    Json query,
    int page,
    int size, {
    String? sort,
  }) async {
    final result = await http.json(
      _uri('$path/list').replace(
        queryParameters: {'page': '$page', 'size': '$size', 'sort': ?sort},
      ),
      post: query,
    );
    final rows = result['content'];
    if (rows is! List || rows.any((r) => r is! Json)) throw _invalid;
    final info = result['page'] is Json ? result['page'] as Json : result;
    final total = info['totalPages'];
    final last = result['last'];
    if (info['number'] != null && info['number'] != page) throw _invalid;
    final more = last is bool
        ? !last
        : total is int
        ? page + 1 < total
        : rows.length == size;
    if (rows.isEmpty && more) throw _invalid;
    return (rows: rows.cast<Json>(), next: more ? page + 1 : null);
  }

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    final result = await _list(
      'series',
      {if (keyword.isNotEmpty) 'fullTextSearch': keyword},
      offset,
      30,
      sort: keyword.isEmpty ? 'metadata.titleSort,asc' : null,
    );
    return (
      books: [
        for (final row in result.rows)
          if (row['deleted'] != true)
            (
              site: site,
              id: _id(row['id']),
              title: _title(row),
              subtitle: row['booksCount'] is int
                  ? '${row["booksCount"]} 卷'
                  : 'Komga',
              cover: _uri('series/${_id(row["id"])}/thumbnail'),
            ),
      ],
      next: result.next,
    );
  }

  OnlineChapter? _chapter(Json row, String series) {
    if (row['seriesId'] != series) throw _invalid;
    final media = row['media'];
    if (row['deleted'] == true ||
        media is! Json ||
        media['status'] != 'READY') {
      return null;
    }
    final pages = media['pagesCount'];
    if (pages is! int ||
        pages < 1 ||
        media['mediaProfile'] == 'EPUB' &&
            media['epubDivinaCompatible'] != true) {
      return null;
    }
    if (pages > 10000) throw _invalid;
    final hash = row['fileHash'];
    final modified = row['fileLastModified'];
    final version = hash is String && hash.isNotEmpty ? hash : modified;
    if (version is! String || version.isEmpty) throw _invalid;
    final revision = sha256
        .convert(utf8.encode('$version|${row["sizeBytes"]}|$pages'))
        .toString();
    return (
      id: '${_id(row["id"])}.$revision',
      title: _title(row),
      pages: pages,
    );
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async {
    final result = <OnlineChapter>[];
    final seen = <String>{};
    int? page = 0;
    while (page != null) {
      final batch = await _list(
        'books',
        {
          'condition': {
            'seriesId': {'operator': 'is', 'value': _id(bookId)},
          },
        },
        page,
        100,
        sort: 'metadata.numberSort,asc',
      );
      for (final row in batch.rows) {
        if (!seen.add(_id(row['id'])) || seen.length > 10000) throw _invalid;
        final chapter = _chapter(row, bookId);
        if (chapter != null) result.add(chapter);
      }
      page = batch.next;
    }
    return result;
  }

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    final id = _id(chapterId.split('.').first);
    final chapter = _chapter(await http.json(_uri('books/$id')), bookId);
    if (chapter == null || chapter.id != chapterId) {
      throw const ParseException(message: '远程卷已更换或移除，请刷新目录选择当前版本');
    }
    return OnlinePages(
      keys: List.generate(chapter.pages, (i) => '$chapterId/${i + 1}'),
      read: (i) => http.image(_uri('books/$id/pages/${i + 1}')),
    );
  }

  @override
  void close() => http.close();
}

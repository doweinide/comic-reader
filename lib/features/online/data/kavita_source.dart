import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'online_http.dart';
import 'remote_library.dart';

const _invalid = ParseException(message: '无法读取 Kavita 书库，请检查服务地址和接口版本');
const _changed = ParseException(message: '远程章节已更换或移除，请刷新目录选择当前版本');

int _id(Object? value) {
  if (value is! int || value < 1 || value > 0x7fffffff) throw _invalid;
  return value;
}

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

class KavitaSource implements OnlineSource {
  KavitaSource(this.library, this.http);
  final RemoteLibrary library;
  final OnlineHttp http;
  @override
  OnlineSite get site => library.site;

  Uri _api(String path, Map<String, String> query) =>
      library.base.resolve('api/$path').replace(queryParameters: query);

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    const size = 30;
    final rows = await http.jsonList(
      _api('Series/all-v2', {
        'PageNumber': '${offset + 1}',
        'PageSize': '$size',
      }),
      post: {
        'id': 0,
        'entityType': 0,
        'combination': 1,
        'limitTo': 0,
        'sortOptions': {'sortField': 1, 'isAscending': true},
        'statements': [
          // SeriesName / Contains. Filtering on the server preserves paging.
          if (keyword.isNotEmpty)
            {'field': 1, 'comparison': 5, 'value': keyword},
        ],
      },
    );
    if (rows.length > size) throw _invalid;
    final books = <OnlineBook>[];
    for (final row in rows) {
      final id = _id(row['id']).toString();
      final title = _text(row['name']) ?? _text(row['localizedName']);
      if (title == null || row['format'] is! int) throw _invalid;
      // Kavita MangaFormat: Image, Archive, Pdf. EPUB requires a different reader.
      if (!const {0, 1, 4}.contains(row['format'])) continue;
      books.add((
        site: site,
        id: id,
        title: title,
        subtitle: _text(row['libraryName']) ?? 'Kavita',
        cover: row['hasCoverImage'] == false
            ? null
            : _api('Image/series-cover', {'seriesId': id}),
      ));
    }
    return (books: books, next: rows.length == size ? offset + 1 : null);
  }

  OnlineChapter? _chapter(Json row, int series) {
    final id = _id(row['id']);
    final volume = _id(row['volumeId']);
    final pages = row['pages'];
    if (pages is! int || pages < 0 || pages > 10000) throw _invalid;
    if (pages == 0 || row['format'] == 3) return null;
    final modified = _text(row['lastModifiedUtc']);
    if (modified == null || DateTime.tryParse(modified) == null) throw _invalid;
    final revision = sha256.convert(
      utf8.encode('$series|$volume|$id|$modified|$pages'),
    );
    final range = _text(row['range']);
    final title =
        _text(row['titleName']) ??
        _text(row['title']) ??
        (range == null || range == '0' ? '章节 $id' : '第 $range 话');
    return (id: '$id.$revision', title: title, pages: pages);
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async {
    final series = _id(int.tryParse(bookId));
    final volumes = await http.jsonList(
      _api('Series/volumes', {'seriesId': '$series'}),
    );
    final seen = <int>{};
    final result = <OnlineChapter>[];
    for (final volume in volumes) {
      final volumeId = _id(volume['id']);
      if (volume['seriesId'] != series) throw _invalid;
      final children = volume['chapters'];
      if (children == null) continue;
      if (children is! List || children.length + seen.length > 10000) {
        throw _invalid;
      }
      final entries = <Json>[];
      for (final child in children) {
        if (child is! Json ||
            child['volumeId'] != volumeId ||
            child['sortOrder'] is! num ||
            !seen.add(_id(child['id']))) {
          throw _invalid;
        }
        entries.add(child);
      }
      entries.sort((a, b) {
        final order = (a['sortOrder'] as num).compareTo(b['sortOrder'] as num);
        return order != 0 ? order : _id(a['id']).compareTo(_id(b['id']));
      });
      final name = _text(volume['name']);
      for (final row in entries) {
        final chapter = _chapter(row, series);
        if (chapter == null) continue;
        result.add(
          name == null || name == '0' || name == chapter.title
              ? chapter
              : (
                  id: chapter.id,
                  title: '$name · ${chapter.title}',
                  pages: chapter.pages,
                ),
        );
      }
    }
    return result;
  }

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    final series = _id(int.tryParse(bookId));
    final id = _id(int.tryParse(chapterId.split('.').first));
    final details = await http.json(
      _api('Series/chapter', {'chapterId': '$id'}),
    );
    final chapter = _chapter(details, series);
    if (chapter == null || chapter.id != chapterId) throw _changed;
    final files = details['files'];
    if (files is! List || files.isEmpty) throw _invalid;
    var pdf = details['format'] == 4;
    final versions = <List<Object?>>[];
    for (final file in files) {
      if (file is! Json ||
          file['chapterId'] != id ||
          file['bytes'] is! int ||
          !const {0, 1, 4}.contains(file['format'])) {
        throw _invalid;
      }
      if (file['format'] == 4) pdf = true;
      versions.add([
        _id(file['id']),
        file['bytes'],
        file['pages'],
        file['created'],
        file['koreaderHash'],
      ]);
    }
    // Never persist server paths, credentials, or transient reading progress.
    final version = sha256.convert(utf8.encode(jsonEncode(versions)));
    return OnlinePages(
      keys: List.generate(chapter.pages, (i) => '$chapterId/$version/$i'),
      read: (i) {
        RangeError.checkValueInInterval(i, 0, chapter.pages - 1, 'page');
        return http.image(
          _api('Reader/image', {
            'chapterId': '$id',
            'page': '$i',
            if (pdf) 'extractPdf': 'true',
          }),
        );
      },
    );
  }

  @override
  void close() => http.close();
}

import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'online_http.dart';
import 'source_catalog.dart';

const _invalid = ParseException(message: '漫画源返回的数据不符合版本 1 格式');

String _text(Object? value, {int limit = 512}) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > limit ||
      value.contains(RegExp(r'[\x00-\x1f]'))) {
    throw _invalid;
  }
  return value;
}

String _id(Object? value) {
  final id = _text(value, limit: 200);
  if (id == '.' || id == '..' || id.contains('/') || id.contains('\\')) {
    throw _invalid;
  }
  return id;
}

List<Json> _rows(Object? value, {String key = 'id'}) {
  if (value is! List || value.length > 10000) throw _invalid;
  final keys = <String>{};
  return [
    for (final row in value)
      if (row is Json &&
          keys.add(key == 'id' ? _id(row[key]) : _text(row[key])))
        row
      else
        throw _invalid,
  ];
}

/// Version 1 accepts either a paginated API or a static catalog with nested
/// chapters and pages. Static catalogs are filtered locally within a session.
class ConfiguredSource implements OnlineSource {
  ConfiguredSource(this.entry, this.http);
  final SourceEntry entry;
  final OnlineHttp http;
  Uri get _base => entry.endpoint!;
  @override
  OnlineSite get site => entry.site;

  Future<List<Json>>? _catalog;
  Future<List<Json>> _books() => _catalog ??= http
      .json(_base)
      .then((doc) => _rows(doc['books']))
      .onError((Object e, StackTrace trace) {
        _catalog = null;
        Error.throwWithStackTrace(e, trace);
      });

  Uri _image(Object? value) {
    final uri = _base.resolve(_text(value, limit: 4096));
    if (uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        !entry.imageHosts.contains(uri.host)) {
      throw const ParseException(message: '图片地址超出了漫画源授权范围');
    }
    return uri;
  }

  OnlineBook _book(Json book) => (
    site: site,
    id: _id(book['id']),
    title: _text(book['title']),
    subtitle: book['subtitle'] == null || book['subtitle'] == ''
        ? ''
        : _text(book['subtitle']),
    cover: book['cover'] == null ? null : _image(book['cover']),
  );

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    if (entry.isStatic) {
      final query = keyword.toLowerCase();
      final matches = (await _books())
          .where((row) => _text(row['title']).toLowerCase().contains(query))
          .skip(offset)
          .take(31)
          .toList();
      return (
        books: matches.take(30).map(_book).toList(),
        next: matches.length > 30 ? offset + 30 : null,
      );
    }
    final doc = await http.json(
      _base
          .resolve('search')
          .replace(
            queryParameters: {'q': keyword, 'offset': offset.toString()},
          ),
    );
    final next = doc['next'];
    if (next != null && (next is! int || next <= offset)) throw _invalid;
    return (books: _rows(doc['books']).map(_book).toList(), next: next as int?);
  }

  Uri _chaptersUrl(String id) =>
      _base.resolve('books/${Uri.encodeComponent(_id(id))}/chapters');

  Future<List<Json>> _chapters(String bookId) async {
    final doc = entry.isStatic
        ? (await _books()).where((b) => b['id'] == bookId).firstOrNull
        : await http.json(_chaptersUrl(bookId));
    if (doc == null) throw const ParseException(message: '漫画已不在目录中');
    return _rows(doc['chapters']);
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async {
    return (await _chapters(bookId)).map((row) {
      final pages = row['pages'];
      if (entry.isStatic && pages is! List) throw _invalid;
      final count = entry.isStatic ? (pages as List).length : pages;
      if (count is! int || count < 1 || count > 10000) throw _invalid;
      return (id: _id(row['id']), title: _text(row['title']), pages: count);
    }).toList();
  }

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    final doc = entry.isStatic
        ? (await _chapters(
            bookId,
          )).where((c) => c['id'] == chapterId).firstOrNull
        : await http.json(
            Uri.parse(
              '${_chaptersUrl(bookId)}/${Uri.encodeComponent(_id(chapterId))}/pages',
            ),
          );
    final rows = _rows(doc?['pages'], key: 'key');
    if (rows.isEmpty) throw _invalid;
    final urls = rows.map((row) => _image(row['url'])).toList();
    return OnlinePages(
      keys: rows.map((row) => _text(row['key'])),
      read: (i) => http.image(urls[i]),
    );
  }

  @override
  void close() => http.close();
}

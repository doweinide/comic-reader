import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'online_http.dart';

/// Commons renders the requested scan as an image. The client never downloads
/// or parses an entire PDF/DjVu to show one page.
class CommonsSource implements OnlineSource {
  CommonsSource(this.http);
  final OnlineHttp http;
  @override
  OnlineSite get site => OnlineSite.commons;

  Future<Json> _query(Json params, {Duration? timeout}) => http.json(
    Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'format': 'json',
      'formatversion': '2',
      ...params,
    }),
    timeout: timeout,
  );

  // MediaWiki returns imageinfo in page-ID order, independent of search rank.
  Future<Map<String, Json>> _images(
    Iterable<String> ids, {
    int? page,
    bool covers = false,
  }) async {
    final result = await _query({
      'prop': 'imageinfo',
      'iiprop': 'size|mime|sha1|url',
      'pageids': ids.join('|'),
      if (covers) 'iiurlwidth': '240',
      if (page != null) ...{
        'iiurlwidth': '1280',
        'iiurlparam': 'page$page-1280px',
      },
    }, timeout: covers ? const Duration(seconds: 5) : null);
    final query = result['query'];
    if (query is! Json || query['pages'] is! List) {
      throw const ParseException(message: '维基共享资源未返回文件信息');
    }
    final images = <String, Json>{};
    for (final row in (query['pages'] as List).whereType<Json>()) {
      if (row case {
        'pageid': final int id,
        'imageinfo': [final Json info, ...],
      }) {
        images['$id'] = info;
      }
    }
    return images;
  }

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    final data = await _query({
      'list': 'search',
      'srnamespace': '6',
      'srlimit': '20',
      'srprop': '',
      'srsearch': '$keyword filetype:office',
      'sroffset': '$offset',
    });
    final query = data['query'];
    if (query is! Json || query['search'] is! List) {
      throw const ParseException(message: '维基共享资源未返回有效的搜索结果');
    }
    final names = <String, String>{};
    for (final item in (query['search'] as List).whereType<Json>()) {
      final id = item['pageid'], title = item['title'];
      if (id is! int || id <= 0 || title is! String) continue;
      final name = title.replaceFirst('File:', '');
      if (RegExp(r'^.+\.(pdf|djvu)$', caseSensitive: false).hasMatch(name)) {
        names['$id'] = name;
      }
    }
    Map<String, Json> images = const {};
    if (names.isNotEmpty) {
      try {
        images = await _images(names.keys, covers: true);
      } on AppException {
        // Book IDs suffice for navigation. Opening the title fetches fresh metadata.
      }
    }
    final books = <OnlineBook>[];
    for (final entry in names.entries) {
      final name = entry.value;
      final dot = name.lastIndexOf('.');
      final info = images[entry.key];
      final url = info?['thumburl'];
      final count = info?['pagecount'];
      books.add((
        site: site,
        id: entry.key,
        cover: url is String ? Uri.tryParse(url) : null,
        title: name.substring(0, dot),
        subtitle: [
          name.substring(dot + 1).toUpperCase(),
          if (count is int && count > 0) '$count 页',
        ].join(' · '),
      ));
    }
    final more = data['continue'];
    final next = more is Json ? more['sroffset'] : null;
    return (books: books, next: next is int && next > offset ? next : null);
  }

  Future<Json> _file(String id, [int? page]) async {
    final info = (await _images([id], page: page))[id];
    if (info == null ||
        info['sha1'] is! String ||
        info['pagecount'] is! int ||
        (info['pagecount'] as int) <= 0) {
      throw const ParseException(message: '此扫描本暂无可读页面');
    }
    return info;
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async {
    final file = await _file(bookId);
    return [
      (
        id: file['sha1'] as String,
        title: '全册',
        pages: file['pagecount'] as int,
      ),
    ];
  }

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    final info = await _file(bookId);
    void check(Json data) {
      if (data['sha1'] != chapterId) {
        throw const ParseException(message: '扫描本已更换，请返回目录刷新');
      }
    }

    check(info);
    final count = info['pagecount'] as int;
    if (count > 10000) throw const ParseException(message: '扫描本页数过多');
    return OnlinePages(
      keys: Iterable.generate(count, (i) => '$chapterId/${i + 1}'),
      read: (index) async {
        final page = await _file(bookId, index + 1);
        check(page);
        final url = page['thumburl'];
        if (url is! String || !url.contains('page${index + 1}-')) {
          throw const ParseException(message: '此页暂无预览');
        }
        return http.image(Uri.parse(url));
      },
    );
  }

  @override
  void close() => http.close();
}

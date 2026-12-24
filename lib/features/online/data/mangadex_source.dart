import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'online_http.dart';

class MangaDexSource implements OnlineSource {
  MangaDexSource(this.http);
  final OnlineHttp http;
  @override
  OnlineSite get site => OnlineSite.mangaDex;

  static const _languages = {'zh': '简中', 'zh-hk': '繁中', 'en': '英文'};

  static String languageLabel(String id) =>
      _languages[id.split('.').last] ?? '';

  Future<Json> _get(String path, [Json? query]) =>
      http.json(Uri.https('api.mangadex.org', path, query));

  static String _title(Json titles) {
    for (final lang in [..._languages.keys, 'ja', ...titles.keys]) {
      final text = titles[lang];
      if (text is String && text.trim().isNotEmpty) return text.trim();
    }
    return '未命名漫画';
  }

  static Iterable<String> _names(Json item, String type) sync* {
    for (final rel
        in (item['relationships'] as List? ?? []).whereType<Json>()) {
      if (rel['type'] != type) continue;
      final name = rel['attributes']?['name'];
      if (name is String && name.isNotEmpty) yield name;
    }
  }

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    final result = await _get('/manga', {
      'title': keyword,
      'limit': '20',
      'offset': '$offset',
      'includes[]': ['author', 'cover_art'],
      'order[relevance]': 'desc',
      'contentRating[]': ['safe'],
      'hasAvailableChapters': 'true',
      'availableTranslatedLanguage[]': _languages.keys.toList(),
    });
    final items = result['data'] as List;
    final books = <OnlineBook>[];
    for (final item in items.whereType<Json>()) {
      final attrs = item['attributes'] as Json;
      final title = _title(attrs['title'] as Json);
      final cover = (item['relationships'] as List? ?? [])
          .whereType<Json>()
          .where((rel) => rel['type'] == 'cover_art')
          .firstOrNull?['attributes']?['fileName'];
      final translations = attrs['availableTranslatedLanguages'] as List? ?? [];
      for (final lang in _languages.entries) {
        if (!translations.contains(lang.key)) continue;
        books.add((
          site: site,
          id: "${item['id']}.${lang.key}",
          title: title,
          cover: cover is String
              ? Uri.https(
                  'uploads.mangadex.org',
                  "/covers/${item['id']}/$cover.256.jpg",
                )
              : null,
          subtitle: [lang.value, ..._names(item, 'author')].join(' · '),
        ));
      }
    }
    final end = offset + items.length;
    return (
      books: books,
      next: items.isNotEmpty && end < result['total'] && end < 10000
          ? end
          : null,
    );
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async {
    final parts = bookId.split('.');
    final chapters = <String, OnlineChapter>{};
    var offset = 0;
    while (true) {
      final response = await _get('/manga/${parts.first}/feed', {
        'translatedLanguage[]': [parts.last],
        'includes[]': ['scanlation_group'],
        'order[volume]': 'asc',
        'order[chapter]': 'asc',
        'limit': '500',
        'offset': '$offset',
        'includeExternalUrl': '0',
        'includeEmptyPages': '0',
        'contentRating[]': ['safe'],
      });
      final items = response['data'] as List;
      for (final item in items.whereType<Json>()) {
        final attrs = item['attributes'] as Json;
        final count = attrs['pages'] as int? ?? 0;
        if (attrs['externalUrl'] != null ||
            count <= 0 ||
            attrs['translatedLanguage'] != parts.last) {
          continue;
        }
        final label = [
          if (attrs['volume'] != null) "第 ${attrs['volume']} 卷",
          if (attrs['chapter'] != null) "第 ${attrs['chapter']} 话",
          if ((attrs['title'] as String? ?? '').trim().isNotEmpty)
            attrs['title'],
        ].join(' ');
        final credits = _names(item, 'scanlation_group').join(' / ');
        final id = "${item['id']}.${attrs['version']}";
        chapters[id] = (
          id: id,
          pages: count,
          title: [
            label.isEmpty ? '单篇' : label,
            if (credits.isNotEmpty) credits,
          ].join(' · '),
        );
      }
      offset += items.length;
      if (offset >= response['total']) break;
      if (items.isEmpty || offset >= 10000) {
        throw const ParseException(message: '章节目录不完整，请稍后重试');
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return chapters.values.toList();
  }

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    final id = chapterId.split('.').first;
    Future<({String hash, List<String> names, Uri base})> locate() async {
      final data = await _get('/at-home/server/$id', {'forcePort443': 'true'});
      final chapter = data['chapter'] as Json;
      return (
        hash: chapter['hash'] as String,
        names: (chapter['data'] as List).cast<String>(),
        base: Uri.parse(data['baseUrl'] as String),
      );
    }

    var location = await locate();
    final original = location;
    Future<void>? renewal;
    Future<void> renew() async {
      final next = await locate();
      if (next.hash != original.hash ||
          next.names.length != original.names.length ||
          next.names.indexed.any((e) => e.$2 != original.names[e.$1])) {
        throw const ParseException(message: '章节内容有变化，请返回目录刷新');
      }
      location = next;
    }

    return OnlinePages(
      keys: [for (final name in original.names) '${original.hash}/$name'],
      read: (index) async {
        Uri url() => location.base.replace(
          pathSegments: [
            ...location.base.pathSegments.where((s) => s.isNotEmpty),
            'data',
            original.hash,
            original.names[index],
          ],
        );
        final before = location;
        try {
          return await http.image(url());
        } on ServerException catch (e) {
          if (![403, 404, 410].contains(e.code)) rethrow;
          if (location == before) {
            await (renewal ??= renew().whenComplete(() => renewal = null));
          }
          return http.image(url());
        }
      },
    );
  }

  @override
  void close() => http.close();
}

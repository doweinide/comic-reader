import 'dart:typed_data';

/// Identifiers are supplied by the catalog, never by a temporary image URL.
final class OnlineSite {
  static const mangaDex = OnlineSite._('mangadex', 'MangaDex', '简中、繁中和英文连载');
  static const commons = OnlineSite._('commons', '维基共享资源', '整册扫描本 · PDF、DjVu');
  // Only reachable via the live download session, never a searchable source.
  static const bt = OnlineSite._('bt', 'BT', '下载中的图片卷');
  static const builtins = [mangaDex, commons];
  static final _customKey = RegExp(r'^ext-[0-9a-f]{40}$');

  const OnlineSite._(this.key, this.name, this.description);
  final String key;
  final String name;
  final String description;

  static bool validKey(String key) =>
      builtins.any((site) => site.key == key) || _customKey.hasMatch(key);

  // Offline copies outlive the installation. A valid identity alone never
  // authorizes a connection. Only an enabled catalog entry can do that.
  static OnlineSite fromKey(String key, {String? name, String? description}) {
    if (_customKey.hasMatch(key)) {
      return OnlineSite._(key, name ?? '自定义漫画源', description ?? '');
    }
    return builtins.firstWhere((s) => s.key == key);
  }

  @override
  bool operator ==(Object other) => other is OnlineSite && other.key == key;
  @override
  int get hashCode => key.hashCode;
}

typedef OnlineBook = ({
  OnlineSite site,
  String id,
  String title,
  String subtitle,
  Uri? cover,
});
typedef OnlineResults = ({List<OnlineBook> books, int? next});

/// Zero pages means the count is resolved on opening the chapter (WebDAV).
typedef OnlineChapter = ({String id, String title, int pages});

String onlineBookPath(OnlineBook book) => Uri(
  scheme: 'online',
  host: book.site.key,
  pathSegments: [book.id],
).toString();

String onlineChapterPath(OnlineBook book, OnlineChapter chapter) => Uri(
  scheme: 'online',
  host: book.site.key,
  pathSegments: [book.id, chapter.id],
).toString();

/// The ordered page keys include the version of the chapter. The resolver may
/// renew expiring URLs, but must never change which image a key represents.
class OnlinePages {
  OnlinePages({required Iterable<String> keys, required this.read})
    : keys = List.unmodifiable(keys) {
    if (this.keys.isEmpty ||
        this.keys.length > 10000 ||
        this.keys.any((key) => key.isEmpty)) {
      throw const FormatException('无效的在线页数');
    }
  }
  final List<String> keys;
  final Future<Uint8List> Function(int index) read;
}

abstract interface class OnlineSource {
  OnlineSite get site;
  Future<OnlineResults> search(String keyword, int offset);
  Future<List<OnlineChapter>> chapters(String bookId);
  Future<OnlinePages> pages(String bookId, String chapterId);
  void close();
}

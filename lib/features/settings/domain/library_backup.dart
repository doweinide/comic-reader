import 'dart:convert';

import '../../library/domain/entities/bookmark_codec.dart';

/// Portable metadata only. Paths, file bytes, credentials and grants are excluded.
class LibraryBackup {
  LibraryBackup._(this.data);

  static const format = 'comic-reader-metadata';
  static const version = 2;
  static const maxBytes = 32 * 1024 * 1024;

  final Map<String, dynamic> data;
  List<Map<String, dynamic>> get comics =>
      (data['comics'] as List).cast<Map<String, dynamic>>();
  List<String> get tags => (data['tags'] as List).cast<String>();
  List<String> get collections => (data['collections'] as List).cast<String>();
  Map<String, dynamic>? get readerConfig =>
      data['readerConfig'] as Map<String, dynamic>?;

  String encode() => const JsonEncoder.withIndent('  ').convert(data);

  factory LibraryBackup.parse(String source) {
    if (utf8.encode(source).length > maxBytes) {
      throw const FormatException('备份超过 32 MiB 限制');
    }
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != format ||
        (decoded['version'] != 1 && decoded['version'] != version)) {
      throw const FormatException('不是受支持的漫画元数据备份（版本 1 或 2）');
    }
    _date(decoded['createdAt']);
    _names(decoded['tags']);
    _names(decoded['collections']);
    _config(decoded['readerConfig']);
    final comics = _list(decoded['comics']);
    for (final raw in comics) {
      final comic = _map(raw);
      _string(comic['key']);
      _string(comic['title']);
      _string(comic['sortKey']);
      if (comic['author'] != null &&
          (comic['author'] is! String ||
              (comic['author'] as String).length > 8192)) {
        throw const FormatException('作者字段无效');
      }
      if (comic['favorite'] is! bool || comic['private'] is! bool) {
        throw const FormatException('漫画状态无效');
      }
      _date(comic['updatedAt']);
      if (comic['lastReadAt'] != null) _date(comic['lastReadAt']);
      _names(comic['tags']);
      _names(comic['collections']);
      _config(comic['readerConfig']);
      final progress = comic['progress'];
      if (progress != null) {
        final p = _map(progress);
        _string(p['chapter']);
        _page(p['page']);
        _date(p['updatedAt']);
        if (!const ['full', 'left', 'right'].contains(p['part'])) {
          throw const FormatException('阅读部位无效');
        }
        _fraction(p['pageFraction'], nullable: true);
        _fraction(p['viewportFraction']);
      }
      for (final raw in _list(comic['favoritePages'])) {
        final page = _map(raw);
        _string(page['chapter']);
        _page(page['page']);
      }
      for (final raw in _list(comic['pairings'])) {
        final pairing = _map(raw);
        _string(pairing['chapter']);
        _names(pairing['sourceKeys']);
      }
      for (final raw in _list(comic['bookmarks'] ?? const [])) {
        final bookmark = _map(raw);
        _string(bookmark['chapter']);
        _page(bookmark['page']);
        BookmarkCodec.fromJson(
          bookmark,
          comicId: 0,
          chapterId: 0,
          page: bookmark['page'] as int,
        );
      }
    }
    return LibraryBackup._(decoded);
  }

  static List<dynamic> _list(Object? value) {
    if (value is! List || value.length > 100000) {
      throw const FormatException('备份列表无效或过大');
    }
    return value;
  }

  static Map<String, dynamic> _map(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('备份条目无效');
    }
    return value;
  }

  static String _string(Object? value) {
    if (value is! String || value.isEmpty || value.length > 8192) {
      throw const FormatException('备份文本字段无效');
    }
    return value;
  }

  static void _names(Object? value) {
    for (final name in _list(value)) {
      _string(name);
    }
  }

  static void _date(Object? value) {
    if (value is! String || DateTime.tryParse(value) == null) {
      throw const FormatException('备份日期无效');
    }
  }

  static void _page(Object? value) {
    if (value is! int || value < 0 || value > 10000000) {
      throw const FormatException('备份页码无效');
    }
  }

  static void _fraction(Object? value, {bool nullable = false}) {
    if (nullable && value == null) return;
    if (value is! num || !value.isFinite || value < 0 || value > 1) {
      throw const FormatException('备份页内位置无效');
    }
  }

  static void _config(Object? value) {
    if (value != null) _map(value);
  }
}

class BackupPreview {
  const BackupPreview({
    required this.backup,
    required this.matched,
    required this.missing,
    required this.ambiguous,
    required this.missingChapters,
    required this.privateComics,
  });

  final LibraryBackup backup;
  final int matched;
  final int missing;
  final int ambiguous;
  final int missingChapters;
  final int privateComics;
}

class BackupRestoreResult {
  const BackupRestoreResult(this.restored, this.skipped, this.skippedLocations);
  final int restored;
  final int skipped;
  final int skippedLocations;
}

/// A mapping always selects an already indexed local comic; it grants no access.
class BackupMappingOption {
  const BackupMappingOption({
    required this.index,
    required this.title,
    required this.key,
    required this.automaticComicId,
  });
  final int index;
  final String title;
  final String key;
  final int? automaticComicId;
}

class BackupLocalTarget {
  const BackupLocalTarget({required this.id, required this.title});
  final int id;
  final String title;
}

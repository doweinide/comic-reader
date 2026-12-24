import 'dart:convert';

import '../../library/domain/contracts/page_ocr_exchange.dart';

class PageOcrProtocol {
  static const path = '/sync/page-ocr';
  static const header = 'x-sync-page-ocr';
  static const catalogBatch = 64;
  static const pageBatch = PageOcrEdition.maxPagesPerRequest;
  static const maxBytes = 512 * 1024;
  static final _digest = RegExp(r'^[0-9a-f]{64}$');

  static Map<String, Object> edition(PageOcrEdition e) => {
    'revision': e.revision,
    'pageCount': e.pageCount,
    'digest': ?e.digest,
  };

  static String? catalogCursor(Object? raw) {
    if (raw == null) return null;
    if (raw is String && PageOcrEdition.hasContentDigest(raw)) return raw;
    throw const FormatException('台词清单游标无效');
  }

  static PageOcrEdition readEdition(Object? raw, {bool allowUnknown = false}) {
    if (raw case {'revision': final String revision, 'pageCount': final int n}
        when PageOcrEdition.hasContentDigest(revision) &&
            n >= (allowUnknown ? 0 : 1) &&
            n <= PageOcrEdition.maxPageCount) {
      final digest = raw['digest'];
      if (digest != null && (digest is! String || !_digest.hasMatch(digest))) {
        throw const FormatException('台词章节清单摘要无效');
      }
      return PageOcrEdition(
        revision: revision,
        pageCount: n,
        digest: digest as String?,
      );
    }
    throw const FormatException('台词章节摘要或页数无效');
  }

  static List<PageOcrEdition> readCatalog(Object? raw, String? after) {
    if (raw is! List || raw.length > catalogBatch) {
      throw const FormatException('台词清单超过批次限制');
    }
    final result = <PageOcrEdition>[];
    for (final item in raw) {
      final e = readEdition(item, allowUnknown: true);
      if (after != null && e.revision.compareTo(after) <= 0) {
        throw const FormatException('台词版本清单顺序无效');
      }
      result.add(e);
      after = e.revision;
    }
    return result;
  }

  static List<Object> stamp(PageOcrStamp s) => [
    s.page,
    s.algorithm,
    s.length,
    s.digest,
    s.refreshedAt,
  ];

  static List<PageOcrStamp> readStamps(
    Object? raw,
    PageOcrEdition e,
    int after,
  ) {
    if (raw is! List || raw.length > pageBatch) {
      throw const FormatException('台词页清单超出限制');
    }
    final result = <PageOcrStamp>[];
    for (final item in raw) {
      if (item
          case [
            final int p,
            final int a,
            final int length,
            final String digest,
            final int refreshedAt,
          ]
          when p > after &&
              p < e.pageCount &&
              a > 0 &&
              length >= 0 &&
              length <= PageOcrEdition.maxTextBytes &&
              _digest.hasMatch(digest) &&
              refreshedAt >= 0 &&
              refreshedAt <= PageOcrEdition.maxRefreshedAt) {
        result.add(
          PageOcrStamp(
            page: p,
            algorithm: a,
            length: length,
            digest: digest,
            refreshedAt: refreshedAt,
          ),
        );
        after = p;
      } else {
        throw const FormatException('台词页摘要无效');
      }
    }
    return result;
  }

  static List<int> readPages(Object? raw, PageOcrEdition e) {
    if (raw is! List || raw.length > pageBatch || raw.isEmpty) {
      throw const FormatException('台词页码批次无效');
    }
    final result = <int>[];
    for (final item in raw) {
      if (item is! int ||
          item < 0 ||
          item >= e.pageCount ||
          (result.isNotEmpty && item <= result.last)) {
        throw const FormatException('台词页码无效');
      }
      result.add(item);
    }
    return result;
  }

  static Map<int, PageOcrRecord> readRecords(Object? raw, PageOcrEdition e) {
    if (raw is! List || raw.length > pageBatch) {
      throw const FormatException('台词正文批次无效');
    }
    final result = <int, PageOcrRecord>{};
    for (final item in raw) {
      if (item
          case [
            final int p,
            final int a,
            final String text,
            final int refreshedAt,
          ]
          when p >= 0 &&
              p < e.pageCount &&
              !result.containsKey(p) &&
              a > 0 &&
              a <= PageOcrEdition.currentAlgorithm &&
              refreshedAt >= 0 &&
              refreshedAt <= PageOcrEdition.maxRefreshedAt &&
              text.length <= PageOcrEdition.maxTextBytes &&
              utf8.encode(text).length <= PageOcrEdition.maxTextBytes) {
        result[p] = PageOcrRecord(
          algorithm: a,
          text: text,
          refreshedAt: refreshedAt,
        );
      } else {
        throw const FormatException('台词正文或识别版本无效');
      }
    }
    return result;
  }

  // JSON may escape control characters. Size batches by the actual wire size
  // and reserve space for the edition and request/response envelope.
  static ({List<List<Object>> rows, int through}) pack(
    List<int> requested,
    Map<int, PageOcrRecord>? records, {
    required int maxAlgorithm,
  }) {
    final rows = <List<Object>>[];
    var bytes = 0;
    for (var i = 0; i < requested.length; i++) {
      final page = requested[i];
      final value = records?[page];
      if (value == null || value.algorithm > maxAlgorithm) continue;
      final row = <Object>[
        page,
        value.algorithm,
        value.text,
        value.refreshedAt,
      ];
      final size = utf8.encode(jsonEncode(row)).length + 1;
      if (rows.isNotEmpty && bytes + size > maxBytes - 1024) {
        return (rows: rows, through: requested[i - 1]);
      }
      rows.add(row);
      bytes += size;
    }
    return (rows: rows, through: requested.last);
  }
}

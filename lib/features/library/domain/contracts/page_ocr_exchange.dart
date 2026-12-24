import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A zero count announces a local public copy whose page count has not been
/// measured. Only editions with a measured count can exchange page documents.
class PageOcrEdition {
  const PageOcrEdition({
    required this.revision,
    required this.pageCount,
    this.digest,
  });

  static const currentAlgorithm = 4;
  static const maxEditionsPerRequest = 128;
  static const maxPagesPerRequest = 32;
  static const maxTextBytes = 65536;
  static const maxPageCount = 10000000;
  static const maxRefreshedAt = 8640000000000000;
  static final _digest = RegExp(r'^sha256-(?:file|pages):[0-9a-f]{64}$');
  static bool hasContentDigest(String value) => _digest.hasMatch(value);

  final String revision;
  final int pageCount;
  final String? digest;

  bool get supported =>
      hasContentDigest(revision) && pageCount >= 0 && pageCount <= maxPageCount;
}

class PageOcrRecord {
  const PageOcrRecord({
    required this.algorithm,
    required this.text,
    this.refreshedAt = 0,
  });

  final int algorithm;
  final String text;

  /// Time of explicit single-page recognition. Automatic scans and old records
  /// have no operator override.
  final int refreshedAt;

  PageOcrStamp stamp(int page) => PageOcrStamp(
    page: page,
    algorithm: algorithm,
    refreshedAt: refreshedAt,
    length: text.trim().runes.length,
    digest: sha256.convert(utf8.encode(text)).toString(),
  );
}

class PageOcrStamp {
  const PageOcrStamp({
    required this.page,
    required this.algorithm,
    required this.length,
    required this.digest,
    this.refreshedAt = 0,
  });

  final int page, algorithm, refreshedAt, length;
  final String digest;

  /// A nonempty result survives a peer that found no text. Prefer a newer
  /// model and an explicit reread, then retain the more complete transcription.
  /// The digest breaks equal-length ties consistently on both devices.
  int compareQuality(PageOcrStamp other) {
    if ((length == 0) != (other.length == 0)) return length == 0 ? -1 : 1;
    final model = algorithm.compareTo(other.algorithm);
    if (model != 0) return model;
    final reread = refreshedAt.compareTo(other.refreshedAt);
    if (reread != 0) return reread;
    final size = length.compareTo(other.length);
    return size == 0 ? digest.compareTo(other.digest) : size;
  }
}

abstract interface class PageOcrExchange {
  Future<List<PageOcrEdition>> listOcrEditions({
    String? afterRevision,
    int limit = 64,
  });

  Future<List<PageOcrStamp>> listOcrStamps(
    PageOcrEdition edition, {
    required int afterPage,
    int limit = 32,
  });

  Future<Map<int, PageOcrRecord>?> exportOcrPages(
    PageOcrEdition edition,
    List<int> pages,
  );

  Future<int> importOcrPages(
    PageOcrEdition edition,
    Map<int, PageOcrRecord> pages, {
    bool Function()? canApply,
  });
}

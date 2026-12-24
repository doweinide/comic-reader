import 'dart:convert';
import 'dart:typed_data';

import 'bookmark.dart';
import 'reading_progress.dart';

/// 备份/事件共用的白名单编码，不包含本机源路径或授权。
class BookmarkCodec {
  const BookmarkCodec._();

  static const maxSnapshotBytes = 256 * 1024;
  static const maxNoteLength = 8192;
  static const maxCategoryLength = 48;
  static const _maxPage = 10000000;

  static Map<String, dynamic> toJson(Bookmark bookmark) => {
    'id': bookmark.id,
    if (bookmark.entryId != null) 'entryId': bookmark.entryId,
    'note': bookmark.note,
    'category': bookmark.category,
    'color': bookmark.color?.name,
    'createdAt': bookmark.createdAt?.toUtc().toIso8601String(),
    'updatedAt': bookmark.updatedAt?.toUtc().toIso8601String(),
    'pagePart': bookmark.pagePart.name,
    'pageFraction': bookmark.pageFraction,
    'viewportFraction': bookmark.viewportFraction,
    'snapshotBase64': bookmark.snapshot == null
        ? null
        : base64Encode(bookmark.snapshot!),
    if (bookmark.coverCrop case final crop?)
      'coverCrop': {
        'left': crop.left,
        'top': crop.top,
        'width': crop.width,
        'height': crop.height,
        if (crop.firstPage != null) 'firstPage': crop.firstPage,
        if (crop.pageCount > 2)
          'lastPage': crop.secondPage
        else if (crop.secondPage != null)
          'secondPage': crop.secondPage,
        if (crop.secondPage != null ||
            crop.layout != BookmarkCoverLayout.vertical)
          'layout': crop.pageCount > 2
              ? '${crop.layout.name}Range'
              : crop.layout.name,
        if (crop.aspectRatio != null) 'aspectRatio': crop.aspectRatio,
      },
  };

  static Bookmark fromJson(
    Map<String, dynamic> value, {
    required int comicId,
    required int chapterId,
    required int page,
    Bookmark? fallbackMetadata,
  }) {
    if (!_isPage(page)) throw const FormatException('书签页码无效');
    final entryId = value['entryId'];
    if (entryId != null &&
        (entryId is! String || !Bookmark.isValidEntryId(entryId))) {
      throw const FormatException('书签标识无效');
    }
    final note = value['note'];
    if (note != null && (note is! String || note.length > maxNoteLength)) {
      throw const FormatException('书签笔记过长或无效');
    }
    // Older snapshots and peers omit these fields. Explicit null in a new
    // record clears the corresponding value.
    final category = value.containsKey('category')
        ? value['category']
        : fallbackMetadata?.category;
    if (category != null &&
        (category is! String || category.trim().length > maxCategoryLength)) {
      throw const FormatException('书签标签过长或无效');
    }
    final name = (category as String?)?.trim();
    final colorKey = value.containsKey('color')
        ? value['color']
        : fallbackMetadata?.color?.name;
    final color = BookmarkColor.values
        .where((color) => color.name == colorKey)
        .firstOrNull;
    if (colorKey != null && color == null) {
      throw const FormatException('书签颜色无效');
    }
    Uint8List? snapshot;
    final encoded = value['snapshotBase64'];
    if (encoded != null) {
      if (encoded is! String ||
          encoded.length > (maxSnapshotBytes * 4 ~/ 3) + 4) {
        throw const FormatException('书签快照过大');
      }
      snapshot = base64Decode(encoded);
      validateSnapshot(snapshot);
    }
    final createdAt = _date(value['createdAt']);
    final updatedAt = _date(value['updatedAt']) ?? createdAt;
    final fraction = ReadingProgress.normalizeFraction(value['pageFraction']);
    return Bookmark(
      id: value['id'] is int
          ? value['id'] as int
          : (createdAt ?? DateTime.now()).microsecondsSinceEpoch,
      entryId: entryId as String?,
      comicId: comicId,
      chapterId: chapterId,
      page: page,
      note: note as String?,
      category: name == null || name.isEmpty ? null : name,
      color: color,
      createdAt: createdAt,
      updatedAt: updatedAt,
      pagePart: ReadingPagePart.fromName(value['pagePart']),
      pageFraction: fraction,
      viewportFraction: fraction == null
          ? 0
          : ReadingProgress.normalizeFraction(value['viewportFraction']) ?? 0,
      snapshot: snapshot,
      coverCrop: _coverCrop(value['coverCrop'], page),
    );
  }

  static BookmarkCoverCrop? _coverCrop(Object? value, int bookmarkPage) {
    if (value == null) return null;
    if (value is Map<String, dynamic>) {
      final left = value['left'];
      final top = value['top'];
      final width = value['width'];
      final height = value['height'];
      if (left is num &&
          left.isFinite &&
          left >= 0 &&
          left < 1 &&
          top is num &&
          top.isFinite &&
          top >= 0 &&
          top < 1 &&
          width is num &&
          width.isFinite &&
          width > 0 &&
          width <= 1 &&
          height is num &&
          height.isFinite &&
          height > 0 &&
          height <= 1 &&
          left + width <= 1 &&
          top + height <= 1) {
        final firstPage = value['firstPage'];
        final lastPage = value['lastPage'];
        final range = lastPage != null;
        final secondPage = range ? lastPage : value['secondPage'];
        final layout = switch (value['layout']) {
          null || 'vertical' when !range => BookmarkCoverLayout.vertical,
          'horizontal' when !range => BookmarkCoverLayout.horizontal,
          'verticalRange' when range => BookmarkCoverLayout.vertical,
          'horizontalRange' when range => BookmarkCoverLayout.horizontal,
          _ => throw const FormatException('书签封面拼接方向无效'),
        };
        final aspectRatio = value['aspectRatio'];
        if (aspectRatio != null &&
            (aspectRatio is! num ||
                !aspectRatio.isFinite ||
                aspectRatio <= 0)) {
          throw const FormatException('书签封面比例无效');
        }
        if (secondPage == null) {
          if ((firstPage != null &&
                  (firstPage is! int || firstPage != bookmarkPage)) ||
              layout != BookmarkCoverLayout.vertical) {
            throw const FormatException('书签封面页码无效');
          }
        } else if (firstPage is! int ||
            !_isPage(firstPage) ||
            secondPage is! int ||
            !_isPage(secondPage) ||
            (range
                ? value['secondPage'] != null ||
                      (firstPage - secondPage).abs() < 2
                : (firstPage - secondPage).abs() != 1) ||
            bookmarkPage < firstPage && bookmarkPage < secondPage ||
            bookmarkPage > firstPage && bookmarkPage > secondPage) {
          throw const FormatException('书签封面拼接页码无效');
        }
        return BookmarkCoverCrop(
          left: left.toDouble(),
          top: top.toDouble(),
          width: width.toDouble(),
          height: height.toDouble(),
          firstPage: firstPage as int?,
          secondPage: secondPage as int?,
          layout: layout,
          aspectRatio: (aspectRatio as num?)?.toDouble(),
        );
      }
    }
    throw const FormatException('书签封面选区无效');
  }

  static bool _isPage(Object? value) =>
      value is int && value >= 0 && value <= _maxPage;

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    if (value is! String || DateTime.tryParse(value) == null) {
      throw const FormatException('书签时间无效');
    }
    return DateTime.parse(value);
  }

  static void validateSnapshot(Uint8List bytes) {
    const png = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length < 24 ||
        bytes.length > maxSnapshotBytes ||
        !List.generate(8, (i) => bytes[i] == png[i]).every((v) => v)) {
      throw const FormatException('书签快照必须是有效的小尺寸 PNG');
    }
    final data = ByteData.sublistView(bytes);
    final width = data.getUint32(16);
    final height = data.getUint32(20);
    if (width < 1 || height < 1 || width > 1024 || height > 1024) {
      throw const FormatException('书签快照尺寸超过限制');
    }
  }
}

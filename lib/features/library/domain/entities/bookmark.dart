import 'dart:collection';
import 'dart:typed_data';

import '../../../../core/utils/uuid.dart';
import 'chapter.dart';
import 'reading_progress.dart';

enum BookmarkCoverLayout { vertical, horizontal }

enum BookmarkColor { red, orange, yellow, green, blue, purple }

/// A cover rectangle in fractions of an upright, joined source canvas.
class BookmarkCoverCrop {
  const BookmarkCoverCrop({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.firstPage,
    this.secondPage,
    this.layout = BookmarkCoverLayout.vertical,
    this.aspectRatio,
  });

  final double left;
  final double top;
  final double width;
  final double height;

  /// Inclusive endpoints in visual order. Every physical page between them
  /// belongs to the cover. A single page may omit both and use the bookmark.
  final int? firstPage;
  final int? secondPage;
  final BookmarkCoverLayout layout;

  int get pageCount => firstPage == null || secondPage == null
      ? 1
      : (secondPage! - firstPage!).abs() + 1;

  int pageAt(int index, int bookmarkPage) {
    RangeError.checkValidIndex(index, this, 'index', pageCount);
    final start = firstPage ?? bookmarkPage;
    return secondPage != null && secondPage! < start
        ? start - index
        : start + index;
  }

  bool fitsChapter(int count) =>
      count <= 0 || ((firstPage ?? 0) < count && (secondPage ?? 0) < count);

  /// Width divided by height of the selected image region in source pixels.
  /// Legacy covers without this field were square.
  final double? aspectRatio;

  @override
  bool operator ==(Object other) =>
      other is BookmarkCoverCrop &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height &&
      other.firstPage == firstPage &&
      other.secondPage == secondPage &&
      other.layout == layout &&
      other.aspectRatio == aspectRatio;

  @override
  int get hashCode => Object.hash(
    left,
    top,
    width,
    height,
    firstPage,
    secondPage,
    layout,
    aspectRatio,
  );
}

typedef BookmarkIdentity = (
  int comicId,
  int chapterId,
  int page,
  String? entryId,
);

/// 锚定在物理页的书签；注释、封面选区和小尺寸页面快照均可选。
class Bookmark {
  const Bookmark({
    required this.id,
    required this.comicId,
    required this.chapterId,
    required this.page,
    this.entryId,
    this.note,
    this.category,
    this.color,
    this.createdAt,
    this.updatedAt,
    this.pagePart = ReadingPagePart.full,
    this.pageFraction,
    this.viewportFraction = 0,
    this.snapshot,
    this.coverCrop,
  });

  final int id;
  final int comicId;
  final int chapterId;
  final int page;

  /// Stable across devices. Older page marks occupy the null slot at their location.
  final String? entryId;
  BookmarkIdentity get identity => (comicId, chapterId, page, entryId);

  static String newEntryId() => generateUuidV4().replaceAll('-', '');
  static final _entryIdPattern = RegExp(r'^[a-f0-9]{32}$');
  static bool isValidEntryId(String value) =>
      value.length == 32 && _entryIdPattern.hasMatch(value);

  /// 用户笔记
  final String? note;
  final String? category;

  /// Legacy manual mark retained when round-tripping backups and peer records.
  final BookmarkColor? color;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final ReadingPagePart pagePart;
  final double? pageFraction;
  final double viewportFraction;
  final Uint8List? snapshot;
  final BookmarkCoverCrop? coverCrop;
}

class BookmarkOverviewEntry {
  const BookmarkOverviewEntry({
    required this.bookmark,
    required this.comicTitle,
    required this.chapter,
    this.sourceRevision,
  });

  final Bookmark bookmark;
  final String comicTitle;
  final Chapter chapter;

  /// Indexed content revision of the local source, when available.
  final String? sourceRevision;

  String get chapterTitle => chapter.title;
}

/// Keep the identity lookup already built when merging legacy page marks.
/// The ordered view and the lookup refer to the same public entries.
class BookmarkOverviewList extends UnmodifiableListView<BookmarkOverviewEntry> {
  BookmarkOverviewList.fromMerged(
    Map<BookmarkIdentity, BookmarkOverviewEntry> merged,
    Comparator<BookmarkOverviewEntry> compare,
  ) : _byIdentity = UnmodifiableMapView(merged),
      super(merged.values.toList()..sort(compare));

  final Map<BookmarkIdentity, BookmarkOverviewEntry> _byIdentity;

  BookmarkOverviewEntry? lookup(BookmarkIdentity key) => _byIdentity[key];
}

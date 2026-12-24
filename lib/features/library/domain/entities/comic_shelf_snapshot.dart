import 'dart:collection';

import 'comic_list_item.dart';

/// 固定书序的只读快照。进度变化只复制命中的分块，旧快照仍可用于转场与拖动。
final class ComicShelfSnapshot extends UnmodifiableListView<ComicListItem> {
  static const _blockSize = 128;

  factory ComicShelfSnapshot(Iterable<ComicListItem> items) {
    final ids = <int>[];
    final positions = <int, int>{};
    final blocks = <List<ComicListItem>>[];
    for (final item in items) {
      final id = item.comic.id;
      if (ids.length % _blockSize == 0) blocks.add([]);
      positions[id] = ids.length;
      ids.add(id);
      blocks.last.add(item);
    }
    return ComicShelfSnapshot._(
      UnmodifiableListView(ids),
      UnmodifiableMapView(positions),
      blocks,
    );
  }

  ComicShelfSnapshot._(this.ids, this.positions, this._blocks)
    : super(_blocks.expand((block) => block));

  final List<int> ids;
  final Map<int, int> positions;
  final List<List<ComicListItem>> _blocks;

  @override
  int get length => ids.length;

  @override
  ComicListItem operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return _blocks[index ~/ _blockSize][index % _blockSize];
  }

  ComicListItem byId(int id) => this[positions[id]!];

  /// 事务回滚也可能发出失效通知，显示值未变时沿用原快照。
  ComicShelfSnapshot withProgress(Iterable<ComicListItem> changes) {
    List<List<ComicListItem>>? next;
    for (final item in changes) {
      final index = positions[item.comic.id]!;
      final previous = this[index];
      if (previous.comic.lastReadAt == item.comic.lastReadAt &&
          previous.readingFraction == item.readingFraction &&
          previous.chapterCount == item.chapterCount) {
        continue;
      }
      next ??= List.of(_blocks, growable: false);
      final block = index ~/ _blockSize;
      if (identical(next[block], _blocks[block])) {
        next[block] = List.of(_blocks[block], growable: false);
      }
      next[block][index % _blockSize] = item;
    }
    return next == null ? this : ComicShelfSnapshot._(ids, positions, next);
  }
}

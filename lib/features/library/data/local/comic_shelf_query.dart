import 'dart:async';

import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/entities/comic_shelf_snapshot.dart';
import 'comic_row_mapping.dart';

typedef ShelfRow = (ComicRow, int, double?);

ComicListItem toComicListItem(ShelfRow row) {
  final (comic, chapterCount, position) = row;
  return ComicListItem(
    comic: comic.toComic(),
    chapterCount: chapterCount,
    readingFraction: position != null && chapterCount > 0
        ? position / chapterCount
        : null,
  );
}

/// 只用于进度不改变成员与顺序的书架。每个订阅持有自己的位置索引，
/// 同步或导入改变了书目、章节时丢弃局部结果，重新按数据库排序。
Stream<List<ComicListItem>> watchStableShelf(
  AppDatabase db,
  Selectable<ShelfRow> Function([Iterable<int>? ids]) query,
) => Stream.multi((events) {
  final pending = <int>{};
  late ComicShelfSnapshot items;
  var reload = true;
  var running = false;
  var closed = false;
  var unpublished = false;

  Future<void> refresh() async {
    if (running) return;
    running = true;
    try {
      while (!closed && (reload || pending.isNotEmpty)) {
        final full = reload || pending.length > 500;
        reload = false;
        final ids = full
            ? null
            : pending.where(items.positions.containsKey).toList();
        pending.clear();
        if (ids != null && ids.isEmpty) continue;
        final rows = await query(ids).get();
        if (closed || reload) continue;
        if (ids == null) {
          items = ComicShelfSnapshot(rows.map(toComicListItem));
          unpublished = true;
        } else {
          if (rows.length != ids.length) {
            reload = true;
            continue;
          }
          final next = items.withProgress(rows.map(toComicListItem));
          if (!identical(next, items)) {
            items = next;
            unpublished = true;
          }
        }
        // 嵌套事务可连续发出多个通知。等同批的补查全部完成，再交付完整快照。
        if (unpublished && !pending.any(items.positions.containsKey)) {
          events.add(items);
          unpublished = false;
        }
      }
    } catch (error, stack) {
      reload = true;
      if (!closed) events.addError(error, stack);
    } finally {
      running = false;
    }
  }

  // 先订阅再读取，避免初次加载或上一次查询期间的提交丢失。
  final subscription = db.tableUpdates().listen(
    (changes) {
      final comics = db.comics.actualTableName;
      final chapters = db.chapters.actualTableName;
      final progress = db.readingProgresses.actualTableName;
      if (!changes.any(
        (e) => e.table == comics || e.table == chapters || e.table == progress,
      )) {
        return;
      }
      final ids = changes
          .where((e) => e.table.startsWith(ReadingProgressDao.changePrefix))
          .map(
            (e) => int.parse(
              e.table.substring(ReadingProgressDao.changePrefix.length),
            ),
          );
      if (ids.isEmpty ||
          changes.any(
            (e) =>
                e.table == comics ||
                e.table == chapters ||
                (e.table == progress && e.kind != null),
          )) {
        reload = true;
      } else {
        pending.addAll(ids);
      }
      unawaited(refresh());
    },
    onError: events.addError,
    onDone: () {
      closed = true;
      events.close();
    },
  );
  events.onCancel = () {
    closed = true;
    return subscription.cancel();
  };
  unawaited(refresh());
});

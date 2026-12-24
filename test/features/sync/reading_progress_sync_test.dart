import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'metadata_sync_e2e_test.dart' show createNode, seedComic, seedChapter;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('转发后的同秒进度仍按原变更时间排序，读回前一页属于较新操作', () async {
    final source = await createNode('a-source', withServer: false);
    final relay = await createNode('relay', withServer: false);
    final target = await createNode('z-target', withServer: false);
    for (final node in [source, relay, target]) {
      addTearDown(node.close);
      final book = await seedComic(node.db, '/${node.deviceId}/comic');
      await seedChapter(node.db, book, '01');
    }

    final earlier = DateTime.utc(2026, 1, 1, 0, 0, 0, 100);
    final later = earlier.add(const Duration(milliseconds: 600));
    Future<void> read(
      LibraryLocalDataSource library,
      int book,
      int chapter,
      DateTime time,
      int page,
    ) => library.saveProgress(
      ReadingProgress(
        comicId: book,
        chapterId: chapter,
        page: page,
        updatedAt: time,
        pagePart: ReadingPagePart.left,
        pageFraction: 0.45,
        viewportFraction: 0.15,
      ),
    );
    final sourceBook = (await source.db.comicDao.getAll()).single.id;
    final sourceChapter = (await source.db.chapterDao.getByComic(
      sourceBook,
    )).single.id;
    final targetBook = (await target.db.comicDao.getAll()).single.id;
    final targetChapter = (await target.db.chapterDao.getByComic(
      targetBook,
    )).single.id;
    await read(source.local(), sourceBook, sourceChapter, later, 2);
    await read(target.local(), targetBook, targetChapter, earlier, 8);

    final event = (await source.eventStore.eventsSince(null)).single;
    expect(await relay.syncService.applyRemoteEvent(event), isTrue);
    final forwarded = (await relay.eventStore.eventsSince(null)).single;
    expect(forwarded.eventId, event.eventId);
    expect(forwarded.deviceId, source.deviceId);
    expect(forwarded.changedAt, later);
    expect(await target.syncService.applyRemoteEvent(forwarded), isTrue);
    expect(await target.syncService.applyRemoteEvent(forwarded), isFalse);
    final progress = (await target.local().getProgress(targetBook))!;
    expect(progress.page, 2);
    expect(progress.chapterId, targetChapter);
    expect(progress.pagePart, ReadingPagePart.left);
    expect(progress.pageFraction, 0.45);
    expect(progress.viewportFraction, 0.15);
  });

  test('未知来源保留进度及清除时间，晚到的文件无旧进度复活', () async {
    final source = await createNode('source', withServer: false);
    final target = await createNode('target', withServer: false);
    addTearDown(source.close);
    addTearDown(target.close);
    final book = await seedComic(source.db, '/source/comic');
    final chapter = await seedChapter(source.db, book, '01');
    await source.local().saveProgress(
      ReadingProgress(
        comicId: book,
        chapterId: chapter,
        page: 12,
        updatedAt: DateTime.utc(2026),
      ),
    );
    await source.local().clearProgress(book);
    expect((await source.db.comicDao.getById(book))!.lastReadAt, isNull);
    final events = await source.eventStore.eventsSince(null);
    expect(events, hasLength(2));
    for (final event in events.reversed) {
      expect(await target.syncService.applyRemoteEvent(event), isFalse);
    }
    final receivedBook = await seedComic(target.db, '/target/comic');
    await seedChapter(target.db, receivedBook, '01');
    await target.syncService.restoreProgress('comic');
    expect(await target.local().getProgress(receivedBook), isNull);
    expect(
      (await target.db.comicDao.getById(receivedBook))!.lastReadAt,
      isNull,
    );

    final later = events.last.changedAt.add(const Duration(milliseconds: 150));
    final current = SyncEvent(
      eventId: 'continue',
      deviceId: source.deviceId,
      entityType: 'reading_progress',
      entityId: 'comic',
      operation: SyncOperation.update,
      timestamp: later,
      payload: const {'chapterSortKey': '01', 'page': 4},
    );
    expect(await target.syncService.applyRemoteEvent(current), isTrue);
    expect((await target.local().getProgress(receivedBook))!.page, 4);
  });

  test('补录已有进度沿用原时间，直接接收旧事件不覆盖本机存量进度', () async {
    final target = await createNode('target', withServer: false);
    addTearDown(target.close);
    final book = await seedComic(target.db, '/target/comic');
    final chapter = await seedChapter(target.db, book, '01');
    final savedAt = DateTime.utc(2026, 1, 2);
    await LibraryLocalDataSource(target.db).saveProgress(
      ReadingProgress(
        comicId: book,
        chapterId: chapter,
        page: 22,
        updatedAt: savedAt,
      ),
    );
    final old = SyncEvent(
      eventId: 'old-decision',
      deviceId: 'old-peer',
      entityType: 'reading_progress',
      entityId: 'comic',
      operation: SyncOperation.delete,
      timestamp: savedAt.subtract(const Duration(days: 1)),
    );
    expect(await target.syncService.applyRemoteEvent(old), isFalse);
    await target.syncService.backfillProgress();
    await target.syncService.backfillProgress();
    final log = await target.eventStore.eventsSince(null);
    expect(log, hasLength(2));
    expect(log.last.payload['page'], 22);
    expect(log.last.changedAt, savedAt);
    expect((await target.local().getProgress(book))!.page, 22);
  });

  test('迟到的本机保存不能盖过已接收的清除，同时间的本机保存按版本更新', () async {
    final node = await createNode('self', withServer: false);
    addTearDown(node.close);
    final book = await seedComic(node.db, '/self/comic');
    final chapter = await seedChapter(node.db, book, '01');
    final library = node.local();
    final clearedAt = DateTime.utc(2026, 1, 1, 0, 0, 0, 250);
    final clear = SyncEvent(
      eventId: 'clear',
      deviceId: 'peer',
      entityType: 'reading_progress',
      entityId: 'comic',
      operation: SyncOperation.delete,
      timestamp: clearedAt,
    );
    expect(await node.syncService.applyRemoteEvent(clear), isTrue);

    Future<void> save(int page, DateTime time) => library.saveProgress(
      ReadingProgress(
        comicId: book,
        chapterId: chapter,
        page: page,
        updatedAt: time,
      ),
    );
    await save(8, clearedAt.subtract(const Duration(milliseconds: 100)));
    expect(await library.getProgress(book), isNull);
    expect((await node.db.comicDao.getById(book))!.lastReadAt, isNull);

    final resumedAt = clearedAt.add(const Duration(milliseconds: 100));
    await save(5, resumedAt);
    await save(3, resumedAt);
    final latest = await node.eventStore.latestFor('reading_progress', 'comic');
    expect(latest!.payload['page'], 3);
    expect(latest.changedAt, resumedAt);
    expect((await library.getProgress(book))!.page, 3);
  });

  test('清空阅读历史可清除已观察到的较快时钟进度', () async {
    final node = await createNode('self', withServer: false);
    addTearDown(node.close);
    final book = await seedComic(node.db, '/self/comic');
    await seedChapter(node.db, book, '01');
    final peerTime = DateTime.now().add(const Duration(minutes: 10));
    final event = SyncEvent(
      eventId: 'peer-reading',
      deviceId: 'peer',
      entityType: 'reading_progress',
      entityId: 'comic',
      operation: SyncOperation.update,
      timestamp: peerTime,
      payload: const {'chapterSortKey': '01', 'page': 5},
    );
    expect(await node.syncService.applyRemoteEvent(event), isTrue);
    await node.local().clearAllHistory();
    final cleared = await node.eventStore.latestFor(
      'reading_progress',
      'comic',
    );
    expect(cleared!.operation, SyncOperation.delete);
    expect(cleared.changedAt.isAfter(peerTime), isTrue);
    expect(await node.local().getProgress(book), isNull);
    expect((await node.db.comicDao.getById(book))!.lastReadAt, isNull);
  });
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/error/failures.dart';
import 'package:flutter_starter/core/result/result.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/local/bookmark_local_store.dart';
import 'package:flutter_starter/features/library/data/repositories/bookmark_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_codec.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/settings/data/library_backup_service.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/protocol/sync_protocol.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/archive_event_address.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_event_sink.dart';

import 'privacy_sync_test.dart' show MemoryTokenStore;

class _Identity extends DeviceIdentityStore {
  _Identity(super.storage, this.id);
  final String id;
  @override
  Future<DeviceIdentity> load() async =>
      DeviceIdentity(deviceId: id, name: id, platform: DevicePlatform.linux);
}

class _FailingEvents implements SyncEventSink {
  bool fail = true;
  int deletes = 0;
  @override
  Future<void> recordBookmark({
    required Bookmark bookmark,
    required bool deleted,
  }) async {
    if (fail) throw StateError('outbox unavailable');
    if (deleted) deletes++;
  }

  @override
  Future<void> recordFavoritePage({
    required int comicId,
    required int chapterId,
    required int page,
    required bool favorite,
  }) async {
    if (fail) throw StateError('outbox unavailable');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FlakyBookmarks extends BookmarkRepositoryImpl {
  _FlakyBookmarks(super.store);
  bool fail = true;
  @override
  Future<Result<Bookmark>> save(
    Bookmark bookmark, {
    bool emitEvent = true,
  }) async {
    if (fail) return Result.failure(const UnknownFailure(message: 'disk full'));
    return super.save(bookmark, emitEvent: emitEvent);
  }
}

class _ShelfAdapter implements HttpClientAdapter {
  _ShelfAdapter(
    this.handler, {
    this.responseChunkBytes,
    this.responseChunkDelay = Duration.zero,
  });
  shelf.Handler handler;
  final int? responseChunkBytes;
  final Duration responseChunkDelay;
  int getCount = 0;
  int? failGet;

  Stream<Uint8List> _responseStream(Stream<List<int>> source) async* {
    await for (final bytes in source) {
      final chunkBytes = responseChunkBytes;
      if (chunkBytes == null) {
        yield Uint8List.fromList(bytes);
        continue;
      }
      for (var offset = 0; offset < bytes.length; offset += chunkBytes) {
        await Future<void>.delayed(responseChunkDelay);
        final end = (offset + chunkBytes).clamp(0, bytes.length);
        yield Uint8List.fromList(bytes.sublist(offset, end));
      }
    }
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET' && options.path.contains('/sync/events')) {
      getCount++;
      if (getCount == failGet) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          error: 'lost connection',
        );
      }
    }
    final response = await handler(
      shelf.Request(
        options.method,
        options.uri,
        headers: options.headers.map((key, value) => MapEntry(key, '$value')),
        body: requestStream,
      ),
    );
    return ResponseBody(
      _responseStream(response.read()),
      response.statusCode,
      headers: response.headers.map((key, value) => MapEntry(key, [value])),
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<(int, int)> _seed(
  AppDatabase db, {
  int? id,
  String key = 'Series',
  bool private = false,
}) async {
  final comic = await db
      .into(db.comics)
      .insert(
        ComicsCompanion.insert(
          id: id == null ? const Value.absent() : Value(id),
          title: key,
          sortKey: key,
          sourcePath: '/root/$key',
          isPrivate: Value(private),
        ),
      );
  final chapter = await db
      .into(db.chapters)
      .insert(
        ChaptersCompanion.insert(
          comicId: comic,
          title: '第一章',
          sortKey: 'chapter1',
          path: '/root/$key/chapter1',
          pageCount: const Value(5),
        ),
      );
  return (comic, chapter);
}

/// Emulate the pre-unification client's storage and wire event. The current
/// favorite-named application API now creates a canonical quick bookmark.
Future<void> _legacyMark(
  AppDatabase db,
  SyncEventSink events,
  int comicId,
  int chapterId,
  int page,
  bool enabled,
) => db.transaction(() async {
  if (enabled) {
    await db.comicFavoritePageDao.addPage(
      comicId: comicId,
      chapterId: chapterId,
      page: page,
    );
  } else {
    await db.comicFavoritePageDao.removePage(
      comicId: comicId,
      chapterId: chapterId,
      page: page,
    );
  }
  await events.recordFavoritePage(
    comicId: comicId,
    chapterId: chapterId,
    page: page,
    favorite: enabled,
  );
});

Uint8List _largePng() {
  const side = 220;
  final raw = Uint8List(side * (side * 4 + 1));
  var seed = 12345;
  for (var y = 0; y < side; y++) {
    for (var x = 1; x <= side * 4; x++) {
      seed = (seed * 1664525 + 1013904223) & 0xffffffff;
      raw[y * (side * 4 + 1) + x] = seed >> 24;
    }
  }
  final bytes = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final content = [...ascii.encode(type), ...data];
    var crc = 0xffffffff;
    for (final byte in content) {
      crc ^= byte;
      for (var bit = 0; bit < 8; bit++) {
        crc = crc & 1 == 1 ? 0xedb88320 ^ (crc >> 1) : crc >> 1;
      }
    }
    final length = ByteData(4)..setUint32(0, data.length);
    final checksum = ByteData(4)..setUint32(0, crc ^ 0xffffffff);
    bytes
      ..add(length.buffer.asUint8List())
      ..add(content)
      ..add(checksum.buffer.asUint8List());
  }

  final header = ByteData(13)
    ..setUint32(0, side)
    ..setUint32(4, side)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  chunk('IHDR', header.buffer.asUint8List());
  chunk('IDAT', ZLibEncoder().convert(raw));
  chunk('IEND', []);
  return bytes.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final priorWarnings = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(
    () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = priorWarnings,
  );
  late AppDatabase source;
  late AppDatabase target;
  late LocalStorage storage;
  late MemoryTokenStore tokens;
  late SyncEventLocalDataSource sourceEvents;
  late SyncEventLocalDataSource targetEvents;
  late SyncEventSinkImpl sink;
  late BookmarkRepositoryImpl sourceBookmarks;
  late BookmarkRepositoryImpl targetBookmarks;
  late MetadataSyncServiceImpl receiver;
  late (int, int) a;
  late (int, int) b;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    tokens = MemoryTokenStore();
    source = AppDatabase.forTesting(NativeDatabase.memory());
    target = AppDatabase.forTesting(NativeDatabase.memory());
    a = await _seed(source);
    b = await _seed(target, id: 7);
    sourceEvents = SyncEventLocalDataSource(source);
    targetEvents = SyncEventLocalDataSource(target);
    sink = SyncEventSinkImpl(
      source,
      sourceEvents,
      _Identity(storage, 'source'),
    );
    sourceBookmarks = BookmarkRepositoryImpl(BookmarkLocalStore(source), sink);
    targetBookmarks = BookmarkRepositoryImpl(BookmarkLocalStore(target));
    receiver = MetadataSyncServiceImpl(
      target,
      targetEvents,
      tokens,
      DeviceRepositoryImpl(DeviceLocalDataSource(target)),
      _Identity(storage, 'target'),
      SyncClient(),
      200,
      null,
      targetBookmarks,
    );
  });
  tearDown(() async {
    await sink.dispose();
    await receiver.dispose();
    await source.close();
    await target.close();
  });

  const coverCropJson = {'left': .5, 'top': 0.0, 'width': .5, 'height': 1.0};
  const pairCrop = BookmarkCoverCrop(
    left: .3,
    top: .25,
    width: .5,
    height: .6,
    firstPage: 3,
    secondPage: 2,
    layout: BookmarkCoverLayout.horizontal,
    aspectRatio: 1.6,
  );
  const pairCropJson = {
    'left': .3,
    'top': .25,
    'width': .5,
    'height': .6,
    'firstPage': 3,
    'secondPage': 2,
    'layout': 'horizontal',
    'aspectRatio': 1.6,
  };
  Bookmark bookmark({
    String? entryId,
    String note = '原笔记',
    String? category,
    BookmarkColor? color,
    BookmarkCoverCrop? crop = const BookmarkCoverCrop(
      left: .5,
      top: 0,
      width: .5,
      height: 1,
    ),
  }) => Bookmark(
    id: 1,
    entryId: entryId,
    comicId: a.$1,
    chapterId: a.$2,
    page: 2,
    note: note,
    category: category,
    color: color,
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.now(),
    pagePart: ReadingPagePart.right,
    pageFraction: .73,
    viewportFraction: .2,
    snapshot: png,
    coverCrop: crop,
  );

  Future<Router> passiveRoutes() async {
    await tokens.write('source', 'token');
    final router = Router();
    SyncRoutes(
      db: target,
      eventStore: targetEvents,
      tokenStore: tokens,
      syncService: receiver,
      manifestBuilder: ManifestBuilder(target),
      incomingDir: Directory.systemTemp,
      localStorage: storage,
    ).mount(router);
    return router;
  }

  Future<void> oldMark(int page, String note) async {
    final saved = await targetBookmarks.save(
      Bookmark(
        id: page,
        comicId: b.$1,
        chapterId: b.$2,
        page: page,
        note: note,
        updatedAt: DateTime.utc(2026, 10),
      ),
      emitEvent: false,
    );
    expect(saved.isSuccess, isTrue);
  }

  final archiveHash = 'a' * 64;
  Future<void> indexArchive(
    AppDatabase db,
    (int, int) ids,
    String name,
    String chapterKey, {
    String? digest,
  }) async {
    final path = '/storage/$name';
    await (db.update(db.comics)..where((row) => row.id.equals(ids.$1))).write(
      ComicsCompanion(sourcePath: Value(path)),
    );
    await (db.update(db.chapters)..where((row) => row.id.equals(ids.$2))).write(
      ChaptersCompanion(path: Value(path), sortKey: Value(chapterKey)),
    );
    await (db.delete(
      db.fileReferences,
    )..where((row) => row.chapterId.equals(ids.$2))).go();
    await db
        .into(db.fileReferences)
        .insert(
          FileReferencesCompanion.insert(
            chapterId: ids.$2,
            path: path,
            fileHash: Value('sha256-file:${digest ?? archiveHash}'),
          ),
        );
  }

  test('不同摘要的同名漫画隔离书签和进度，暂存墓碑不阻塞本机写入', () async {
    final otherHash = 'b' * 64;
    await indexArchive(source, a, 'Same.cbz', '0');
    await indexArchive(target, b, 'Same.cbz', '0', digest: otherHash);
    final localEntry = Bookmark.newEntryId();
    final remoteEntry = Bookmark.newEntryId();
    final local = Bookmark(
      id: 1,
      comicId: b.$1,
      chapterId: b.$2,
      page: 2,
      entryId: localEntry,
      note: '本机原书签',
      updatedAt: DateTime.utc(2026),
    );
    await targetBookmarks.save(local);
    await target
        .into(target.readingProgresses)
        .insert(
          ReadingProgressesCompanion.insert(
            comicId: b.$1,
            chapterId: Value(b.$2),
            page: const Value(1),
            updatedAt: Value(DateTime.utc(2026)),
          ),
        );
    final time = DateTime.utc(2099);
    SyncEvent foreign(
      String type,
      String id,
      Map<String, dynamic> payload,
      SyncOperation operation,
      int sequence,
    ) => SyncEvent(
      eventId: 'other-edition-$sequence',
      deviceId: 'source',
      entityType: type,
      entityId: id,
      operation: operation,
      timestamp: time.add(Duration(seconds: sequence)),
      payload: {
        ...payload,
        archiveDigestField: archiveHash,
        'changedAt': time.add(Duration(seconds: sequence)).toIso8601String(),
      },
    );
    const key = 'same.cbz';
    Map<String, dynamic> pagePayload(String? entry) => {
      'comicSyncKey': key,
      'chapterSortKey': '0',
      'page': 2,
      'entryId': ?entry,
    };
    final remote = [
      foreign(
        'bookmark_entry',
        SyncKeys.pageAnnotationId(key, '0', 2, entryId: remoteEntry),
        {...pagePayload(remoteEntry), 'note': '异版书签'},
        SyncOperation.update,
        1,
      ),
      foreign(
        'bookmark_entry',
        SyncKeys.pageAnnotationId(key, '0', 2, entryId: localEntry),
        pagePayload(localEntry),
        SyncOperation.delete,
        2,
      ),
      foreign(
        'favorite_page',
        SyncKeys.pageAnnotationId(key, '0', 2),
        {...pagePayload(null), 'favorite': true},
        SyncOperation.create,
        3,
      ),
      foreign(
        'reading_progress',
        key,
        {'chapterSortKey': '0', 'page': 4},
        SyncOperation.update,
        4,
      ),
      foreign('reading_progress', key, {}, SyncOperation.delete, 5),
    ];
    for (final event in remote) {
      expect(await receiver.applyRemoteEvent(event), isFalse);
    }
    expect(
      await targetEvents.pendingArchiveEventIds(),
      remote.map((e) => e.eventId).toSet(),
    );
    expect((await targetEvents.shareableEventPage()).events, isEmpty);
    expect(await targetEvents.filterShareable(remote), isEmpty);

    // Replay and legacy backfill must select the local edition, not the
    // foreign clock or tombstone sharing its filename and entry ID.
    await receiver.restoreProgress(key, chapterSortKey: '0');
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: localEntry,
      )).dataOrNull?.note,
      '本机原书签',
    );
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: remoteEntry,
      )).dataOrNull,
      isNull,
    );
    expect(await target.select(target.comicFavoritePages).get(), isEmpty);
    expect((await target.readingProgressDao.getByComic(b.$1))?.page, 1);
    await receiver.backfillPageAnnotations();
    await receiver.backfillProgress();
    final localEvents = (await targetEvents.shareableEventPage()).events;
    expect(
      localEvents.map((e) => e.entityType),
      unorderedEquals(['bookmark_entry', 'reading_progress']),
    );
    expect(
      localEvents.every((e) => e.payload[archiveDigestField] == otherHash),
      isTrue,
    );

    final localSink = SyncEventSinkImpl(
      target,
      targetEvents,
      _Identity(storage, 'target'),
    );
    addTearDown(localSink.dispose);
    final repo = BookmarkRepositoryImpl(BookmarkLocalStore(target), localSink);
    await repo.save(
      Bookmark(
        id: 1,
        comicId: b.$1,
        chapterId: b.$2,
        page: 2,
        entryId: localEntry,
        note: '本机继续编辑',
      ),
    );
    final latest = await targetEvents.latestFor(
      'bookmark_entry',
      SyncKeys.pageAnnotationId(key, '0', 2, entryId: localEntry),
    );
    expect(latest?.payload['note'], '本机继续编辑');
    expect(latest!.changedAt.isBefore(time), isTrue);
    expect(latest.payload[archiveDigestField], otherHash);

    // The correct content can arrive under a different name while the old
    // same-name edition remains in place. Only the correct book receives it.
    final correct = await _seed(target, key: 'Correct');
    await indexArchive(target, correct, 'Correct.cbt', 'correct');
    await receiver.restoreProgress('correct.cbt', chapterSortKey: 'correct');
    expect(await targetEvents.pendingArchiveEventIds(), isEmpty);
    expect(
      (await repo.getAt(
        correct.$1,
        correct.$2,
        2,
        entryId: remoteEntry,
      )).dataOrNull?.note,
      '异版书签',
    );
    expect(
      (await repo.getAt(b.$1, b.$2, 2, entryId: localEntry)).dataOrNull?.note,
      '本机继续编辑',
    );
    expect(await target.readingProgressDao.getByComic(correct.$1), isNull);
    expect((await target.readingProgressDao.getByComic(b.$1))?.page, 1);
    final favorite =
        (await target.select(target.comicFavoritePages).get()).single;
    expect(favorite.comicId, correct.$1);
    expect(
      (await targetEvents.shareableEventPage()).events
          .where((e) => e.eventId == remote.first.eventId)
          .single
          .payload['comicSyncKey'],
      'correct.cbt',
    );
  });

  test('已记录摘要的旧书签不会在本机源版本变化后改写摘要或重放', () async {
    await indexArchive(source, a, 'Same.cbz', '0');
    final entry = Bookmark.newEntryId();
    await sourceBookmarks.save(bookmark(entryId: entry));
    final old = (await sourceEvents.eventsSince(null)).single;
    expect(old.payload[archiveDigestField], archiveHash);
    await indexArchive(source, a, 'Same.cbz', '0', digest: 'b' * 64);
    expect((await sourceEvents.shareableEventPage()).events, isEmpty);
    expect(await sourceEvents.filterShareable([old]), isEmpty);

    await indexArchive(target, b, 'Same.cbz', '0', digest: 'b' * 64);
    // Simulate a pre-fix log row that did not have a pending marker.
    await targetEvents.insertEvent(old);
    expect(await targetEvents.latestFor(old.entityType, old.entityId), isNull);
    await receiver.restoreProgress('same.cbz', chapterSortKey: '0');
    expect((await targetBookmarks.getByComic(b.$1)).dataOrNull, isEmpty);
    expect((await targetEvents.shareableEventPage()).events, isEmpty);
    expect(
      (await targetEvents.eventsSince(null)).single.payload[archiveDigestField],
      archiveHash,
    );
  });

  test('有摘要但本地摘要尚不可用时暂存，同名来源验证后重推可应用', () async {
    await indexArchive(source, a, 'Same.cbz', '0');
    final entry = Bookmark.newEntryId();
    await sourceBookmarks.save(bookmark(entryId: entry));
    final event = (await sourceEvents.shareableEventPage()).events.single;
    // Same key and chapter are indexed but no reliable digest yet.
    await indexArchive(target, b, 'Same.cbz', '0');
    await (target.delete(
      target.fileReferences,
    )..where((r) => r.chapterId.equals(b.$2))).go();
    expect(await receiver.applyRemoteEvent(event), isFalse);
    expect((await targetBookmarks.getByComic(b.$1)).dataOrNull, isEmpty);
    final cursor = (await targetEvents.shareableEventPage()).nextCursor;
    await indexArchive(target, b, 'Same.cbz', '0');
    expect(await receiver.applyRemoteEvent(event), isTrue);
    expect(await receiver.applyRemoteEvent(event), isFalse);
    expect(
      (await targetBookmarks.getByComic(b.$1)).dataOrNull?.single.entryId,
      entry,
    );
    expect(
      (await targetEvents.shareableEventPage(
        cursor: cursor,
      )).events.single.eventId,
      event.eventId,
    );
  });

  test('扫描和系统导入同一压缩包时书签合并到原章节，删除墓碑可反向同步', () async {
    await indexArchive(source, a, 'Book.zip', 'book');
    await indexArchive(target, b, '$archiveHash.cbz', '0');
    final mobileSink = SyncEventSinkImpl(
      target,
      targetEvents,
      _Identity(storage, 'target'),
    );
    addTearDown(mobileSink.dispose);
    final mobileBookmarks = BookmarkRepositoryImpl(
      BookmarkLocalStore(target),
      mobileSink,
    );
    final localEntry = Bookmark.newEntryId();
    final fromDesktop = Bookmark.newEntryId();
    await mobileBookmarks.save(
      Bookmark(
        id: 1,
        entryId: localEntry,
        comicId: b.$1,
        chapterId: b.$2,
        page: 2,
        note: '手机',
      ),
    );
    await sourceBookmarks.save(bookmark(entryId: fromDesktop));
    final sent = (await sourceEvents.shareableEventPage()).events.single;
    expect(sent.payload['archiveSha256'], archiveHash);
    expect(await receiver.applyRemoteEvent(sent), isTrue);
    expect(await receiver.applyRemoteEvent(sent), isFalse);
    expect(
      (await mobileBookmarks.getAllAt(
        b.$1,
        b.$2,
        2,
      )).dataOrNull!.map((item) => item.entryId),
      unorderedEquals([localEntry, fromDesktop]),
    );
    await mobileBookmarks.remove(b.$1, b.$2, 2, entryId: fromDesktop);
    final desktop = MetadataSyncServiceImpl(
      source,
      sourceEvents,
      tokens,
      DeviceRepositoryImpl(DeviceLocalDataSource(source)),
      _Identity(storage, 'source'),
      SyncClient(),
      200,
      null,
      sourceBookmarks,
    );
    addTearDown(desktop.dispose);
    final fromMobile = (await targetEvents.shareableEventPage(
      excludeDeviceId: 'source',
    )).events;
    for (final event in fromMobile) {
      await desktop.applyRemoteEvent(event);
    }
    expect(
      (await sourceBookmarks.getAllAt(
        a.$1,
        a.$2,
        2,
      )).dataOrNull!.map((item) => item.entryId),
      [localEntry],
    );
    expect(await receiver.applyRemoteEvent(sent), isFalse);
    expect(
      (await mobileBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: fromDesktop,
      )).dataOrNull,
      isNull,
    );
  });

  test('旧游标已确认的异名书签可凭摘要重新挂接，摘要也能先于漫画到达', () async {
    await indexArchive(source, a, 'Book.zip', 'book');
    final entry = Bookmark.newEntryId();
    await sourceBookmarks.save(bookmark(entryId: entry));
    // Old sender supplied the archive filename only. Its event was logged
    // when the receiving library did not yet contain the book.
    final legacy = withArchiveDigest(
      (await sourceEvents.eventsSince(null)).single,
      null,
    );
    expect(await receiver.applyRemoteEvent(legacy), isFalse);
    final enriched = (await sourceEvents.shareableEventPage()).events.single;
    expect(await receiver.applyRemoteEvent(enriched), isFalse);
    await indexArchive(target, b, '$archiveHash.cbz', '0');
    await receiver.restoreProgress('$archiveHash.cbz', chapterSortKey: '0');
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: entry,
      )).dataOrNull?.note,
      '原笔记',
    );
    expect(
      (await targetEvents.eventsSince(null)).single.eventId,
      legacy.eventId,
    );
    expect(await receiver.applyRemoteEvent(enriched), isFalse);
  });

  test('手机去重改挂章节后，桌面已确认的旧书签按原条目和物理页补齐', () async {
    await indexArchive(source, a, 'Old.zip', 'old');
    final entry = Bookmark.newEntryId();
    await sourceBookmarks.save(bookmark(entryId: entry));
    final original = withArchiveDigest(
      (await sourceEvents.eventsSince(null)).single,
      null,
    );
    expect(await receiver.applyRemoteEvent(original), isFalse);

    await indexArchive(source, a, 'Merged.zip', 'merged');
    await sourceEvents.rebindComicEvents('old.zip', 'merged.zip', {
      'old': 'merged',
    });
    await indexArchive(target, b, 'Local.cbz', '0');
    final replay = (await sourceEvents.shareableEventPage()).events.single;
    expect(replay.eventId, original.eventId);
    final differentPage = SyncEvent(
      eventId: replay.eventId,
      deviceId: replay.deviceId,
      entityType: replay.entityType,
      entityId: SyncKeys.pageAnnotationId(
        'merged.zip',
        'merged',
        3,
        entryId: entry,
      ),
      operation: replay.operation,
      timestamp: replay.timestamp,
      version: replay.version,
      payload: {...replay.payload, 'page': 3},
    );
    expect(await receiver.applyRemoteEvent(differentPage), isFalse);
    expect(await receiver.applyRemoteEvent(replay), isTrue);
    expect(await receiver.applyRemoteEvent(replay), isFalse);
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: entry,
      )).dataOrNull?.note,
      '原笔记',
    );
    expect(
      (await targetBookmarks.getAt(b.$1, b.$2, 3, entryId: entry)).dataOrNull,
      isNull,
    );
  });

  for (final sessionHeader in [true, false]) {
    test('被动端带旧游标补送旧书签，一轮分页只回补一次（会话头 $sessionHeader）', () async {
      final router = await passiveRoutes();
      var round = 1;
      Future<SyncEventPage> pull({
        String? cursor,
        String content = 'bookmark',
      }) async {
        final uri = Uri.http('peer', '/sync/events', {
          'paged': '1',
          'limit': '1',
          'cursor': ?cursor,
        });
        final response = await router.call(
          shelf.Request(
            'GET',
            uri,
            headers: {
              'x-device-id': 'source',
              'authorization': 'Bearer token',
              'x-sync-protocol': SyncProtocol.version,
              'x-sync-content': content,
              if (sessionHeader) 'x-sync-session': 'round-$round',
            },
          ),
        );
        expect(response.statusCode, 200);
        final value = SyncProtocol.decodeJson(await response.readAsString());
        return SyncEventPage(
          events: SyncProtocol.eventsFromJson(value['events']),
          hasMore: value['hasMore'] as bool,
          nextCursor: value['nextCursor'] as String,
        );
      }

      final initial = await pull();
      expect(initial.events, isEmpty);
      await oldMark(0, '旧分镜一');
      await oldMark(1, '旧分镜二');
      ++round;
      expect(
        (await pull(cursor: initial.nextCursor, content: 'tag')).events,
        isEmpty,
      );
      expect(await targetEvents.countAll(), 0);
      final first = await pull(cursor: initial.nextCursor);
      expect(first.hasMore, isTrue);
      await oldMark(2, '下一轮补送');
      final second = await pull(cursor: first.nextCursor);
      expect([
        first.events.single.payload['note'],
        second.events.single.payload['note'],
      ], unorderedEquals(['旧分镜一', '旧分镜二']));
      expect(second.hasMore, isFalse);

      ++round;
      final next = await pull(cursor: second.nextCursor);
      expect(next.events.single.payload['note'], '下一轮补送');
      expect(next.hasMore, isFalse);
      ++round;
      expect((await pull(cursor: next.nextCursor)).events, isEmpty);
    });
  }

  test('直接推送迟到旧删除之前，被动端先保存本机历史书签的版本', () async {
    final router = await passiveRoutes();
    await oldMark(1, '本机较新笔记');
    final payload = {
      'comicSyncKey': 'series',
      'chapterSortKey': 'chapter1',
      'page': 1,
    };
    final event = SyncEvent(
      eventId: 'early-delete',
      deviceId: 'source',
      entityType: 'bookmark',
      entityId: SyncKeys.pageAnnotationId('series', 'chapter1', 1),
      operation: SyncOperation.delete,
      timestamp: DateTime.utc(2026, 4),
      payload: payload,
    );
    final response = await router.call(
      shelf.Request(
        'POST',
        Uri.http('peer', '/sync/events'),
        headers: {
          'x-device-id': 'source',
          'authorization': 'Bearer token',
          'x-sync-protocol': SyncProtocol.version,
          'x-sync-content': 'bookmark',
        },
        body: jsonEncode({
          'events': SyncProtocol.eventsToJson([event]),
        }),
      ),
    );
    expect(response.statusCode, 200);
    expect(
      SyncProtocol.decodeJson(await response.readAsString())['skipped'],
      1,
    );
    expect(
      (await targetBookmarks.getAt(b.$1, b.$2, 1)).dataOrNull?.note,
      '本机较新笔记',
    );
    expect(await targetEvents.countAll(), 2);
  });

  test('反向多页封面完整同步，中间页仍是书签锚点', () async {
    const crop = BookmarkCoverCrop(
      firstPage: 4,
      secondPage: 0,
      left: .1,
      top: .2,
      width: .8,
      height: .6,
      layout: BookmarkCoverLayout.horizontal,
    );
    final saved = await sourceBookmarks.save(
      bookmark(crop: crop, entryId: Bookmark.newEntryId()),
    );
    expect(saved.isSuccess, isTrue);
    final created = (await sourceEvents.eventsSince(null)).single;
    final wire = SyncProtocol.eventToJson(created);
    expect(wire['payload']['coverCrop']['lastPage'], 0);
    expect(wire['payload']['coverCrop'], isNot(contains('secondPage')));
    expect(wire['payload'], isNot(contains('snapshotBase64')));
    expect(
      await receiver.applyRemoteEvent(SyncProtocol.eventFromJson(wire)),
      isTrue,
    );
    final remote = (await targetBookmarks.getByComic(b.$1)).dataOrNull!.single;
    expect(remote.page, 2);
    expect(remote.coverCrop, crop);
    expect(
      List.generate(
        crop.pageCount,
        (i) => remote.coverCrop!.pageAt(i, remote.page),
      ),
      [4, 3, 2, 1, 0],
    );
    expect(remote.snapshot, isNull);
  });

  test('旧端同步兼容书签及其他事件，升级后用原游标补收多页书签', () async {
    const range = BookmarkCoverCrop(
      firstPage: 0,
      secondPage: 4,
      left: 0,
      top: .1,
      width: 1,
      height: .8,
    );
    final singleId = Bookmark.newEntryId();
    final pairId = Bookmark.newEntryId();
    final rangeId = Bookmark.newEntryId();
    for (final mark in [
      bookmark(entryId: singleId),
      bookmark(entryId: rangeId, crop: range),
      bookmark(entryId: pairId, crop: pairCrop),
    ]) {
      expect((await sourceBookmarks.save(mark)).isSuccess, isTrue);
    }
    await sink.recordProgress(
      comicId: a.$1,
      chapterId: a.$2,
      page: 3,
      scrollOffset: 0,
    );
    await sink.recordTagChange(tagName: '分镜', deleted: false);
    final original = (await sourceEvents.eventsSince(
      null,
    )).singleWhere((e) => e.payload['entryId'] == rangeId);
    final legacyTypes = SyncSelection.all
        .copyWith(readerSettings: false)
        .entityTypes;
    final currentTypes = SyncSelection.all.negotiatedEntityTypes;
    expect(legacyTypes, isNot(contains(SyncSelection.bookmarkRangeCapability)));
    expect(currentTypes, contains(SyncSelection.bookmarkRangeCapability));
    final legacy = await sourceEvents.shareableEventPage(
      entityTypes: legacyTypes,
    );
    expect(
      legacy.allowedEntityTypes,
      isNot(contains(SyncSelection.bookmarkRangeCapability)),
    );
    expect(
      legacy.events.map((e) => e.entityType),
      unorderedEquals([
        'bookmark_entry',
        'bookmark_entry',
        'reading_progress',
        'tag',
      ]),
    );
    expect(
      legacy.events
          .where((e) => e.entityType == 'bookmark_entry')
          .map((e) => e.payload['entryId']),
      unorderedEquals([singleId, pairId]),
    );
    for (final event in legacy.events) {
      expect(await receiver.applyRemoteEvent(event), isTrue);
    }
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: pairId,
      )).dataOrNull!.coverCrop,
      pairCrop,
    );
    expect(await target.tagDao.getByName('分镜'), isNotNull);
    expect((await target.readingProgressDao.getByComic(b.$1))?.page, 3);
    final upgraded = await sourceEvents.shareableEventPage(
      cursor: legacy.nextCursor,
      entityTypes: currentTypes,
    );
    final replay = upgraded.events.singleWhere(
      (e) => e.eventId == original.eventId,
    );
    expect(
      (replay.entityId, replay.entityType),
      (original.entityId, original.entityType),
    );
    expect(await receiver.applyRemoteEvent(replay), isTrue);
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: rangeId,
      )).dataOrNull!.coverCrop,
      range,
    );

    expect(
      (await sourceBookmarks.remove(a.$1, a.$2, 2, entryId: rangeId)).isSuccess,
      isTrue,
    );
    final deleted = (await sourceEvents.shareableEventPage(
      entityTypes: legacyTypes,
      cursor: legacy.nextCursor,
    )).events.single;
    expect(
      (deleted.operation, deleted.entityId),
      (SyncOperation.delete, original.entityId),
    );
    final newPeerDelete = (await sourceEvents.shareableEventPage(
      entityTypes: currentTypes,
      cursor: upgraded.nextCursor,
    )).events.single;
    expect(newPeerDelete.eventId, deleted.eventId);
    expect(await receiver.applyRemoteEvent(deleted), isTrue);
    expect(await receiver.applyRemoteEvent(replay), isFalse);
    expect(
      (await targetBookmarks.getAllAt(
        b.$1,
        b.$2,
        2,
      )).dataOrNull!.map((e) => e.entryId),
      unorderedEquals([singleId, pairId]),
    );
  });

  test('书签同步双页选区、笔记与半页锚点，快照仅留本机及备份，墓碑阻止旧更新复活', () async {
    expect(
      (await sourceBookmarks.save(
        bookmark(crop: pairCrop, category: '名场面', color: BookmarkColor.blue),
      )).isSuccess,
      isTrue,
    );
    final created = (await sourceEvents.eventsSince(null)).single;
    expect(created.payload['snapshotBase64'], base64Encode(png));
    final wire = SyncProtocol.eventToJson(created);
    expect(wire['payload'], isNot(contains('snapshotBase64')));
    expect(wire['payload'], {...created.payload}..remove('snapshotBase64'));
    expect(wire['payload']['coverCrop'], pairCropJson);
    expect(wire['payload']['category'], '名场面');
    expect(wire['payload']['color'], 'blue');
    expect(created.payload['snapshotBase64'], base64Encode(png));
    final oldPeerWire = {
      ...wire,
      'payload': {...created.payload, 'snapshotBase64': 'ignored-old-image'},
    };
    expect(
      SyncProtocol.eventFromJson(oldPeerWire).payload,
      isNot(contains('snapshotBase64')),
    );
    final backup = await LibraryBackupService(source).export();
    expect(backup.encode(), contains(base64Encode(png)));
    expect(await receiver.applyRemoteEvent(created), isTrue);
    expect(await receiver.applyRemoteEvent(created), isFalse);
    final restored = (await targetBookmarks.getByComic(
      b.$1,
    )).dataOrNull!.single;
    expect(
      (restored.comicId, restored.chapterId, restored.page),
      (b.$1, b.$2, 2),
    );
    expect(restored.note, '原笔记');
    expect(restored.category, '名场面');
    expect(restored.color, BookmarkColor.blue);
    expect(restored.snapshot, isNull);
    expect(restored.pagePart, ReadingPagePart.right);
    expect(restored.pageFraction, .73);
    expect(restored.viewportFraction, .2);
    expect(restored.coverCrop, pairCrop);
    expect(BookmarkCodec.toJson(restored)['coverCrop'], pairCropJson);
    expect(await targetEvents.countAll(), 1);
    expect(
      (await targetEvents.eventsSince(null)).single.payload,
      isNot(contains('snapshotBase64')),
    );
    expect(
      (await sourceBookmarks.getByComic(a.$1)).dataOrNull!.single.snapshot,
      png,
    );
    await sourceBookmarks.save(bookmark(note: '修改后的笔记', crop: null));
    final updated = (await sourceEvents.eventsSince(null)).last;
    await receiver.applyRemoteEvent(updated);
    final reset = (await targetBookmarks.getByComic(b.$1)).dataOrNull!.single;
    expect(reset.note, '修改后的笔记');
    expect(reset.coverCrop, isNull);
    expect(reset.category, isNull);
    expect(reset.color, isNull);
    await sourceBookmarks.remove(a.$1, a.$2, 2);
    final deleted = (await sourceEvents.eventsSince(null)).last;
    await receiver.applyRemoteEvent(deleted);
    expect((await targetBookmarks.getByComic(b.$1)).dataOrNull, isEmpty);
    expect(
      await receiver.applyRemoteEvent(
        SyncEvent(
          eventId: 'delayed-old-copy',
          deviceId: created.deviceId,
          entityType: created.entityType,
          entityId: created.entityId,
          operation: created.operation,
          timestamp: created.timestamp,
          payload: created.payload,
        ),
      ),
      isFalse,
    );
    expect((await targetBookmarks.getByComic(b.$1)).dataOrNull, isEmpty);
  });

  test('同页独立书签的同步、历史重放和单条墓碑按条目匹配', () async {
    final left = Bookmark.newEntryId();
    final right = Bookmark.newEntryId();
    Future<SyncEvent> latest(String type, [String? id]) async {
      return (await sourceEvents.latestFor(
        type,
        SyncKeys.pageAnnotationId('series', 'chapter1', 2, entryId: id),
      ))!;
    }

    for (final (id, note) in [(left, '左侧'), (right, '右侧'), (null, '旧页书签')]) {
      expect(
        (await sourceBookmarks.save(
          bookmark(entryId: id, note: note),
        )).isSuccess,
        isTrue,
      );
    }
    final first = await latest('bookmark_entry', left);
    final second = await latest('bookmark_entry', right);
    final legacy = await latest('bookmark');
    expect(
      SyncProtocol.eventToJson(first)['payload'],
      isNot(contains('snapshotBase64')),
    );
    for (final event in [second, legacy, first]) {
      expect(
        await receiver.applyRemoteEvent(
          SyncProtocol.eventFromJson(SyncProtocol.eventToJson(event)),
        ),
        isTrue,
      );
    }
    Future<Map<String?, String?>> notes() async => {
      for (final row in (await targetBookmarks.getByComic(b.$1)).dataOrNull!)
        row.entryId: row.note,
    };
    expect(await notes(), {left: '左侧', right: '右侧', null: '旧页书签'});
    await sourceBookmarks.save(
      bookmark(entryId: left, note: '修改左侧', crop: pairCrop),
    );
    final edit = await latest('bookmark_entry', left);
    await receiver.applyRemoteEvent(edit);
    expect(
      (await targetBookmarks.getAt(
        b.$1,
        b.$2,
        2,
        entryId: left,
      )).dataOrNull!.coverCrop,
      pairCrop,
    );
    expect(await notes(), {left: '修改左侧', right: '右侧', null: '旧页书签'});
    await sourceBookmarks.remove(a.$1, a.$2, 2, entryId: right);
    final deleted = await latest('bookmark_entry', right);
    expect(deleted.payload['entryId'], right);
    expect(await receiver.applyRemoteEvent(deleted), isTrue);
    expect(await receiver.applyRemoteEvent(second), isFalse);
    await receiver.restoreProgress('series');
    expect(await notes(), {left: '修改左侧', null: '旧页书签'});
    await sourceBookmarks.remove(a.$1, a.$2, 2);
    expect(await receiver.applyRemoteEvent(await latest('bookmark')), isTrue);
    expect(await notes(), {left: '修改左侧'});
    // A mismatched entity ID must not delete another panel or poison its clock.
    final invalid = SyncEvent(
      eventId: 'invalid-entry',
      deviceId: 'source',
      entityType: 'bookmark_entry',
      entityId: first.entityId,
      operation: SyncOperation.delete,
      timestamp: DateTime.now(),
      payload: deleted.payload,
    );
    expect(await receiver.applyRemoteEvent(invalid), isFalse);
    expect(await targetEvents.exists(invalid.eventId), isFalse);
  });

  test('两端同页独立书签取并集，时钟落后的一端可更新和删除已见版本', () async {
    final sourcePeer = MetadataSyncServiceImpl(
      source,
      sourceEvents,
      tokens,
      DeviceRepositoryImpl(DeviceLocalDataSource(source)),
      _Identity(storage, 'source'),
      SyncClient(),
      200,
      null,
      sourceBookmarks,
    );
    addTearDown(sourcePeer.dispose);
    final otherSink = SyncEventSinkImpl(
      target,
      targetEvents,
      _Identity(storage, 'target'),
    );
    addTearDown(otherSink.dispose);
    final otherBookmarks = BookmarkRepositoryImpl(
      BookmarkLocalStore(target),
      otherSink,
    );
    final left = Bookmark.newEntryId();
    final right = Bookmark.newEntryId();
    await sourceBookmarks.save(bookmark(entryId: left));
    final rightBookmark = Bookmark(
      id: 1,
      comicId: b.$1,
      chapterId: b.$2,
      page: 2,
      entryId: right,
      note: '右侧',
    );
    await otherBookmarks.save(rightBookmark);

    Future<void> exchange() async {
      for (final (store, peer, peerId) in [
        (targetEvents, sourcePeer, 'source'),
        (sourceEvents, receiver, 'target'),
      ]) {
        final page = await store.shareableEventPage(excludeDeviceId: peerId);
        for (final e in page.events) {
          await peer.applyRemoteEvent(
            SyncProtocol.eventFromJson(SyncProtocol.eventToJson(e)),
          );
        }
      }
    }

    Future<void> expectNotes(Map<String?, String?> expected) async {
      for (final (repo, id) in [
        (sourceBookmarks, a.$1),
        (otherBookmarks, b.$1),
      ]) {
        expect({
          for (final row in (await repo.getByComic(id)).dataOrNull!)
            row.entryId: row.note,
        }, expected);
      }
    }

    await exchange();
    await expectNotes({left: '原笔记', right: '右侧'});
    final original = (await targetEvents.latestFor(
      'bookmark_entry',
      SyncKeys.pageAnnotationId('series', 'chapter1', 2, entryId: right),
    ))!;
    final ahead = DateTime.now().toUtc().add(const Duration(days: 2));
    final fastEdit = SyncEvent(
      eventId: 'fast-clock-edit',
      deviceId: 'target',
      entityType: original.entityType,
      entityId: original.entityId,
      operation: SyncOperation.update,
      timestamp: ahead,
      payload: {
        ...original.payload,
        'changedAt': ahead.toIso8601String(),
        'note': '快钟版本',
      },
    );
    await receiver.applyRemoteEvent(fastEdit);
    await exchange();
    await expectNotes({left: '原笔记', right: '快钟版本'});

    // Both offline writers have observed the same future timestamp. Their
    // concurrent edits tie on time and resolve identically by device ID.
    await sourceBookmarks.save(bookmark(entryId: right, note: '左设备编辑'));
    await otherBookmarks.save(rightBookmark);
    await exchange();
    await expectNotes({left: '原笔记', right: '右侧'});

    await sourceBookmarks.save(bookmark(entryId: right, note: '再次编辑'));
    await exchange();
    await expectNotes({left: '原笔记', right: '再次编辑'});
    await sourceBookmarks.remove(a.$1, a.$2, 2, entryId: right);
    await exchange();
    await exchange();
    await sourcePeer.restoreProgress('series');
    await receiver.restoreProgress('series');
    await expectNotes({left: '原笔记'});

    // Offline changes to the same entry use the same order for edits and
    // tombstones. The later deletion wins on both sides.
    await sourceBookmarks.save(bookmark(entryId: left, note: '离线编辑'));
    await otherBookmarks.remove(b.$1, b.$2, 2, entryId: left);
    await exchange();
    await expectNotes({});
  });

  test('远端元数据更新保留接收端已有快照，不采用对端图片', () async {
    final localSnapshot = _largePng();
    await targetBookmarks.save(
      Bookmark(
        id: 99,
        comicId: b.$1,
        chapterId: b.$2,
        page: 2,
        note: '本机旧笔记',
        snapshot: localSnapshot,
        updatedAt: DateTime.utc(2020),
      ),
      emitEvent: false,
    );
    await sourceBookmarks.save(bookmark());
    final event = (await sourceEvents.eventsSince(null)).single;
    expect(await receiver.applyRemoteEvent(event), isTrue);
    final updated = (await targetBookmarks.getByComic(b.$1)).dataOrNull!.single;
    expect(updated.note, '原笔记');
    expect(updated.snapshot, localSnapshot);
    expect(updated.pagePart, ReadingPagePart.right);
    expect(updated.pageFraction, .73);
    expect(updated.viewportFraction, .2);
    expect(
      (await sourceEvents.eventsSince(null)).single.payload['snapshotBase64'],
      base64Encode(png),
    );
  });

  test('旧入站日志重放仅恢复书签元数据，不还原对端快照', () async {
    await sourceBookmarks.save(bookmark());
    final historical = (await sourceEvents.eventsSince(null)).single;
    await target.comicDao.remove(b.$1);
    // Old versions already stored the complete incoming payload in the log.
    // Replaying it bypasses both HTTP decoding and applyRemoteEvent.
    await targetEvents.insertEvent(historical);
    final replacement = await _seed(target, id: 20);
    await receiver.restoreProgress('series');
    final restored = (await targetBookmarks.getByComic(
      replacement.$1,
    )).dataOrNull!.single;
    expect(restored.note, '原笔记');
    expect(restored.page, 2);
    expect(restored.pagePart, ReadingPagePart.right);
    expect(restored.pageFraction, .73);
    expect(restored.viewportFraction, .2);
    expect(restored.snapshot, isNull);
    expect(BookmarkCodec.toJson(restored)['coverCrop'], coverCropJson);
    expect(
      (await targetEvents.eventsSince(null)).single.payload['snapshotBase64'],
      base64Encode(png),
    );
  });

  test('旧端快捷标记生成稳定事件，跨端增加/取消并拒绝旧创建复活', () async {
    await _legacyMark(source, sink, a.$1, a.$2, 1, true);
    final created = (await sourceEvents.eventsSince(null)).single;
    expect(await receiver.applyRemoteEvent(created), isTrue);
    expect((await target.comicFavoritePageDao.getByComic(b.$1)).single.page, 1);
    await _legacyMark(source, sink, a.$1, a.$2, 1, false);
    final removed = (await sourceEvents.eventsSince(null)).last;
    expect(await receiver.applyRemoteEvent(removed), isTrue);
    expect(await target.comicFavoritePageDao.getByComic(b.$1), isEmpty);
    expect(
      await receiver.applyRemoteEvent(
        SyncEvent(
          eventId: 'old-favorite',
          deviceId: created.deviceId,
          entityType: created.entityType,
          entityId: created.entityId,
          operation: created.operation,
          timestamp: created.timestamp,
          payload: created.payload,
        ),
      ),
      isFalse,
    );
    expect(await target.comicFavoritePageDao.getByComic(b.$1), isEmpty);
  });

  test('旧快捷标记与完整书签跨端合成一条，旧端取消不会删除笔记', () async {
    await _legacyMark(source, sink, a.$1, a.$2, 2, true);
    final marked = (await sourceEvents.eventsSince(null)).single;
    await receiver.applyRemoteEvent(marked);
    final quick = (await targetBookmarks.getByComic(b.$1)).dataOrNull!.single;
    expect(quick.page, 2);
    expect(quick.note, isNull);
    expect(
      (await targetBookmarks.getByComic(
        b.$1,
        includeLegacyFavorites: false,
      )).dataOrNull,
      isEmpty,
      reason: '旧标记仅作为统一列表的兼容投影，不另造完整书签',
    );

    await sourceBookmarks.save(bookmark());
    final saved = (await sourceEvents.eventsSince(null)).last;
    await receiver.applyRemoteEvent(saved);
    expect((await targetBookmarks.getByComic(b.$1)).dataOrNull, hasLength(1));
    await _legacyMark(source, sink, a.$1, a.$2, 2, false);
    final removed = (await sourceEvents.eventsSince(null)).last;
    await receiver.applyRemoteEvent(removed);
    final retained = (await targetBookmarks.getByComic(
      b.$1,
    )).dataOrNull!.single;
    expect(retained.note, '原笔记');
    expect(retained.snapshot, isNull);
    expect(retained.pagePart, ReadingPagePart.right);
    expect(retained.pageFraction, .73);
    expect(await targetEvents.countAll(), 3, reason: '远端投影/应用不得补发回声事件');
  });

  test('统一取消发出双墓碑，另一端尚未到达的旧爱心不能复活书签', () async {
    await sourceBookmarks.save(bookmark());
    final saved = (await sourceEvents.eventsSince(null)).single;
    await receiver.applyRemoteEvent(saved);
    await sourceBookmarks.remove(a.$1, a.$2, 2);
    final deleted = (await sourceEvents.eventsSince(
      null,
    )).where((event) => event.operation == SyncOperation.delete).toList();
    expect(deleted.map((event) => event.entityType).toSet(), {
      'favorite_page',
      'bookmark',
    });
    // Either arrival order must converge; a full bookmark tombstone alone is
    // not enough to suppress the legacy entity from another device.
    for (final event in deleted.reversed) {
      await receiver.applyRemoteEvent(event);
    }
    final old = DateTime.utc(2020);
    expect(
      await receiver.applyRemoteEvent(
        SyncEvent(
          eventId: 'late-legacy-mark',
          deviceId: 'old-peer',
          entityType: 'favorite_page',
          entityId: saved.entityId,
          operation: SyncOperation.create,
          timestamp: old,
          payload: {
            'comicSyncKey': 'series',
            'chapterSortKey': 'chapter1',
            'page': 2,
            'favorite': true,
            'changedAt': old.toIso8601String(),
          },
        ),
      ),
      isFalse,
    );
    expect((await targetBookmarks.getByComic(b.$1)).dataOrNull, isEmpty);
    expect(await target.comicFavoritePageDao.getByComic(b.$1), isEmpty);
  });

  test('同微秒不同version的墓碑在来源缺失后重放仍胜出', () async {
    await sourceBookmarks.save(bookmark());
    final original = (await sourceEvents.eventsSince(null)).single;
    final changed = DateTime.utc(2026, 11, 1, 12, 0, 0, 123, 456);
    final payload = {
      ...original.payload,
      'changedAt': changed.toIso8601String(),
    };
    await target.comicDao.remove(b.$1);
    await receiver.applyRemoteEvent(
      SyncEvent(
        eventId: 'z-create',
        deviceId: 'source',
        entityType: 'bookmark',
        entityId: original.entityId,
        operation: SyncOperation.update,
        timestamp: changed,
        version: 1,
        payload: payload,
      ),
    );
    await receiver.applyRemoteEvent(
      SyncEvent(
        eventId: 'a-delete',
        deviceId: 'source',
        entityType: 'bookmark',
        entityId: original.entityId,
        operation: SyncOperation.delete,
        timestamp: changed,
        version: 2,
        payload: payload,
      ),
    );
    final replacement = await _seed(target, id: 20);
    await receiver.restoreProgress('series');
    expect(
      (await targetBookmarks.getByComic(replacement.$1)).dataOrNull,
      isEmpty,
    );
  });

  test('远端落库失败返回503且回滚去重日志，同一eventId重推可成功', () async {
    await sourceBookmarks.save(bookmark());
    final event = (await sourceEvents.eventsSince(null)).single;
    final flaky = _FlakyBookmarks(BookmarkLocalStore(target));
    final service = MetadataSyncServiceImpl(
      target,
      targetEvents,
      tokens,
      DeviceRepositoryImpl(DeviceLocalDataSource(target)),
      _Identity(storage, 'target'),
      SyncClient(),
      200,
      null,
      flaky,
    );
    addTearDown(service.dispose);
    final router = Router();
    final dir = await Directory.systemTemp.createTemp('bookmark-write-failure');
    addTearDown(() => dir.delete(recursive: true));
    await tokens.write('source', 'token');
    SyncRoutes(
      db: target,
      eventStore: targetEvents,
      tokenStore: tokens,
      syncService: service,
      manifestBuilder: ManifestBuilder(target),
      incomingDir: dir,
      localStorage: storage,
    ).mount(router);
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = _ShelfAdapter(router.call);
    final client = SyncClient(dio: dio);
    await expectLater(
      client.pushEvents(
        address: 'in-process:80',
        token: 'token',
        selfDeviceId: 'source',
        events: [event],
      ),
      throwsA(
        isA<SyncHttpException>().having((e) => e.statusCode, 'statusCode', 503),
      ),
    );
    expect(await targetEvents.exists(event.eventId), isFalse);
    flaky.fail = false;
    await client.pushEvents(
      address: 'in-process:80',
      token: 'token',
      selfDeviceId: 'source',
      events: [event],
    );
    expect(await targetEvents.exists(event.eventId), isTrue);
    expect(
      (await targetBookmarks.getByComic(b.$1)).dataOrNull!.single.note,
      '原笔记',
    );
  });

  test('新私有标记不进Outbox，历史页级记录不出站，普通配对不能改私有书', () async {
    await sourceBookmarks.save(bookmark());
    final event = (await sourceEvents.eventsSince(null)).single;
    await (source.update(source.comics)..where((t) => t.id.equals(a.$1))).write(
      const ComicsCompanion(isPrivate: Value(true)),
    );
    await sourceBookmarks.save(bookmark(note: '私有笔记'));
    await LibraryLocalDataSource(
      source,
      sink,
    ).setFavoritePage(a.$1, a.$2, 1, true);
    expect(await sourceEvents.countAll(), 1);
    expect(await sourceEvents.filterShareable([event]), isEmpty);
    await (target.update(target.comics)..where((t) => t.id.equals(b.$1))).write(
      const ComicsCompanion(isPrivate: Value(true)),
    );
    expect(await receiver.applyRemoteEvent(event), isFalse);
    expect(await targetEvents.countAll(), 0);
  });

  test('书签或墓碑Outbox失败整体回滚，重试删除仍能写墓碑', () async {
    final events = _FailingEvents();
    final repository = BookmarkRepositoryImpl(
      BookmarkLocalStore(source),
      events,
    );
    expect((await repository.save(bookmark())).isFailure, isTrue);
    expect((await repository.getByComic(a.$1)).dataOrNull, isEmpty);
    events.fail = false;
    await repository.save(bookmark());
    events.fail = true;
    expect((await repository.remove(a.$1, a.$2, 2)).isFailure, isTrue);
    expect((await repository.getByComic(a.$1)).dataOrNull, hasLength(1));
    events.fail = false;
    expect((await repository.remove(a.$1, a.$2, 2)).isSuccess, isTrue);
    expect(events.deletes, 1);
  });

  test('删除comic1书签不会匹配comic11，物理页边界及快照限制生效', () async {
    final other = await _seed(source, id: 11, key: 'Other');
    await sourceBookmarks.save(bookmark());
    await sourceBookmarks.save(
      Bookmark(id: 11, comicId: other.$1, chapterId: other.$2, page: 1),
    );
    await BookmarkLocalStore(source).removeComic(a.$1);
    expect(
      (await sourceBookmarks.getByComic(other.$1)).dataOrNull,
      hasLength(1),
    );
    expect(
      (await sourceBookmarks.save(
        Bookmark(id: 2, comicId: a.$1, chapterId: a.$2, page: 9),
      )).isFailure,
      isTrue,
    );
    expect(
      () => BookmarkCodec.validateSnapshot(Uint8List(1024)),
      throwsFormatException,
    );
  });

  test('非法页面事件不污染LWW日志，缺失来源入库后可重放书签和喜欢页', () async {
    await sourceBookmarks.save(bookmark());
    final event = (await sourceEvents.eventsSince(null)).single;
    final invalid = SyncEvent(
      eventId: 'invalid',
      deviceId: event.deviceId,
      entityType: event.entityType,
      entityId: 'forged',
      operation: event.operation,
      timestamp: event.timestamp,
      payload: event.payload,
    );
    expect(await receiver.applyRemoteEvent(invalid), isFalse);
    expect(
      await receiver.applyRemoteEvent(
        SyncEvent(
          eventId: 'invalid-cover-crop',
          deviceId: event.deviceId,
          entityType: event.entityType,
          entityId: event.entityId,
          operation: event.operation,
          timestamp: event.timestamp,
          payload: {
            ...event.payload,
            'coverCrop': {...coverCropJson, 'width': .75},
          },
        ),
      ),
      isFalse,
    );
    for (final (i, invalidCrop) in [
      {...pairCropJson, 'firstPage': 4},
      {...pairCropJson, 'secondPage': 4},
      {...pairCropJson, 'layout': 'diagonal'},
      {...pairCropJson, 'aspectRatio': 0},
      {...pairCropJson}..remove('firstPage'),
      {...pairCropJson, 'lastPage': 0, 'layout': 'horizontalRange'},
      {...coverCropJson, 'firstPage': 3, 'lastPage': 0, 'layout': 'vertical'},
      {
        ...coverCropJson,
        'firstPage': 5,
        'lastPage': 3,
        'layout': 'verticalRange',
      },
    ].indexed) {
      expect(
        await receiver.applyRemoteEvent(
          SyncEvent(
            eventId: 'invalid-pair-cover-$i',
            deviceId: event.deviceId,
            entityType: event.entityType,
            entityId: event.entityId,
            operation: event.operation,
            timestamp: event.timestamp,
            payload: {...event.payload, 'coverCrop': invalidCrop},
          ),
        ),
        isFalse,
      );
    }
    expect(
      await receiver.applyRemoteEvent(
        SyncEvent(
          eventId: 'invalid-time',
          deviceId: event.deviceId,
          entityType: event.entityType,
          entityId: event.entityId,
          operation: event.operation,
          timestamp: event.timestamp,
          payload: {...event.payload, 'changedAt': 123},
        ),
      ),
      isFalse,
    );
    expect(await targetEvents.countAll(), 0);
    await target.comicDao.remove(b.$1);
    expect(await receiver.applyRemoteEvent(event), isFalse);
    final replacement = await _seed(target, id: 20);
    await receiver.restoreProgress('series');
    expect(
      (await targetBookmarks.getByComic(
        replacement.$1,
      )).dataOrNull!.single.note,
      '原笔记',
    );
  });

  test('客户端接受旧时间戳协议响应，并流式拒绝超8MiB响应而不消费后续数据', () async {
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    final adapter = _ShelfAdapter(
      (_) async => shelf.Response.ok(
        jsonEncode({
          'events': SyncProtocol.eventsToJson([
            SyncEvent(
              eventId: 'legacy',
              deviceId: 'peer',
              entityType: 'tag',
              entityId: 'legacy',
              operation: SyncOperation.create,
              timestamp: DateTime.utc(2026),
              payload: const {'name': 'legacy'},
            ),
          ]),
        }),
      ),
    );
    dio.httpClientAdapter = adapter;
    final client = SyncClient(dio: dio);
    await expectLater(
      client.pullEventPage(
        address: 'in-process:80',
        token: 'token',
        selfDeviceId: 'target',
      ),
      throwsA(
        isA<SyncHttpException>().having((e) => e.statusCode, 'status', 426),
      ),
    );
    var chunksConsumed = 0;
    Stream<List<int>> oversized() async* {
      for (var i = 0; i < 32; i++) {
        chunksConsumed++;
        yield Uint8List(1024 * 1024);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    }

    adapter.handler = (_) async => shelf.Response.ok(oversized());
    await expectLater(
      client.pullEventPage(
        address: 'in-process:80',
        token: 'token',
        selfDeviceId: 'target',
      ),
      throwsA(
        isA<SyncHttpException>().having((e) => e.statusCode, 'statusCode', 413),
      ),
    );
    expect(chunksConsumed, lessThan(32));
  });

  test('公开来源登记后旧游标重放此前unknown事件；私有同键仍阻止出站', () async {
    final event = SyncEvent(
      eventId: 'unknown-favorite',
      deviceId: 'peer',
      entityType: 'favorite',
      entityId: 'new-series',
      operation: SyncOperation.update,
      timestamp: DateTime.utc(2026),
      payload: const {'favorite': true},
    );
    await sourceEvents.insertEvent(event);
    final before = await sourceEvents.shareableEventPage();
    expect(before.events, isEmpty);
    await _seed(source, key: 'new-series');
    final visible = await sourceEvents.shareableEventPage(
      cursor: before.nextCursor,
    );
    expect(visible.events.single.eventId, event.eventId);
    expect(visible.nextCursor, isNot(before.nextCursor));
    await _seed(source, key: 'new-series', private: true);
    final hidden = await sourceEvents.shareableEventPage(
      cursor: visible.nextCursor,
    );
    expect(hidden.events, isEmpty);
  });

  Future<void> seedLargeSnapshotEvents() async {
    final snapshot = base64Encode(_largePng());
    await (source.update(source.chapters)..where((t) => t.id.equals(a.$2)))
        .write(const ChaptersCompanion(pageCount: Value(100)));
    await (target.update(target.chapters)..where((t) => t.id.equals(b.$2)))
        .write(const ChaptersCompanion(pageCount: Value(100)));
    for (var i = 0; i < 40; i++) {
      await sourceEvents.insertEvent(
        SyncEvent(
          eventId: 'large-$i',
          deviceId: 'source',
          entityType: 'bookmark',
          entityId: SyncKeys.pageAnnotationId('series', 'chapter1', i),
          operation: SyncOperation.update,
          timestamp: DateTime.utc(2026),
          payload: {
            'comicSyncKey': 'series',
            'chapterSortKey': 'chapter1',
            'page': i,
            'snapshotBase64': snapshot,
          },
        ),
      );
    }
  }

  test('历史快照仅留本地，分页预算按去图后的实际报文计算且不丢事件', () async {
    await seedLargeSnapshotEvents();
    String? cursor;
    final all = <String>{};
    var pages = 0;
    while (true) {
      final page = await sourceEvents.shareableEventPage(
        cursor: cursor,
        limit: 200,
      );
      pages++;
      expect(page.events, isNotEmpty);
      expect(page.nextCursor, isNot(cursor));
      final wireBytes = utf8
          .encode(
            jsonEncode({
              'eventPageVersion': 1,
              'events': SyncProtocol.eventsToJson(page.events),
              'nextCursor': page.nextCursor,
              'hasMore': page.hasMore,
              'serverTime': DateTime.now().millisecondsSinceEpoch,
            }),
          )
          .length;
      expect(wireBytes, lessThanOrEqualTo(SyncEventPage.targetEncodedBytes));
      expect(wireBytes, lessThan(32 * 1024));
      for (final event in page.events) {
        expect(all.add(event.eventId), isTrue);
        expect(await receiver.applyRemoteEvent(event), isTrue);
      }
      cursor = page.nextCursor;
      if (!page.hasMore) break;
      expect(pages, lessThan(40));
    }
    expect(pages, 1);
    expect(all, hasLength(40));
    final settled = await sourceEvents.shareableEventPage(cursor: cursor);
    expect(settled.events, isEmpty);
    expect(settled.hasMore, isFalse);
    expect(settled.nextCursor, cursor);
    final bookmarks = (await targetBookmarks.getByComic(b.$1)).dataOrNull!;
    expect(bookmarks, hasLength(40));
    expect(bookmarks.every((bookmark) => bookmark.snapshot == null), isTrue);
    expect(
      (await sourceEvents.eventsSince(
        null,
      )).every((event) => event.payload['snapshotBase64'] != null),
      isTrue,
    );
  });

  test('历史大快照不进入响应，慢网整轮拉取及逐页同步都只收发书签元数据', () async {
    await seedLargeSnapshotEvents();
    await tokens.write('target', 'token');
    final router = Router();
    SyncRoutes(
      db: source,
      eventStore: sourceEvents,
      tokenStore: tokens,
      syncService: receiver,
      manifestBuilder: ManifestBuilder(source),
      incomingDir: Directory.systemTemp,
      localStorage: storage,
    ).mount(router);
    final adapter = _ShelfAdapter(
      router.call,
      responseChunkBytes: 64 * 1024,
      responseChunkDelay: const Duration(milliseconds: 10),
    );
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(() => dio.close(force: true));
    final client = SyncClient(
      dio: dio,
      metadataTimeout: const Duration(milliseconds: 500),
    );

    // The existing local logs contain over 9 MiB of real PNG snapshots. The
    // current wire protocol strips them, so the same slow response now fits one chunk.
    final raw = await sourceEvents.eventsSince(null);
    expect(
      utf8
          .encode(jsonEncode(raw.map((event) => event.payload).toList()))
          .length,
      greaterThan(9 * 1024 * 1024),
    );
    final fetched = await client.pullEvents(
      address: 'in-process:80',
      token: 'token',
      selfDeviceId: 'target',
      limit: 40,
    );
    expect(fetched, hasLength(40));
    expect(
      fetched.every((event) => !event.payload.containsKey('snapshotBase64')),
      isTrue,
    );
    expect(await targetEvents.countAll(), 0);

    String? cursor;
    final received = <String>{};
    while (true) {
      final page = await client.pullEventPage(
        address: 'in-process:80',
        token: 'token',
        selfDeviceId: 'target',
        cursor: cursor,
      );
      expect(page.nextCursor, isNot(cursor));
      for (final event in page.events) {
        expect(event.payload, isNot(contains('snapshotBase64')));
        expect(received.add(event.eventId), isTrue);
        expect(await receiver.applyRemoteEvent(event), isTrue);
      }
      cursor = page.nextCursor;
      if (!page.hasMore) break;
      expect(adapter.getCount, lessThan(42));
    }
    expect(received, hasLength(40));
    expect(adapter.getCount, 2);
    final bookmarks = (await targetBookmarks.getByComic(b.$1)).dataOrNull!;
    expect(bookmarks, hasLength(40));
    expect(bookmarks.every((bookmark) => bookmark.snapshot == null), isTrue);
    final settled = await client.pullEventPage(
      address: 'in-process:80',
      token: 'token',
      selfDeviceId: 'target',
      cursor: cursor,
    );
    expect(settled.events, isEmpty);
    expect(settled.hasMore, isFalse);
    expect(settled.nextCursor, cursor);
  });

  SyncEvent tag(int i, {String type = 'tag', String owner = 'source'}) =>
      SyncEvent(
        eventId: 'event-$type-$i',
        deviceId: owner,
        entityType: type,
        entityId: type == 'tag' ? 'tag-$i' : 'private',
        operation: SyncOperation.create,
        timestamp: DateTime.utc(2026, 11, 1, 12),
        payload: type == 'tag' ? {'name': 'tag-$i'} : {'favorite': true},
      );

  test('同秒多页与整页私有记录持续推进，游标重开保留且清日志旋转generation', () async {
    await _seed(source, key: 'private', private: true);
    for (var i = 0; i < 250; i++) {
      await sourceEvents.insertEvent(tag(i, type: 'favorite'));
    }
    for (var i = 0; i < 450; i++) {
      await sourceEvents.insertEvent(tag(i));
    }
    final first = await sourceEvents.shareableEventPage(limit: 200);
    expect(first.events, isEmpty);
    expect(first.hasMore, isTrue);
    var cursor = first.nextCursor;
    final seen = <String>{};
    while (true) {
      final page = await sourceEvents.shareableEventPage(
        cursor: cursor,
        limit: 200,
      );
      seen.addAll(page.events.map((e) => e.eventId));
      expect(page.nextCursor, isNot(cursor));
      cursor = page.nextCursor;
      if (!page.hasMore) break;
    }
    expect(seen, hasLength(450));
    await sourceEvents.savePageCursor('peer', cursor!, outgoing: true);
    final reopened = SyncEventLocalDataSource(source);
    expect(await reopened.pageCursor('peer', outgoing: true), cursor);
    await reopened.clearEvents();
    await reopened.insertEvent(tag(999));
    final reset = await reopened.shareableEventPage(cursor: cursor);
    expect(reset.events.single.eventId, 'event-tag-999');
    expect(reset.nextCursor, isNot(cursor));
  });

  test('真实Shelf/Dio分页断线恢复，同秒450条无丢失，新到达的旧时钟事件仍能拉取', () async {
    final dir = await Directory.systemTemp.createTemp('annotation-http');
    addTearDown(() => dir.delete(recursive: true));
    await tokens.write('target', 'token');
    await tokens.write('source', 'token');
    final router = Router();
    final server = MetadataSyncServiceImpl(
      source,
      sourceEvents,
      tokens,
      DeviceRepositoryImpl(DeviceLocalDataSource(source)),
      _Identity(storage, 'source'),
      SyncClient(),
      200,
      null,
      sourceBookmarks,
    );
    addTearDown(server.dispose);
    SyncRoutes(
      db: source,
      eventStore: sourceEvents,
      tokenStore: tokens,
      syncService: server,
      manifestBuilder: ManifestBuilder(source),
      incomingDir: dir,
      localStorage: storage,
    ).mount(router);
    for (var i = 0; i < 450; i++) {
      await sourceEvents.insertEvent(tag(i));
    }
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    final adapter = _ShelfAdapter(router.call)..failGet = 2;
    dio.httpClientAdapter = adapter;
    final devices = DeviceRepositoryImpl(DeviceLocalDataSource(target));
    await devices.upsertDevice(
      const Device(
        deviceId: 'source',
        name: 'source',
        platform: DevicePlatform.linux,
        pairStatus: PairStatus.paired,
        address: 'in-process:80',
      ),
    );
    final clientService = MetadataSyncServiceImpl(
      target,
      targetEvents,
      tokens,
      devices,
      _Identity(storage, 'target'),
      SyncClient(dio: dio),
      200,
      null,
      targetBookmarks,
    );
    addTearDown(clientService.dispose);
    await expectLater(
      clientService.syncWithDevice('source'),
      throwsA(anything),
    );
    expect(await targetEvents.countAll(), 200);
    expect(
      await targetEvents.pageCursor(
        'source',
        outgoing: false,
        scope: SyncSelection.all.metadataScope,
      ),
      isNotNull,
    );
    adapter.failGet = null;
    await clientService.syncWithDevice('source');
    expect(await targetEvents.countAll(), 450);
    await sourceEvents.insertEvent(
      SyncEvent(
        eventId: 'late-old-clock',
        deviceId: 'source',
        entityType: 'tag',
        entityId: 'late',
        operation: SyncOperation.create,
        timestamp: DateTime.utc(2000),
        payload: const {'name': 'late'},
      ),
    );
    await clientService.syncWithDevice('source');
    expect(await targetEvents.countAll(), 451);
    expect(await target.tagDao.getByName('late'), isNotNull);
    await target
        .into(target.comicFavoritePages)
        .insert(
          ComicFavoritePagesCompanion.insert(
            comicId: b.$1,
            chapterId: Value(b.$2),
            page: 3,
            createdAt: Value(DateTime.utc(1999)),
          ),
        );
    await clientService.syncWithDevice('source');
    expect((await source.comicFavoritePageDao.getByComic(a.$1)).single.page, 3);
    expect((await sourceBookmarks.getByComic(a.$1)).dataOrNull!.single.page, 3);
    expect(
      (await targetEvents.eventsSince(
        null,
        limit: 1000,
      )).where((event) => event.entityType == 'bookmark'),
      isEmpty,
      reason: '补发旧爱心只产生兼容事件，不能将统一列表投影再次补成书签',
    );
    final generated = (await targetEvents.eventsSince(
      null,
      limit: 1000,
    )).where((e) => e.entityType == 'favorite_page').single;
    expect(generated.payload['changedAt'], startsWith('1999-'));
    final localSink = SyncEventSinkImpl(
      target,
      targetEvents,
      _Identity(storage, 'target'),
    );
    addTearDown(localSink.dispose);
    await _legacyMark(target, localSink, b.$1, b.$2, 3, false);
    await clientService.syncWithDevice('source');
    expect(await source.comicFavoritePageDao.getByComic(a.$1), isEmpty);
    expect((await sourceBookmarks.getByComic(a.$1)).dataOrNull, isEmpty);
    await target
        .into(target.comicFavoritePages)
        .insert(
          ComicFavoritePagesCompanion.insert(
            comicId: b.$1,
            chapterId: Value(b.$2),
            page: 3,
          ),
        );
    await clientService.syncWithDevice('source', fullSync: true);
    expect(
      await source.comicFavoritePageDao.getByComic(a.$1),
      isEmpty,
      reason: '旧本地行不覆盖既有删除墓碑',
    );
  });
}

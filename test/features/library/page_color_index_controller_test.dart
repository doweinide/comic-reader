import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_starter/features/library/data/local/page_color_index_store.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_index_provider.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements PageColorIndexStore {
  final changes = StreamController<void>.broadcast();
  String revision = 'v1';
  bool visible = true;
  int count = 0;
  int pendingChecks = 0;
  Completer<void>? heldCopy;
  bool Function()? canCopy;
  final written = <(String, int), BookmarkImagePalette?>{};
  final commits = <int>[];
  @override
  Stream<void> watchCatalog() => changes.stream;
  @override
  Future<List<PageColorChapter>> chaptersAfter(
    int afterId, {
    int limit = 64,
    bool onlyPending = false,
    bool retryFailed = false,
  }) async =>
      afterId > 0 ||
          !visible ||
          (onlyPending &&
              count > 0 &&
              Iterable.generate(count).every(
                (page) =>
                    written.containsKey((revision, page)) &&
                    (!retryFailed || written[(revision, page)] != null),
              ))
      ? []
      : [
          PageColorChapter(
            id: 1,
            comicId: 2,
            path: 'fixture',
            revision: revision,
            pageCount: count,
            comicTitle: 'Book',
            chapterTitle: 'Chapter',
          ),
        ];
  @override
  Future<List<Chapter>> unversionedChaptersAfter(
    int afterId, {
    int limit = 64,
  }) async => [];
  @override
  Future<bool> isCurrent(PageColorChapter c) async =>
      visible && revision == c.revision;
  @override
  Future<bool> reuseLocalEdition(
    PageColorChapter chapter, {
    bool Function()? canApply,
  }) async {
    canCopy = canApply;
    if (heldCopy != null) await heldCopy!.future;
    return false;
  }

  @override
  Future<bool> setPageCount(PageColorChapter c, int n) async {
    if (!await isCurrent(c)) return false;
    count = n;
    return true;
  }

  @override
  Future<List<int>> pendingPages(
    PageColorChapter c, {
    required int afterPage,
    int limit = 64,
    bool retryFailed = false,
  }) async {
    pendingChecks++;
    return [
      for (var page = afterPage + 1; page < count; page++)
        if (!written.containsKey((c.revision, page)) ||
            (retryFailed && written[(c.revision, page)] == null))
          page,
    ].take(limit).toList();
  }

  @override
  Future<bool> savePages(
    PageColorChapter c,
    Map<int, BookmarkImagePalette?> pages,
  ) async {
    if (!await isCurrent(c)) return false;
    commits.add(pages.length);
    for (final item in pages.entries) {
      written[(c.revision, item.key)] = item.value;
    }
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements ComicSource, ReaderEngine {
  final reads = <int>[];
  int lists = 0;
  Completer<Uint8List>? holdSecond;
  bool failFirst = false;
  bool failListing = false;
  int count = 3;
  @override
  ComicSource sourceFor(String path) => this;
  @override
  Future<List<PageEntry>> getPages(String path) async {
    lists++;
    if (failListing) throw const FormatException('unreadable');
    return [
      for (var i = 0; i < count; i++) PageEntry(index: i, name: '$i.png'),
    ];
  }

  @override
  Future<Uint8List> readPage(String path, int page) async {
    reads.add(page);
    if (page == 1 && holdSecond != null) return holdSecond!.future;
    if (page == 0 && failFirst) throw const FormatException('corrupt');
    return Uint8List.fromList([page]);
  }

  @override
  Future<void> dispose() async {}
}

Future<void> _until(bool Function() ready) async {
  for (var i = 0; i < 300 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  expect(ready(), isTrue);
}

void main() {
  late _Store store;
  late _Source source;
  bool preference = false;
  PageColorIndexController openController({void Function()? onLocalWrite}) =>
      PageColorIndexController(
        store: store,
        reader: source,
        onLocalWrite: onLocalWrite,
        initialPreference: preference,
        prepare: () async {},
        persist: (value) async {
          preference = value;
          return true;
        },
        sample: (bytes, _) async => BookmarkImagePalette([
          BookmarkImageSwatch(rgb: bytes[0], fraction: 1),
        ]),
        versionChapter: (_, _) async {},
        invalidateSource: (_) {},
      );
  setUp(() {
    store = _Store();
    source = _Source();
    preference = false;
  });
  tearDown(() => store.changes.close());

  test(
    'pausing an in-flight edition lookup prevents fallback source reads',
    () async {
      final worker = openController();
      final gate = store.heldCopy = Completer<void>();
      try {
        await worker.start();
        await _until(() => store.canCopy != null);
        expect(store.canCopy!(), isTrue);
        await worker.pause();
        expect(store.canCopy!(), isFalse);
        gate.complete();
        store.heldCopy = null;
        await Future<void>.delayed(Duration.zero);
        expect(store.pendingChecks, 0);
        expect(source.lists, 0);
        expect(source.reads, isEmpty);
        await worker.start();
        await _until(() => store.written.length == 3);
      } finally {
        worker.dispose();
      }
    },
  );

  test('failure markers and idle checks do not notify palette sync', () async {
    source.count = 1;
    source.failFirst = true;
    var writes = 0;
    final worker = openController(onLocalWrite: () => writes++);
    final states = <PageColorIndexState>[];
    worker.addListener(states.add);
    try {
      await worker.start();
      await _until(() => !states.last.running);
      expect(store.written[('v1', 0)], isNull);
      expect(writes, 0);
      source.failFirst = false;
      await worker.retry();
      await _until(() => !states.last.running);
      expect(writes, 1);
      await worker.start();
      await _until(() => !states.last.running);
      expect(writes, 1);
    } finally {
      worker.dispose();
    }
  });

  test(
    'hidden failed chapters stop contributing to the current retry status',
    () async {
      source.failListing = true;
      final worker = openController();
      final states = <PageColorIndexState>[];
      worker.addListener(states.add);
      try {
        await worker.start();
        await _until(
          () => !states.last.running && states.last.failedSources == 1,
        );
        store.visible = false;
        store.changes.add(null);
        await _until(
          () => !states.last.running && states.last.failedSources == 0,
        );
        expect(source.lists, 1);
      } finally {
        worker.dispose();
      }
    },
  );

  test(
    'chapter listing failure survives pause and can be retried; writes use bounded batches',
    () async {
      final worker = openController();
      final states = <PageColorIndexState>[];
      worker.addListener(states.add);
      try {
        source.failListing = true;
        await worker.start();
        await _until(() => states.last.failed == 1 && !states.last.running);
        await worker.pause();
        await worker.start();
        await _until(() => !states.last.running);
        expect(states.last.failed, 1);
        expect(source.lists, 1);
        source.failListing = false;
        source.count = 49;
        await worker.retry();
        await _until(() => !states.last.running);
        expect(states.last.failed, 0);
        expect(store.written.length, 49);
        expect(store.commits, everyElement(inInclusiveRange(1, 16)));
        expect(store.commits.length, lessThan(12));
        expect(states.where((s) => s.processed > 0).length, lessThan(15));
      } finally {
        worker.dispose();
      }
    },
  );

  test(
    'start indexes once; pause fences an active page and reopen resumes only missing pages',
    () async {
      var worker = openController();
      expect(source.lists, 0);
      final gate = source.holdSecond = Completer();
      await worker.start();
      await _until(() => source.reads.contains(1));
      expect(store.count, 3);
      expect(store.written.keys, [('v1', 0)]);
      await worker.pause();
      expect(preference, false);
      source.holdSecond = null;
      gate.complete(Uint8List.fromList([1]));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(store.written.keys, [('v1', 0)]);
      worker.dispose();
      worker = openController();
      try {
        await Future<void>.delayed(Duration.zero);
        expect(source.reads, [0, 1]);
        await worker.start();
        await _until(() => store.written.length == 3);
        expect(source.reads, [0, 1, 1, 2]);
        worker.dispose();
        final before = source.lists;
        final pendingBefore = store.pendingChecks;
        worker = openController();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(source.lists, before);
        expect(store.pendingChecks, pendingBefore);
      } finally {
        worker.dispose();
      }
    },
  );

  test(
    'page failure is isolated and retried explicitly without rereading successes',
    () async {
      final worker = openController();
      try {
        source.failFirst = true;
        await worker.start();
        await _until(() => store.written.length == 3);
        expect(store.written[('v1', 0)], isNull);
        source.failFirst = false;
        await worker.start();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(source.reads, [0, 1, 2]);
        await worker.retry();
        await _until(() => store.written[('v1', 0)] != null);
        expect(source.reads, [0, 1, 2, 0]);
      } finally {
        worker.dispose();
      }
    },
  );

  test(
    'app suspension drops the active read without changing the saved opt-in',
    () async {
      final worker = openController();
      try {
        final gate = source.holdSecond = Completer();
        await worker.start();
        await _until(() => source.reads.contains(1));
        worker.setSuspended(true);
        source.holdSecond = null;
        gate.complete(Uint8List.fromList([1]));
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(preference, isTrue);
        expect(store.written.keys, [('v1', 0)]);
        worker.setSuspended(false);
        await _until(() => store.written.length == 3);
        expect(source.reads, [0, 1, 1, 2]);
      } finally {
        worker.dispose();
      }
    },
  );

  test(
    'late private/source-revision read is discarded and catalog change queues new edition',
    () async {
      final worker = openController();
      try {
        final gate = source.holdSecond = Completer();
        await worker.start();
        await _until(() => source.reads.contains(1));
        store.visible = false;
        store.changes.add(null);
        source.holdSecond = null;
        gate.complete(Uint8List.fromList([1]));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(store.written.keys, [('v1', 0)]);
        store.revision = 'v2';
        store.visible = true;
        store.changes.add(null);
        await _until(() => store.written.containsKey(('v2', 2)));
        expect(
          store.written.keys,
          containsAll([('v2', 0), ('v2', 1), ('v2', 2)]),
        );
        expect(store.written.containsKey(('v1', 1)), isFalse);
      } finally {
        worker.dispose();
      }
    },
  );
}

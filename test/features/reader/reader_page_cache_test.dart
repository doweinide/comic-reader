import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/reader/data/services/reader_page_cache.dart';

void main() {
  late Directory directory;
  late ReaderPageCache cache;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reader_page_cache_');
    cache = ReaderPageCache(
      directory: directory,
      memoryBytes: 6,
      diskBytes: 100,
    );
  });

  tearDown(() async {
    cache.dispose();
    await cache.flush();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  Future<Uint8List> read(
    String key,
    int value, {
    int length = 3,
    bool persist = false,
  }) => cache.read(
    key,
    persist: persist,
    load: () async => Uint8List.fromList(List.filled(length, value)),
  );
  File diskFile(String key) =>
      File('${directory.path}/${sha256.convert(utf8.encode(key))}.page');

  test(
    'encoded cache evicts by bytes and LRU, an oversized page is never retained',
    () async {
      await read('a', 1);
      await read('b', 2);
      expect(cache.memorySizeBytes, 6);
      expect(await read('a', 9), [1, 1, 1]);
      await read('c', 3);
      expect(await read('b', 8), [8, 8, 8]);
      expect(cache.memorySizeBytes, lessThanOrEqualTo(6));
      await read('huge', 7, length: 12);
      expect(cache.memorySizeBytes, lessThanOrEqualTo(6));
      expect(await read('huge', 6, length: 12), List.filled(12, 6));
    },
  );

  test(
    'concurrent requests share one source read and the same page bytes',
    () async {
      final source = Completer<Uint8List>();
      var calls = 0;
      final a = cache.read(
        'same',
        persist: false,
        load: () {
          calls++;
          return source.future;
        },
      );
      final b = cache.read(
        'same',
        persist: false,
        load: () async {
          calls++;
          return Uint8List(3);
        },
      );
      source.complete(Uint8List.fromList([1, 2, 3]));
      final result = await Future.wait([a, b]);
      expect(calls, 1);
      expect(identical(result[0], result[1]), isTrue);
    },
  );

  test(
    'a thirteen-page prefetch starts only two source reads and shares queued keys',
    () async {
      final gates = List.generate(13, (_) => Completer<Uint8List>());
      final started = List.generate(13, (_) => Completer<void>());
      var calls = 0;
      var active = 0;
      var peak = 0;
      final reads = [
        for (var page = 0; page < gates.length; page++)
          cache.read(
            'prefetch-$page',
            persist: false,
            load: () async {
              calls++;
              active++;
              if (active > peak) peak = active;
              started[page].complete();
              try {
                return await gates[page].future;
              } finally {
                active--;
              }
            },
          ),
      ];
      final duplicate = cache.read(
        'prefetch-12',
        persist: false,
        load: () async => throw StateError('queued key loaded twice'),
      );
      try {
        await Future.wait(started.take(2).map((signal) => signal.future));
        expect(calls, 2);
        expect(active, 2);
        for (var page = 0; page < gates.length; page++) {
          gates[page].complete(Uint8List.fromList([page]));
          expect(await reads[page], [page]);
          if (page + 2 < gates.length) await started[page + 2].future;
          expect(active, lessThanOrEqualTo(2));
        }
        expect(await duplicate, [12]);
        expect(calls, 13);
        expect(peak, 2);
        expect(active, 0);
      } finally {
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete(Uint8List(1));
        }
        await Future.wait([...reads, duplicate]);
      }
    },
  );

  test('a failed source read releases its slot for waiting pages', () async {
    final first = Completer<Uint8List>();
    final second = Completer<Uint8List>();
    final thirdStarted = Completer<void>();
    final failed = cache.read(
      'failed-read',
      persist: false,
      load: () => first.future,
    );
    final error = expectLater(failed, throwsA(isA<StateError>()));
    final held = cache.read(
      'held-read',
      persist: false,
      load: () => second.future,
    );
    final waiting = cache.read(
      'waiting-read',
      persist: false,
      load: () async {
        thirdStarted.complete();
        return Uint8List.fromList([3]);
      },
    );
    try {
      await Future<void>.delayed(Duration.zero);
      expect(thirdStarted.isCompleted, isFalse);
      first.completeError(StateError('source failed'));
      await error;
      await thirdStarted.future;
      expect(await waiting, [3]);
      second.complete(Uint8List.fromList([2]));
      expect(await held, [2]);
      expect(await read('failed-read', 7), [7, 7, 7]);
    } finally {
      if (!first.isCompleted) first.complete(Uint8List(1));
      if (!second.isCompleted) second.complete(Uint8List(1));
      await error;
      await Future.wait([held, waiting]);
    }
  });

  test(
    'queued old reads return results without refilling the next session',
    () async {
      final gates = List.generate(3, (_) => Completer<Uint8List>());
      var calls = 0;
      final reads = [
        for (var page = 0; page < gates.length; page++)
          cache.read(
            'old-queued-$page',
            persist: false,
            load: () {
              calls++;
              return gates[page].future;
            },
          ),
      ];
      try {
        await Future<void>.delayed(Duration.zero);
        expect(calls, 2);
        cache.releaseSession();
        final current = read('new-session', 9);
        gates[0].complete(Uint8List.fromList([0]));
        expect(await reads[0], [0]);
        gates[1].complete(Uint8List.fromList([1]));
        expect(await reads[1], [1]);
        expect(await current, [9, 9, 9]);
        gates[2].complete(Uint8List.fromList([2]));
        expect(await reads[2], [2]);
        expect(calls, 3);
        expect(cache.memoryEntryCount, 1);
        expect(cache.memorySizeBytes, 3);
        expect(await read('new-session', 1), [9, 9, 9]);
      } finally {
        for (final gate in gates) {
          if (!gate.isCompleted) gate.complete(Uint8List(1));
        }
        await Future.wait(reads);
      }
    },
  );

  test(
    'clear and a new reading lifetime prevent stale completion from refilling memory or disk',
    () async {
      final source = Completer<Uint8List>();
      final old = cache.read('revision', load: () => source.future);
      await Future<void>.delayed(Duration.zero);
      await cache.clear();
      await read('revision', 2, persist: true);
      source.complete(Uint8List.fromList([9, 9, 9]));
      await old;
      await cache.flush();
      expect(await read('revision', 7), [2, 2, 2]);
      cache.releaseSession();
      expect(
        await cache.read(
          'revision',
          load: () async => throw StateError('source should not be read'),
        ),
        [2, 2, 2],
      );
    },
  );

  test('a cancelled publisher does not retain its late result', () async {
    final source = Completer<Uint8List>();
    var cancelled = false;
    final result = cache.read(
      'cancelled',
      load: () => source.future,
      isCancelled: () => cancelled,
    );
    await Future<void>.delayed(Duration.zero);
    cancelled = true;
    source.complete(Uint8List.fromList([7, 7, 7]));
    await result;
    await cache.flush();
    expect(cache.memorySizeBytes, 0);
    expect(await diskFile('cancelled').exists(), isFalse);
    expect(await read('cancelled', 3), [3, 3, 3]);
  });

  test(
    'a request delayed before cache lookup cannot publish into the next reading lifetime',
    () async {
      final oldGeneration = cache.generation;
      cache.releaseSession();
      expect(
        await cache.read(
          'late-descriptor',
          expectedGeneration: oldGeneration,
          load: () async => Uint8List.fromList([7, 8, 9]),
        ),
        [7, 8, 9],
      );
      await cache.flush();
      expect(cache.memorySizeBytes, 0);
      expect(await diskFile('late-descriptor').exists(), isFalse);
    },
  );

  test(
    'verified content revisions survive restart and different content does not reuse the old page',
    () async {
      await read('chapter\x00sha256:v1\x00001.png', 4, persist: true);
      await cache.flush();
      cache.dispose();
      cache = ReaderPageCache(
        directory: directory,
        memoryBytes: 6,
        diskBytes: 100,
      );
      expect(
        await cache.read(
          'chapter\x00sha256:v1\x00001.png',
          load: () async => throw StateError('offline source'),
        ),
        [4, 4, 4],
      );
      expect(await read('chapter\x00sha256:v2\x00001.png', 5, persist: true), [
        5,
        5,
        5,
      ]);
    },
  );

  test('unverified source pages never create reusable disk entries', () async {
    await read('unknown revision', 1, persist: false);
    await cache.flush();
    expect(await diskFile('unknown revision').exists(), isFalse);
  });

  test('a disk page published during a source read can be replaced', () async {
    const key = 'shared-disk-key';
    final started = Completer<void>();
    final pending = Completer<Uint8List>();
    final other = ReaderPageCache(
      directory: directory,
      memoryBytes: 0,
      diskBytes: 100,
    );
    final current = cache.read(
      key,
      load: () {
        started.complete();
        return pending.future;
      },
    );

    try {
      await started.future;
      await other.read(key, load: () async => Uint8List.fromList([1]));
      await other.flush();
      expect(await diskFile(key).exists(), isTrue);

      pending.complete(Uint8List.fromList([2, 3]));
      expect(await current, [2, 3]);
      await cache.flush();
      cache.releaseSession();

      expect(
        await cache.read(key, load: () async => fail('expected a disk hit')),
        [2, 3],
      );
      expect(await directory.list().map((file) => file.path).toList(), [
        diskFile(key).path,
      ]);
    } finally {
      if (!pending.isCompleted) pending.complete(Uint8List(1));
      await current;
      other.dispose();
      await other.flush();
    }
  });

  test('disk quota uses LRU and counts serialized bytes', () async {
    await cache.configure(
      memoryBytes: 0,
      diskBytes: 22,
    ); // two 3-byte pages + headers
    await read('a', 1, persist: true);
    await read('b', 2, persist: true);
    await cache.flush();
    await diskFile('a').setLastModified(DateTime(2020));
    await diskFile('b').setLastModified(DateTime(2021));
    expect(await read('a', 9, persist: true), [1, 1, 1]);
    await read('c', 3, persist: true);
    await cache.flush();
    expect(await diskFile('a').exists(), isTrue);
    expect(await diskFile('b').exists(), isFalse);
    expect(await diskFile('c').exists(), isTrue);
    final files = await directory
        .list()
        .where((file) => file.path.endsWith('.page'))
        .cast<File>()
        .toList();
    var total = 0;
    for (final file in files) {
      total += await file.length();
    }
    expect(total, lessThanOrEqualTo(22));
  });

  test(
    'truncated disk entries and abandoned temporary writes recover from the source',
    () async {
      await File('${directory.path}/old.part').writeAsBytes([7]);
      await File('${directory.path}/old.part').setLastModified(DateTime(2020));
      await cache.configure(memoryBytes: 0, diskBytes: 100);
      await read('broken', 1, persist: true);
      await cache.flush();
      await diskFile('broken').writeAsBytes([1, 2]);
      expect(await read('broken', 3, persist: true), [3, 3, 3]);
      await cache.flush();
      expect(await File('${directory.path}/old.part').exists(), isFalse);
      expect(await diskFile('broken').length(), 11);
    },
  );

  test(
    'long reading scans the cache directory once and prunes incrementally',
    () async {
      cache.dispose();
      final observed = _ObservedDirectory(directory);
      cache = ReaderPageCache(
        directory: observed,
        memoryBytes: 0,
        diskBytes: 110,
      );
      for (var page = 0; page < 128; page++) {
        await read('page-$page', page, persist: true);
        await cache.flush();
      }
      expect(observed.listCalls, 1);
      expect(await diskFile('page-0').exists(), isFalse);
      expect(await diskFile('page-127').exists(), isTrue);
      expect(await directory.list().length, 10);
      await cache.configure(memoryBytes: 0, diskBytes: 22);
      expect(observed.listCalls, 1);
      expect(await directory.list().length, 2);
    },
  );

  test(
    'a slow disk retains at most two writes and serves reads before the next write',
    () async {
      cache.dispose();
      final writeGate = Completer<void>();
      final writeStarted = Completer<void>();
      final events = <String>[];
      final observed = _ObservedDirectory(directory)
        ..onCreate = () async {
          events.add('write');
          if (!writeStarted.isCompleted) {
            writeStarted.complete();
            await writeGate.future;
          }
        };
      cache = ReaderPageCache(
        directory: observed,
        memoryBytes: 0,
        diskBytes: 64 * 1024 * 1024,
      );
      final sources = List.generate(12, (_) => Completer<Uint8List>());
      final initialReadsStarted = Completer<void>();
      var started = 0;
      final reads = [
        for (var page = 0; page < sources.length; page++)
          cache.read(
            'burst-$page',
            load: () {
              if (++started == 2) initialReadsStarted.complete();
              return sources[page].future;
            },
          ),
      ];
      await initialReadsStarted.future;
      try {
        sources.first.complete(Uint8List(3 * 1024 * 1024));
        await writeStarted.future;
        for (final source in sources.skip(1)) {
          source.complete(Uint8List(3 * 1024 * 1024));
        }
        await Future.wait(reads);
        expect(cache.pendingWriteCount, 2);
        expect(cache.pendingWriteBytes, 6 * 1024 * 1024);
        final urgent = cache.read(
          'urgent',
          load: () async {
            events.add('urgent');
            return Uint8List(1);
          },
        );
        writeGate.complete();
        await urgent;
        await cache.flush();
        expect(events.take(3), ['write', 'urgent', 'write']);
        expect(cache.pendingWriteBytes, 0);
        expect(cache.pendingWriteCount, 0);
        expect(await diskFile('burst-0').exists(), isTrue);
        expect(await diskFile('burst-1').exists(), isFalse);
        expect(await diskFile('burst-11').exists(), isTrue);
      } finally {
        if (!writeGate.isCompleted) writeGate.complete();
        for (final source in sources) {
          if (!source.isCompleted) source.complete(Uint8List(1));
        }
        await Future.wait(reads);
        await cache.flush();
      }
    },
  );

  test(
    'ending a session immediately drops queued writes and invalidates the active write',
    () async {
      cache.dispose();
      final gate = Completer<void>();
      final started = Completer<void>();
      final observed = _ObservedDirectory(directory)
        ..onCreate = () async {
          if (!started.isCompleted) started.complete();
          await gate.future;
        };
      cache = ReaderPageCache(
        directory: observed,
        memoryBytes: 0,
        diskBytes: 100,
      );
      final sources = [Completer<Uint8List>(), Completer<Uint8List>()];
      final allStarted = Completer<void>();
      var sourceCount = 0;
      final reads = [
        for (var page = 0; page < sources.length; page++)
          cache.read(
            'old-$page',
            load: () {
              if (++sourceCount == sources.length) allStarted.complete();
              return sources[page].future;
            },
          ),
      ];
      await allStarted.future;
      try {
        sources[0].complete(Uint8List(3));
        await started.future;
        sources[1].complete(Uint8List(3));
        await Future.wait(reads);
        expect(cache.pendingWriteCount, 2);
        cache.releaseSession();
        expect(cache.pendingWriteCount, 1);
        expect(cache.pendingWriteBytes, 3);
        gate.complete();
        await cache.flush();
        expect(cache.pendingWriteCount, 0);
        expect(await directory.list().length, 0);
      } finally {
        if (!gate.isCompleted) gate.complete();
        for (final source in sources) {
          if (!source.isCompleted) source.complete(Uint8List(1));
        }
        await Future.wait(reads);
        await cache.flush();
      }
    },
  );

  test(
    'large pages remain readable without retaining a large background write',
    () async {
      cache.dispose();
      cache = ReaderPageCache(
        directory: directory,
        memoryBytes: 0,
        diskBytes: 32 * 1024 * 1024,
      );
      final bytes = Uint8List(9 * 1024 * 1024);
      bytes.first = 42;
      expect(await cache.read('large', load: () async => bytes), same(bytes));
      await cache.flush();
      expect(cache.pendingWriteBytes, 0);
      expect(await diskFile('large').exists(), isFalse);

      // An existing page may have been written by an earlier cache version.
      final header = Uint8List(8);
      ByteData.sublistView(header).setUint64(0, bytes.length);
      final sink = diskFile('large').openWrite();
      sink.add(header);
      sink.add(bytes);
      await sink.close();
      final restored = await cache.read(
        'large',
        load: () async {
          fail(
            'a readable large disk page must not be rejected by the write budget',
          );
        },
      );
      expect(restored.length, bytes.length);
      expect(restored.first, 42);
    },
  );

  test(
    'external deletion and replacement recover disk accounting on read',
    () async {
      await cache.configure(memoryBytes: 0, diskBytes: 22);
      await read('a', 1, persist: true);
      await read('b', 2, persist: true);
      await cache.flush();
      await diskFile('a').delete();
      expect(await read('a', 3, persist: true), [3, 3, 3]);
      await cache.flush();
      await diskFile('b').writeAsBytes([1]);
      expect(await read('b', 4, persist: true), [4, 4, 4]);
      await cache.flush();
      expect(await diskFile('a').length(), 11);
      expect(await diskFile('b').length(), 11);
      await read('c', 5, persist: true);
      await cache.flush();
      expect(await diskFile('a').exists(), isFalse);
      expect(await diskFile('b').exists(), isTrue);
      expect(await diskFile('c').exists(), isTrue);
    },
  );

  test(
    'background write errors leave the source usable and later writes recover',
    () async {
      cache.dispose();
      final observed = _ObservedDirectory(directory)
        ..onCreate = () async => throw StateError('cache unavailable');
      cache = ReaderPageCache(
        directory: observed,
        memoryBytes: 0,
        diskBytes: 100,
      );
      expect(await read('failed', 1, persist: true), [1, 1, 1]);
      await cache.flush();
      expect(cache.pendingWriteCount, 0);
      observed.onCreate = null;
      expect(await read('recovered', 2, persist: true), [2, 2, 2]);
      await cache.flush();
      expect(await diskFile('recovered').exists(), isTrue);
    },
  );

  test(
    'changing budgets shrinks retained memory and disk without touching source data',
    () async {
      await read('a', 1, persist: true);
      await read('b', 2, persist: true);
      await cache.flush();
      await cache.configure(memoryBytes: 3, diskBytes: 11);
      expect(cache.memorySizeBytes, 3);
      final files = await directory
          .list()
          .where((file) => file.path.endsWith('.page'))
          .toList();
      expect(files.length, 1);
      await cache.clear();
      expect(cache.memorySizeBytes, 0);
      expect(await directory.exists(), isFalse);
    },
  );
}

class _ObservedDirectory implements Directory {
  _ObservedDirectory(this.delegate);

  final Directory delegate;
  int listCalls = 0;
  Future<void> Function()? onCreate;

  @override
  String get path => delegate.path;

  @override
  Future<bool> exists() => delegate.exists();

  @override
  Future<Directory> create({bool recursive = false}) async {
    await onCreate?.call();
    return delegate.create(recursive: recursive);
  }

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) {
    listCalls++;
    return delegate.list(recursive: recursive, followLinks: followLinks);
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      delegate.delete(recursive: recursive);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

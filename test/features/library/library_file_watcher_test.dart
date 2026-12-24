import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/data/services/library_file_watcher.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';

void main() {
  const root = LibraryRoot(id: 1, name: 'root', path: '/old');
  test(
    'unwatch and dispose invalidate a pending directory existence check',
    () async {
      for (final dispose in [false, true]) {
        final exists = Completer<bool>();
        var subscriptions = 0;
        final watcher = LibraryFileWatcher(
          directoryExists: (_) => exists.future,
          events: (_) {
            subscriptions++;
            return const Stream<FileSystemEvent>.empty();
          },
        );
        final pending = watcher.watch(root, (_) => fail('stale callback'));
        if (dispose) {
          watcher.dispose();
        } else {
          watcher.unwatch(root.id);
        }
        exists.complete(true);
        await pending;
        expect(subscriptions, 0);
        expect(watcher.watchedIds, isEmpty);
        watcher.dispose();
      }
    },
  );

  test(
    'overlapping watches install only the newest subscription and path',
    () async {
      final first = Completer<bool>();
      final second = Completer<bool>();
      final events = StreamController<FileSystemEvent>();
      final subscribed = <String>[];
      final watcher = LibraryFileWatcher(
        directoryExists: (path) =>
            path == '/old' ? first.future : second.future,
        events: (path) {
          subscribed.add(path);
          return events.stream;
        },
      );
      final oldWatch = watcher.watch(root, (_) {});
      final newWatch = watcher.watch(
        const LibraryRoot(id: 1, name: 'renamed', path: '/new'),
        (_) {},
      );
      second.complete(true);
      await newWatch;
      first.complete(true);
      await oldWatch;
      expect(subscribed, ['/new']);
      expect(watcher.watchedPath(1), '/new');
      watcher.dispose();
      await events.close();
    },
  );

  test(
    'debounce combines events and stop prevents a queued callback',
    () async {
      final events = StreamController<FileSystemEvent>();
      final calls = <int>[];
      final watcher = LibraryFileWatcher(
        debounce: const Duration(milliseconds: 5),
        directoryExists: (_) async => true,
        events: (_) => events.stream,
      );
      await watcher.watch(root, (root) => calls.add(root.id));
      events.add(FileSystemCreateEvent('/old/1.png', false));
      events.add(FileSystemCreateEvent('/old/2.png', false));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, [1]);
      events.add(FileSystemCreateEvent('/old/3.png', false));
      await Future<void>.delayed(Duration.zero);
      watcher.unwatch(root.id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, [1]);
      watcher.dispose();
      await events.close();
    },
  );
}

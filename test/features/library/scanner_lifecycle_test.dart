import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/library/application/models/scan_models.dart';
import 'package:flutter_starter/features/library/application/usecases/scan_library.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/domain/repositories/chapter_repository.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/domain/repositories/library_root_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/platform/platform_providers.dart';

class _Unused
    implements
        FileSystemService,
        ComicRepository,
        ChapterRepository,
        LibraryRootRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected IO');
}

class _ControlledScanner extends LibraryScanner {
  _ControlledScanner()
    : super(
        fileSystem: _Unused(),
        comicRepository: _Unused(),
        chapterRepository: _Unused(),
        libraryRootRepository: _Unused(),
      );
  final calls = <int>[];
  final streams = <StreamController<ScanProgress>>[];
  @override
  Stream<ScanProgress> scan(LibraryRoot root) {
    calls.add(root.id);
    final controller = StreamController<ScanProgress>();
    streams.add(controller);
    return controller.stream;
  }
}

void main() {
  const first = LibraryRoot(id: 1, name: 'first', path: '/first');
  const second = LibraryRoot(id: 2, name: 'second', path: '/second');
  late _ControlledScanner scanner;
  late ProviderContainer container;

  setUp(() {
    scanner = _ControlledScanner();
    container = ProviderContainer(
      overrides: [libraryScannerProvider.overrideWithValue(scanner)],
    );
    container.listen(scanControllerProvider, (_, _) {});
  });
  tearDown(() => container.dispose());

  test(
    'busy scan queues roots, deduplicates pending notifications and waits for completion',
    () async {
      final controller = container.read(scanControllerProvider.notifier);
      final a = controller.scan(first);
      final b = controller.scan(second);
      final c = controller.scan(second);
      expect(scanner.calls, [1]);
      await scanner.streams.first.close();
      await a;
      expect(scanner.calls, [1, 2]);
      await scanner.streams.last.close();
      await Future.wait([b, c]);
      expect(scanner.calls, [1, 2]);
    },
  );

  test(
    'cancel completes callers and clears pending roots without starting them',
    () async {
      final controller = container.read(scanControllerProvider.notifier);
      final a = controller.scan(first);
      final b = controller.scan(second);
      controller.cancel();
      await Future.wait([a, b]);
      expect(scanner.calls, [1]);
      expect(
        container.read(scanControllerProvider).progress!.phase,
        ScanPhase.canceled,
      );
      final again = controller.scan(second);
      expect(scanner.calls, [1, 2]);
      await scanner.streams.last.close();
      await again;
    },
  );

  testWidgets(
    'mobile resume rechecks enabled roots sequentially without filesystem watching',
    (tester) async {
      final mobile = ProviderContainer(
        overrides: [
          platformCapabilitiesProvider.overrideWithValue(
            const MobileCapabilities(),
          ),
          libraryScannerProvider.overrideWithValue(scanner),
          libraryRootsProvider.overrideWith(
            (ref) => Stream.value([
              first,
              second,
              const LibraryRoot(
                id: 3,
                name: 'off',
                path: '/off',
                enabled: false,
              ),
            ]),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: mobile,
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(libraryResumeRescanProvider);
              return const SizedBox();
            },
          ),
        ),
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(scanner.calls, [1]);
      final closeFirst = scanner.streams.first.close();
      await tester.pump();
      await closeFirst;
      await tester.pump();
      expect(scanner.calls, [1, 2]);
      final closeSecond = scanner.streams.last.close();
      await tester.pump();
      await closeSecond;
      expect(scanner.calls, [1, 2]);
      await tester.pumpWidget(const SizedBox());
      mobile.dispose();
    },
  );
}

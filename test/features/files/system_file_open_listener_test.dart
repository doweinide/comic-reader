import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/system_file_open_listener.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/files/domain/contracts/archive_import_service.dart';
import 'package:flutter_starter/features/library/application/usecases/open_comic_file.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/platform/platform_file_bridge.dart';

import '../../helpers/forui_test_app.dart';

class _Incoming extends PlatformFileBridge {
  final changes = StreamController<void>.broadcast();
  final pending = <PlatformOpenFile>[];
  final completed = <String>[];
  @override
  Stream<void> get filesChanged => changes.stream;
  @override
  Future<List<PlatformOpenFile>> takePendingFiles() async => pending.toList();
  @override
  Future<void> complete(String id) async {
    completed.add(id);
    pending.removeWhere((f) => f.id == id);
  }

  @override
  Future<bool> openSourceFolder(String path) async => false;
  @override
  Future<bool> shareFile(String path, {required String mimeType}) async => true;
  @override
  Future<void> dispose() => changes.close();
}

class _Copies implements ArchiveImportService {
  var count = 0;
  @override
  Future<List<String>> pickArchives() async => const [];
  @override
  Future<ImportedArchive> importArchive(
    String path, {
    Uint8List? accessBookmark,
  }) async {
    count++;
    final title = path.split('/').last;
    return ImportedArchive(
      path: '/owned/$title',
      title: title,
      pageCount: 3,
      size: 40,
      modifiedAt: DateTime(2026),
    );
  }
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late GoRouter router;
  late _Incoming incoming;
  late _Copies copies;
  late ComicRepositoryImpl comics;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final local = LibraryLocalDataSource(db);
    comics = ComicRepositoryImpl(local);
    copies = _Copies();
    incoming = _Incoming();
    router = GoRouter(
      initialLocation: '/library',
      routes: [
        GoRoute(
          path: '/library',
          builder: (_, _) => const Scaffold(body: Text('书架')),
        ),
        GoRoute(
          path: '/reader/:id',
          builder: (_, state) =>
              Scaffold(body: Text('阅读 ${state.pathParameters['id']}')),
        ),
      ],
    );
    container = ProviderContainer(
      overrides: [
        goRouterProvider.overrideWithValue(router),
        platformFileBridgeProvider.overrideWithValue(incoming),
        openComicFileProvider.overrideWithValue(
          OpenComicFile(
            imports: copies,
            comics: comics,
            chapters: ChapterRepositoryImpl(local),
          ),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    router.dispose();
    await incoming.dispose();
    await db.close();
  });

  Future<void> tick(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) =>
              withForuiTheme(context, SystemFileOpenListener(child: child!)),
        ),
      ),
    );
    await tick(tester);
  }

  testWidgets('App收到冷启动和热打开后经入库导航，多文件进入书架', (tester) async {
    incoming.pending.add(
      const PlatformOpenFile(id: 'cold', path: '/staged/one.cbz'),
    );
    await show(tester);
    expect(find.text('阅读 1'), findsOneWidget);
    expect(incoming.completed, ['cold']);
    incoming.pending.add(
      const PlatformOpenFile(id: 'hot', path: '/staged/two.zip'),
    );
    incoming.changes.add(null);
    await tick(tester);
    expect(find.text('阅读 2'), findsOneWidget);
    incoming.pending.addAll([
      const PlatformOpenFile(id: 'three', path: '/staged/three.cbz'),
      const PlatformOpenFile(id: 'four', path: '/staged/four.cbz'),
    ]);
    incoming.changes.add(null);
    await tick(tester);
    expect(find.text('书架'), findsOneWidget);
    expect((await comics.getComics()).dataOrNull!.length, 4);
    expect(copies.count, 4);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('私有原来源被暂存后仍拒绝自动打开并显示解锁入口提示', (tester) async {
    await comics.saveComic(
      const Comic(
        id: 0,
        title: '隐私',
        sortKey: '隐私',
        sourcePath: '/secret',
        isPrivate: true,
      ),
    );
    incoming.pending.add(
      const PlatformOpenFile(
        id: 'private',
        path: '/staged/secret.cbz',
        originalPath: '/secret/book.cbz',
      ),
    );
    await show(tester);
    expect(find.text('书架'), findsOneWidget);
    expect(find.text('此文件属于隐私书库，请从隐私文件夹解锁后阅读'), findsOneWidget);
    expect(copies.count, 0);
    expect(incoming.completed, ['private']);
    expect((await comics.getComics()).dataOrNull!.single.isPrivate, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}

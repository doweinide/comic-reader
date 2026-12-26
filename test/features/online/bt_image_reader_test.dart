import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/online/data/bt_catalog.dart';
import 'package:flutter_starter/features/online/data/bt_image_reader.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/qbittorrent.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';

final _image = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAGCAYAAADkOT91AAAAEklEQVR4nGNwq9j3Hxkz0EIAAL/XO4m+2IySAAAAAElFTkSuQmCC',
);

class _Images extends QBittorrent {
  _Images(OnlineDatabase db) : super('https://example.org/qb/', db);
  @override
  bool direct = true;
  bool ready = false, selected = true, owned = true, truncated = false;
  String name = '目录/10.png';
  String state = 'downloading';
  final requests = <int>[];
  CancelToken? last;
  BtTask get task => BtTask.parse({
    'name': '连载',
    'hash': 'a' * 40,
    'state': state,
    'progress': ready ? 1 : 0.6,
  });
  @override
  Future<void> connect(String username, String password) async {}
  @override
  Future<List<BtTask>> tasks() async => [task];
  @override
  Future<BtTask> current(BtTask previous) async {
    if (!owned) throw const ServerException(message: '其他任务');
    return task;
  }

  @override
  Future<BtCatalog> files(BtTask task) async => BtCatalog.live(task, [
    {
      'index': 0,
      'name': name,
      'size': _image.length,
      'priority': selected ? 1 : 0,
      'progress': ready ? 1 : .2,
    },
    {
      'index': 1,
      'name': '目录/2.png',
      'size': _image.length,
      'priority': 1,
      'progress': 1,
    },
    {'index': 2, 'name': '卷.zip', 'size': 300, 'priority': 1, 'progress': .2},
  ]);
  @override
  Future<Stream<Uint8List>> download(
    BtTask task,
    BtFile file,
    CancelToken token,
  ) async {
    last = token;
    requests.add(file.index);
    return Stream.value(truncated ? _image.sublist(1) : _image);
  }
}

void main() {
  test('只取已完成的单页，保持自然页序，任务变化、越界、截断与退出不返回内容', () async {
    final library = OnlineLibrary(OnlineDatabase.inMemory());
    final client = _Images(library.database);
    addTearDown(library.database.close);
    addTearDown(client.close);
    final volume = (await client.files(
      client.task,
    )).volumes.singleWhere((v) => v.images);
    final reader = await BtImageReader.open(
      client,
      client.task,
      volume,
      library,
    );
    final path = reader.path;
    final chapter = (await library.database.chapterDao.getByComic(
      reader.comicId,
    )).single;
    await library.saveProgress(
      ReadingProgress(comicId: reader.comicId, chapterId: chapter.id, page: 1),
    );
    expect(await library.history().first, isEmpty);
    expect(
      await library.database.select(library.database.syncEvents).get(),
      isEmpty,
    );
    final entries = await reader.getPages(path);
    expect(entries.map((e) => e.name), ['2.png', '10.png']);
    expect(entries.any((e) => e.versioned), isFalse);
    expect(await reader.readPage(path, 0), _image);
    await expectLater(reader.readPage(path, 1), throwsA(isA<PagePending>()));
    expect(await reader.pagesToRefresh(), isEmpty);
    expect(client.requests, [1]);
    client.owned = false;
    expect(await reader.pagesToRefresh(), isEmpty);
    expect(await reader.pagesToRefresh(), isEmpty);
    expect(await reader.pagesToRefresh(), [1]);
    expect(reader.waiting, isFalse);
    await expectLater(
      reader.readPage(path, 1),
      throwsA(isA<ServerException>()),
    );
    expect(client.requests, [1]);
    client.owned = true;
    await expectLater(reader.readPage(path, 1), throwsA(isA<PagePending>()));
    client.ready = true;
    expect(await reader.pagesToRefresh(), [1]);
    expect(reader.waiting, isFalse);
    expect(await reader.readPage(path, 1), _image);
    expect(client.requests, [1, 0]);
    await expectLater(
      reader.readPage('other', 1),
      throwsA(isA<ServerException>()),
    );
    await expectLater(reader.readPage(path, 2), throwsRangeError);
    for (final update in <void Function()>[
      () {
        client.selected = false;
      },
      () {
        client.selected = true;
        client.name = '目录/11.png';
      },
      () {
        client.name = '目录/10.png';
        client.state = 'checkingDL';
      },
      () {
        client.state = 'downloading';
        client.owned = false;
      },
    ]) {
      update();
      await expectLater(
        reader.readPage(path, 1),
        throwsA(isA<ServerException>()),
      );
    }
    expect(client.requests, [1, 0]);
    client.owned = true;
    client.truncated = true;
    await expectLater(
      reader.readPage(path, 1),
      throwsA(isA<ServerException>()),
    );
    await reader.dispose();
    expect(client.last!.isCancelled, isTrue);
    await expectLater(
      reader.readPage(path, 0),
      throwsA(isA<ServerException>()),
    );
    final archive = (await client.files(
      client.task,
    )).volumes.singleWhere((v) => !v.images);
    await expectLater(
      BtImageReader.open(client, client.task, archive, library),
      throwsA(isA<ServerException>()),
    );
    client.direct = false;
    await expectLater(
      BtImageReader.open(client, client.task, volume, library),
      throwsA(isA<ServerException>()),
    );
  });

  testWidgets('BT 任务打开原阅读器，等待页完成自动载入，返回后可续读且未导入书架', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => null,
    );
    tester.view.devicePixelRatio = 1;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final library = OnlineLibrary(OnlineDatabase.inMemory());
    final client = _Images(library.database);
    final local = AppDatabase.forTesting(NativeDatabase.memory());
    await ReaderConfigLocalDataSource(
      local,
    ).save(const ReaderConfig(mode: ReaderMode.single));
    final dir = Directory.systemTemp.createTempSync('bt-reader-');
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        appDatabaseProvider.overrideWithValue(local),
        onlineLibraryProvider.overrideWithValue(library),
        managedStorageBaseDirProvider.overrideWithValue(dir),
        btClientProvider.overrideWithValue((_) => client),
      ],
    );
    final router = container.read(goRouterProvider)..go(AppRoutes.onlineBt);
    Future<void> pump() async {
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await pump();
    }

    ProviderContainer scope() => ProviderScope.containerOf(
      tester.element(find.byType(ReaderPage)),
      listen: false,
    );
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: withForuiTheme,
          ),
        ),
      );
      await pump();
      await tester.enterText(
        find.byType(EditableText).first,
        client.base.toString(),
      );
      await tap('连接下载器');
      await tap('连载');
      await tap('边下边读');
      expect(scope().read(readerControllerProvider).pages, hasLength(2));
      scope().read(readerControllerProvider.notifier).setPage(1);
      await pump();
      expect(find.textContaining('等待下载'), findsOneWidget);
      expect(client.requests, isNot(contains(0)));
      client.ready = true;
      await tester.pump(const Duration(seconds: 4));
      await pump();
      expect(client.requests, contains(0));
      expect(find.textContaining('等待下载'), findsNothing);
      router.pop();
      await pump();
      expect(client.last!.isCancelled, isTrue);
      await tap('直接阅读');
      expect(scope().read(readerControllerProvider).pageIndex, 1);
      router.pop();
      await pump();
      expect(await local.comicDao.getAll(), isEmpty);
      expect(
        (await library.database
                .select(library.database.readingProgresses)
                .get())
            .single
            .page,
        1,
      );
    } finally {
      await unmountImagePreviews(tester);
      container.dispose();
      await pump();
      await library.database.close();
      await local.close();
      dir.deleteSync(recursive: true);
    }
  });
}

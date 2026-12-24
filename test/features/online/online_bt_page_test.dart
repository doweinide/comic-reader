import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/online/data/bt_catalog.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/qbittorrent.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';

import '../../helpers/forui_test_app.dart';

const _id = '1234567890123456789012345678901234567890';

class _Client extends QBittorrent {
  _Client(super.address, super.db);
  final selected = <int>{};
  int previews = 0;
  bool loggedIn = false, stopped = false, ready = false, closed = false;
  @override
  String get version => '2.16.0';
  @override
  bool get direct => true;
  @override
  Future<void> connect(String username, String password) async {
    loggedIn = true;
  }

  @override
  Future<BtCatalog> magnet(String input, CancelToken token) async {
    previews++;
    if (previews == 1) await token.whenCancel;
    return BtCatalog.metadata({
      'hash': _id,
      'info': {
        'name': '新漫画',
        'files': [
          {'path': '卷10.zip', 'length': 4096},
          {'path': '卷2.zip', 'length': 1024},
          {'path': '文档.txt', 'length': 33},
        ],
      },
    });
  }

  @override
  Future<void> add(BtCatalog catalog, Set<int> selection) async {
    selected.addAll(selection);
  }

  @override
  Future<List<BtTask>> tasks() async => [
    if (selected.isNotEmpty)
      BtTask.parse({
        'hash': _id,
        'name': '新漫画',
        'state': stopped ? 'stoppedDL' : 'downloading',
        'progress': ready ? 1 : 0.5,
      }),
  ];
  @override
  Future<BtCatalog> files(BtTask task) async => BtCatalog.live(task, [
    {'index': 0, 'name': '卷10.zip', 'size': 4096, 'progress': 0, 'priority': 0},
    {
      'index': 1,
      'name': '卷2.zip',
      'size': 1024,
      'progress': task.progress,
      'priority': 1,
    },
  ]);
  @override
  Future<void> setStopped(BtTask task, bool stop) async {
    stopped = stop;
  }

  @override
  void close() {
    closed = true;
    super.close();
  }
}

void main() {
  testWidgets('窄屏 BT 入口，明文确认、取消解析、按卷选择、暂停与完成后才可导入', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.reset);
    final db = OnlineDatabase.inMemory();
    _Client? client;
    final container = ProviderContainer(
      overrides: [
        onlineLibraryProvider.overrideWithValue(OnlineLibrary(db)),
        managedStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
        btClientProvider.overrideWithValue(
          (address) => client = _Client(address, db),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final router = container.read(goRouterProvider)..go(AppRoutes.online);
    Future<void> pump() async {
      for (var i = 0; i < 9; i++) {
        await tester.pump(const Duration(milliseconds: 70));
      }
    }

    Future<void> tap(String label) async {
      final finder = find.text(label);
      expect(finder, findsOneWidget);
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await pump();
    }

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
    await tap('BT');
    final fields = find.byType(EditableText);
    expect(fields, findsNWidgets(3));
    expect(tester.widget<EditableText>(fields.last).obscureText, isTrue);
    await tester.enterText(fields.first, 'http://127.0.0.1:8080');
    await tester.enterText(fields.at(1), 'reader');
    await tester.enterText(fields.last, 'password');
    await pump();
    expect(client, isNull);
    await tap('连接下载器');
    expect(client!.loggedIn, isFalse);
    await tap('继续连接');
    expect(client!.loggedIn, isTrue);
    await tester.enterText(fields, 'magnet:?xt=urn:btih:$_id');
    await pump();
    expect(client!.previews, 0);
    await tap('解析磁力链接');
    await tap('取消');
    expect(find.text('选择下载卷'), findsNothing);
    await tap('解析磁力链接');
    expect(client!.selected, isEmpty);
    expect(find.text('文档.txt'), findsNothing);
    await tap('卷2.zip');
    await tap('下载所选 1 卷 · 1 KB');
    expect(client!.selected, {1});
    expect(find.text('卷10.zip'), findsNothing);
    expect(find.text('导入并阅读'), findsNothing);
    await tap('补选卷');
    expect(find.text('卷2.zip'), findsNothing);
    expect(find.text('卷10.zip'), findsOneWidget);
    await tap('取消选卷');
    await tap('暂停');
    expect(client!.stopped, true);
    await tap('恢复');
    expect(client!.stopped, false);
    client!.ready = true;
    await tap('刷新');
    await tap('导入并阅读');
    expect(find.textContaining('公开书架'), findsOneWidget);
    await tap('取消');
    await tap('断开连接');
    expect(client!.closed, isTrue);
    expect(tester.widget<EditableText>(fields.last).controller.text, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

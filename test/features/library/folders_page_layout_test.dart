import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/domain/directory_move.dart';
import 'package:flutter_starter/features/library/data/services/local_source_removal.dart';
import 'package:flutter_starter/features/library/presentation/providers/local_source_removal_provider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/library_root.dart';
import 'package:flutter_starter/features/library/presentation/pages/folders_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  const longPath =
      '/Users/reader/Library/Application Support/a-very-long-application-id/sync_incoming';
  const publicRoots = [
    LibraryRoot(id: 11, name: '同步漫画', path: longPath),
    LibraryRoot(
      id: 22,
      name: '一个保留真实名称的较长授权根目录',
      path: '/Volumes/Comics/Archive',
      enabled: false,
    ),
    LibraryRoot(
      id: 33,
      name: LibraryDirectoryNames.privacyRootName,
      path: '/managed/private-hidden-path',
    ),
  ];
  late LocalStorage storage;
  late GoRouter router;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
  });

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    router.dispose();
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    double width = 1440,
    double scale = 1,
    bool embedded = true,
    List<LibraryRoot> roots = publicRoots,
    Stream<List<LibraryRoot>> Function()? rootStream,
    bool settle = true,
    _TestRootRemoval? removal,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => embedded
              ? const Scaffold(
                  body: AppPageBody(child: FoldersPage(embedded: true)),
                )
              : const FoldersPage(),
        ),
        GoRoute(
          path: AppRoutes.files,
          builder: (_, _) => const Scaffold(body: Text('目录管理已打开')),
        ),
        GoRoute(
          path: AppRoutes.directoryContent,
          name: AppRoutes.directoryContentName,
          builder: (_, state) =>
              Scaffold(body: Text('实际根目录 ${state.pathParameters['rootId']}')),
        ),
        GoRoute(
          path: AppRoutes.privacyFolder,
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (_, ref, _) =>
                  Text('隐私已解锁：${ref.watch(privacyFolderUnlockedProvider)}'),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          localSourceRemovalProvider.overrideWithValue(
            removal ?? _TestRootRemoval(() {}),
          ),
          libraryRootsProvider.overrideWith(
            (_) => rootStream?.call() ?? Stream.value(roots),
          ),
          publicComicCountsByRootProvider.overrideWith(
            (_) => Stream.value({11: 1, 99: 1}),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  testWidgets('目录行在窄屏、全屏与放大文字下共享边距，长路径无溢出', (tester) async {
    addTearDown(tester.view.reset);
    for (final width in [320.0, 390.0, 800.0, 1440.0, 2560.0]) {
      for (final scale in [1.0, 2.0]) {
        try {
          await pumpPage(tester, width: width, scale: scale);
          final rows = [
            for (final key in [
              'folder-root-11',
              'folder-root-22',
              'folder-privacy',
            ])
              tester.getRect(find.byKey(ValueKey(key))),
          ];
          for (var i = 1; i < rows.length; i++) {
            expect(rows[i].left, rows.first.left);
            expect(rows[i].right, rows.first.right);
            expect(rows[i].top, greaterThanOrEqualTo(rows[i - 1].bottom));
          }
          expect(rows.first.width, greaterThan(width * .80));
          if (scale == 1 && width >= 800) {
            expect(rows.first.height, inInclusiveRange(44, 80));
          }
          expect(find.text('按文件夹浏览'), findsNothing);
          expect(find.text('查看已授权目录中的漫画'), findsNothing);
          expect(
            find.text('管理目录'),
            width <= appCompactNavigationWidth ? findsOneWidget : findsNothing,
          );
          expect(tester.takeException(), isNull, reason: '$width / $scale');
        } finally {
          await unmount(tester);
        }
      }
    }
  });

  testWidgets('展示目录公开计数，隐私根与路径不外露，保留完整路径提示', (tester) async {
    addTearDown(tester.view.reset);
    try {
      await pumpPage(tester);
      expect(find.text('1 本漫画'), findsOneWidget);
      expect(find.text('2 本漫画'), findsNothing);
      expect(find.text('已停用'), findsOneWidget);
      expect(find.byKey(const ValueKey('folder-root-33')), findsNothing);
      expect(find.text('/managed/private-hidden-path'), findsNothing);
      expect(find.text('隐藏漫画'), findsNothing);
      expect(findForuiTooltip(tester, longPath), findsOneWidget);
      expect(
        find.text('…/a-very-long-application-id/sync_incoming'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('folder-root-11')));
      await tester.pumpAndSettle();
      expect(find.text('实际根目录 11'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('手机文件夹沿用我的分组，大字下目录与管理入口可滚动访问', (tester) async {
    addTearDown(tester.view.reset);
    try {
      await pumpPage(tester, width: 320, scale: 2, embedded: false);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('文件夹')),
        findsOneWidget,
      );
      expect(find.text('来源目录'), findsOneWidget);
      expect(find.text('1 本漫画'), findsOneWidget);
      expect(find.text('已停用'), findsOneWidget);
      await tester.ensureVisible(find.text('隐私文件夹'));
      await tester.pumpAndSettle();
      expect(find.text('管理'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('管理目录'));
      await tester.pumpAndSettle();
      expect(find.text('目录管理已打开'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('宽屏独立页面仅在主标题栏提供管理入口并打开真实管理路由', (tester) async {
    addTearDown(tester.view.reset);
    try {
      await pumpPage(tester, embedded: false);
      expect(find.text('管理目录'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppPageHeader),
          matching: find.text('管理目录'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('管理目录'));
      await tester.pumpAndSettle();
      expect(find.text('目录管理已打开'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('长按来源文件夹原地打开菜单，删除整目录需确认，取消可重试', (tester) async {
    addTearDown(tester.view.reset);
    final stream = StreamController<List<LibraryRoot>>.broadcast();
    final target = publicRoots[1];
    final removal = _TestRootRemoval(() => stream.add([]));
    try {
      await pumpPage(
        tester,
        width: 390,
        rootStream: () => stream.stream,
        removal: removal,
        settle: false,
      );
      stream.add([target]);
      await tester.pumpAndSettle();
      Future<void> open() async {
        final row = find.byKey(ValueKey('folder-root-${target.id}'));
        final hold = await tester.startGesture(tester.getCenter(row));
        await tester.pump(const Duration(milliseconds: 1499));
        expect(find.text('删除本地文件夹'), findsNothing);
        await tester.pump(const Duration(milliseconds: 1));
        await hold.up();
        await tester.pumpAndSettle();
        await tester.tap(find.text('删除本地文件夹'));
        await tester.pumpAndSettle();
        expect(find.byType(UiDialog), findsOneWidget);
        expect(find.textContaining('包括非漫画文件'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(UiDialog),
            matching: find.textContaining(target.path),
          ),
          findsOneWidget,
        );
        expect(removal.deleted, isEmpty);
      }

      await open();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text(target.name), findsOneWidget);

      await open();
      await tester.tap(find.text('永久删除'));
      await tester.pumpAndSettle();
      expect(removal.deleted, [target.path]);
      expect(find.text('暂无授权目录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
      await stream.close();
    }
  });

  testWidgets('隐私行保留密码验证，正确密码进入且返回重新锁定', (tester) async {
    addTearDown(tester.view.reset);
    await PrivacyPasswordStore(storage).setPassword('correct-password');
    try {
      await pumpPage(tester);
      await tester.tap(find.byKey(const ValueKey('folder-privacy')));
      await tester.pumpAndSettle();
      expect(find.text('输入密码以查看隐私文件夹内容。'), findsOneWidget);
      expect(find.text('隐私已解锁：true'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'correct-password');
      await tester.tap(find.text('验证'));
      await tester.pumpAndSettle();
      expect(find.text('隐私已解锁：true'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(FoldersPage)),
      );
      expect(container.read(privacyFolderUnlockedProvider), isFalse);
      expect(find.text('1 本漫画'), findsOneWidget);
    } finally {
      await unmount(tester);
    }
  });

  testWidgets('加载、错误重试及空目录状态保留隐私入口', (tester) async {
    addTearDown(tester.view.reset);
    final loading = StreamController<List<LibraryRoot>>();
    try {
      await pumpPage(tester, rootStream: () => loading.stream, settle: false);
      expect(find.byKey(const ValueKey('folder-privacy')), findsOneWidget);
      expect(find.text('同步漫画'), findsNothing);
    } finally {
      await unmount(tester);
      await loading.close();
    }
    var attempts = 0;
    try {
      await pumpPage(
        tester,
        rootStream: () => ++attempts == 1
            ? Stream.error(StateError('test failure'))
            : Stream.value(const []),
      );
      expect(find.textContaining('读取目录失败'), findsOneWidget);
      expect(find.byKey(const ValueKey('folder-privacy')), findsOneWidget);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('暂无授权目录'), findsOneWidget);
      expect(find.byKey(const ValueKey('folder-privacy')), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await unmount(tester);
    }
  });
}

class _TestRootRemoval extends Fake implements LocalSourceRemoval {
  _TestRootRemoval(this.onDeleted);
  final VoidCallback onDeleted;
  final deleted = <String>[];

  @override
  bool canDeleteRoot(LibraryRoot root) => true;

  @override
  Future<void> deleteRoot(LibraryRoot root) async {
    deleted.add(root.path);
    onDeleted();
  }
}

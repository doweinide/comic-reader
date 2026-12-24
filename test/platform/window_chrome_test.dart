import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_chrome.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_top_bar.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/platform/window_chrome.dart';
import 'package:flutter_starter/shared/widgets/app_brand.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';

class _ReaderController extends ReaderController {
  @override
  ReaderSession build() => const ReaderSession(menuVisible: true);

  @override
  Future<void> open(
    int comicId, {
    int? initialChapterId,
    int? initialPage,
    Bookmark? initialBookmark,
  }) async {}

  @override
  Future<void> onExit() async {}
}

void main() {
  Future<ProviderContainer> pumpApp(
    WidgetTester tester, {
    required bool unified,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [
        unifiedMacTitleBarProvider.overrideWithValue(unified),
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        libraryAutoRescanProvider.overrideWithValue(false),
        automaticBackupAutoStartProvider.overrideWith((ref) async {}),
        syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
        syncServiceAutoStartProvider.overrideWith((ref) async => false),
        readerControllerProvider.overrideWith(_ReaderController.new),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      container.dispose();
      await db.close();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const App()),
    );
    await tester.pumpAndSettle();
    return container;
  }

  for (final unified in [false, true]) {
    testWidgets('mac 顶栏整合 $unified：桌面页头与侧栏共用顶部留白', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.reset);
      final container = await pumpApp(tester, unified: unified);
      final actions = tester.widget<AppPageActions>(
        find.byType(AppPageActions),
      );

      for (final width in [1440.0, 840.0, 651.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        expect(
          tester.widget<AppPageActions>(find.byType(AppPageActions)),
          same(actions),
        );
        final header = find.byKey(const ValueKey('desktop-toolbar'));
        final brand = find.byType(AppBrandMark);
        final sidebar = find.byKey(const ValueKey('desktop-sidebar'));
        final sidebarRect = tester.getRect(sidebar);
        final compact = width <= 1050;
        expect(sidebarRect.left, 0);
        expect(sidebarRect.width, compact ? (unified ? 92 : 68) : 214);
        expect(
          tester.getTopLeft(header).dx,
          greaterThanOrEqualTo(sidebarRect.right),
        );
        if (unified && compact) {
          // 原生按钮默认右缘为 69dp，侧栏右缘应留出至少 16dp。
          expect(sidebarRect.right - 69, greaterThanOrEqualTo(16));
        }
        final top = unified ? unifiedMacTitleBarInset : 24.0;
        expect(sidebarRect.top, 0);
        final rail = find.byKey(const ValueKey('sidebar-canvas'));
        final body = find.byKey(const ValueKey('shell-canvas'));
        List<Color> stops(Finder finder) =>
            ((tester.widget<DecoratedBox>(finder).decoration as BoxDecoration)
                        .gradient!
                    as LinearGradient)
                .colors;
        for (final i in [0, 1]) {
          expect(
            stops(rail)[i].computeLuminance(),
            lessThan(stops(body)[i].computeLuminance()),
          );
        }
        Color titleStripColor(Finder finder) => tester
            .widget<ColoredBox>(
              find
                  .ancestor(of: finder, matching: find.byType(ColoredBox))
                  .first,
            )
            .color;
        expect(titleStripColor(rail), stops(rail).first);
        expect(titleStripColor(body), stops(body).first);
        expect(tester.getTopLeft(header).dy, top);
        expect(tester.getSize(header).height, inInclusiveRange(56, 68));
        expect(tester.getTopLeft(brand).dy, greaterThanOrEqualTo(top + 8));
        expect(
          find.descendant(of: header, matching: find.byType(DragToMoveArea)),
          unified ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      final canvas = find.byKey(const ValueKey('shell-canvas'));
      final bounds = tester.getRect(canvas);
      final gradient = tester.widget<DecoratedBox>(canvas).decoration;
      for (final route in [
        AppRoutes.collections,
        AppRoutes.favorites,
        AppRoutes.pageSearch,
        AppRoutes.settings,
        AppRoutes.files,
      ]) {
        container.read(goRouterProvider).go(route);
        await tester.pumpAndSettle();
        final surface = find.byType(ShellPageSurface).last;
        expect(
          tester.getTopLeft(surface).dy,
          tester
              .getBottomLeft(find.byKey(const ValueKey('desktop-toolbar')))
              .dy,
        );
        expect(tester.getRect(canvas), bounds);
        expect(tester.widget<DecoratedBox>(canvas).decoration, gradient);
        expect(tester.takeException(), isNull, reason: route);
      }
    });
  }

  testWidgets('mac 窄窗和独立 Reader 使用根安全区，阅读画布保持完整窗口', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final container = await pumpApp(tester, unified: true);
    final header = find.byKey(const ValueKey('shelf-section-bar'));
    expect(tester.getTopLeft(header).dy, unifiedMacTitleBarInset);
    expect(tester.getSize(header).height, 52);

    for (final width in [390.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 844);
      container.read(goRouterProvider).go(AppRoutes.readerPath(1));
      await tester.pumpAndSettle();
      final reader = find.byType(ReaderPage);
      final topBar = find.byType(ReaderTopBar);
      final strip = find.byKey(const ValueKey('reader-top-strip'));
      expect(reader, findsOneWidget);
      expect(MediaQuery.paddingOf(tester.element(topBar)).top, 32);
      expect(MediaQuery.viewPaddingOf(tester.element(topBar)).top, 32);
      expect(tester.getTopLeft(strip).dy, greaterThanOrEqualTo(32));
      final scaffold = find.descendant(
        of: reader,
        matching: find.byType(Scaffold),
      );
      expect(tester.getRect(scaffold), Rect.fromLTWH(0, 0, width, 844));
      expect(
        find.descendant(of: topBar, matching: find.byType(DragToMoveArea)),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.byType(ReaderContent),
          matching: find.byType(DragToMoveArea),
        ),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.descendant(
            of: topBar,
            matching: find.byType(ReaderControlButton),
          ),
          matching: find.byType(DragToMoveArea),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('页头标题和空白可拖动及双击，leading 和 actions 独立点击', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 700);
    addTearDown(tester.view.reset);
    final calls = <String>[];
    const channel = MethodChannel('window_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      return call.method == 'isMaximized' ? false : null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    var leadingClicks = 0;
    var actionClicks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AppPageActions(
          onSearch: (_) {},
          onToggleTheme: () {},
          windowDragBuilder: buildWindowDragArea,
          child: Scaffold(
            body: AppPageHeader(
              title: '文件夹',
              showSearch: false,
              showTheme: false,
              leading: IconButton(
                key: const ValueKey('header-leading'),
                onPressed: () => leadingClicks++,
                icon: const Icon(Icons.arrow_back),
              ),
              actions: [
                TextButton(
                  key: const ValueKey('header-action'),
                  onPressed: () => actionClicks++,
                  child: const Text('管理目录'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final leading = find.byKey(const ValueKey('header-leading'));
    final action = find.byKey(const ValueKey('header-action'));
    for (final control in [leading, action]) {
      expect(
        find.ancestor(of: control, matching: find.byType(DragToMoveArea)),
        findsNothing,
      );
      await tester.tap(control);
    }
    await tester.pumpAndSettle();
    expect(leadingClicks, 1);
    expect(actionClicks, 1);
    expect(calls, isEmpty);

    final dragRect = tester.getRect(find.byType(DragToMoveArea));
    final blank = Offset(dragRect.right - 20, dragRect.center.dy);
    await tester.dragFrom(
      blank,
      const Offset(35, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(calls, ['startDragging']);
    calls.clear();
    await tester.tapAt(blank);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(blank);
    await tester.pumpAndSettle();
    expect(calls, ['isMaximized', 'maximize']);
    expect(tester.takeException(), isNull);
  });
}

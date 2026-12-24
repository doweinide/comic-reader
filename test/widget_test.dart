import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/shells/app_shell.dart';
import 'package:flutter_starter/app/shells/desktop_shell.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:flutter_starter/app/theme/theme_provider.dart';
import 'package:flutter_starter/app/widgets/library_search_content.dart';
import 'package:flutter_starter/core/constants/app_constants.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/files/presentation/pages/files_page.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/pages/bookmark_overview_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/collections_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/desktop_collection_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/history_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/comic_detail_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/folders_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/library_page.dart';
import 'package:flutter_starter/features/library/presentation/pages/page_search_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reading_settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/reader_profile_page.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/sync/presentation/pages/sync_page.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';

import 'package:flutter_starter/platform/platform_file_bridge.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart'
    show FDialog, UiButton;

import 'helpers/forui_test_app.dart';

void main() {
  Future<ProviderScope> buildApp(
    AppDatabase db, {
    PlatformCapabilities? platform,
    String? managedLibraryPath,
    Future<void> Function(String?)? switchManagedLibrary,
    Future<void> Function(String)? renameManagedLibrary,
    PlatformFileBridge? fileBridge,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final sharedPreferences = await SharedPreferences.getInstance();
    final localStorage = LocalStorage(sharedPreferences);

    return ProviderScope(
      overrides: [
        if (platform != null)
          platformCapabilitiesProvider.overrideWithValue(platform),
        if (managedLibraryPath != null)
          managedLibraryPathProvider.overrideWithValue(managedLibraryPath),
        if (switchManagedLibrary != null)
          switchManagedLibraryProvider.overrideWithValue(switchManagedLibrary),
        if (renameManagedLibrary != null)
          renameManagedLibraryProvider.overrideWithValue(renameManagedLibrary),
        if (fileBridge != null)
          platformFileBridgeProvider.overrideWithValue(fileBridge),
        localStorageProvider.overrideWithValue(localStorage),
        // 测试环境无 path_provider，使用内存数据库
        appDatabaseProvider.overrideWithValue(db),
      ],
      child: const App(),
    );
  }

  /// 收尾：卸载 App 并消化 drift 流关闭时的 pending timer
  Future<void> teardownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  }

  testWidgets('鼠标侧键回退与前进跨侧栏和阅读器，保留跳页参数', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 850);
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '侧键测试',
            sortKey: 'side-button',
            sourcePath: '/books/side-button',
          ),
        );
    addTearDown(db.close);
    await tester.pumpWidget(
      await buildApp(db, platform: const DesktopCapabilities()),
    );
    await tester.pumpAndSettle();
    final router = ProviderScope.containerOf(
      tester.element(find.byType(App)),
    ).read(goRouterProvider);
    final detail = AppRoutes.comicDetailPath(comicId);
    final reader = AppRoutes.readerPath(comicId);

    Future<void> settleNavigation() async {
      // The reader can keep its loading animation active while opening files.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
    }

    Future<void> press(int button) async {
      await tester.tapAt(
        const Offset(650, 450),
        kind: PointerDeviceKind.mouse,
        buttons: button,
      );
      await settleNavigation();
    }

    await tester.tap(find.byKey(const ValueKey('desktop-nav-settings')));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, AppRoutes.settings);
    router.go(AppRoutes.favorites);
    await tester.pumpAndSettle();
    await press(kBackMouseButton);
    expect(router.state.uri.path, AppRoutes.settings);
    await tester.sendKeyEvent(
      LogicalKeyboardKey.browserForward,
      physicalKey: PhysicalKeyboardKey.browserForward,
      platform: 'windows',
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, AppRoutes.favorites);

    unawaited(router.push<void>(detail));
    await tester.pumpAndSettle();
    const position = (chapterId: 17, page: 3);
    unawaited(router.push<void>(reader, extra: position));
    await settleNavigation();
    expect(router.state.uri.path, reader);

    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(ReaderPage)),
        builder: (_) => const AlertDialog(title: Text('阅读确认')),
      ),
    );
    await settleNavigation();
    await press(kBackMouseButton);
    expect(find.text('阅读确认'), findsNothing);
    expect(router.state.uri.path, reader);

    for (var i = 0; i < 2; i++) {
      await press(kBackMouseButton);
      expect(router.state.uri.path, detail);
      await press(kBackMouseButton);
      expect(router.state.uri.path, AppRoutes.favorites);
      await press(kForwardMouseButton);
      expect(router.state.uri.path, detail);
      await press(kForwardMouseButton);
      expect(router.state.uri.path, reader);
      expect(router.state.extra, position);
    }
    expect(tester.takeException(), isNull);
    await teardownApp(tester);
  });

  testWidgets('产生新导航会清除前进记录，已归档漫画不能从历史打开', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 850);
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '归档测试',
            sortKey: 'archived',
            sourcePath: '/books/archived',
          ),
        );
    await tester.pumpWidget(
      await buildApp(db, platform: const DesktopCapabilities()),
    );
    await tester.pumpAndSettle();
    final router = ProviderScope.containerOf(
      tester.element(find.byType(App)),
    ).read(goRouterProvider);

    Future<void> pressBrowserKey(bool forward) async {
      await tester.sendKeyEvent(
        forward
            ? LogicalKeyboardKey.browserForward
            : LogicalKeyboardKey.browserBack,
        physicalKey: forward
            ? PhysicalKeyboardKey.browserForward
            : PhysicalKeyboardKey.browserBack,
        platform: 'windows',
      );
      await tester.pumpAndSettle();
    }

    router.go(AppRoutes.settings);
    await tester.pumpAndSettle();
    await pressBrowserKey(false);
    expect(router.state.uri.path, AppRoutes.library);
    final detail = AppRoutes.comicDetailPath(comicId);
    unawaited(router.push<void>(detail));
    await tester.pumpAndSettle();
    await pressBrowserKey(true);
    expect(router.state.uri.path, detail);
    await pressBrowserKey(false);
    await (db.update(db.comics)..where((row) => row.id.equals(comicId))).write(
      const ComicsCompanion(isPrivate: Value(true)),
    );
    await pressBrowserKey(true);
    expect(router.state.uri.path, AppRoutes.library);
    await teardownApp(tester);
  });

  testWidgets('手机我的分组可滚动，设备与同步共用入口，各项均可返回', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      await tester.pumpWidget(await buildApp(db));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mobile-nav-profile')));
      await tester.pumpAndSettle();
      final profile = find.byType(ReaderProfilePage);
      final title = find.descendant(of: profile, matching: find.text('我的'));
      final tabs = find.byKey(const ValueKey('mobile-tabs'));
      final headerBounds = tester.getRect(title);
      final tabsBounds = tester.getRect(tabs);
      expect(headerBounds.center.dx, closeTo(160, .01));
      final router = GoRouter.of(tester.element(profile));
      expect(
        find.descendant(of: profile, matching: find.text('我的设备')),
        findsNothing,
      );
      for (final (label, path) in [
        ('最近浏览', AppRoutes.librarySection('history')),
        ('我的收藏', AppRoutes.favorites),
        ('创建的收藏夹', AppRoutes.collections),
        ('文件夹', AppRoutes.folders),
        ('同步中心', AppRoutes.sync),
        ('设置', AppRoutes.settings),
      ]) {
        final row = find.descendant(of: profile, matching: find.text(label));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        expect(tester.getRect(title), headerBounds);
        expect(tester.getRect(tabs), tabsBounds);
        await tester.tap(row);
        await tester.pumpAndSettle();
        final match =
            router.routerDelegate.currentConfiguration.last
                as ImperativeRouteMatch;
        expect(match.matches.uri.toString(), path);
        if (path == AppRoutes.sync) {
          expect(await tester.binding.handlePopRoute(), isTrue);
        } else {
          router.pop();
        }
        await tester.pumpAndSettle();
        expect(profile, findsOneWidget);
      }
      await tester.tap(
        find.descendant(of: profile, matching: find.byType(IconButton)).first,
      );
      await tester.pumpAndSettle();
      expect(find.byType(LibraryPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      router.go(AppRoutes.devices);
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.sync);
      expect(find.byType(SyncPage), findsOneWidget);
      expect(router.canPop(), isFalse);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(profile, findsOneWidget);
    } finally {
      await teardownApp(tester);
      await db.close();
    }
  });

  testWidgets('移动设备横屏及平板从设置或旧设备链接进入同一个同步中心', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      for (final size in [const Size(844, 390), const Size(1180, 820)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          await buildApp(db, platform: const MobileCapabilities()),
        );
        await tester.pumpAndSettle();
        final router = GoRouter.of(
          tester.element(find.byType(LibraryPage).first),
        );
        for (final (route, type) in [
          (AppRoutes.profile, ReaderProfilePage),
          (AppRoutes.settings, SettingsPage),
        ]) {
          router.go(route);
          await tester.pumpAndSettle();
          final page = find.byType(type);
          expect(
            find.descendant(of: page, matching: find.text('我的设备')),
            findsNothing,
          );
          final entry = find.descendant(of: page, matching: find.text('同步中心'));
          await tester.scrollUntilVisible(
            entry,
            100,
            scrollable: find
                .descendant(of: page, matching: find.byType(Scrollable))
                .first,
          );
          await Scrollable.ensureVisible(tester.element(entry), alignment: .5);
          await tester.pumpAndSettle();
          await tester.tap(entry.hitTestable());
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('sync-mobile-options')),
            findsOneWidget,
          );
          expect(await tester.binding.handlePopRoute(), isTrue);
          await tester.pumpAndSettle();
          expect(page, findsOneWidget);
        }
        router.go(AppRoutes.devices);
        await tester.pumpAndSettle();
        expect(router.routeInformationProvider.value.uri.path, AppRoutes.sync);
        final devices = find.byKey(const ValueKey('sync-manage-devices'));
        await tester.tap(devices);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('sync-devices-dialog')),
          findsOneWidget,
        );
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(SyncPage), findsOneWidget);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(ReaderProfilePage), findsOneWidget);
        expect(tester.takeException(), isNull);
        await teardownApp(tester);
      }
    } finally {
      await teardownApp(tester);
      await db.close();
    }
  });

  testWidgets('桌面左上角区分当前书库位置和切换书库', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      await tester.pumpWidget(
        await buildApp(
          db,
          platform: const DesktopCapabilities(),
          managedLibraryPath: '/library/测试书库',
        ),
      );
      await tester.pumpAndSettle();
      final menu = find.byKey(const ValueKey('desktop-library-menu'));
      expect(
        find.descendant(of: menu, matching: find.text('测试书库')),
        findsOneWidget,
      );
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(find.text('打开当前书库位置'), findsOneWidget);
      expect(find.text('切换书库'), findsOneWidget);
      expect(find.text('创建书库'), findsOneWidget);
      expect(find.text('重命名书库'), findsOneWidget);
      expect(find.text('导出书库'), findsOneWidget);
    } finally {
      await teardownApp(tester);
      await db.close();
    }
  });

  testWidgets(
    '桌面重命名应用内书库保存显示名称并持久化',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final menu = find.byKey(const ValueKey('desktop-library-menu'));
      final input = find.descendant(
        of: find.byType(FDialog),
        matching: find.byType(EditableText),
      );
      Finder menuName(String name) =>
          find.descendant(of: menu, matching: find.text(name));
      Future<void> showApp() async {
        await tester.pumpWidget(
          await buildApp(db, platform: const DesktopCapabilities()),
        );
        await tester.pumpAndSettle();
      }

      Future<void> openRename(String name) async {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text('重命名书库'));
        await tester.pumpAndSettle();
        expect(find.byType(FDialog), findsOneWidget);
        expect(find.text('显示名称'), findsOneWidget);
        expect(tester.widget<EditableText>(input).controller.text, name);
      }

      try {
        await showApp();
        const initialName = '漫画阅读器';
        await openRename(initialName);
        await tester.enterText(input, '未保存');
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(menuName(initialName), findsOneWidget);
        expect(menuName('未保存'), findsNothing);

        await openRename(initialName);
        const newName = '按季度整理：漫画/插画收藏书库';
        await tester.enterText(input, '  $newName  ');
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(input, findsNothing);
        expect(
          tester.widget<Text>(menuName(newName)).overflow,
          TextOverflow.ellipsis,
        );
        expect(findForuiTooltip(tester, newName), findsOneWidget);

        await teardownApp(tester);
        await showApp();
        expect(menuName(newName), findsOneWidget);
        await openRename(newName);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        tester.view.physicalSize = const Size(950, 800);
        await tester.pumpAndSettle();
        expect(menuName(newName), findsNothing);
        expect(findForuiTooltip(tester, newName), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await teardownApp(tester);
        await db.close();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets(
    '桌面重命名管理书库可用旧显示名称同步文件夹',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const alias = '测试 书库';
      const oldPath = '/library/测试%20书库';
      const newPath = '/library/$alias';
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final bridge = _LibraryLocationBridge();
      final currentPath = ValueNotifier(oldPath);
      final submittedNames = <String>[];
      final renamed = Completer<void>();
      final menu = find.byKey(const ValueKey('desktop-library-menu'));
      final dialog = find.byType(FDialog);
      final input = find.descendant(
        of: dialog,
        matching: find.byType(EditableText),
      );
      final save = find.ancestor(
        of: find.text('保存'),
        matching: find.byType(UiButton),
      );
      Future<void> chooseMenuItem(String label) async {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      try {
        await db.appSettingDao.set(
          LibraryStorageKeys.managedLibraryDisplayName,
          alias,
        );
        final oldApp = await buildApp(
          db,
          platform: const DesktopCapabilities(),
          managedLibraryPath: oldPath,
          renameManagedLibrary: (name) async {
            submittedNames.add(name);
            currentPath.value = newPath;
            await renamed.future;
          },
          fileBridge: bridge,
        );
        final newApp = await buildApp(
          db,
          platform: const DesktopCapabilities(),
          managedLibraryPath: newPath,
          fileBridge: bridge,
        );
        await tester.pumpWidget(
          ValueListenableBuilder(
            valueListenable: currentPath,
            builder: (_, path, _) => KeyedSubtree(
              key: ValueKey(path),
              child: path == oldPath ? oldApp : newApp,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await chooseMenuItem('打开当前书库位置');
        expect(bridge.openedPaths, [oldPath]);
        expect(find.byType(FilesPage), findsNothing);

        await chooseMenuItem('重命名书库');
        expect(tester.widget<EditableText>(input).controller.text, alias);
        expect(find.text('书库名称'), findsOneWidget);
        expect(find.text('保存时会同步重命名磁盘文件夹。系统可能要求授权上一级文件夹。'), findsOneWidget);
        expect(tester.widget<UiButton>(save).enabled, isTrue);
        await tester.enterText(input, '../非法路径');
        await tester.pumpAndSettle();
        expect(find.text('书库名称不能包含路径分隔符、非法字符或以句点结尾'), findsOneWidget);
        expect(tester.widget<UiButton>(save).enabled, isFalse);
        expect(submittedNames, isEmpty);

        await tester.enterText(input, alias);
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(submittedNames, [alias]);
        expect(dialog, findsNothing);
        renamed.complete();
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: menu, matching: find.text(alias)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await chooseMenuItem('打开当前书库位置');
        expect(bridge.openedPaths, [oldPath, newPath]);
        await chooseMenuItem('重命名书库');
        expect(tester.widget<UiButton>(save).enabled, isFalse);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        await chooseMenuItem('管理书库');
        final filesPage = find.byType(FilesPage);
        expect(
          find.descendant(
            of: filesPage,
            matching: find.text('$alias\n$newPath'),
          ),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(of: filesPage, matching: find.text('打开当前书库位置')),
        );
        await tester.pumpAndSettle();
        expect(bridge.openedPaths, [oldPath, newPath, newPath]);
      } finally {
        if (!renamed.isCompleted) renamed.complete();
        await teardownApp(tester);
        currentPath.dispose();
        await db.close();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('桌面重命名失败显示错误并保留输入', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final menu = find.byKey(const ValueKey('desktop-library-menu'));
    final input = find.descendant(
      of: find.byType(FDialog),
      matching: find.byType(EditableText),
    );
    final saving = Completer<void>();
    try {
      await tester.pumpWidget(
        await buildApp(
          db,
          platform: const DesktopCapabilities(),
          renameManagedLibrary: (_) => saving.future,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('重命名书库'));
      await tester.pumpAndSettle();
      await tester.enterText(input, '新书库');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('正在保存…'), findsOneWidget);
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);
      saving.completeError(StateError('测试保存失败'));
      await tester.pumpAndSettle();
      expect(find.text('测试保存失败'), findsOneWidget);
      expect(tester.widget<EditableText>(input).controller.text, '新书库');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(input, findsNothing);
      expect(
        find.descendant(of: menu, matching: find.text('漫画阅读器')),
        findsOneWidget,
      );
    } finally {
      await teardownApp(tester);
      await db.close();
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('空管理书库提供切回应用内书库入口', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final switches = <String?>[];
    try {
      await tester.pumpWidget(
        await buildApp(
          db,
          platform: const DesktopCapabilities(),
          managedLibraryPath: '/library/empty',
          switchManagedLibrary: (path) async => switches.add(path),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('当前管理书库暂无公开漫画。'), findsOneWidget);
      await tester.tap(find.text('切换到应用内书库'));
      await tester.pumpAndSettle();
      expect(switches, [null]);
    } finally {
      await teardownApp(tester);
      await db.close();
    }
  });

  Future<void> verifyCompactLibrary(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(await buildApp(db));
    await tester.pumpAndSettle();

    final shell = find.byType(AppShell);
    expect(shell, findsOneWidget);
    final scaffold = find.descendant(
      of: shell,
      matching: find.byType(Scaffold),
    );
    expect(
      tester.widget<Scaffold>(scaffold.first).bottomNavigationBar,
      isNotNull,
    );
    expect(find.text('我的书架'), findsNothing);
    expect(find.byKey(const ValueKey('mobile-tabs')), findsOneWidget);
    expect(find.text('全部'), findsWidgets);
    expect(find.text('收藏夹'), findsOneWidget);
    expect(find.text('阅读足迹'), findsOneWidget);
    expect(find.text('文件夹'), findsNothing);
    expect(find.text('书架为空'), findsOneWidget);
    expect(find.text('切换到应用内书库'), findsNothing);

    await tester.tap(find.text('收藏夹'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CollectionsPage>(find.byType(CollectionsPage)).embedded,
      isTrue,
    );
    expect(find.byKey(const ValueKey('mobile-tabs')), findsOneWidget);

    await tester.tap(find.text('阅读足迹'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<HistoryPage>(find.byType(HistoryPage)).embedded,
      isTrue,
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(App)),
      listen: false,
    );
    final router = container.read(goRouterProvider);
    for (final (key, page) in [
      ('shelf-bookmarks', BookmarkOverviewPage),
      ('shelf-page-search', PageSearchPage),
    ]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      expect(
        tester.widget<ShellCanvas>(find.byType(ShellCanvas)).titleStripColor,
        isNull,
      );
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(HistoryPage), findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('mobile-nav-profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件夹'));
    await tester.pumpAndSettle();
    expect(find.byType(FoldersPage), findsOneWidget);
    await tester.tap(find.text('管理目录'));
    await tester.pumpAndSettle();
    expect(find.byType(FilesPage), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(FoldersPage), findsOneWidget);

    expect(find.byKey(const ValueKey('mobile-tabs')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ReaderProfilePage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('profile-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-nav-library')));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryPage), findsOneWidget);

    router.go('/library?section=collections');
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.collections,
    );
    expect(find.byType(CollectionsPage), findsOneWidget);
    router.go(AppRoutes.history);
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.queryParameters['section'],
      'history',
    );
    expect(find.byType(HistoryPage), findsOneWidget);

    for (final legacy in [
      '/library/favorites',
      '/library/tag/1?title=测试标签',
      '/library/collection/1?title=测试集合',
    ]) {
      router.go(legacy);
      await tester.pumpAndSettle();
      final canonical = router.routeInformationProvider.value.uri;
      expect(
        canonical.path,
        Uri.parse(legacy).path.replaceFirst('/library', '/collections'),
      );
      expect(canonical.queryParameters, Uri.parse(legacy).queryParameters);
      expect(find.byKey(const ValueKey('mobile-tabs')), findsOneWidget);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shelf-section-bar')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    router.go(AppRoutes.files);
    await tester.pumpAndSettle();
    container.read(privacyFolderUnlockedProvider.notifier).unlock();
    router.go(AppRoutes.library);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('add-comics')),
        matching: find.byIcon(AppIcons.plus),
      ),
      findsOneWidget,
    );
    await tester.tap(findForuiTooltip(tester, '添加漫画'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    final anchor = tester.getRect(find.byKey(const ValueKey('add-comics')));
    expect(
      tester.getTopLeft(find.text('导入漫画文件')).dy,
      inInclusiveRange(anchor.bottom, anchor.bottom + 64),
    );
    expect(find.text('导入漫画文件'), findsOneWidget);
    expect(
      find.text('导入漫画文件夹'),
      container.read(platformCapabilitiesProvider).isDesktop
          ? findsOneWidget
          : findsNothing,
    );
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('导入漫画文件'), findsNothing);
    expect(router.state.name, AppRoutes.libraryName);
    await tester.tap(findForuiTooltip(tester, '添加漫画'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从其他设备获取'));
    await tester.pumpAndSettle();
    expect(find.byType(SyncPage), findsOneWidget);
    expect(container.read(privacyFolderUnlockedProvider), isFalse);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(LibraryPage), findsOneWidget);

    await teardownApp(tester);
  }

  testWidgets(
    '窄屏书架保留收藏和足迹，从我的打开文件夹和设置',
    verifyCompactLibrary,
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    }),
  );

  testWidgets('桌面侧栏进入书架、收藏和搜页，设置可管理漫画来源', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      await buildApp(db, platform: const DesktopCapabilities()),
    );
    await tester.pumpAndSettle();

    final router = ProviderScope.containerOf(
      tester.element(find.byType(App)),
      listen: false,
    ).read(goRouterProvider);
    Finder keyed(String key) => find.byKey(ValueKey(key));
    Future<void> enter(String key) async {
      await tester.tap(keyed(key));
      await tester.pumpAndSettle();
    }

    expect(find.byType(DesktopSidebar), findsOneWidget);
    for (final (key, label) in [
      ('desktop-nav-shelf', '书架'),
      ('desktop-nav-favorites', '我的收藏'),
      ('desktop-nav-history', '最近浏览'),
      ('desktop-nav-bookmarks', '页面书签'),
      ('desktop-nav-page-search', '搜页'),
    ]) {
      expect(tester.getSemantics(keyed(key)).label, label);
    }
    await enter('desktop-nav-history');
    expect(find.byType(HistoryPage), findsOneWidget);
    expect(
      router.routeInformationProvider.value.uri.queryParameters['section'],
      'history',
    );
    expect(
      tester
          .getSemantics(keyed('desktop-nav-history'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    await enter('desktop-nav-shelf');
    await enter('shelf-section-folders');
    expect(find.byType(FoldersPage), findsOneWidget);
    expect(
      router.routeInformationProvider.value.uri.queryParameters['section'],
      'folders',
    );
    expect(
      tester
          .getSemantics(keyed('desktop-nav-shelf'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    await enter('shelf-section-all');
    expect(find.text('书架为空'), findsOneWidget);

    await enter('desktop-nav-collections');
    expect(find.byType(CollectionsPage), findsOneWidget);
    final collection = find.byType(DesktopCollectionPage);
    final header = keyed('desktop-toolbar');
    final headerElement = tester.element(header);
    final headerBounds = tester.getRect(header);
    expect(
      find.descendant(of: collection, matching: find.text('我的收藏')),
      findsNothing,
    );
    void expectStableHeader() {
      expect(tester.element(header), same(headerElement));
      expect(tester.getRect(header), headerBounds);
    }

    await tester.tap(keyed('desktop-nav-bookmarks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    expectStableHeader();
    expect(find.byType(CollectionsPage, skipOffstage: false), findsNothing);
    final contentTransition = tester.widget<FadeTransition>(
      find.descendant(
        of: collection,
        matching: find.ancestor(
          of: find.byType(BookmarkOverviewPage),
          matching: find.byType(FadeTransition),
        ),
      ),
    );
    expect(contentTransition.opacity.value, inInclusiveRange(.01, .99));
    await tester.pumpAndSettle();
    expect(find.byType(BookmarkOverviewPage), findsOneWidget);
    expect(
      find.descendant(of: header, matching: find.text('页面书签')),
      findsNothing,
    );
    expect(router.routeInformationProvider.value.uri.path, AppRoutes.bookmarks);
    expect(
      tester
          .getSemantics(keyed('desktop-nav-bookmarks'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    await enter('desktop-nav-collections');
    expectStableHeader();
    expect(find.byType(CollectionsPage), findsOneWidget);

    final sidebar = keyed('desktop-sidebar');
    final settings = keyed('desktop-nav-settings');
    expect(find.descendant(of: sidebar, matching: settings), findsNothing);
    expect(
      tester.getCenter(settings).dy,
      closeTo(tester.getCenter(header).dy, 1),
    );
    final settingsX = tester.getCenter(settings).dx;
    await enter('desktop-nav-favorites');
    expect(tester.getCenter(settings).dx, closeTo(settingsX, 1));
    await enter('desktop-nav-settings');
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('同步中心'), findsOneWidget);
    await tester.tap(find.text('同步中心'));
    await tester.pumpAndSettle();
    expect(find.byType(SyncPage), findsOneWidget);
    expect(find.text('同步中心'), findsOneWidget);
    expect(find.text('我的设备'), findsNothing);
    await enter('sync-manage-devices');
    final deviceDialog = keyed('sync-devices-dialog');
    expect(deviceDialog, findsOneWidget);
    await tester.tap(
      find.descendant(of: deviceDialog, matching: find.byTooltip('Close')),
    );
    await tester.pumpAndSettle();
    expect(deviceDialog, findsNothing);
    expect(find.byType(SyncPage), findsOneWidget);

    await enter('desktop-nav-settings');
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.text('同步中心'), findsOneWidget);
    expect(find.text('我的设备'), findsNothing);
    expect(find.text('漫画来源'), findsOneWidget);
    await tester.tap(find.text('漫画来源'));
    await tester.pumpAndSettle();
    expect(find.byType(FilesPage), findsOneWidget);
    expect(tester.takeException(), isNull);

    await teardownApp(tester);
  });

  testWidgets(
    '桌面从收藏和最近阅读直达书签或搜页时，过渡帧不显示书架首页',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(await buildApp(db));
      await tester.pumpAndSettle();

      final home = find.byWidgetPredicate(
        (widget) => widget is LibraryPage && widget.initialSection == 'all',
        skipOffstage: false,
      );
      expect(home, findsOneWidget);
      final router = ProviderScope.containerOf(
        tester.element(find.byType(App)),
        listen: false,
      ).read(goRouterProvider);

      try {
        for (final (source, sourcePage, destination, destinationPage) in [
          (
            AppRoutes.librarySection('collections'),
            CollectionsPage,
            'desktop-nav-bookmarks',
            BookmarkOverviewPage,
          ),
          (
            AppRoutes.librarySection('collections'),
            CollectionsPage,
            'desktop-nav-page-search',
            PageSearchPage,
          ),
          (
            AppRoutes.history,
            HistoryPage,
            'desktop-nav-page-search',
            PageSearchPage,
          ),
        ]) {
          router.go(source);
          await tester.pumpAndSettle();
          expect(find.byType(sourcePage), findsOneWidget);

          await tester.tap(find.byKey(ValueKey(destination)));
          await tester.pump();
          expect(home, findsNothing, reason: '$source → $destination');
          for (
            var frame = 0;
            frame < 30 && tester.binding.hasScheduledFrame;
            frame++
          ) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(home, findsNothing, reason: '$source → $destination');
          }
          await tester.pumpAndSettle();
          expect(find.byType(destinationPage), findsOneWidget);
          expect(home, findsNothing, reason: '$source → $destination');
          expect(find.byType(DesktopSidebar), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      } finally {
        await teardownApp(tester);
      }
    },
    variant: TargetPlatformVariant({TargetPlatform.macOS}),
  );

  ProviderContainer isolatedContainer(AppDatabase db, LocalStorage storage) =>
      ProviderContainer(
        overrides: [
          platformCapabilitiesProvider.overrideWithValue(
            const DesktopCapabilities(),
          ),
          localStorageProvider.overrideWithValue(storage),
          appDatabaseProvider.overrideWithValue(db),
          libraryAutoRescanProvider.overrideWithValue(false),
          automaticBackupAutoStartProvider.overrideWith((ref) async {}),
          syncServiceAutoStartProvider.overrideWith((ref) async => false),
          syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
        ],
      );

  testWidgets('全局快捷搜索连按与主题重建不叠层，关闭后可重开且隔离隐私', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '月光下的旅行',
            sortKey: 'public-moon',
            sourcePath: '/test/public-moon',
          ),
        );
    await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '月光下的秘密',
            sortKey: 'private-moon',
            sourcePath: '/test/private-moon',
            isPrivate: const Value(true),
          ),
        );
    final container = isolatedContainer(db, storage);
    try {
      Future<void> searchShortcut(
        LogicalKeyboardKey modifier, {
        int presses = 1,
      }) async {
        await tester.sendKeyDownEvent(modifier);
        for (var index = 0; index < presses; index++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        }
        await tester.sendKeyUpEvent(modifier);
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const App()),
      );
      await tester.pumpAndSettle();
      final router = container.read(goRouterProvider);
      router.go(AppRoutes.settings);
      await tester.pumpAndSettle();
      // 即使隐私入口临时解锁，全局搜索也只查公开书库。
      container.read(privacyFolderUnlockedProvider.notifier).unlock();
      // 同一帧连续触发快捷键，也只展开一个浮层。
      await searchShortcut(LogicalKeyboardKey.metaLeft, presses: 5);
      await searchShortcut(LogicalKeyboardKey.controlLeft, presses: 5);
      await tester.pump();
      final panel = find.byType(LibrarySearchContent);
      expect(panel, findsOneWidget);
      final searchState = tester.state(panel);
      await tester.pump(const Duration(milliseconds: 16));
      await searchShortcut(LogicalKeyboardKey.metaLeft);
      await searchShortcut(LogicalKeyboardKey.controlLeft);
      expect(panel, findsOneWidget);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      final input = find.descendant(
        of: find.byKey(const ValueKey('desktop-search-box')),
        matching: find.byType(EditableText),
      );
      final inputState = tester.state(input);
      await tester.enterText(input, '月光');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: panel, matching: find.text('月光下的旅行')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('月光下的秘密')),
        findsNothing,
      );

      // 长按重复事件和在输入框内重新调用快捷键均保留原查询。
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
      for (var index = 0; index < 5; index++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyK);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(tester.state(panel), same(searchState));
      expect(tester.widget<EditableText>(input).controller.text, '月光');

      container.read(themeModeProvider.notifier).setThemeMode(ThemeMode.dark);
      await tester.pump();
      await searchShortcut(LogicalKeyboardKey.controlLeft, presses: 3);
      await searchShortcut(LogicalKeyboardKey.metaLeft, presses: 3);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      expect(tester.state(panel), same(searchState));
      expect(tester.state(input), same(inputState));
      expect(tester.widget<EditableText>(input).controller.text, '月光');
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      expect(
        find.descendant(of: panel, matching: find.text('月光下的秘密')),
        findsNothing,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.settings,
      );

      await searchShortcut(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(panel, findsOneWidget);
      await tester.enterText(input, '月光');
      await tester.pumpAndSettle();
      // 编辑通知已经到达，结果行尚未重建时立即选择漫画。
      tester.widget<EditableText>(input).controller.text = '  月光下  ';
      await tester.tap(
        find.descendant(of: panel, matching: find.text('月光下的旅行')),
      );
      await tester.pumpAndSettle();
      expect(container.read(searchHistoryProvider), ['月光下']);
      expect(panel, findsNothing);
      expect(
        tester.widget<ComicDetailPage>(find.byType(ComicDetailPage)).comicId,
        comicId,
      );
      expect(find.byType(DesktopSidebar), findsOneWidget);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await db.close();
    }
  });

  testWidgets('顶栏外观切换持久化，管理页面保留侧栏且阅读器独立', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setString(StorageKeys.themeMode, ThemeMode.light.name);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '侧栏导航测试漫画',
            sortKey: 'navigation',
            sourcePath: '/test/navigation',
          ),
        );
    final container = isolatedContainer(db, storage);
    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const App()),
      );
      await tester.pumpAndSettle();
      final router = container.read(goRouterProvider);
      router.go(AppRoutes.settings);
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.light);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('desktop-toolbar')),
          matching: findForuiTooltip(tester, '切换外观'),
        ),
      );
      await tester.pumpAndSettle();
      expect(container.read(themeModeProvider), ThemeMode.dark);
      expect(storage.getString(StorageKeys.themeMode), ThemeMode.dark.name);
      final restored = ProviderContainer(
        overrides: [localStorageProvider.overrideWithValue(storage)],
      );
      try {
        expect(restored.read(themeModeProvider), ThemeMode.dark);
      } finally {
        restored.dispose();
      }
      for (final destination in <(String, Type)>[
        (AppRoutes.comicDetailPath(comicId), ComicDetailPage),
        (AppRoutes.readingSettings, ReadingSettingsPage),
        (AppRoutes.devices, SyncPage),
        (AppRoutes.sync, SyncPage),
      ]) {
        router.go(destination.$1);
        await tester.pumpAndSettle();
        expect(find.byType(destination.$2), findsOneWidget);
        if (destination.$1 == AppRoutes.devices) {
          expect(
            router.routeInformationProvider.value.uri.path,
            AppRoutes.sync,
          );
        }
        expect(
          find.byType(DesktopSidebar),
          findsOneWidget,
          reason: destination.$1,
        );
        expect(tester.takeException(), isNull, reason: destination.$1);
      }
      // 非数字 ID 不打开漫画源，只验证独立全屏路由的布局边界。
      router.go('/reader/no-comic');
      await tester.pumpAndSettle();
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(find.byType(DesktopSidebar), findsNothing);
      expect(find.byKey(const ValueKey('mobile-tabs')), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      await db.close();
    }
  });
}

class _LibraryLocationBridge extends Fake implements PlatformFileBridge {
  final openedPaths = <String>[];

  @override
  Stream<void> get filesChanged => const Stream.empty();

  @override
  Future<List<PlatformOpenFile>> takePendingFiles() async => const [];

  @override
  Future<bool> openSourceFolder(String path) async {
    openedPaths.add(path);
    return true;
  }
}

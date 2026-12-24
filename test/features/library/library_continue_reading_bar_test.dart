import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/shared/widgets/overflow_marquee.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/app/shells/app_shell.dart';
import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/platform/platform_file_bridge.dart';
import 'package:flutter_starter/platform/platform_providers.dart';
import 'package:flutter_starter/features/library/presentation/pages/library_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart'
    show readerEngineProvider;
import '../../helpers/forui_test_app.dart';

class _ArchiveManifest extends Fake implements ReaderEngine, ComicSource {
  int reads = 0;
  @override
  ComicSource sourceFor(String chapterPath) => this;
  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    reads++;
    return List.generate(20, (i) => PageEntry(index: i, name: '$i.jpg'));
  }

  @override
  Future<void> dispose() async {}
}

class _FolderBridge extends Fake implements PlatformFileBridge {
  String? opened;
  @override
  Future<bool> openSourceFolder(String path) async {
    opened = path;
    return true;
  }
}

void main() {
  testWidgets('手机续读浮条随底部导航显示，跟随公开进度并适配窄屏大字', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(bottom: 26);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    final router = GoRouter(
      initialLocation: AppRoutes.library,
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, state, navigationShell) =>
              AppShell(navigationShell: navigationShell, uri: state.uri),
          branches: [
            StatefulShellBranch(
              routes: [
                for (final path in [
                  AppRoutes.library,
                  AppRoutes.sync,
                  AppRoutes.settings,
                ])
                  GoRoute(
                    path: path,
                    builder: (_, _) => Scaffold(body: Text(path)),
                  ),
                GoRoute(
                  path: AppRoutes.comicDetail,
                  builder: (_, state) => Scaffold(body: Text(state.uri.path)),
                ),
                GoRoute(
                  path: AppRoutes.devices,
                  redirect: (_, _) => AppRoutes.sync,
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: AppRoutes.reader,
          builder: (_, state) => Scaffold(body: Text(state.uri.path)),
        ),
      ],
    );
    Future<void> mount(Brightness brightness) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: brightness == Brightness.light
                ? AppTheme.light()
                : AppTheme.dark(),
            routerConfig: router,
            builder: withForuiTheme,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    try {
      await mount(Brightness.light);
      final tabs = find.byKey(const ValueKey('mobile-tabs'));
      final page = find
          .ancestor(
            of: find.text(AppRoutes.library),
            matching: find.byType(Scaffold),
          )
          .first;
      final gradient = find.byKey(const ValueKey('mobile-continue-gradient'));
      final initialTabs = tester.getRect(tabs);
      expect(gradient, findsNothing);
      expect(initialTabs.bottom, 844 - 26);
      expect(tester.getBottomLeft(page).dy, initialTabs.top);
      expect(
        find.byKey(const ValueKey('mobile-continue-reading')),
        findsNothing,
      );
      await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: '最近阅读的隐私漫画',
              sortKey: 'private',
              sourcePath: '/test/private',
              isPrivate: const Value(true),
              lastReadAt: Value(DateTime(2026, 11, 1)),
            ),
          );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('mobile-continue-reading')),
        findsNothing,
      );
      expect(gradient, findsNothing, reason: '只有隐私漫画时也不显示渐变');
      final comicId = await db
          .into(db.comics)
          .insert(
            ComicsCompanion.insert(
              title: '公开漫画',
              sortKey: 'public',
              sourcePath: '/test/public',
              lastReadAt: Value(DateTime(2026, 10, 1)),
            ),
          );
      final chapterId = await db
          .into(db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: comicId,
              title: '第 1 章',
              path: '/test/public/chapter',
              sortKey: 'chapter',
              pageCount: const Value(26),
            ),
          );
      await container
          .read(readingProgressRepositoryProvider)
          .saveProgress(
            ReadingProgress(
              comicId: comicId,
              chapterId: chapterId,
              page: 2,
              updatedAt: DateTime(2026, 10, 1),
            ),
          );
      for (final brightness in Brightness.values) {
        for (final scale in [1.0, 2.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          for (final width in [320.0, 390.0, 650.0]) {
            tester.view.physicalSize = Size(width, 844);
            await mount(brightness);
            expect(tester.takeException(), isNull);
            expect(find.text('第 3 页 · 共 26 页'), findsOneWidget);
            expect(
              find.byKey(const ValueKey('desktop-continue-reading')),
              findsNothing,
            );
            expect(
              tester.widget<ComicCover>(find.byType(ComicCover)).comicId,
              comicId,
            );
            final pill = tester.getRect(
              find.byKey(const ValueKey('mobile-continue-reading')),
            );
            expect(tester.getSize(gradient).height, 28);
            expect(
              tester.getBottomLeft(gradient).dy,
              tester.getBottomLeft(page).dy,
            );
            final tabBounds = tester.getRect(tabs);
            expect(tabBounds.bottom, initialTabs.bottom);
            if (scale == 1) expect(tabBounds.top, initialTabs.top);
            expect(pill.bottom, lessThan(tabBounds.top));
            // Only the upper edge of the pill overlaps the scrollable route.
            expect(
              tester.getBottomLeft(page).dy,
              inExclusiveRange(pill.top, pill.center.dy),
            );
            final cover = tester.getRect(find.byType(ComicCover));
            final title = tester.getRect(find.byType(OverflowMarquee));
            final play = tester.getRect(find.byTooltip('继续阅读'));
            expect(cover.right, lessThan(title.left));
            expect(title.right, lessThan(play.left));
            expect(find.text('最近阅读的隐私漫画'), findsNothing);
          }
        }
      }
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      final cover = find.byType(ComicCover);
      for (var tap = 0; tap < 3; tap++) {
        await tester.tap(cover);
      }
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.comicDetailPath(comicId));
      expect(find.text(AppRoutes.comicDetailPath(comicId)), findsOneWidget);
      for (var tap = 0; tap < 3; tap++) {
        await tester.tap(find.byType(OverflowMarquee));
        await tester.pump();
      }
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text(AppRoutes.library), findsOneWidget);
      expect(router.canPop(), isFalse);
      await tester.tap(find.byType(OverflowMarquee));
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.comicDetailPath(comicId));
      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('继续阅读'));
      await tester.pumpAndSettle();
      expect(find.text(AppRoutes.comicDetailPath(comicId)), findsOneWidget);
      expect(router.state.extra, AppRouteOrigin.quickRead);
      for (final route in [
        AppRoutes.sync,
        AppRoutes.devices,
        AppRoutes.settings,
      ]) {
        router.go(route);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('mobile-continue-reading')),
          findsNothing,
        );
      }
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
    }
  });

  testWidgets('续读操作靠右相邻，长标题和放大文字不挤占操作，进度及入口可用', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    const title = '[作者] 很长的漫画标题与附加版本信息 · 完整收录版 [中文翻译]';
    const chapter = '第 128 章 · 很长的章节名称与其他附加说明';
    final comicId = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: title,
            sortKey: 'long-title',
            sourcePath: '/test/long-title',
            lastReadAt: Value(DateTime(2026, 1, 1)),
          ),
        );
    final folder = _FolderBridge();
    final manifest = _ArchiveManifest();
    final container = ProviderContainer(
      overrides: [
        platformCapabilitiesProvider.overrideWithValue(
          const DesktopCapabilities(),
        ),
        platformFileBridgeProvider.overrideWithValue(folder),
        readerEngineProvider.overrideWithValue(manifest),
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    Object? readerExtra;
    final router = GoRouter(
      initialLocation: AppRoutes.library,
      routes: [
        GoRoute(
          path: AppRoutes.library,
          builder: (_, _) => const Scaffold(
            body: LibraryContinueReadingLayout(child: SizedBox.shrink()),
          ),
        ),
        for (final path in [
          AppRoutes.comicDetail,
          AppRoutes.reader,
          AppRoutes.history,
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              if (state.uri.path.startsWith('/reader/')) {
                readerExtra = state.extra;
              }
              return Scaffold(body: Text(state.uri.path));
            },
          ),
      ],
    );
    Future<void> mount(Brightness brightness) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: brightness == Brightness.light
                ? AppTheme.light()
                : AppTheme.dark(),
            routerConfig: router,
            builder: withForuiTheme,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    late int chapterId;
    try {
      for (final hasProgress in [false, true]) {
        if (hasProgress) {
          chapterId = await db
              .into(db.chapters)
              .insert(
                ChaptersCompanion.insert(
                  comicId: comicId,
                  title: chapter,
                  path: '/test/long-title/chapter',
                  sortKey: 'chapter',
                  pageCount: const Value(123456),
                ),
              );
          await container
              .read(readingProgressRepositoryProvider)
              .saveProgress(
                ReadingProgress(
                  comicId: comicId,
                  chapterId: chapterId,
                  page: 12344,
                  updatedAt: DateTime(2026, 2, 1),
                ),
              );
        }
        for (final brightness in Brightness.values) {
          for (final scale in [1.0, 2.0]) {
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            for (final width in [
              651.0,
              840.0,
              953.0,
              1050.0,
              1051.0,
              1440.0,
              1920.0,
            ]) {
              tester.view.physicalSize = Size(width, 600);
              await mount(brightness);
              expect(
                tester.takeException(),
                isNull,
                reason: '$brightness / $width / $scale / $hasProgress',
              );
              final barBounds = tester.getRect(
                find.byKey(const ValueKey('desktop-continue-reading')),
              );
              final textBounds = tester.getRect(find.byType(OverflowMarquee));
              final playBounds = tester.getRect(
                find.ancestor(
                  of: find.byIcon(AppIcons.playFill),
                  matching: find.byType(UiButton),
                ),
              );
              final moreBounds = tester.getRect(
                find.byKey(const ValueKey('continue-reading-more')),
              );
              expect(barBounds.left, 0);
              expect(barBounds.width, width);
              expect(barBounds.center.dx, closeTo(width / 2, .01));
              expect(barBounds.bottom, 600);
              if (scale == 1) expect(barBounds.height, 68);
              final favorite = tester.getRect(
                find.byKey(const ValueKey('continue-reading-favorite')),
              );
              expect(textBounds.right, lessThan(favorite.left));
              expect(favorite.right, lessThan(moreBounds.left));
              expect(playBounds.center.dx, greaterThan(barBounds.center.dx));
              expect(playBounds.overlaps(moreBounds), isFalse);
              expect(
                playBounds.left - moreBounds.right,
                inInclusiveRange(0, 24),
              );
              expect(
                barBounds.right - playBounds.right,
                inInclusiveRange(0, 32),
              );
              expect(
                find.text(hasProgress ? chapter : '继续上次阅读'),
                findsOneWidget,
              );
              final seek = find.byKey(const ValueKey('continue-reading-seek'));
              final line = find.byType(LinearProgressIndicator);
              expect(seek, hasProgress ? findsOneWidget : findsNothing);
              final track = tester.getRect(hasProgress ? seek : line);
              expect(track.left, greaterThan(textBounds.right));
              expect(track.right, lessThan(favorite.left));
              expect(track.width, greaterThan(80));
              expect(barBounds.contains(track.center), isTrue);
              if (hasProgress) {
                expect(tester.widget<Slider>(seek).value, 12345 / 123456);
                expect(find.text('第 12345 / 123456 页'), findsOneWidget);
              } else {
                expect(tester.widget<LinearProgressIndicator>(line).value, 0);
              }
            }
          }
        }
      }
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pumpAndSettle();
      await tester.tap(find.byType(OverflowMarquee));
      await tester.pumpAndSettle();
      expect(find.text(AppRoutes.comicDetailPath(comicId)), findsOneWidget);
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(AppIcons.playFill));
      await tester.pumpAndSettle();
      expect(find.text(AppRoutes.readerPath(comicId)), findsOneWidget);
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      final bookmarks = container.read(bookmarkRepositoryProvider);
      for (final entry in [null, Bookmark.newEntryId()]) {
        final result = await bookmarks.save(
          Bookmark(
            id: 0,
            comicId: comicId,
            chapterId: chapterId,
            page: 3,
            entryId: entry,
          ),
          emitEvent: false,
        );
        expect(result.isSuccess, isTrue);
      }
      await db.comicFavoritePageDao.addPage(
        comicId: comicId,
        chapterId: chapterId,
        page: 3,
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('本书共 2 个书签'), findsOneWidget);
      await container.read(comicRepositoryProvider).setFavorite(comicId, true);
      await tester.pumpAndSettle();
      expect(find.byIcon(AppIcons.heartFill), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('continue-reading-favorite')));
      await tester.pumpAndSettle();
      expect(find.byIcon(AppIcons.heart), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      Future<void> openMore() async {
        await tester.tap(find.byKey(const ValueKey('continue-reading-more')));
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(find.text('最近浏览')).dy,
          lessThan(
            tester
                .getTopRight(
                  find.byKey(const ValueKey('continue-reading-more')),
                )
                .dy,
          ),
        );
      }

      await openMore();
      await tester.tap(find.text('打开所在文件夹'));
      await tester.pumpAndSettle();
      expect(folder.opened, '/test/long-title');
      await openMore();
      await tester.tap(find.text('打开漫画详情'));
      await tester.pumpAndSettle();
      expect(find.text(AppRoutes.comicDetailPath(comicId)), findsOneWidget);
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      final slider = tester.getRect(find.byType(Slider));
      await tester.tapAt(slider.center);
      await tester.pumpAndSettle();
      expect(readerExtra, (chapterId: chapterId, page: 61727));
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(slider.center);
      await drag.moveTo(slider.centerRight);
      await tester.pumpAndSettle();
      expect(find.text('第 123456 / 123456 页'), findsOneWidget);
      expect(tester.getRect(find.byType(Slider)), slider);
      expect(router.state.uri.path, AppRoutes.library);
      await drag.up();
      await tester.pumpAndSettle();
      expect(readerExtra, (chapterId: chapterId, page: 123455));
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      expect(manifest.reads, 0);
      await (db.update(
        db.chapters,
      )..where((c) => c.id.equals(chapterId))).write(
        const ChaptersCompanion(
          path: Value('/test/new.cbz'),
          pageCount: Value(0),
        ),
      );
      await container
          .read(readingProgressRepositoryProvider)
          .saveProgress(
            ReadingProgress(comicId: comicId, chapterId: chapterId, page: 7),
          );
      await tester.pumpAndSettle();
      expect(manifest.reads, 1);
      expect(find.text('第 8 / 20 页'), findsOneWidget);
      await openMore();
      await tester.tap(find.text('最近浏览'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, AppRoutes.history);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      container.dispose();
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
    }
  });
}

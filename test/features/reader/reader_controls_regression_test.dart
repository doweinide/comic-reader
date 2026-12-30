import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_bottom_bar.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_chrome.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/settings/reader_settings_panel.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_opening_frame.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/tap_zones.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

class _Controller extends ReaderController {
  Bookmark? _bookmark;

  @override
  ReaderSession build() => const ReaderSession(
    chapters: [
      Chapter(id: 1, comicId: 1, title: '第1章', path: '/c1', sortKey: '1'),
      Chapter(id: 2, comicId: 1, title: '第2章', path: '/c2', sortKey: '2'),
    ],
    chapterIndex: 0,
    pageIndex: 0,
    pages: [
      PageEntry(index: 0, name: '1.png'),
      PageEntry(index: 1, name: '2.png'),
    ],
  );

  @override
  void syncViewportPage(int pageIndex) {
    state = state.copyWith(pageIndex: pageIndex);
  }

  @override
  Future<void> jumpToChapter(int index) async {
    if (index < 0 || index >= state.chapters.length) return;
    state = state.copyWith(chapterIndex: index, pageIndex: 0);
  }

  @override
  Future<void> setFavoritePage(bool favorite) async {
    final key = (state.currentChapter!.path, state.displayPageIndex);
    final favorites = {...state.favoritePages};
    favorite ? favorites.add(key) : favorites.remove(key);
    state = state.copyWith(favoritePages: favorites);
  }

  @override
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async => [?_bookmark];

  @override
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    if (chapter.comicId != comicId) return;
    _bookmark = favorite ? restoreBookmark : null;
    final key = (chapter.path, pageIndex);
    final favorites = {...state.favoritePages};
    favorite ? favorites.add(key) : favorites.remove(key);
    state = state.copyWith(favoritePages: favorites);
  }

  @override
  Future<void> updateConfig(ReaderConfig config, {ConfigScope? scope}) async {
    state = state.copyWith(config: config);
  }
}

class _MessageController extends ReaderController {
  _MessageController(this.session);

  final ReaderSession session;

  @override
  ReaderSession build() => session;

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
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<ProviderContainer> pumpReader(
    WidgetTester tester, {
    bool splitPages = false,
    Color canvasColor = Colors.black,
  }) async {
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerControllerProvider.overrideWith(_Controller.new),
        pageBytesProvider.overrideWith(
          (ref, key) async => readerBookmarkPagePng,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: splitPages
                      ? const Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: TapZones(
                                child: ColoredBox(color: Colors.black),
                              ),
                            ),
                            Expanded(
                              child: TapZones(
                                child: ColoredBox(color: Colors.black),
                              ),
                            ),
                          ],
                        )
                      : TapZones(child: ColoredBox(color: canvasColor)),
                ),
                ReaderBottomBar(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> pumpReaderPage(
    WidgetTester tester,
    ReaderSession session,
  ) async {
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(
          () => _MessageController(session),
        ),
        pageBytesProvider.overrideWith(
          (ref, key) async => readerBookmarkPagePng,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          builder: withForuiTheme,
          home: ReaderPage(comicId: 1),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> openMenu(
    WidgetTester tester, {
    bool longPress = false,
    bool favorited = false,
  }) async {
    if (longPress) {
      final gesture = await tester.startGesture(const Offset(100, 100));
      await tester.pump(secondaryTouchHoldDuration);
      await gesture.up();
    } else {
      await tester.tapAt(
        const Offset(100, 100),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
    }
    await tester.pumpAndSettle();
    expect(find.text(favorited ? '移除第 1 页书签' : '添加第 1 页书签'), findsOneWidget);
  }

  testWidgets('单章同名只显示一次，窄屏和桌面共用单行进度与操作', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpReaderPage(
      tester,
      const ReaderSession(
        menuVisible: true,
        comic: Comic(
          id: 1,
          title: '夜航 &amp; 日记',
          sortKey: '1',
          sourcePath: '/book',
        ),
        chapters: [
          Chapter(
            id: 1,
            comicId: 1,
            title: ' 夜航 & 日记 ',
            path: '/book',
            sortKey: '1',
          ),
        ],
        chapterIndex: 0,
        pages: [
          PageEntry(index: 0, name: '1.png'),
          PageEntry(index: 1, name: '2.png'),
        ],
      ),
    );
    for (final width in [320.0, 390.0, 615.0, 1440.0]) {
      tester.view.physicalSize = Size(width, 840);
      await tester.pumpAndSettle();
      expect(find.text('夜航 & 日记'), findsOneWidget);
      expect(find.byIcon(AppIcons.skipBack), findsNothing);
      expect(find.byIcon(AppIcons.skipForward), findsNothing);
      expect(
        find.byKey(const ValueKey('reader-chapter-selector')),
        findsNothing,
      );
      final slider = tester.getRect(find.byType(AppSlider));
      expect(slider.width, greaterThan(70));
      expect(
        tester.getCenter(find.byIcon(AppIcons.sliders)).dy,
        slider.center.dy,
      );
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byType(ReaderBottomBar),
                matching: find.byType(ReaderGlass),
              ),
            )
            .height,
        lessThanOrEqualTo(56),
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('窄屏章节序号可展开完整章节名，切章后更新序号', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    await pumpReader(tester);
    final selector = find.byKey(const ValueKey('reader-chapter-selector'));
    expect(
      find.descendant(of: selector, matching: find.text('1/2')),
      findsOneWidget,
    );
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('第2章'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: selector, matching: find.text('2/2')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('首末章箭头可点击，边界时显示提示弹窗；有章节时跳转', (tester) async {
    final container = await pumpReader(tester);
    await tester.tap(find.byIcon(AppIcons.skipBack));
    await tester.pumpAndSettle();
    expect(find.text('没有上一章'), findsOneWidget);
    expect(find.byType(UiDialog), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.skipForward));
    await tester.pumpAndSettle();
    expect(container.read(readerControllerProvider).chapterIndex, 1);
    expect(find.byType(UiDialog), findsNothing);
    await tester.tap(find.byIcon(AppIcons.skipForward));
    await tester.pumpAndSettle();
    expect(find.text('没有下一章'), findsOneWidget);
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.skipBack));
    await tester.pumpAndSettle();
    expect(container.read(readerControllerProvider).chapterIndex, 0);
  });

  testWidgets('阅读进度更新页码并复用章节菜单，非展示设置不重建底栏', (tester) async {
    final container = await pumpReader(tester);
    final controller = container.read(readerControllerProvider.notifier);
    final slider = find.byType(AppSlider);
    final trigger = find.byKey(const ValueKey('reader-chapter-selector'));
    final chapterMenu = find.ancestor(
      of: trigger,
      matching: find.byType(UiMenu),
    );
    final initialMenu = tester.widget<UiMenu>(chapterMenu);

    controller.syncViewportPage(1);
    await tester.pump();
    expect(tester.widget<AppSlider>(slider).value, 2);
    expect(tester.widget<UiMenu>(chapterMenu), same(initialMenu));

    final updatedSlider = tester.widget<AppSlider>(slider);
    await controller.updateConfig(const ReaderConfig(fit: PageFit.height));
    await tester.pump();
    expect(tester.widget<AppSlider>(slider), same(updatedSlider));

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(find.text('第2章'));
    await tester.pumpAndSettle();
    expect(container.read(readerControllerProvider).chapterIndex, 1);
    expect(tester.widget<AppSlider>(slider).value, 1);
    expect(
      find.descendant(of: trigger, matching: find.text('第2章')),
      findsOneWidget,
    );
  });

  testWidgets('宽窗阅读控制条宽度不超过 620 且保持 18 底距', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpReader(tester);
    final dock = find.descendant(
      of: find.byType(ReaderBottomBar),
      matching: find.byType(ReaderGlass),
    );
    expect(find.byTooltip('上一页'), findsNothing);
    expect(find.byTooltip('下一页'), findsNothing);
    final rect = tester.getRect(dock);
    expect(rect.width, 620);
    expect(rect.height, 87);
    expect(rect.center.dx, 720);
    expect(rect.bottom, 882);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '宽窗阅读设置贴右侧且不覆盖底部控制条',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpReader(tester);
      await tester.tap(find.byIcon(AppIcons.sliders));
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byType(UiPopoverSurface));
      final dock = tester.getRect(
        find.descendant(
          of: find.byType(ReaderBottomBar),
          matching: find.byType(ReaderGlass),
        ),
      );
      expect(rect.width, 350);
      expect(rect.right, 1422);
      expect(rect.bottom, lessThan(dock.top));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  testWidgets('首开等待章节期间只绘制底色，展开完成后仍能取消加载', (tester) async {
    final opening = ValueNotifier(true);
    addTearDown(opening.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerControllerProvider.overrideWith(
            () => _MessageController(const ReaderSession(loading: true)),
          ),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: ValueListenableBuilder<bool>(
            valueListenable: opening,
            builder: (_, active, child) => ReaderOpeningFrame(
              inFlight: active,
              isPending: () => true,
              onReady: () {},
              child: child!,
            ),
            child: const ReaderPage(comicId: 1, allowLoadingExit: true),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Scaffold), findsNothing);
    expect(find.byType(UiLoading), findsNothing);
    opening.value = false;
    await tester.pump();
    expect(find.byType(UiLoading), findsOneWidget);
    expect(find.byTooltip('取消加载'), findsOneWidget);
  });

  testWidgets('浅色应用中阅读器加载图案仍继承深色画布主题', (tester) async {
    await pumpReaderPage(tester, const ReaderSession(loading: true));
    final context = tester.element(find.byType(UiLoading));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(
      FTheme.of(context).colors.foreground.computeLuminance(),
      greaterThan(0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('浅色应用中阅读器错误态的返回和重试仍为亮色', (tester) async {
    await pumpReaderPage(tester, const ReaderSession(error: '读取失败'));
    for (final label in ['返回', '重试']) {
      final context = tester.element(find.text(label));
      expect(
        DefaultTextStyle.of(context).style.color!.computeLuminance(),
        greaterThan(0.5),
      );
    }
    expect(tester.takeException(), isNull);
  });

  for (final customGestures in [false, true]) {
    testWidgets('沉浸模式通过${customGestures ? '右下页码' : '画面中间'}恢复控制栏', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpReaderPage(
        tester,
        ReaderSession(
          chapters: const [
            Chapter(id: 1, comicId: 1, title: '第1章', path: '/c1', sortKey: '1'),
          ],
          chapterIndex: 0,
          pageIndex: 0,
          pages: const [PageEntry(index: 0, name: '1.png')],
          config: ReaderConfig(
            gestures: GestureMapping(
              tapCenter: customGestures
                  ? ReaderAction.none
                  : ReaderAction.toggleMenu,
            ),
          ),
        ),
      );
      final dock = find.byType(ReaderBottomBar);
      final badge = find.text('1 / 1');
      expect(dock, findsNothing);
      expect(find.byIcon(AppIcons.sliders), findsNothing);
      expect(tester.getCenter(badge).dx, greaterThan(240));
      await tester.tapAt(const Offset(160, 320));
      await tester.pump(kDoubleTapTimeout);
      await tester.pumpAndSettle();
      if (customGestures) {
        expect(dock, findsNothing);
        await tester.tap(badge);
        await tester.pumpAndSettle();
      }
      expect(dock, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    '白色漫画上的阅读设置面板具有不透明深色背景',
    (tester) async {
      await pumpReader(tester, canvasColor: Colors.white);
      await tester.tap(find.byIcon(AppIcons.sliders));
      await tester.pumpAndSettle();
      final panel = find.byType(ReaderSettingsPanel);
      final background = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(UiPopoverSurface),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final color = (background.decoration as BoxDecoration).color!;
      expect(color.a, 1);
      expect(color.computeLuminance(), lessThan(0.1));
      expect(Theme.of(tester.element(panel)).brightness, Brightness.dark);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );

  for (final longPress in [false, true]) {
    testWidgets('${longPress ? "长按" : "右键"}菜单点击页面空白处后关闭', (tester) async {
      await pumpReader(tester);
      await openMenu(tester, longPress: longPress);
      await tester.tapAt(const Offset(400, 200));
      await tester.pumpAndSettle();
      expect(find.text('添加第 1 页书签'), findsNothing);
    });
  }

  testWidgets('右键另一个漫画页时只保留新浮框', (tester) async {
    await pumpReader(tester, splitPages: true);
    await openMenu(tester);
    await tester.tapAt(
      const Offset(100, 350),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('添加第 1 页书签'), findsOneWidget);
  });

  testWidgets('点击其他工具按钮时关闭喜欢浮框，仍打开目标选择框', (tester) async {
    await pumpReader(tester);
    await openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('reader-mode-selector')));
    await tester.pumpAndSettle();
    expect(find.text('添加第 1 页书签'), findsNothing);
    expect(find.text('连续滚动'), findsOneWidget);
  });

  testWidgets('鼠标滚轮滚动时关闭喜欢浮框', (tester) async {
    await pumpReader(tester);
    await openMenu(tester);
    await tester.sendEventToBinding(
      const PointerScrollEvent(
        position: Offset(400, 200),
        scrollDelta: Offset(0, 100),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('添加第 1 页书签'), findsNothing);
  });

  testWidgets('点选书签后关闭菜单，确认封面后才保存', (tester) async {
    final container = await pumpReader(tester);
    await openMenu(tester);
    await tester.tap(find.text('添加第 1 页书签'));
    expect(container.read(readerControllerProvider).favoritePages, isEmpty);
    await confirmReaderBookmarkCover(tester);
    expect(
      container.read(readerControllerProvider).favoritePages,
      contains(('/c1', 0)),
    );
    expect(find.text('添加第 1 页书签'), findsNothing);
    await openMenu(tester, favorited: true);
    await tester.tap(find.text('移除第 1 页书签'));
    await tester.pumpAndSettle();
    expect(find.text('移除书签'), findsOneWidget);
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(container.read(readerControllerProvider).favoritePages, isEmpty);
    expect(find.text('移除第 1 页书签'), findsNothing);
  });

  testWidgets('喜欢浮框在切换阅读配置后关闭', (tester) async {
    final container = await pumpReader(tester);
    await openMenu(tester);
    await container
        .read(readerControllerProvider.notifier)
        .updateConfig(const ReaderConfig(mode: ReaderMode.continuous));
    await tester.pumpAndSettle();
    expect(find.text('添加第 1 页书签'), findsNothing);
  });

  testWidgets('320px 窄屏切换连续滚动后工具栏不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pumpReader(tester);
    final modeTrigger = find.byKey(const ValueKey('reader-mode-selector'));
    await tester.tap(modeTrigger);
    await tester.pumpAndSettle();
    await tester.tap(find.text('连续滚动'));
    await tester.pumpAndSettle();
    expect(
      container.read(readerControllerProvider).config.mode,
      ReaderMode.continuous,
    );
    expect(tester.getSize(modeTrigger), const Size(44, 44));
    expect(
      find.descendant(of: modeTrigger, matching: find.byIcon(AppIcons.list)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('阅读器选择按钮普通态和聚焦态都不绘制边框', (tester) async {
    await pumpReader(tester);
    final trigger = find.byKey(const ValueKey('reader-mode-selector'));
    void expectNoBorder() {
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(of: trigger, matching: find.byType(DecoratedBox)),
      );
      for (final box in boxes) {
        final decoration = box.decoration;
        if (decoration is BoxDecoration && decoration.border is Border) {
          final border = decoration.border! as Border;
          for (final side in [
            border.top,
            border.right,
            border.bottom,
            border.left,
          ]) {
            expect(
              side.style == BorderStyle.none || side.width == 0,
              isTrue,
              reason: '阅读器图标不应出现描边',
            );
          }
        }
      }
    }

    expectNoBorder();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expectNoBorder();
  });
  testWidgets('四种阅读模式使用不同且对应的图标', (tester) async {
    final container = await pumpReader(tester);
    for (final entry in {
      ReaderMode.single: AppIcons.rectangleVertical,
      ReaderMode.doublePage: AppIcons.bookOpen,
      ReaderMode.adaptive: AppIcons.layers,
      ReaderMode.continuous: AppIcons.list,
    }.entries) {
      final controller = container.read(readerControllerProvider.notifier);
      await controller.updateConfig(ReaderConfig(mode: entry.key));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('reader-mode-selector')),
          matching: find.byIcon(entry.value),
        ),
        findsOneWidget,
      );
    }
  });
}

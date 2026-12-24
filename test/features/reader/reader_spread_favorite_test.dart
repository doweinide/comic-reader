import 'dart:async';

import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_gesture.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/tap_zones.dart';

import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

class _SpreadFavoriteController extends ReaderController {
  _SpreadFavoriteController(this.config, this.privateComic);

  final bool privateComic;

  final ReaderConfig config;
  final actions = <ReaderAction>[];
  final writes =
      <({int comicId, int chapterId, int pageIndex, bool favorite})>[];
  final _bookmarks = <(int, int, int), Bookmark>{};

  @override
  ReaderSession build() => ReaderSession(
    comic: Comic(
      id: 1,
      title: '书',
      sortKey: '1',
      sourcePath: '/book',
      isPrivate: privateComic,
    ),
    chapters: const [
      Chapter(id: 10, comicId: 1, title: '第一章', path: '/c1', sortKey: '1'),
      Chapter(id: 20, comicId: 1, title: '第二章', path: '/c2', sortKey: '2'),
    ],
    chapterIndex: 0,
    pageIndex: 1,
    pages: [for (var i = 0; i < 5; i++) PageEntry(index: i, name: '$i.png')],
    config: config,
  );

  @override
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async => [?_bookmarks[(comicId, chapterId, page)]];

  @override
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    final bookmarkKey = (comicId, chapterId, pageIndex);
    if (favorite) {
      expect(restoreBookmark?.coverCrop, isNotNull);
      _bookmarks[bookmarkKey] = restoreBookmark!;
    } else {
      _bookmarks.remove(bookmarkKey);
    }
    writes.add((
      comicId: comicId,
      chapterId: chapterId,
      pageIndex: pageIndex,
      favorite: favorite,
    ));
    final chapter = state.chapters.firstWhere((c) => c.id == chapterId);
    final key = (chapter.path, pageIndex);
    final favorites = {...state.favoritePages};
    favorite ? favorites.add(key) : favorites.remove(key);
    state = state.copyWith(favoritePages: favorites);
  }

  @override
  Future<bool?> executeAction(ReaderAction action) async {
    actions.add(action);
    return null;
  }

  void navigate({int chapterIndex = 0, int pageIndex = 4}) {
    state = state.copyWith(chapterIndex: chapterIndex, pageIndex: pageIndex);
  }
}

void main() {
  Future<_SpreadFavoriteController> pumpSpread(
    WidgetTester tester, {
    ReadingDirection direction = ReadingDirection.ltr,
    GestureMapping gestures = const GestureMapping(),
    bool privateComic = false,
    List<Override> overrides = const [],
  }) async {
    final controller = _SpreadFavoriteController(
      ReaderConfig(direction: direction, gestures: gestures),
      privateComic,
    );
    final container = ProviderContainer(
      overrides: [
        ...overrides,
        readerControllerProvider.overrideWith(() => controller),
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
            body: SizedBox.expand(
              child: TapZones(
                pageAtPosition: (position, size) {
                  final leftHalf = position.dx < size.width / 2;
                  return leftHalf == (direction == ReadingDirection.rtl)
                      ? 2
                      : 1;
                },
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('双页右键添加与移除命中页书签，菜单原位退场', (tester) async {
    final controller = await pumpSpread(tester);
    for (final (label, added) in [('添加第 3 页书签', true), ('移除第 3 页书签', false)]) {
      await tester.tapAt(
        const Offset(600, 300),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      final item = find.text(label, skipOffstage: false);
      final openedAt = tester.getTopLeft(item);
      await tester.tap(item);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(item, findsOneWidget);
      expect((tester.getTopLeft(item) - openedAt).distance, lessThan(8));
      expect(controller.writes, hasLength(added ? 0 : 1));
      if (added) {
        await confirmReaderBookmarkCover(tester);
      } else {
        await tester.pumpAndSettle();
        await tester.tap(find.text('移除'));
        await tester.pumpAndSettle();
      }
      expect(item, findsNothing);
      expect(controller.writes.last, (
        comicId: 1,
        chapterId: 10,
        pageIndex: 2,
        favorite: added,
      ));
    }
    expect(controller.writes, hasLength(2));
  });

  testWidgets('RTL 双页左侧长按映射第二张物理页', (tester) async {
    var vibrations = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') vibrations++;
        return null;
      },
    );
    final controller = await pumpSpread(
      tester,
      direction: ReadingDirection.rtl,
    );
    final gesture = await tester.startGesture(const Offset(200, 300));
    await tester.pump(
      secondaryTouchHoldDuration - const Duration(milliseconds: 1),
    );
    expect(vibrations, 0);
    expect(find.text('添加第 3 页书签'), findsNothing);
    // Natural finger jitter before the hold deadline does not create a crop.
    await gesture.moveBy(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 1));
    expect(vibrations, 1);
    expect(find.text('添加第 3 页书签'), findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(vibrations, 1);
    await tester.tap(find.text('添加第 3 页书签'));
    await confirmReaderBookmarkCover(tester);
    expect(controller.writes.single.pageIndex, 2);
    expect(controller.actions, isEmpty);
  });

  testWidgets('右键查看命中物理页台词，更新和复制原文始终绑定原章页', (tester) async {
    final texts = StreamController<PageOcrPageText>();
    addTearDown(texts.close);
    final recognized = Completer<void>();
    const target = (comicId: 1, chapterId: 10, page: 2);
    const original = '明天見！\n等你回來。';
    var refreshes = 0;
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = call.arguments['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final controller = await pumpSpread(
      tester,
      overrides: [
        pageOcrPageTextProvider.overrideWith((_, key) {
          expect(key, target);
          return texts.stream;
        }),
        pageOcrRefreshPageProvider.overrideWithValue((key) async {
          expect(key, target);
          refreshes++;
          await recognized.future;
        }),
      ],
    );
    await tester.tapAt(
      const Offset(600, 300),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看本页台词'));
    texts.add(
      const PageOcrPageText(status: PageOcrPageStatus.outdated, text: original),
    );
    await tester.pumpAndSettle();
    expect(find.text('第一章 · 第 3 页'), findsOneWidget);
    expect(find.text('旧版识别结果，等待更新'), findsOneWidget);
    final originalText = find.text(original);
    expect(originalText, findsOneWidget);
    expect(SelectionContainer.maybeOf(tester.element(originalText)), isNotNull);
    controller.navigate(chapterIndex: 1);
    await tester.pump();
    await tester.tap(find.text('复制全文'));
    await tester.pump();
    expect(copied, original);
    await tester.tap(find.text('重新识别'));
    await tester.pump();
    expect(find.text('正在识别…'), findsOneWidget);
    expect(refreshes, 1);
    recognized.complete();
    texts.add(
      const PageOcrPageText(
        status: PageOcrPageStatus.recognized,
        text: '我們明天見。',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('旧版识别结果，等待更新'), findsNothing);
    expect(find.text('我們明天見。'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('本页台词'), findsNothing);
  });

  testWidgets('RTL 双页触屏长按查看第二页，区分未识别与已识别空页', (tester) async {
    final texts = StreamController<PageOcrPageText>();
    addTearDown(texts.close);
    await pumpSpread(
      tester,
      direction: ReadingDirection.rtl,
      overrides: [
        pageOcrPageTextProvider.overrideWith((_, key) {
          expect(key, (comicId: 1, chapterId: 10, page: 2));
          return texts.stream;
        }),
        pageOcrRefreshPageProvider.overrideWithValue((key) async {
          texts.add(const PageOcrPageText(status: PageOcrPageStatus.empty));
        }),
      ],
    );
    final gesture = await tester.startGesture(const Offset(200, 300));
    await tester.pump(secondaryTouchHoldDuration);
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看本页台词'));
    texts.add(const PageOcrPageText(status: PageOcrPageStatus.pending));
    await tester.pumpAndSettle();
    expect(find.text('本页尚未识别'), findsOneWidget);
    expect(find.text('复制全文'), findsNothing);
    await tester.tap(find.text('识别本页'));
    await tester.pumpAndSettle();
    expect(find.text('本页未识别到文字'), findsOneWidget);
    expect(find.text('复制全文'), findsNothing);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });

  testWidgets('隐私漫画页面菜单保留书签并隐藏台词入口', (tester) async {
    await pumpSpread(tester, privateComic: true);
    await tester.tapAt(
      const Offset(600, 300),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('添加第 3 页书签'), findsOneWidget);
    expect(find.text('查看本页台词'), findsNothing);
  });

  testWidgets('换章后撤销仍作用原书原章原页', (tester) async {
    final controller = await pumpSpread(tester);
    await tester.tapAt(
      const Offset(600, 300),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加第 3 页书签'));
    await confirmReaderBookmarkCover(tester);
    controller.navigate(chapterIndex: 1);
    await tester.pump();
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(controller.writes.last, (
      comicId: 1,
      chapterId: 10,
      pageIndex: 2,
      favorite: false,
    ));
  });

  testWidgets('三区导航按整屏计算，不按双页各自划分', (tester) async {
    final controller = await pumpSpread(tester);
    await tester.tapAt(const Offset(300, 300));
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(controller.actions, [ReaderAction.toggleMenu]);
    expect(controller.writes, isEmpty);
  });

  testWidgets('自定义点击喜欢按触点选择物理页', (tester) async {
    final controller = await pumpSpread(
      tester,
      gestures: const GestureMapping(tapCenter: ReaderAction.favoritePage),
    );
    await tester.tapAt(const Offset(450, 300));
    await tester.pump(kDoubleTapTimeout);
    await confirmReaderBookmarkCover(tester);
    expect(controller.writes.single.pageIndex, 2);
    expect(controller.actions, isEmpty);
  });

  testWidgets('自定义双击喜欢按第二次触点选择物理页', (tester) async {
    final controller = await pumpSpread(
      tester,
      gestures: const GestureMapping(doubleTap: ReaderAction.favoritePage),
    );
    await tester.tapAt(const Offset(600, 300));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(600, 300));
    await confirmReaderBookmarkCover(tester);
    expect(controller.writes.single.pageIndex, 2);
    expect(controller.actions, isEmpty);
  });
}

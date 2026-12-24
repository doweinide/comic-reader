import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';

import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/settings/reader_settings_panel.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/tap_zones.dart';

import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

class _PairingController extends ReaderController {
  _PairingController({
    this.mode = ReaderMode.doublePage,
    this.direction = ReadingDirection.ltr,
    this.starts = const {},
    this.widePages = const {},
    this.correctionCount = 0,
    this.preview = false,
  });

  final ReaderMode mode;
  final ReadingDirection direction;
  final Set<int> starts;
  final Set<int> widePages;
  final int correctionCount;
  final bool preview;
  final writes =
      <({int comicId, int chapterId, String sourceKey, bool enabled})>[];
  final resets = <({int comicId, int chapterId})>[];
  final favorites = <({int chapterId, int pageIndex, bool favorite})>[];
  bool failSave = false;
  bool failReset = false;
  Completer<void>? pendingSave;
  Completer<void>? pendingReset;

  @override
  ReaderSession build() => ReaderSession(
    chapters: const [
      Chapter(id: 10, comicId: 1, title: '第一章', path: '/c1', sortKey: '1'),
      Chapter(id: 20, comicId: 1, title: '第二章', path: '/c2', sortKey: '2'),
    ],
    chapterIndex: 0,
    pages: [
      for (var i = 0; i < 5; i++)
        PageEntry(index: i, name: '$i.png', sourceKey: 'volume/scan-$i.png'),
    ],
    pageIndex: 1,
    previewPageIndex: preview ? 1 : null,
    pairingStartPages: starts,
    pairingCorrectionCount: correctionCount,
    widePages: widePages,
    config: ReaderConfig(mode: mode, direction: direction),
  );

  @override
  Future<void> setPairingStartAt({
    required int comicId,
    required int chapterId,
    required String sourceKey,
    required bool enabled,
  }) async {
    writes.add((
      comicId: comicId,
      chapterId: chapterId,
      sourceKey: sourceKey,
      enabled: enabled,
    ));
    await pendingSave?.future;
    if (failSave) throw StateError('test persistence failed');
  }

  @override
  Future<void> resetChapterPairing({
    required int comicId,
    required int chapterId,
  }) async {
    resets.add((comicId: comicId, chapterId: chapterId));
    await pendingReset?.future;
    if (failReset) throw StateError('test persistence failed');
  }

  @override
  Future<List<Bookmark>> bookmarksAt(
    int comicId,
    int chapterId,
    int page,
  ) async => const [];

  @override
  Future<void> setFavoritePageAt({
    required int comicId,
    required int chapterId,
    required int pageIndex,
    required bool favorite,
    Bookmark? restoreBookmark,
  }) async {
    favorites.add((
      chapterId: chapterId,
      pageIndex: pageIndex,
      favorite: favorite,
    ));
  }

  void navigate() => state = state.copyWith(chapterIndex: 1, pageIndex: 4);

  void previewCurrentPage() => state = state.copyWith(previewPageIndex: 1);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Future<void> pumpReader(
    WidgetTester tester,
    _PairingController controller, {
    bool settings = false,
    int? hitPage,
    bool knownSize = true,
  }) async {
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith(
          (ref, key) async => readerBookmarkPagePng,
        ),
        pageDimensionsProvider.overrideWith((ref, key) async {
          return controller.widePages.contains(key.$2)
              ? const Size(1600, 1000)
              : const Size(800, 1200);
        }),
      ],
    );
    addTearDown(container.dispose);
    if (knownSize) {
      await container.read(
        pageDimensionsProvider(('/c1', hitPage ?? 2)).future,
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: settings
                ? const ReaderSettingsPanel()
                : SizedBox.expand(
                    child: TapZones(
                      pageAtPosition: (position, size) {
                        if (hitPage != null) return hitPage;
                        final leftHalf = position.dx < size.width / 2;
                        return leftHalf ==
                                (controller.direction == ReadingDirection.rtl)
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
  }

  Future<void> openMenu(WidgetTester tester, {bool longPress = false}) async {
    final point = Offset(longPress ? 200 : 600, 300);
    if (longPress) {
      final gesture = await tester.startGesture(point);
      await tester.pump(secondaryTouchHoldDuration);
      await gesture.up();
    } else {
      await tester.tapAt(
        point,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
    }
    await tester.pumpAndSettle();
  }

  testWidgets('右键保留收藏并按命中的物理页来源建立配对', (tester) async {
    final controller = _PairingController();
    await pumpReader(tester, controller);
    await openMenu(tester);
    expect(find.text('添加第 3 页书签'), findsOneWidget);
    await tester.tap(find.text('从第 3 页重新配对'));
    await tester.pumpAndSettle();
    expect(controller.writes.single, (
      comicId: 1,
      chapterId: 10,
      sourceKey: 'volume/scan-2.png',
      enabled: true,
    ));
    expect(find.text('已从第 3 页重新配对'), findsOneWidget);
  });

  testWidgets('RTL 左侧长按建立第二张物理页的配对', (tester) async {
    final controller = _PairingController(direction: ReadingDirection.rtl);
    await pumpReader(tester, controller);
    await openMenu(tester, longPress: true);
    await tester.tap(find.text('从第 3 页重新配对'));
    await tester.pumpAndSettle();
    expect(controller.writes.single.sourceKey, 'volume/scan-2.png');
  });

  testWidgets('已有边界即使变成横图也可以清除', (tester) async {
    final controller = _PairingController(
      starts: {2},
      widePages: {2},
      correctionCount: 1,
    );
    await pumpReader(tester, controller);
    await openMenu(tester);
    expect(find.text('从第 3 页重新配对'), findsNothing);
    await tester.tap(find.text('清除此页配对校正'));
    await tester.pumpAndSettle();
    expect(controller.writes.single.enabled, isFalse);
    expect(find.text('已清除此页配对校正'), findsOneWidget);
  });

  testWidgets('横图、封面、未知尺寸均不添加新边界', (tester) async {
    for (final scenario in ['wide', 'cover', 'unknown']) {
      final controller = _PairingController(
        widePages: scenario == 'wide' ? {2} : {},
      );
      await pumpReader(
        tester,
        controller,
        hitPage: scenario == 'cover' ? 0 : 2,
        knownSize: scenario != 'unknown',
      );
      await openMenu(tester);
      expect(find.textContaining('重新配对'), findsNothing);
      expect(find.textContaining('添加第'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('只有有效双页且非预览时显示校正，收藏行为保留', (tester) async {
    for (final controller in [
      _PairingController(mode: ReaderMode.single),
      _PairingController(mode: ReaderMode.adaptive),
      _PairingController(preview: true),
    ]) {
      await pumpReader(tester, controller);
      await openMenu(tester);
      expect(find.text('从第 3 页重新配对'), findsNothing);
      await tester.tap(find.text('添加第 3 页书签'));
      await confirmReaderBookmarkCover(tester);
      expect(controller.favorites.single.pageIndex, 2);
      expect(controller.writes, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('原页进入预览也关闭已经打开的校正菜单', (tester) async {
    final controller = _PairingController();
    await pumpReader(tester, controller);
    await openMenu(tester);
    expect(find.text('从第 3 页重新配对'), findsOneWidget);
    controller.previewCurrentPage();
    await tester.pumpAndSettle();
    expect(find.text('从第 3 页重新配对'), findsNothing);
  });

  testWidgets('保存完成前不报成功，换章后仍提交捕获的来源标识', (tester) async {
    final controller = _PairingController()..pendingSave = Completer<void>();
    await pumpReader(tester, controller);
    await openMenu(tester);
    await tester.tap(find.text('从第 3 页重新配对'));
    await tester.pumpAndSettle();
    expect(find.text('已从第 3 页重新配对'), findsNothing);
    controller.navigate();
    controller.pendingSave!.complete();
    await tester.pumpAndSettle();
    expect(controller.writes.single.chapterId, 10);
    expect(controller.writes.single.sourceKey, 'volume/scan-2.png');
    expect(find.text('已从第 3 页重新配对'), findsOneWidget);
  });

  testWidgets('保存失败只显示失败反馈', (tester) async {
    final controller = _PairingController()..failSave = true;
    await pumpReader(tester, controller);
    await openMenu(tester);
    await tester.tap(find.text('从第 3 页重新配对'));
    await tester.pumpAndSettle();
    expect(find.text('保存配对校正失败，请重试'), findsOneWidget);
    expect(find.text('已从第 3 页重新配对'), findsNothing);
  });

  testWidgets('设置中未匹配校正仍计数并能按原章节重置', (tester) async {
    final controller = _PairingController(correctionCount: 2)
      ..pendingReset = Completer<void>();
    await pumpReader(tester, controller, settings: true);
    expect(find.text('本章配对校正 2 处'), findsOneWidget);
    await tester.ensureVisible(find.text('重置本章配对'));
    await tester.tap(find.text('重置本章配对'));
    await tester.pumpAndSettle();
    expect(find.text('已重置该章配对'), findsNothing);
    controller.navigate();
    controller.pendingReset!.complete();
    await tester.pumpAndSettle();
    expect(controller.resets.single, (comicId: 1, chapterId: 10));
    expect(find.text('已重置该章配对'), findsOneWidget);
  });

  testWidgets('自动双页窄窗也允许重置已有校正，失败不假报成功', (tester) async {
    final controller = _PairingController(
      mode: ReaderMode.adaptive,
      correctionCount: 1,
    )..failReset = true;
    await pumpReader(tester, controller, settings: true);
    await tester.ensureVisible(find.text('重置本章配对'));
    await tester.tap(find.text('重置本章配对'));
    await tester.pumpAndSettle();
    expect(find.text('重置配对失败，请重试'), findsOneWidget);
    expect(find.text('已重置该章配对'), findsNothing);
  });
}

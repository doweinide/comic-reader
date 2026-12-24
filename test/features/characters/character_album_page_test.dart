import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/characters/application/character_analysis_controller.dart';
import 'package:flutter_starter/features/characters/data/local/keys/character_storage_keys.dart';
import 'package:flutter_starter/features/characters/domain/character_inference.dart';
import 'package:flutter_starter/features/characters/domain/character_models.dart';
import 'package:flutter_starter/features/characters/domain/character_repository.dart';
import 'package:flutter_starter/features/characters/presentation/pages/character_album_page.dart';
import 'package:flutter_starter/features/characters/presentation/providers/character_providers.dart';
import 'package:flutter_starter/features/characters/presentation/widgets/character_cards.dart';
import 'package:flutter_starter/features/characters/presentation/widgets/character_dialogs.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/repositories/chapter_repository.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/scan_controller.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/reader_bookmark_cover.dart';

CharacterAppearance _appearance(
  int id, {
  int? groupId = 1,
  String chapterTitle = '第一话',
}) => CharacterAppearance(
  id: id,
  comicId: 1,
  chapterId: 2,
  chapterTitle: chapterTitle,
  chapterPath: '/comic/chapter',
  page: 0,
  sourceKey: 'face.png',
  sourceRevision: sha256.convert(readerBookmarkPagePng).toString(),
  modelVersion: 'test',
  box: const CharacterBox(left: 0, top: 0, width: 1, height: 1),
  confidence: .95,
  manuallyAssigned: false,
  groupId: groupId,
  thumbnail: readerBookmarkPagePng,
);

class _Repository implements CharacterRepository {
  List<CharacterGroup> groups = [];
  List<CharacterAppearance> appearances = [];
  final changed = StreamController<void>.broadcast();
  final offsets = <int>[];
  final thumbnailBatches = <List<int>>[];
  int? failOffset;
  bool failThumbnails = false;
  Completer<void>? nextPage;
  final moves = <(int, int?)>[];
  final batchMoves = <(Set<int>, int?)>[];
  final merges = <(int, int)>[];
  int groupSubscriptions = 0;

  @override
  Stream<List<CharacterGroup>> watchGroups(int comicId) async* {
    groupSubscriptions++;
    yield groups;
    await for (final _ in changed.stream) {
      yield groups;
    }
  }

  @override
  Stream<int> watchUnassignedCount(int comicId) async* {
    yield appearances.where((a) => a.groupId == null).length;
    await for (final _ in changed.stream) {
      yield appearances.where((a) => a.groupId == null).length;
    }
  }

  @override
  Stream<List<CharacterAppearance>> watchAppearances(
    int comicId, {
    int? groupId,
    bool unassignedOnly = false,
    int limit = 200,
    int offset = 0,
    bool includeThumbnails = true,
  }) async* {
    offsets.add(offset);
    if (offset == failOffset) throw StateError('读取失败');
    if (offset > 0 && nextPage != null) await nextPage!.future;
    List<CharacterAppearance> filtered() => appearances
        .where(
          (a) => unassignedOnly
              ? a.groupId == null
              : groupId == null || a.groupId == groupId,
        )
        .skip(offset)
        .take(limit)
        .toList();
    yield filtered();
    await for (final _ in changed.stream) {
      yield filtered();
    }
  }

  @override
  Future<Map<int, Uint8List>> readAppearanceThumbnails(
    int comicId,
    List<int> ids,
  ) async {
    thumbnailBatches.add(ids);
    if (failThumbnails) throw StateError('缩略图读取失败');
    return {for (final id in ids) id: readerBookmarkPagePng};
  }

  @override
  Future<void> renameGroup(int comicId, int groupId, String name) async {
    groups = [
      for (final g in groups)
        CharacterGroup(
          id: g.id,
          comicId: g.comicId,
          name: g.id == groupId ? name : g.name,
          appearanceCount: g.appearanceCount,
          cover: g.cover,
        ),
    ];
    changed.add(null);
  }

  @override
  Future<void> createGroupWithAppearances(
    int comicId,
    String name,
    Iterable<int> appearanceIds,
  ) async {
    final ids = appearanceIds.toSet();
    final groupId =
        groups.fold<int>(0, (last, group) {
          return group.id > last ? group.id : last;
        }) +
        1;
    final cover = appearances.firstWhere((a) => ids.contains(a.id));
    groups = [
      ...groups,
      CharacterGroup(
        id: groupId,
        comicId: comicId,
        name: name,
        appearanceCount: ids.length,
        cover: cover,
      ),
    ];
    await moveAppearances(comicId, ids, groupId);
  }

  @override
  Future<void> moveAppearance(int comicId, int appearanceId, int? groupId) =>
      moveAppearances(comicId, [appearanceId], groupId);

  @override
  Future<void> moveAppearances(
    int comicId,
    Iterable<int> appearanceIds,
    int? groupId,
  ) async {
    final ids = appearanceIds.toSet();
    batchMoves.add((ids, groupId));
    moves.addAll(ids.map((id) => (id, groupId)));
    appearances = [
      for (final a in appearances)
        ids.contains(a.id) ? _appearance(a.id, groupId: groupId) : a,
    ];
    changed.add(null);
  }

  @override
  Future<void> mergeGroups(
    int comicId,
    int sourceGroupId,
    int targetGroupId,
  ) async {
    merges.add((sourceGroupId, targetGroupId));
    groups = groups.where((g) => g.id != sourceGroupId).toList();
    appearances = [
      for (final a in appearances)
        a.groupId == sourceGroupId
            ? _appearance(a.id, groupId: targetGroupId)
            : a,
    ];
    changed.add(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Unused
    implements ComicRepository, ChapterRepository, CharacterInferenceLoader {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Source implements ComicSource, ReaderEngine {
  Uint8List bytes = readerBookmarkPagePng;
  @override
  ComicSource sourceFor(String chapterPath) => this;
  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => [
    const PageEntry(index: 3, name: 'face.png', sourceKey: 'face.png'),
  ];
  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async => bytes;
  @override
  Future<void> dispose() async {}
}

class _Controller extends CharacterAnalysisController {
  _Controller(_Repository repo, _Source source)
    : super(
        characterRepository: () => repo,
        comics: _Unused(),
        chapters: _Unused(),
        reader: source,
        loader: _Unused(),
        privacyUnlocked: () => false,
      );
  int starts = 0;
  int cancels = 0;
  bool get running => state.busy;
  void showState(CharacterAnalysisState next) => state = next;
  @override
  Future<void> start(int comicId) async {
    starts++;
    state = CharacterAnalysisState(
      comicId: comicId,
      phase: CharacterAnalysisPhase.analyzing,
      message: '正在分析',
      totalPages: 4,
    );
  }

  @override
  void cancel({int? comicId}) {
    if (!mounted) return;
    cancels++;
    state = CharacterAnalysisState(
      comicId: comicId,
      phase: CharacterAnalysisPhase.cancelled,
      message: '已停止',
    );
  }
}

Future<(_Controller, GoRouter)> _pump(
  WidgetTester tester,
  _Repository repo, {
  double width = 390,
  double textScale = 1,
  bool private = false,
  bool shell = false,
  ValueChanged<String>? onSearch,
  _Source? source,
  LocalStorage? storage,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final reader = source ?? _Source();
  final controller = _Controller(repo, reader);
  if (storage == null) {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
  }
  final album = GoRoute(
    path: AppRoutes.comicCharacters,
    builder: (_, _) => const CharacterAlbumPage(comicId: 1),
  );
  final router = GoRouter(
    initialLocation: AppRoutes.comicCharactersPath(1),
    routes: [
      if (shell)
        StatefulShellRoute.indexedStack(
          builder: (_, _, navigation) => Scaffold(body: navigation),
          branches: [
            StatefulShellBranch(
              initialLocation: AppRoutes.comicCharactersPath(1),
              routes: [album],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/settings',
                  builder: (_, _) => const Scaffold(body: Text('设置页')),
                ),
              ],
            ),
          ],
        )
      else
        album,
      GoRoute(
        path: AppRoutes.library,
        builder: (_, _) => const Scaffold(body: Text('书架主页')),
      ),
      GoRoute(
        path: '/reader/:comicId',
        builder: (_, state) {
          final loc = state.extra as ({int chapterId, int page});
          return Scaffold(body: Text('原页 ${loc.chapterId}:${loc.page}'));
        },
      ),
      GoRoute(
        path: AppRoutes.comicDetail,
        builder: (_, _) => const Scaffold(body: Text('漫画详情')),
      ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(repo.changed.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        comicByIdProvider(1).overrideWith(
          (_) => Stream.value(
            Comic(
              id: 1,
              title: '测试漫画',
              sortKey: 'test',
              sourcePath: '/comic',
              isPrivate: private,
            ),
          ),
        ),
        characterRepositoryProvider.overrideWithValue(repo),
        characterAnalysisProvider.overrideWith((_) => controller),
        missingComicSourcesProvider.overrideWith((_) => Stream.value(<int>{})),
        readerEngineProvider.overrideWithValue(reader),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) {
          final page = MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
          return withForuiTheme(
            context,
            onSearch == null
                ? page
                : AppPageActions(
                    onSearch: onSearch,
                    onToggleTheme: () {},
                    child: page,
                  ),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (controller, router);
}

Finder _faceCard(int id) => find.byKey(ValueKey('character-appearance-$id'));

Finder _faceImage(int id) => find.descendant(
  of: _faceCard(id),
  matching: find.byType(CharacterThumbnail),
);

Finder _groupImage(int id) => find.descendant(
  of: find.byKey(ValueKey('character-group-$id')),
  matching: find.byType(CharacterThumbnail),
);

Finder _dropTarget(int? id) =>
    find.byKey(ValueKey('character-drop-target-$id'));

Future<void> _clickFace(WidgetTester tester, int id) async {
  await tester.tapAt(
    tester.getCenter(_faceImage(id)),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
}

void main() {
  test('分析时持续显示新增角色、已有角色出场数与待确认画面，进度变化不重订阅', () async {
    final repo = _Repository();
    final controller = _Controller(repo, _Source());
    final container = ProviderContainer(
      overrides: [
        characterRepositoryProvider.overrideWithValue(repo),
        characterAnalysisProvider.overrideWith((_) => controller),
      ],
    );
    addTearDown(repo.changed.close);
    addTearDown(container.dispose);
    final groups = characterGroupsProvider(1);
    final count = characterUnassignedCountProvider(1);
    final appearances = characterAppearancesProvider((
      comicId: 1,
      groupId: null,
      unassignedOnly: true,
      limit: 80,
      offset: 0,
    ));
    container.listen(groups, (_, _) {});
    container.listen(count, (_, _) {});
    container.listen(appearances, (_, _) {});

    void setResults(int size) {
      repo.groups = [
        for (var i = 1; i <= size; i++)
          CharacterGroup(
            id: i,
            comicId: 1,
            name: '角色 $i',
            appearanceCount: size - i + 1,
          ),
      ];
      repo.appearances = [
        for (var i = 1; i <= size; i++) _appearance(i, groupId: null),
      ];
      repo.changed.add(null);
    }

    void progress(int completed) => controller.showState(
      CharacterAnalysisState(
        comicId: 1,
        phase: CharacterAnalysisPhase.analyzing,
        completedPages: completed,
        totalPages: 200,
      ),
    );

    Future<void> expectSize(int size) async {
      await container.pump();
      final items = await container.read(groups.future);
      expect(items, hasLength(size));
      if (size > 0) expect(items.first.appearanceCount, size);
      expect(await container.read(count.future), size);
      expect((await container.read(appearances.future)).length, size);
    }

    await expectSize(0);
    progress(0);
    await expectSize(0);
    await Future<void>.delayed(Duration.zero);
    for (var page = 1; page <= 3; page++) {
      setResults(page);
      progress(page);
      await expectSize(page);
    }
    progress(64);
    await expectSize(3);
    expect(repo.groupSubscriptions, 1);
    expect(repo.offsets, [0]);
    controller.cancel(comicId: 1);
    setResults(4);
    await expectSize(4);
  });

  testWidgets('桌面角色分析按钮与搜索框等高，悬停时保持对齐', (tester) async {
    final repo = _Repository()
      ..groups = [
        const CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
        ),
      ];
    await _pump(tester, repo, width: 1440, onSearch: (_) {});
    final analysis = find.widgetWithText(UiButton, '继续分析');
    final search = find.descendant(
      of: find.byType(AppHeaderControls),
      matching: find.byType(UiSearchField),
    );
    final actionRect = tester.getRect(analysis);
    final searchRect = tester.getRect(search);
    expect(actionRect.height, UiControlSize.regular.extent);
    expect(searchRect.height, actionRect.height);
    expect(searchRect.center.dy, actionRect.center.dy);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: actionRect.topLeft + const Offset(6, 6));
    await tester.pumpAndSettle();
    expect(tester.getRect(analysis), actionRect);
    expect(tester.getRect(search), searchRect);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 1000.0]) {
    testWidgets('角色相册 $width 宽度显示分析说明和可停止任务', (tester) async {
      final repo = _Repository();
      final (controller, _) = await _pump(
        tester,
        repo,
        width: width,
        textScale: 1.6,
      );
      expect(find.textContaining('155 MiB'), findsOneWidget);
      await tester.tap(find.text('待确认 0'));
      await tester.pumpAndSettle();
      final firstUse = find.byKey(const ValueKey('character-album-first-use'));
      expect(
        find.descendant(of: firstUse, matching: find.text('开始分析')),
        findsOneWidget,
      );
      expect(find.text('开始分析'), findsOneWidget);
      expect(find.textContaining('155 MiB'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('character-role-target-list')),
        findsNothing,
      );
      expect(controller.starts, 0);
      await tester.tap(find.text('开始分析'));
      await tester.pump();
      expect(controller.starts, 1);
      expect(find.text('停止分析'), findsOneWidget);
      await tester.tap(find.text('停止分析'));
      await tester.pumpAndSettle();
      expect(controller.cancels, 1);
      expect(find.text('继续分析'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('隐私锁定时不订阅角色或泄漏漫画名称', (tester) async {
    final repo = _Repository();
    await _pump(tester, repo, private: true);
    expect(find.textContaining('解锁'), findsOneWidget);
    expect(find.text('测试漫画'), findsNothing);
    expect(repo.groupSubscriptions, 0);
    expect(find.text('开始分析'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('切换Shell分支后角色分析保持运行', (tester) async {
    final repo = _Repository();
    final (controller, router) = await _pump(tester, repo, shell: true);
    await tester.tap(find.text('开始分析'));
    await tester.pump();
    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('设置页'), findsOneWidget);
    expect(
      find.byType(CharacterAlbumPage, skipOffstage: false),
      findsOneWidget,
    );
    expect(controller.cancels, 0);
    expect(controller.running, isTrue);
    router.go(AppRoutes.comicCharactersPath(1));
    await tester.pumpAndSettle();
    expect(find.text('停止分析'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面面包屑可回到漫画详情和书架，离开相册后分析仍运行', (tester) async {
    final repo = _Repository();
    final (controller, router) = await _pump(tester, repo, width: 1200);
    await tester.tap(find.text('开始分析'));
    await tester.pump();
    await tester.tap(find.text('测试漫画'));
    await tester.pumpAndSettle();
    expect(find.text('漫画详情'), findsOneWidget);
    expect(find.byType(CharacterAlbumPage, skipOffstage: false), findsNothing);
    expect(controller.cancels, 0);
    expect(controller.running, isTrue);
    router.go(AppRoutes.comicCharactersPath(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    expect(find.text('书架主页'), findsOneWidget);
    expect(controller.cancels, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('单卷书名只在页头显示，分析进度在宽屏与操作并排，窄屏移到标签下', (tester) async {
    final repo = _Repository()
      ..appearances = [
        for (var id = 1; id <= 2; id++)
          _appearance(id, groupId: null, chapterTitle: '测试漫画'),
      ];
    final (controller, _) = await _pump(tester, repo, width: 1378);
    await tester.tap(find.text('待确认 2'));
    await tester.pumpAndSettle();
    final viewport = find.byKey(const ValueKey('character-album-viewport'));
    final initial = tester.getRect(viewport);
    expect(find.text('测试漫画'), findsOneWidget);
    expect(find.text('第 1 页'), findsNWidgets(2));
    expect(find.byTooltip('打开原页 · 测试漫画'), findsNWidgets(2));
    controller.showState(
      const CharacterAnalysisState(
        comicId: 1,
        phase: CharacterAnalysisPhase.analyzing,
        message: '测试漫画 · 第 176 页',
        completedPages: 175,
        totalPages: 234,
        detectedFaces: 709,
      ),
    );
    await tester.pumpAndSettle();
    final progress = find.byType(LinearProgressIndicator);
    expect(tester.widget<LinearProgressIndicator>(progress).value, 175 / 234);
    expect(find.text('测试漫画 · 第 176 页'), findsNothing);
    expect(find.text('709 处面孔'), findsOneWidget);
    expect(find.text('全选已加载'), findsNothing);
    expect(
      tester.getRect(progress).right,
      lessThan(tester.getRect(find.text('停止分析')).left),
    );
    expect(tester.getRect(viewport), initial);
    tester.view.physicalSize = const Size(390, 760);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(progress).top,
      greaterThan(tester.getRect(find.text('待确认 2')).bottom),
    );
    expect(
      tester.getRect(progress).bottom,
      lessThan(tester.getRect(viewport).top),
    );
    expect(tester.getSize(_faceImage(1)).width, inInclusiveRange(100, 118));
    tester.view.physicalSize = const Size(1378, 900);
    controller.showState(
      const CharacterAnalysisState(
        comicId: 1,
        phase: CharacterAnalysisPhase.completed,
        message: '分析完成，已检查 234 页',
        completedPages: 234,
        totalPages: 234,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('分析完成，已检查 234 页'), findsOneWidget);
    expect(tester.getRect(viewport), initial);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('暂停保留进度，跳过页面明确提示且可重试', (tester) async {
    final repo = _Repository();
    final (controller, _) = await _pump(tester, repo);
    controller.showState(
      const CharacterAnalysisState(
        comicId: 1,
        phase: CharacterAnalysisPhase.analyzing,
        message: '正在分析第二章',
        paused: true,
        completedPages: 3,
        skippedPages: 1,
        totalPages: 10,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('分析已暂停，回到应用后会继续'), findsOneWidget);
    expect(find.textContaining('已跳过 1 页'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .4,
    );
    controller.showState(
      const CharacterAnalysisState(
        comicId: 1,
        phase: CharacterAnalysisPhase.completed,
        message: '分析完成，已跳过 1 页，可再次分析重试。',
        completedPages: 9,
        skippedPages: 1,
        totalPages: 10,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试分析'), findsOneWidget);
    expect(find.textContaining('已跳过 1 页'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('角色可改名，错分面孔可移到待确认并重新指定', (tester) async {
    final repo = _Repository()
      ..appearances = [_appearance(1)]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
          cover: _appearance(1),
        ),
      ];
    await _pump(tester, repo);
    await tester.tap(find.text('角色 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('改名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), '小明');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('小明'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FItem, '移到待确认'));
    await tester.pumpAndSettle();
    expect(repo.moves, [(1, null)]);
    await tester.tap(find.text('全部角色 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('待确认 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FItem, '指定角色'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('character-choice-1')));
    await tester.pumpAndSettle();
    expect(repo.moves.last, (1, 1));
    expect(find.text('没有待确认的面孔'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('角色出场接近末尾自动追加，保留原有项目且不重复读取首批缩略图', (tester) async {
    final repo = _Repository()
      ..appearances = List.generate(81, (i) => _appearance(i))
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 81,
          cover: _appearance(0),
        ),
      ];
    await _pump(tester, repo, width: 1000);
    await tester.tap(find.text('角色 1'));
    await tester.pumpAndSettle();
    expect(repo.offsets, [0]);
    expect(
      find.byType(CharacterAppearanceCard).evaluate().length,
      lessThan(80),
    );
    expect(find.text('加载更多'), findsNothing);
    expect(repo.thumbnailBatches.single, hasLength(80));
    repo.changed.add(null);
    await tester.pumpAndSettle();
    expect(repo.thumbnailBatches, hasLength(1));
    final grid = find.byKey(const ValueKey('character-appearance-grid'));
    final scroll = tester.widget<CustomScrollView>(grid).controller!;
    final before = scroll.position.maxScrollExtent;
    scroll.jumpTo(before - 150);
    await tester.pumpAndSettle();
    expect(repo.offsets, [0, 80]);
    expect(repo.thumbnailBatches.map((b) => b.first), [0, 80]);
    expect(scroll.offset, closeTo(before - 150, .1));
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(_faceImage(80), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('待确认连续翻页只发一个在途请求，精确整页停止，回滚后保留已选', (tester) async {
    final gate = Completer<void>();
    final repo = _Repository()
      ..appearances = List.generate(240, (i) => _appearance(i, groupId: null))
      ..nextPage = gate;
    await _pump(tester, repo);
    await tester.tap(find.text('待确认 240'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('character-appearance-grid'));
    final scroll = tester.widget<CustomScrollView>(grid).controller!;
    await tester.tapAt(tester.getCenter(_faceImage(0)));
    await tester.pumpAndSettle();
    expect(repo.offsets, [0]);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    scroll.jumpTo(scroll.position.maxScrollExtent - 30);
    await tester.pump();
    expect(repo.offsets, [0, 80]);
    expect(_faceImage(79), findsOneWidget);
    expect(find.text('已选 1 项'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    expect(repo.offsets, [0, 80, 160]);
    expect(_faceImage(239), findsOneWidget);
    expect(repo.thumbnailBatches.map((page) => page.first), [0, 80, 160]);
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(repo.thumbnailBatches.last.first, 0);
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(_faceImage(0), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('列表向上滑动会预取，切换标签后旧请求不会改变新视图', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setString(CharacterStorageKeys.appearanceLayout, 'list');
    final gate = Completer<void>();
    final repo = _Repository()
      ..appearances = List.generate(161, (i) => _appearance(i, groupId: null))
      ..nextPage = gate;
    await _pump(tester, repo, storage: storage);
    await tester.tap(find.text('待确认 161'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('character-appearance-grid'));
    final scroll = tester.widget<CustomScrollView>(grid).controller!;
    expect(
      tester.getRect(_faceImage(1)).top,
      greaterThan(tester.getRect(_faceImage(0)).bottom),
    );
    scroll.jumpTo(
      scroll.position.maxScrollExtent - scroll.position.viewportDimension - 100,
    );
    await tester.pumpAndSettle();
    expect(repo.offsets, [0]);
    await tester.drag(grid, const Offset(0, -240));
    await tester.pump();
    await tester.pump();
    expect(repo.offsets, [0, 80]);
    await tester.tap(find.text('全部角色 0'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(grid, findsNothing);
    expect(find.text('整理待确认画面'), findsOneWidget);
    expect(repo.offsets, [0, 80]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('视口变大时自动补足下一批，无需先滚动', (tester) async {
    final repo = _Repository()
      ..appearances = List.generate(96, (i) => _appearance(i, groupId: null));
    await _pump(tester, repo);
    await tester.tap(find.text('待确认 96'));
    await tester.pumpAndSettle();
    expect(repo.offsets, [0]);
    tester.view.physicalSize = const Size(1800, 1500);
    await tester.pumpAndSettle();
    expect(repo.offsets, [0, 80]);
    expect(find.text('加载更多'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分页失败停止追加并允许原位重试', (tester) async {
    final repo = _Repository()
      ..appearances = List.generate(81, (i) => _appearance(i, groupId: null))
      ..failOffset = 80;
    await _pump(tester, repo);
    await tester.tap(find.text('待确认 81'));
    await tester.pumpAndSettle();
    final grid = find.byKey(const ValueKey('character-appearance-grid'));
    final scroll = tester.widget<CustomScrollView>(grid).controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(repo.offsets, [0, 80]);
    expect(_faceImage(79), findsOneWidget);
    final retry = find.text('读取失败，点击重试');
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    repo.failOffset = null;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(repo.offsets, [0, 80, 80]);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(_faceImage(80), findsOneWidget);
    expect(retry, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('缩略图批次可单独重试，成功后恢复选择且不重新请求分页', (tester) async {
    final repo = _Repository()
      ..appearances = [
        _appearance(1, groupId: null),
        _appearance(2, groupId: null),
      ]
      ..failThumbnails = true;
    await _pump(tester, repo);
    await tester.tap(find.text('待确认 2'));
    await tester.pumpAndSettle();
    final retry = find.byTooltip('缩略图读取失败，点击重试');
    expect(retry, findsNWidgets(2));
    repo.failThumbnails = false;
    await tester.tap(retry.first);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(repo.offsets, [0]);
    expect(repo.thumbnailBatches, [
      [1, 2],
      [1, 2],
    ]);
    await tester.tapAt(tester.getCenter(_faceImage(2)));
    await tester.pump();
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('合并角色需确认并切换到目标角色', (tester) async {
    final repo = _Repository()
      ..appearances = [_appearance(1)]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
          cover: _appearance(1),
        ),
        const CharacterGroup(
          id: 2,
          comicId: 1,
          name: '目标角色',
          appearanceCount: 0,
        ),
      ];
    await _pump(tester, repo);
    await tester.tap(find.text('角色 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('合并角色'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('character-choice-2')));
    await tester.pumpAndSettle();
    expect(repo.merges, isEmpty);
    await tester.tap(find.text('合并'));
    await tester.pumpAndSettle();
    expect(repo.merges, [(1, 2)]);
    expect(find.text('目标角色'), findsOneWidget);
    expect(find.text('第 1 页'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('待确认支持修饰键多选并拖入有头像的角色分类', (tester) async {
    final repo = _Repository()
      ..appearances = [
        for (var id = 1; id <= 4; id++) _appearance(id, groupId: null),
      ]
      ..groups = [
        CharacterGroup(
          id: 5,
          comicId: 1,
          name: '目标角色',
          appearanceCount: 1,
          cover: _appearance(5, groupId: 5),
        ),
      ];
    await _pump(tester, repo, width: 1100);
    await tester.tap(find.text('待确认 4'));
    await tester.pumpAndSettle();
    final target = _dropTarget(5);
    final avatar = find.descendant(
      of: target,
      matching: find.byType(CharacterThumbnail),
    );
    expect(
      tester.widget<CharacterThumbnail>(avatar).bytes,
      readerBookmarkPagePng,
    );
    expect(
      tester.getCenter(_faceImage(1)).dx,
      lessThan(tester.getCenter(target).dx),
    );
    final more = find.descendant(
      of: _faceCard(1),
      matching: find.byTooltip('更多操作'),
    );
    expect(more.hitTestable(), findsNothing);
    final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: tester.getCenter(_faceImage(1)));
    await tester.pumpAndSettle();
    expect(more.hitTestable(), findsOneWidget);
    await hover.removePointer();
    await tester.pumpAndSettle();

    await _clickFace(tester, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await _clickFace(tester, 3);
    expect(find.text('已选 2 项'), findsOneWidget);
    await _clickFace(tester, 3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(find.text('已选 1 项'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _clickFace(tester, 1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('已选 3 项'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(find.text('已选 4 项'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('已选 4 项'), findsNothing);

    await _clickFace(tester, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _clickFace(tester, 2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('已选 2 项'), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    Future<void> dragToTarget() async {
      await mouse.down(tester.getCenter(_faceImage(1)));
      await mouse.moveBy(const Offset(28, 0));
      await tester.pump();
      await mouse.moveTo(tester.getCenter(target));
      await tester.pump();
    }

    await dragToTarget();
    expect(find.text('2 张面孔'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(repo.batchMoves, isEmpty);
    expect(find.text('全选已加载'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('character-assign-selection')),
      findsNothing,
    );

    await _clickFace(tester, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _clickFace(tester, 2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await dragToTarget();
    expect(repo.batchMoves, isEmpty);
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();

    expect(repo.batchMoves, hasLength(1));
    expect(repo.batchMoves.single.$1, {1, 2});
    expect(repo.batchMoves.single.$2, 5);
    expect(_faceCard(1), findsNothing);
    expect(_faceCard(3), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('角色出场可批量改归属，并保留原页入口', (tester) async {
    final repo = _Repository()
      ..appearances = [for (var id = 1; id <= 3; id++) _appearance(id)]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '原角色',
          appearanceCount: 3,
          cover: _appearance(1),
        ),
        CharacterGroup(
          id: 2,
          comicId: 1,
          name: '目标角色',
          appearanceCount: 1,
          cover: _appearance(4, groupId: 2),
        ),
      ];
    await _pump(tester, repo, width: 1100);
    await tester.tap(find.text('原角色'));
    await tester.pumpAndSettle();
    expect(_dropTarget(1), findsNothing);
    expect(_dropTarget(null), findsOneWidget);

    await _clickFace(tester, 1);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _clickFace(tester, 2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(_dropTarget(2));
    await tester.pumpAndSettle();
    expect(repo.batchMoves, hasLength(1));
    expect(repo.batchMoves.single.$1, {1, 2});
    expect(repo.batchMoves.single.$2, 2);
    expect(_faceCard(1), findsNothing);
    expect(_faceCard(3), findsOneWidget);

    await tester.tap(_dropTarget(2));
    await tester.pumpAndSettle();
    expect(_dropTarget(1), findsOneWidget);
    expect(_faceCard(1), findsOneWidget);
    expect(_faceCard(2), findsOneWidget);
    expect(_faceCard(3), findsNothing);

    await tester.tap(
      find.descendant(of: _faceCard(1), matching: find.text('第 1 页')),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('原页 2:3'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('待确认可从空白处框选，Ctrl 框选反选且 Esc 恢复', (tester) async {
    final repo = _Repository()
      ..appearances = [
        for (var id = 1; id <= 4; id++) _appearance(id, groupId: null),
      ];
    await _pump(tester, repo, width: 1100);
    await tester.tap(find.text('待确认 4'));
    await tester.pumpAndSettle();
    final viewport = find.byKey(const ValueKey('character-appearance-grid'));
    final first = tester.getRect(_faceCard(1));
    final origin = Offset(tester.getTopLeft(viewport).dx + 4, first.top + 4);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: origin);
    await mouse.down(origin);
    await mouse.moveTo(tester.getCenter(_faceImage(2)));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    expect(find.text('已选 2 项'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await mouse.moveTo(origin);
    await mouse.down(origin);
    await mouse.moveTo(tester.getCenter(_faceImage(1)));
    await tester.pump();
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await mouse.up();
    await mouse.removePointer();
    await tester.pump();
    expect(find.text('已选 2 项'), findsOneWidget);

    await tester.tapAt(origin, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.tap(find.text('全选已加载'));
    await tester.pumpAndSettle();
    expect(find.text('已选 4 项'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('全选已加载'), findsOneWidget);
    expect(repo.batchMoves, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('小屏大字号下角色总览保留分析和搜索入口，角色名与数量分行', (tester) async {
    final repo = _Repository()
      ..groups = [
        for (var id = 1; id <= 13; id++)
          CharacterGroup(
            id: id,
            comicId: 1,
            name: '角色 $id',
            appearanceCount: 153,
          ),
      ]
      ..appearances = List.generate(436, (i) => _appearance(i, groupId: null));
    await _pump(tester, repo, width: 320, textScale: 1.6);
    expect(find.text('继续分析').hitTestable(), findsOneWidget);
    expect(find.byTooltip('搜索角色名').hitTestable(), findsOneWidget);
    expect(
      tester.getRect(find.text('153 处出场').first).top,
      greaterThanOrEqualTo(tester.getRect(find.text('角色 1')).bottom),
    );
    await tester.tap(find.text('待确认 436'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(_faceImage(0)));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('手机总览用圆角方图，页签紧凑靠左，长名称与出场数分行', (tester) async {
    final repo = _Repository()
      ..groups = [
        for (var id = 1; id <= 13; id++)
          CharacterGroup(
            id: id,
            comicId: 1,
            name: '角色 $id',
            appearanceCount: id == 1 ? 153 : id,
            cover: _appearance(id),
          ),
      ];
    await _pump(tester, repo, width: 568);
    final first = tester.getRect(_groupImage(1));
    expect(tester.getRect(_groupImage(4)).top, first.top);
    expect(tester.getRect(_groupImage(5)).top, greaterThan(first.bottom));
    expect(
      tester.getRect(_groupImage(2)).left - first.right,
      greaterThanOrEqualTo(16),
    );
    expect(
      find.ancestor(of: _groupImage(1), matching: find.byType(ClipRRect)),
      findsWidgets,
    );
    final pending = tester.getRect(find.text('待确认 0'));
    expect(
      pending.left - tester.getRect(find.text('全部角色 13')).right,
      lessThan(40),
    );
    expect(
      pending.right,
      lessThan(tester.getRect(find.byTooltip('搜索角色名')).left),
    );
    expect(
      tester.getCenter(find.text('153')).dy,
      closeTo(tester.getCenter(find.text('角色 1')).dy, 1),
    );
    await tester.tap(find.text('153'));
    await tester.pumpAndSettle();
    expect(find.text('153 处出场'), findsOneWidget);
    await tester.tap(find.text('全部角色 13'));
    await tester.pumpAndSettle();
    repo.groups[0] = const CharacterGroup(
      id: 1,
      comicId: 1,
      name: '小林同学的朋友',
      appearanceCount: 153,
    );
    repo.changed.add(null);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('153 处出场')).top,
      greaterThanOrEqualTo(tester.getRect(find.text('小林同学的朋友')).bottom),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('角色总览和待确认共用固定全宽页头与视口', (tester) async {
    final repo = _Repository()
      ..appearances = [
        for (var id = 1; id <= 60; id++) _appearance(id, groupId: null),
      ]
      ..groups = [
        for (var id = 1; id <= 12; id++)
          CharacterGroup(
            id: id,
            comicId: 1,
            name: '角色 $id',
            appearanceCount: id,
            cover: _appearance(id),
          ),
      ];
    await _pump(tester, repo, width: 1440);
    final header = find.byKey(const ValueKey('character-album-header'));
    final viewport = find.byKey(const ValueKey('character-album-viewport'));
    final allRoles = find.text('全部角色 12');
    final pending = find.text('待确认 60');
    final grid = find.byKey(const ValueKey('character-appearance-grid'));
    final title = find.byKey(const ValueKey('character-album-book-title'));
    final name = find.text('角色 1');
    final count = find.text('1 处出场');
    List<Object> sharedGeometry() => [
      for (final finder in [header, viewport, title, find.text('继续分析')])
        tester.getRect(finder),
      // The active font weight can change text width with platform fonts.
      tester.getCenter(allRoles).dy,
      tester.getCenter(pending).dy,
    ];

    expect(find.text('角色相册'), findsOneWidget);
    expect(find.text('测试漫画'), findsOneWidget);
    expect(tester.getRect(header).top, lessThanOrEqualTo(90));
    final wide = tester.getRect(_groupImage(1));
    expect(wide.size.aspectRatio, closeTo(1, .001));
    expect(wide.width, lessThanOrEqualTo(208));
    expect(tester.widget<CharacterThumbnail>(_groupImage(1)).fit, BoxFit.cover);
    expect(tester.getRect(_groupImage(9)).top, wide.top);
    expect(
      tester.getRect(_groupImage(9)).right,
      closeTo(1440 - wide.left, .01),
    );
    expect(tester.getRect(_groupImage(10)).left, wide.left);
    expect(tester.getRect(_groupImage(10)).top, greaterThan(wide.bottom));
    expect(tester.getRect(name).top, greaterThanOrEqualTo(wide.bottom));
    expect(
      tester.getRect(count).top,
      greaterThanOrEqualTo(tester.getRect(name).bottom),
    );
    expect(tester.getCenter(count).dx, closeTo(wide.center.dx, .01));
    expect(tester.getCenter(name).dx, closeTo(wide.center.dx, .01));
    expect(find.byType(BackButton), findsNothing);
    expect(tester.getSize(header).width, 1440);
    expect(tester.getSize(viewport).width, 1440);
    final analysis = find.text('继续分析');
    expect(tester.getCenter(allRoles).dy, tester.getCenter(pending).dy);
    expect(
      tester.getCenter(allRoles).dy,
      greaterThan(tester.getCenter(analysis).dy),
    );

    final desktopGeometry = sharedGeometry();
    await tester.tap(find.text('角色 1'));
    await tester.pumpAndSettle();
    expect(sharedGeometry(), desktopGeometry);
    await tester.tap(pending);
    await tester.pumpAndSettle();
    expect(sharedGeometry(), desktopGeometry);
    expect(tester.getRect(_faceCard(1)).left, wide.left);
    final appearance = tester.getRect(_faceImage(1));
    expect(appearance.width, closeTo(appearance.height, .01));
    expect(appearance.width, lessThan(wide.width));
    final faces = tester.widget<SliverGrid>(
      find.descendant(of: grid, matching: find.byType(SliverGrid)),
    );
    final columns =
        (faces.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount;
    expect(columns, greaterThanOrEqualTo(8));
    expect(tester.getRect(_faceImage(columns)).top, appearance.top);
    expect(tester.getRect(_faceImage(columns + 1)).left, appearance.left);
    expect(
      tester.getRect(_faceImage(columns + 1)).top,
      greaterThan(appearance.bottom),
    );
    final page = find.descendant(
      of: _faceCard(1),
      matching: find.text('第 1 页'),
    );
    expect(tester.getRect(page).top, greaterThanOrEqualTo(appearance.bottom));
    final chapter = find.descendant(
      of: _faceCard(1),
      matching: find.text('第一话'),
    );
    expect(
      tester.getRect(chapter).top,
      greaterThanOrEqualTo(tester.getRect(page).bottom),
    );
    await tester.drag(grid, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CustomScrollView>(grid).controller!.offset,
      greaterThan(0),
    );
    expect(sharedGeometry(), desktopGeometry);
    await tester.tap(allRoles);
    await tester.pumpAndSettle();
    expect(sharedGeometry(), desktopGeometry);

    tester.view.physicalSize = const Size(1830, 1024);
    await tester.pumpAndSettle();
    final panorama = tester.getRect(_groupImage(1));
    expect(tester.getRect(_groupImage(11)).top, panorama.top);
    expect(panorama.width, lessThanOrEqualTo(208));
    expect(
      tester.getRect(_groupImage(11)).right,
      closeTo(1830 - panorama.left, .01),
    );

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final narrow = tester.getRect(_groupImage(1));
    expect(narrow.width, greaterThanOrEqualTo(104));
    expect(narrow.size.aspectRatio, inInclusiveRange(1.0, 1.25));
    expect(tester.getRect(name).top, greaterThanOrEqualTo(narrow.bottom));
    final mobileCount = find.descendant(
      of: find.byKey(const ValueKey('character-group-1')),
      matching: find.text('1'),
    );
    expect(
      tester.getCenter(mobileCount).dy,
      closeTo(tester.getCenter(name).dy, 1),
    );
    expect(
      tester.getRect(mobileCount).left,
      greaterThan(tester.getRect(name).right),
    );
    expect(tester.getRect(_groupImage(3)).top, narrow.top);
    expect(tester.getRect(_groupImage(4)).left, narrow.left);
    expect(tester.getRect(_groupImage(4)).top, greaterThan(narrow.bottom));
    final phoneGeometry = sharedGeometry();
    final tabX = tester.getCenter(pending).dx;
    expect(tester.getSize(viewport).width, 390);
    for (final item in [title, analysis]) {
      expect(
        find.descendant(of: find.byType(AppBar), matching: item),
        findsOneWidget,
      );
    }
    await tester.tap(pending);
    await tester.pumpAndSettle();
    expect(sharedGeometry(), phoneGeometry);
    expect(tester.getCenter(pending).dx, closeTo(tabX, 1));
    expect(tester.getRect(_faceCard(1)).left, narrow.left);
    expect(
      tester.getCenter(page).dx,
      closeTo(tester.getCenter(_faceImage(1)).dx, 2),
    );
    await tester.tap(allRoles);
    await tester.pumpAndSettle();
    expect(sharedGeometry(), phoneGeometry);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [390.0, 1100.0]) {
    testWidgets('角色总览 $width 按名称过滤并可返回完整相册', (tester) async {
      final repo = _Repository()
        ..groups = [
          for (var id = 1; id <= 12; id++)
            CharacterGroup(
              id: id,
              comicId: 1,
              name: id == 8 ? '林 Hana' : '角色 $id',
              appearanceCount: id,
            ),
        ];
      await _pump(tester, repo, width: width);
      if (width < 600) {
        await tester.tap(find.byTooltip('搜索角色名'));
        await tester.pumpAndSettle();
      }
      final field = find.byType(EditableText);
      await tester.enterText(field, ' hana ');
      await tester.pumpAndSettle();
      expect(_groupImage(8).hitTestable(), findsOneWidget);
      expect(_groupImage(1), findsNothing);
      await tester.enterText(field, '无此角色');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的角色'), findsOneWidget);
      if (width < 600) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byTooltip('清除搜索'));
      }
      await tester.pumpAndSettle();
      expect(_groupImage(1).hitTestable(), findsOneWidget);
      expect(find.text('全部角色 12'), findsOneWidget);
      expect(repo.groupSubscriptions, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    testWidgets('角色归类 $width 搜索目标不改变已选面孔', (tester) async {
      final repo = _Repository()
        ..appearances = [
          _appearance(1, groupId: null),
          _appearance(2, groupId: null),
        ]
        ..groups = [
          for (var id = 1; id <= 32; id++)
            CharacterGroup(
              id: id,
              comicId: 1,
              name: '角色 $id',
              appearanceCount: 1,
            ),
        ];
      await _pump(tester, repo, width: width);
      await tester.tap(find.text('待确认 2'));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(_faceImage(1)));
      await tester.pumpAndSettle();
      final mobile = width < 600;
      if (mobile) {
        await tester.tap(
          find.byKey(const ValueKey('character-assign-selection')),
        );
        await tester.pumpAndSettle();
      } else {
        expect(find.text('选择归属'), findsOneWidget);
      }
      await tester.enterText(find.byType(EditableText), '32');
      await tester.pumpAndSettle();
      expect(_dropTarget(1), findsNothing);
      expect(repo.batchMoves, isEmpty);
      await tester.tap(
        mobile
            ? find.byKey(const ValueKey('character-choice-32'))
            : _dropTarget(32),
      );
      await tester.pumpAndSettle();
      expect(repo.batchMoves.single.$1, {1});
      expect(repo.batchMoves.single.$2, 32);
      expect(_faceCard(2).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('角色和出场各自保存布局与大小，重排保留已选面孔', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final repo = _Repository()
      ..appearances = [
        _appearance(1),
        _appearance(2, groupId: null),
        _appearance(3, groupId: null),
      ]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
          cover: _appearance(1),
        ),
        const CharacterGroup(
          id: 4,
          comicId: 1,
          name: '角色 4',
          appearanceCount: 0,
        ),
      ];
    await _pump(tester, repo, width: 1440, storage: storage);

    final overviewSettings = find.byKey(
      const ValueKey('character-overview-display-options'),
    );
    await tester.tap(overviewSettings);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('character-overview-layout-list')),
    );
    await tester.pumpAndSettle();
    final overviewImage = tester.getRect(_groupImage(1));
    expect(find.text('自动填满宽度'), findsNothing);
    expect(
      tester.getRect(_groupImage(4)).top,
      greaterThan(overviewImage.bottom),
    );
    await tester.tap(overviewSettings);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('放大缩略图'));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(_groupImage(1)).width,
      greaterThan(overviewImage.width),
    );
    expect(storage.getString(CharacterStorageKeys.overviewLayout), 'list');
    expect(
      storage.getDouble(CharacterStorageKeys.overviewThumbnailScale),
      1.25,
    );

    await tester.tap(find.text('待确认 2'));
    await tester.pumpAndSettle();
    final faceGrid = tester.getRect(_faceImage(2));
    expect(tester.getRect(_faceImage(3)).top, faceGrid.top);
    await _clickFace(tester, 2);
    expect(find.text('已选 1 项'), findsOneWidget);

    final appearanceSettings = find.byKey(
      const ValueKey('character-appearances-display-options'),
    );
    await tester.tap(appearanceSettings);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('character-appearances-layout-list')),
    );
    await tester.pumpAndSettle();
    final faceRow = tester.getRect(_faceImage(2));
    expect(find.text('自动填满宽度'), findsNothing);
    expect(tester.getRect(_faceImage(3)).top, greaterThan(faceRow.bottom));
    await tester.tap(appearanceSettings);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('缩小缩略图'));
    await tester.pumpAndSettle();
    expect(tester.getSize(_faceImage(2)).width, lessThan(faceRow.width));
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(storage.getString(CharacterStorageKeys.appearanceLayout), 'list');
    expect(
      storage.getDouble(CharacterStorageKeys.appearanceThumbnailScale),
      .75,
    );
    expect(
      storage.getDouble(CharacterStorageKeys.overviewThumbnailScale),
      1.25,
    );

    await tester.tap(find.text('全部角色 2'));
    await tester.pumpAndSettle();
    await tester.tap(_groupImage(1));
    await tester.pumpAndSettle();
    expect(tester.getSize(_faceImage(1)).width, lessThan(faceRow.width));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('角色头像和待确认网格捏合后可各自铺满宽度，框选按实际卡片命中', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final repo = _Repository()
      ..appearances = [
        _appearance(1),
        _appearance(2, groupId: null),
        _appearance(3, groupId: null),
      ]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
          cover: _appearance(1),
        ),
        const CharacterGroup(
          id: 4,
          comicId: 1,
          name: '角色 4',
          appearanceCount: 0,
        ),
      ];
    await _pump(tester, repo, storage: storage);

    Future<void> shrink(Finder image, Finder nextImage) async {
      final before = tester.getRect(image);
      final first = await tester.startGesture(
        before.center - const Offset(50, 0),
      );
      final second = await tester.startGesture(
        before.center + const Offset(50, 0),
      );
      await first.moveBy(const Offset(5, 0));
      await second.moveBy(const Offset(-5, 0));
      await tester.pump();
      expect(tester.getSize(image).width, closeTo(before.width * .9, .1));
      expect(
        tester.getRect(nextImage).top,
        closeTo(tester.getRect(image).top, .1),
      );
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
    }

    Future<void> fitWidth(String prefix) async {
      final settings = find.byKey(ValueKey('$prefix-display-options'));
      await tester.tap(settings);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('$prefix-fit-width-toggle')));
      await tester.pumpAndSettle();
      await tester.tap(settings);
      await tester.pumpAndSettle();
    }

    final lastGroup = tester.getRect(_groupImage(4));
    await shrink(_groupImage(1), _groupImage(4));
    await fitWidth('character-overview');
    expect(tester.getRect(_groupImage(4)).right, closeTo(lastGroup.right, .1));
    expect(
      storage.getDouble(CharacterStorageKeys.overviewThumbnailScale),
      closeTo(.9, .01),
    );
    await tester.tap(find.text('待确认 2'));
    await tester.pumpAndSettle();
    final lastFace = tester.getRect(_faceCard(3));
    await shrink(_faceImage(2), _faceImage(3));
    final fixedWidthEdge = tester.getRect(_faceCard(3)).right;
    await fitWidth('character-appearances');
    final filled = tester.getRect(_faceCard(3));
    expect(filled.right, closeTo(lastFace.right, .1));
    expect(filled.right - 4, greaterThan(fixedWidthEdge));
    expect(
      storage.getDouble(CharacterStorageKeys.appearanceThumbnailScale),
      closeTo(.9, .01),
    );
    expect(find.text('点选面孔'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('character-assign-selection')),
      findsNothing,
    );
    final mouse = await tester.startGesture(
      Offset(filled.right - 6, filled.top - 4),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(Offset(filled.right - 2, filled.top + 20));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('短横屏的大字角色详情仍显示出场画面和改名合并入口', (tester) async {
    const longName = '一位拥有很长名字的角色';
    final repo = _Repository()
      ..appearances = [_appearance(1)]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: longName,
          appearanceCount: 1,
          cover: _appearance(1),
        ),
        const CharacterGroup(
          id: 2,
          comicId: 1,
          name: '另一个角色',
          appearanceCount: 0,
        ),
      ];
    await _pump(tester, repo, width: 650, textScale: 2);
    await tester.tap(_groupImage(1));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(650, 240);
    await tester.pumpAndSettle();

    final appBar = find.byType(AppBar);
    expect(
      find.descendant(of: appBar, matching: find.text(longName)),
      findsOneWidget,
    );
    for (final label in ['改名', '合并角色']) {
      final action = find.descendant(
        of: appBar,
        matching: find.byTooltip(label),
      );
      expect(action.hitTestable(), findsOneWidget);
      expect(tester.getSize(action), const Size(44, 44));
    }
    expect(_faceCard(1).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('没有角色时可从相册空态直接整理待确认画面', (tester) async {
    final repo = _Repository()..appearances = [_appearance(1, groupId: null)];
    await _pump(tester, repo, width: 320, textScale: 1.6);
    await tester.tap(find.text('整理待确认画面'));
    await tester.pumpAndSettle();
    expect(_faceCard(1).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('桌面目标角色名单独立滚动且保留标题和待确认画面位置', (tester) async {
    final repo = _Repository()
      ..appearances = [_appearance(1, groupId: null)]
      ..groups = [
        for (var id = 1; id <= 32; id++)
          CharacterGroup(
            id: id,
            comicId: 1,
            name: '角色 $id',
            appearanceCount: 1,
          ),
      ];
    await _pump(tester, repo, width: 1100);
    await tester.tap(find.text('待确认 1'));
    await tester.pumpAndSettle();
    final heading = find.byKey(const ValueKey('character-role-rail-heading'));
    final list = find.byKey(const ValueKey('character-role-target-list'));
    final headingRect = tester.getRect(heading);
    final faceRect = tester.getRect(_faceCard(1));
    final toolbar = find.byKey(const ValueKey('character-selection-toolbar'));
    final toolbarRect = tester.getRect(toolbar);
    expect(toolbarRect.bottom, lessThanOrEqualTo(faceRect.top));
    expect(toolbarRect.right, lessThanOrEqualTo(tester.getRect(list).left));
    final firstRoleRect = tester.getRect(_dropTarget(1));
    await _clickFace(tester, 1);
    expect(find.text('已选 1 项'), findsOneWidget);
    expect(tester.getRect(_dropTarget(1)), firstRoleRect);
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      _dropTarget(32),
      400,
      scrollable: scrollable,
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(_dropTarget(32).hitTestable(), findsOneWidget);
    expect(tester.getRect(heading), headingRect);
    expect(tester.getRect(_faceCard(1)), faceRect);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('短横屏下可框选较宽画面的边缘', (tester) async {
    final repo = _Repository()..appearances = [_appearance(1, groupId: null)];
    await _pump(tester, repo, width: 650, textScale: 2);
    await tester.tap(find.text('待确认 1'));
    tester.view.physicalSize = const Size(650, 240);
    await tester.pumpAndSettle();

    final tile = tester.getRect(_faceCard(1));
    expect(tile.width, greaterThan(tile.height));
    final mouse = await tester.startGesture(
      Offset(tile.right - 20, tile.top - 5),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(Offset(tile.right - 6, tile.top + 22));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();

    expect(find.text('已选 1 项'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('320dp 触屏使用全宽网格和带头像的角色选择器', (tester) async {
    final repo = _Repository()
      ..appearances = [
        _appearance(1, groupId: null),
        _appearance(2, groupId: null),
      ]
      ..groups = [
        CharacterGroup(
          id: 3,
          comicId: 1,
          name: '有头像的目标角色',
          appearanceCount: 1,
          cover: _appearance(3, groupId: 3),
        ),
      ];
    await _pump(tester, repo, width: 320, textScale: 1.6);
    await tester.tap(find.text('待确认 2'));
    await tester.pumpAndSettle();
    expect(_dropTarget(3), findsNothing);
    expect(tester.getSize(_faceImage(1)).width, greaterThanOrEqualTo(120));
    expect(
      tester.getRect(_faceImage(1)).top,
      tester.getRect(_faceImage(2)).top,
    );
    await tester.tapAt(tester.getCenter(_faceImage(1)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('character-select-2')));
    await tester.pump();
    expect(find.text('已选 2 项'), findsOneWidget);
    await tester.tapAt(tester.getCenter(_faceImage(1)));
    await tester.pump();
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.tapAt(tester.getCenter(_faceImage(1)));
    await tester.pump();
    final browse = find.byKey(const ValueKey('character-browse-roles'));
    final assign = find.byKey(const ValueKey('character-assign-selection'));
    final toolbar = find.byKey(const ValueKey('character-selection-toolbar'));
    final grid = find.byKey(const ValueKey('character-appearance-grid'));
    expect(
      tester.getRect(toolbar).top,
      greaterThanOrEqualTo(tester.getRect(grid).bottom),
    );
    expect(
      tester.getCenter(browse).dy,
      closeTo(tester.getCenter(assign).dy, 2),
    );
    final count = find.text('已选 2 项');
    expect(tester.getSize(count).height, lessThan(40));
    final menu = find.byKey(const ValueKey('character-selection-actions'));
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消选择'));
    await tester.pumpAndSettle();
    expect(find.text('点选面孔'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('character-assign-selection')),
      findsNothing,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('character-select-all')));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);
    await tester.tap(browse);
    await tester.pumpAndSettle();
    expect(_dropTarget(3), findsOneWidget);
    await tester.tapAt(const Offset(160, 60));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);
    expect(repo.batchMoves, isEmpty);
    await tester.tap(assign);
    await tester.pumpAndSettle();
    final target = find.byKey(const ValueKey('character-choice-3'));
    expect(
      tester
          .widget<CharacterThumbnail>(
            find.descendant(
              of: target,
              matching: find.byType(CharacterThumbnail),
            ),
          )
          .bytes,
      readerBookmarkPagePng,
    );
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(repo.batchMoves, hasLength(1));
    expect(repo.batchMoves.single.$1, {1, 2});
    expect(repo.batchMoves.single.$2, 3);
    expect(find.text('没有待确认的面孔'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分析期间可按当前sourceKey跳转原页且不取消任务', (tester) async {
    final repo = _Repository()
      ..appearances = [_appearance(1)]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
          cover: _appearance(1),
        ),
      ];
    final (controller, _) = await _pump(tester, repo);
    await tester.tap(find.text('角色 1'));
    await tester.pumpAndSettle();
    await controller.start(1);
    await tester.pump();
    await tester.tap(find.text('第 1 页'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('原页 2:3'), findsOneWidget);
    expect(controller.cancels, 0);
    expect(controller.running, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('原页内容变化时阻止跳转并提示重新分析', (tester) async {
    final repo = _Repository()
      ..appearances = [_appearance(1)]
      ..groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '角色 1',
          appearanceCount: 1,
          cover: _appearance(1),
        ),
      ];
    final source = _Source()..bytes = Uint8List.fromList([1, 2, 3]);
    await _pump(tester, repo, source: source);
    await tester.tap(find.text('角色 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第 1 页'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('原页内容已变化'), findsOneWidget);
    expect(find.text('原页 2:3'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final viewport in [
    const Size(320, 900),
    const Size(1000, 900),
    const Size(320, 360),
  ]) {
    testWidgets('指定角色在 $viewport 展示头像并支持长列表滚动', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      int? selected;
      final groups = [
        CharacterGroup(
          id: 1,
          comicId: 1,
          name: '有头像的角色名称很长时也应保持整齐',
          appearanceCount: 12,
          cover: _appearance(1),
        ),
        const CharacterGroup(
          id: 2,
          comicId: 1,
          name: '无头像角色',
          appearanceCount: 3,
        ),
        if (viewport.height < 500)
          for (var id = 3; id <= 60; id++)
            CharacterGroup(
              id: id,
              comicId: 1,
              name: '角色 $id',
              appearanceCount: id,
              cover: _appearance(id),
            ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => withForuiTheme(
            context,
            MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.6)),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  selected = await showCharacterGroupPicker(
                    context,
                    groups: groups,
                    title: '指定角色',
                    allowCreate: true,
                  );
                },
                child: const Text('打开选择'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开选择'));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('character-choice-1'));
      final second = find.byKey(const ValueKey('character-choice-2'));
      final firstImage = find.descendant(
        of: first,
        matching: find.byType(CharacterThumbnail),
      );
      final secondImage = find.descendant(
        of: second,
        matching: find.byType(CharacterThumbnail),
      );
      expect(
        tester.widget<CharacterThumbnail>(firstImage).bytes,
        readerBookmarkPagePng,
      );
      expect(tester.widget<CharacterThumbnail>(secondImage).bytes, isNull);
      expect(
        find.descendant(of: first, matching: find.text('12 处出场')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('3 处出场')),
        findsOneWidget,
      );
      expect(find.text('取消').hitTestable(), findsOneWidget);
      expect(find.text('新建角色').hitTestable(), findsOneWidget);
      if (viewport.height < 500) {
        expect(find.byType(CharacterThumbnail).evaluate().length, lessThan(60));
        final last = find.byKey(const ValueKey('character-choice-60'));
        await tester.scrollUntilVisible(
          last,
          240,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(last);
      } else {
        await tester.tap(second);
      }
      await tester.pumpAndSettle();
      expect(selected, viewport.height < 500 ? 60 : 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

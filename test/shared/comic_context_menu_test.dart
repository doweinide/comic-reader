import '../helpers/forui_test_app.dart';
import 'package:flutter_starter/app/shells/shell_canvas.dart';
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/services/local_source_removal.dart';
import 'package:flutter_starter/features/library/presentation/providers/local_source_removal_provider.dart';
import 'package:flutter_starter/features/library/data/repositories/collection_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_favorite_action.dart';

/// 漫画库 / 漫画选择页共用的长按 / 右键收藏浮窗组件测试
///
/// 有限 pump（drift stream / SnackBar 为持续源，pumpAndSettle 超时）。
void main() {
  late AppDatabase db;
  late ComicRepositoryImpl comicRepo;
  late CollectionRepositoryImpl collectionRepo;
  late Comic comic;
  late _TestRemoval removal;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final local = LibraryLocalDataSource(db);
    comicRepo = ComicRepositoryImpl(local);
    removal = _TestRemoval(comicRepo);
    collectionRepo = CollectionRepositoryImpl(local);

    comic = (await comicRepo.saveComic(
      Comic(
        id: 0,
        title: '【作者】浮窗 &amp; 测试漫画',
        sortKey: '浮窗测试漫画',
        sourcePath: '/root/浮窗测试漫画',
      ),
    )).dataOrNull!;
  });

  tearDown(() async => db.close());

  Future<void> pumpHost(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localSourceRemovalProvider.overrideWithValue(removal),
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: ShellPageSurface(
              child: ComicContextMenuArea(
                comicId: comic.id,
                child: UiButton.ghost(
                  width: 200,
                  height: 100,
                  onPressed: () {},
                  child: const Text('漫画'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // 等 comicByIdProvider 首个事件到达
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// 卸载宿主并消化残余 Timer（SnackBar 1200ms 自动关闭 / drift 流关闭）
  Future<void> teardownHost(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> expectMenuAtFirstFrame(WidgetTester tester, Offset point) async {
    final item = find.ancestor(
      of: find.text('喜欢'),
      matching: find.byType(FItem),
    );
    for (var frame = 0; frame < 4 && item.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(item, findsOneWidget);
    final first = tester.getTopLeft(item);
    expect(first.dx, closeTo(point.dx, 8));
    expect(first.dy, closeTo(point.dy, 8));
  }

  testWidgets('桌面端右键 → 浮窗「喜欢」→ 选分类 → 收藏落库', (tester) async {
    await pumpHost(tester);

    final point = tester.getCenter(find.byType(ComicContextMenuArea));
    final gesture = await tester.startGesture(
      point,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await gesture.up();
    await expectMenuAtFirstFrame(tester, point);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('喜欢'), findsOneWidget, reason: '右键应弹出收藏浮窗');

    await tester.tap(find.text('喜欢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('收藏到分类'), findsOneWidget);

    // 对话框里的默认分类「喜欢」（菜单退出动画期间文本可能重复）
    await tester.tap(
      find.descendant(of: find.byType(UiDialog), matching: find.text('喜欢')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isTrue);

    // 收藏同时加入「喜欢」分类（drift 流刷新靠 Timer，runAsync 切真实时钟）
    List<dynamic>? collections;
    await tester.runAsync(
      () async => collections = await collectionRepo.watchCollections().first,
    );
    final liked = collections!.singleWhere((c) => c.collection.name == '喜欢');
    expect(liked.comicCount, 1);

    await teardownHost(tester);
  });

  Future<void> holdComic(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getTopLeft(find.byType(ComicContextMenuArea)) + const Offset(6, 6),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await gesture.up();
  }

  testWidgets('长按漫画菜单可复制完整的显示书名', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      },
    );
    await pumpHost(tester);
    await holdComic(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('复制书名'));
    await tester.pump();
    expect(copied, '【作者】浮窗 & 测试漫画');
    await teardownHost(tester);
  });

  testWidgets('移动端长按 → 浮窗「取消喜欢」→ 取消收藏', (tester) async {
    var vibrations = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') vibrations++;
        return null;
      },
    );
    await pumpHost(tester);
    await comicRepo.setFavorite(comic.id, true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final trigger = find.byType(ComicContextMenuArea);
    final point = tester.getTopLeft(trigger) + const Offset(6, 6);
    final gesture = await tester.startGesture(point);
    await tester.pump(
      secondaryTouchHoldDuration - const Duration(milliseconds: 1),
    );
    expect(vibrations, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(vibrations, 1);
    await gesture.up();
    await expectMenuAtFirstFrame(tester, point);
    await tester.pump(const Duration(milliseconds: 300));
    expect(vibrations, 1);

    // 双按钮浮窗：两项都在
    expect(find.text('喜欢'), findsOneWidget);
    expect(find.text('取消喜欢'), findsOneWidget);
    await tester.tap(find.text('取消喜欢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isFalse);
    // 提示条带撤销按钮
    expect(find.text('撤销'), findsOneWidget);

    await teardownHost(tester);
  });

  testWidgets('已收藏时点浮窗「喜欢」为幂等无操作', (tester) async {
    await pumpHost(tester);
    await comicRepo.setFavorite(comic.id, true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await holdComic(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('喜欢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 不弹分类对话框、收藏状态不变
    expect(find.text('收藏到分类'), findsNothing);
    final updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isTrue);

    await teardownHost(tester);
  });

  testWidgets('撤销取消收藏：SnackBar 撤销按钮恢复收藏状态', (tester) async {
    await pumpHost(tester);
    await comicRepo.setFavorite(comic.id, true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await holdComic(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('取消喜欢'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    var updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isFalse);

    await tester.tap(find.text('撤销'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    updated = (await comicRepo.getComic(comic.id)).dataOrNull!;
    expect(updated.favorite, isTrue);

    await teardownHost(tester);
  });

  testWidgets('右键本地移除显示当前来源，取消保留漫画，确认后移除选中副本', (tester) async {
    await pumpHost(tester);
    Future<void> open() async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ComicContextMenuArea)),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('本地移除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(UiDialog), findsOneWidget);
      expect(find.textContaining(comic.sourcePath), findsOneWidget);
      expect(removal.deleted, isEmpty);
    }

    await open();
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect((await comicRepo.getComic(comic.id)).dataOrNull, isNotNull);

    await open();
    await tester.tap(find.text('永久删除'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(removal.deleted, [comic.sourcePath]);
    expect((await comicRepo.getComic(comic.id)).dataOrNull, isNull);
    expect(find.text('已移除所选本地来源'), findsOneWidget);
    await teardownHost(tester);
  });

  testWidgets('右键浮窗不拦截常规单击', (tester) async {
    await pumpHost(tester);

    await tester.tap(find.byType(ComicContextMenuArea));
    await tester.pump(const Duration(milliseconds: 300));

    // 无浮窗、无对话框：普通点击穿透给子组件
    expect(find.text('喜欢'), findsNothing);
    expect(find.text('取消喜欢'), findsNothing);

    await teardownHost(tester);
  });
}

class _TestRemoval extends Fake implements LocalSourceRemoval {
  _TestRemoval(this.repo);

  final ComicRepositoryImpl repo;
  final deleted = <String>[];

  @override
  Future<void> deleteComic(Comic comic) async {
    deleted.add(comic.sourcePath);
    await repo.deleteComic(comic.id);
  }
}

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_color_tuning.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reading_settings_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_color_preview.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/settings/reader_settings_panel.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_slider.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';

/// 保留真实 updateConfig 与存储链路，只隔离已打开漫画的内容加载。
class _SettingsController extends ReaderController {
  _SettingsController(this.initialConfig, {this.chapter});

  final ReaderConfig initialConfig;
  final Chapter? chapter;

  @override
  ReaderSession build() => ReaderSession(
    comic: const Comic(
      id: 7,
      title: '独立阅读设置',
      sortKey: '独立阅读设置',
      sourcePath: '/settings-comic',
    ),
    config: initialConfig,
    chapters: [?chapter],
    chapterIndex: chapter == null ? -1 : 0,
    hasComicConfig: true,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  late AppDatabase db;
  late ReaderConfigLocalDataSource store;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = ReaderConfigLocalDataSource(db);
  });

  tearDown(() => db.close());

  Finder splitRow() => find.ancestor(
    of: find.text('拆分横向跨页'),
    matching: find.byType(AppContentRow),
  );

  Finder splitSwitch() =>
      find.descendant(of: splitRow(), matching: find.byType(FSwitch));

  Future<void> pumpSettings(
    WidgetTester tester,
    ProviderContainer container, {
    bool global = false,
  }) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: global
              ? const ReadingSettingsPage()
              : const Scaffold(body: ReaderSettingsPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(splitSwitch());
  }

  for (final global in [false, true]) {
    testWidgets('${global ? '全局' : '本书'}调色取消不写入，应用后独立保存', (tester) async {
      const initial = ReaderConfig(fit: PageFit.width);
      const chapter = Chapter(
        id: 8,
        comicId: 7,
        title: '第一章',
        path: '/settings-chapter',
        sortKey: '01',
      );
      await store.save(initial);
      await store.save(initial, comicId: 7);
      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
          readerConfigLocalProvider.overrideWithValue(store),
          readerControllerProvider.overrideWith(
            () => _SettingsController(initial, chapter: chapter),
          ),
        ],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(
        readerColorPreviewProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      await pumpSettings(tester, container, global: global);

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final scope = global ? null : 7;
      await tap('色彩调校');
      await tap('灰度');
      if (!global) {
        final preview = container.read(readerColorPreviewProvider);
        expect(preview?.chapterPath, chapter.path);
        expect(preview?.tuning.mode, ReaderColorMode.grayscale);
        await tap('查看原图');
        expect(
          container.read(readerColorPreviewProvider)?.tuning.isOriginal,
          isTrue,
        );
      }
      await tap('取消');
      expect(container.read(readerColorPreviewProvider), isNull);
      expect((await store.load(comicId: scope)).colorTuning.isOriginal, isTrue);

      await tap('色彩调校');
      await tap('四色调');
      final brightness = find.byType(AppSlider).first;
      await tester.tapAt(tester.getCenter(brightness) + const Offset(30, 0));
      await tester.pumpAndSettle();
      await tap('应用');
      final saved = await store.load(comicId: scope);
      expect(saved.colorTuning.mode, ReaderColorMode.fourTone);
      expect(saved.colorTuning.brightness, greaterThan(0));
      expect(saved.fit, PageFit.width);
      expect(
        (await store.load(comicId: global ? 7 : null)).colorTuning.isOriginal,
        isTrue,
      );
      expect(container.read(readerColorPreviewProvider), isNull);
      expect(tester.takeException(), isNull);
    });
  }

  for (final global in [true, false]) {
    testWidgets('${global ? '全局' : '本书'}的方向、适配和倍率保存到当前范围', (tester) async {
      const initial = ReaderConfig();
      await store.save(initial);
      await store.save(initial, comicId: 7);
      final container = ProviderContainer(
        overrides: [
          localStorageProvider.overrideWithValue(
            LocalStorage(await SharedPreferences.getInstance()),
          ),
          readerConfigLocalProvider.overrideWithValue(store),
          readerControllerProvider.overrideWith(
            () => _SettingsController(initial),
          ),
        ],
      );
      addTearDown(container.dispose);
      await pumpSettings(tester, container, global: global);

      Future<void> select<T>(String label) async {
        final field = global
            ? find.byType(SettingsChoice<T>)
            : find.byType(UiSelect<T>);
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await select<ReadingDirection>('从左向右 →');
      await select<PageFit>('适应宽度');
      await select<double>('400%');
      final saved = await store.load(comicId: global ? null : 7);
      final other = await store.load(comicId: global ? 7 : null);
      expect(saved.direction, ReadingDirection.ltr);
      expect(saved.fit, PageFit.width);
      expect(saved.shortcutZoomScale, 4);
      expect(other.direction, initial.direction);
      expect(other.fit, initial.fit);
      expect(other.shortcutZoomScale, initial.shortcutZoomScale);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('全局开关在连续模式也能保存，重开设置后保持选择', (tester) async {
    await store.save(const ReaderConfig(mode: ReaderMode.continuous));
    await store.save(const ReaderConfig(autoCrop: true), comicId: 7);
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerConfigLocalProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await pumpSettings(tester, container, global: true);

    expect(tester.widget<FSwitch>(splitSwitch()).value, isFalse);
    await tester.tap(splitSwitch());
    await tester.pumpAndSettle();
    expect((await store.load()).splitWidePages, isTrue);
    expect((await store.load()).mode, ReaderMode.continuous);
    expect((await store.load(comicId: 7)).splitWidePages, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSettings(tester, container, global: true);
    expect(tester.widget<FSwitch>(splitSwitch()).value, isTrue);
    await tester.tap(find.text('拆分横向跨页'));
    await tester.pumpAndSettle();
    expect((await store.load()).splitWidePages, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('本书开关经真实控制器保存独立覆盖，不改变全局默认', (tester) async {
    await store.save(const ReaderConfig());
    const initial = ReaderConfig(mode: ReaderMode.adaptive);
    await store.save(initial, comicId: 7);
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerConfigLocalProvider.overrideWithValue(store),
        readerControllerProvider.overrideWith(
          () => _SettingsController(initial),
        ),
      ],
    );
    addTearDown(container.dispose);
    await pumpSettings(tester, container);

    await tester.tap(splitSwitch());
    await tester.pumpAndSettle();
    expect(
      container.read(readerControllerProvider).config.splitWidePages,
      isTrue,
    );
    final comicConfig = await store.load(comicId: 7);
    expect(comicConfig.splitWidePages, isTrue);
    expect(comicConfig.mode, ReaderMode.adaptive);
    expect(await store.hasComicOverride(7), isTrue);
    expect((await store.load()).splitWidePages, isFalse);

    await tester.tap(splitSwitch());
    await tester.pumpAndSettle();
    expect((await store.load(comicId: 7)).splitWidePages, isFalse);

    await tester.tap(find.text('全局默认'));
    await tester.pumpAndSettle();
    expect(await store.hasComicOverride(7), isFalse);
    expect((await store.load()).mode, ReaderMode.single);
    expect(
      container.read(readerControllerProvider).config.mode,
      ReaderMode.single,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('双页且已旋转时仍可保存拆分偏好，保留模式和旋转设置', (tester) async {
    const initial = ReaderConfig(
      mode: ReaderMode.doublePage,
      rotateQuarterTurns: 1,
    );
    await store.save(initial, comicId: 7);
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        readerConfigLocalProvider.overrideWithValue(store),
        readerControllerProvider.overrideWith(
          () => _SettingsController(initial),
        ),
      ],
    );
    addTearDown(container.dispose);
    await pumpSettings(tester, container);

    await tester.tap(splitSwitch());
    await tester.pumpAndSettle();
    final saved = await store.load(comicId: 7);
    expect(saved.splitWidePages, isTrue);
    expect(saved.mode, ReaderMode.doublePage);
    expect(saved.rotateQuarterTurns, 1);
    expect(tester.takeException(), isNull);
  });
}

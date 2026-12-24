import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/constants/app_constants.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_shelf_order.dart';

class _RejectingStorage extends LocalStorage {
  _RejectingStorage(super.preferences);

  bool rejectWrites = false;

  @override
  Future<bool> setBool(String key, bool value) =>
      rejectWrites ? Future.value(false) : super.setBool(key, value);

  @override
  Future<bool> setStringList(String key, List<String> value) =>
      rejectWrites ? Future.value(false) : super.setStringList(key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RejectingStorage storage;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = _RejectingStorage(await SharedPreferences.getInstance());
    container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
  });

  tearDown(() => container.dispose());

  test('旧安装默认分组、自动排序，无手动书序', () {
    final settings = container.read(librarySettingsProvider);
    expect(settings.grouped, isTrue);
    expect(settings.manualOrder, isFalse);
    expect(container.read(libraryShelfOrderProvider), isEmpty);
    expect(settings.copyWith(search: '测试').grouped, isTrue);
  });

  test('分组和手动排序偏好在 Provider 重建后恢复', () async {
    final notifier = container.read(librarySettingsProvider.notifier);
    await notifier.setGrouped(false);
    await notifier.useManualOrder();
    container.invalidate(librarySettingsProvider);

    final settings = container.read(librarySettingsProvider);
    expect(settings.grouped, isFalse);
    expect(settings.manualOrder, isTrue);
    expect(settings.view, LibraryViewMode.grid);
  });

  test('自动排序退出手动模式，重复自动选择仍切换方向', () async {
    final notifier = container.read(librarySettingsProvider.notifier);
    await notifier.useManualOrder();
    await notifier.setSort(ComicSort.title);
    expect(container.read(librarySettingsProvider).manualOrder, isFalse);
    expect(container.read(librarySettingsProvider).descending, isFalse);
    await notifier.setSort(ComicSort.title);
    expect(container.read(librarySettingsProvider).descending, isTrue);
    await notifier.setSort(ComicSort.lastRead);
    expect(container.read(librarySettingsProvider).descending, isTrue);
    container.invalidate(librarySettingsProvider);
    expect(container.read(librarySettingsProvider).manualOrder, isFalse);
  });

  test('偏好写失败不改变界面状态，之后仍可重试', () async {
    final notifier = container.read(librarySettingsProvider.notifier);
    storage.rejectWrites = true;
    await expectLater(
      notifier.setGrouped(false),
      throwsA(isA<CacheException>()),
    );
    await expectLater(
      notifier.useManualOrder(),
      throwsA(isA<CacheException>()),
    );
    await expectLater(
      notifier.setSort(ComicSort.lastRead),
      throwsA(isA<CacheException>()),
    );
    expect(container.read(librarySettingsProvider).grouped, isTrue);
    expect(container.read(librarySettingsProvider).manualOrder, isFalse);
    expect(container.read(librarySettingsProvider).sort, ComicSort.title);
    storage.rejectWrites = false;
    await notifier.setGrouped(false);
    expect(container.read(librarySettingsProvider).grouped, isFalse);
  });

  test('过滤重排保留不可见书的位置并追加新入库书', () async {
    final notifier = container.read(libraryShelfOrderProvider.notifier);
    await notifier.saveOrder('all', [1, 2, 3, 4]);
    await notifier.saveOrder('all', [4, 2, 5]);
    expect(container.read(libraryShelfOrderProvider)['all'], [1, 4, 3, 2, 5]);
    container.invalidate(libraryShelfOrderProvider);
    expect(container.read(libraryShelfOrderProvider)['all'], [1, 4, 3, 2, 5]);
  });

  test('首次过滤重排使用完整基线，保留隐藏书的位置', () async {
    final notifier = container.read(libraryShelfOrderProvider.notifier);
    await notifier.saveOrder('all', [3, 2], baselineOrder: [1, 2, 3]);
    expect(container.read(libraryShelfOrderProvider)['all'], [1, 3, 2]);
  });

  test('已有手动顺序优先于默认基线，基线也过滤重复和非法 ID', () async {
    final notifier = container.read(libraryShelfOrderProvider.notifier);
    await notifier.saveOrder('all', [3, 2], baselineOrder: [1, 0, 2, 2, -1, 3]);
    await notifier.saveOrder('all', [2, 3], baselineOrder: [3, 2, 1]);
    expect(container.read(libraryShelfOrderProvider)['all'], [1, 2, 3]);
  });

  test('不同分组顺序独立，连续写入不覆盖已排队的改变', () async {
    final notifier = container.read(libraryShelfOrderProvider.notifier);
    await Future.wait([
      notifier.saveOrder('collection_1', [1, 2, 3]),
      notifier.saveOrder('collection_1', [3, 1]),
      notifier.saveOrder('ungrouped', [5, 4]),
    ]);
    expect(container.read(libraryShelfOrderProvider), {
      'collection_1': [3, 2, 1],
      'ungrouped': [5, 4],
    });
  });

  test('读取忽略损坏和重复 ID；保存也去重并过滤无效 ID', () async {
    await storage.setStringList(LibraryStorageKeys.shelfOrder('all'), [
      '1',
      'bad',
      '1',
      '-2',
      '0',
      '3',
    ]);
    expect(container.read(libraryShelfOrderProvider)['all'], [1, 3]);
    await container.read(libraryShelfOrderProvider.notifier).saveOrder('all', [
      3,
      3,
      -1,
      0,
      1,
    ]);
    expect(container.read(libraryShelfOrderProvider)['all'], [3, 1]);
    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getStringList(
        '${AppConstants.storagePrefix}${LibraryStorageKeys.shelfOrder('all')}',
      ),
      ['3', '1'],
    );
  });

  test('顺序写失败保留原状态和持久值，重试可以成功', () async {
    final notifier = container.read(libraryShelfOrderProvider.notifier);
    await notifier.saveOrder('all', [1, 2]);
    storage.rejectWrites = true;
    await expectLater(
      notifier.saveOrder('all', [2, 1]),
      throwsA(isA<CacheException>()),
    );
    expect(container.read(libraryShelfOrderProvider)['all'], [1, 2]);
    expect(storage.getStringList(LibraryStorageKeys.shelfOrder('all')), [
      '1',
      '2',
    ]);
    storage.rejectWrites = false;
    await notifier.saveOrder('all', [2, 1]);
    expect(container.read(libraryShelfOrderProvider)['all'], [2, 1]);
  });
}

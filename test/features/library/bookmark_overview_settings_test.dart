import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_overview_settings.dart';

class _Storage extends LocalStorage {
  _Storage(super.preferences);

  bool rejectWrites = false;
  Completer<void>? nextStringWrite;

  @override
  Future<bool> setString(String key, String value) async {
    final pending = nextStringWrite;
    nextStringWrite = null;
    await pending?.future;
    return rejectWrites ? false : super.setString(key, value);
  }

  @override
  Future<bool> setBool(String key, bool value) =>
      rejectWrites ? Future.value(false) : super.setBool(key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Storage storage;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = _Storage(await SharedPreferences.getInstance());
    container = ProviderContainer(
      overrides: [localStorageProvider.overrideWithValue(storage)],
    );
  });

  tearDown(() => container.dispose());

  test('书签默认平铺瀑布流，旧或未知布局不会沿用书架列表设置', () async {
    await storage.setString(LibraryStorageKeys.libraryViewMode, 'list');
    await storage.setBool(LibraryStorageKeys.libraryGrouped, true);
    final settings = container.read(bookmarkOverviewSettingsProvider);
    expect(settings.layout, BookmarkOverviewLayout.masonry);
    expect(settings.grouped, isFalse);
    expect(settings.showHoverPreview, isTrue);
    expect(settings.thumbnailScale, 1);

    await storage.setString(LibraryStorageKeys.bookmarkOverviewLayout, 'list');
    container.invalidate(bookmarkOverviewSettingsProvider);
    expect(
      container.read(bookmarkOverviewSettingsProvider).layout,
      BookmarkOverviewLayout.masonry,
    );
  });

  test('布局与分组独立恢复，保存期间不抢先切换或覆盖排队选择', () async {
    await storage.setString(LibraryStorageKeys.libraryViewMode, 'list');
    await storage.setBool(LibraryStorageKeys.libraryGrouped, false);
    final notifier = container.read(bookmarkOverviewSettingsProvider.notifier);
    final gate = Completer<void>();
    storage.nextStringWrite = gate;
    final updates = Future.wait([
      notifier.setLayout(BookmarkOverviewLayout.grid),
      notifier.setGrouped(true),
      notifier.setShowHoverPreview(false),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(bookmarkOverviewSettingsProvider).layout,
      BookmarkOverviewLayout.masonry,
    );
    expect(container.read(bookmarkOverviewSettingsProvider).grouped, isFalse);
    gate.complete();
    await updates;

    container.invalidate(bookmarkOverviewSettingsProvider);
    final restored = container.read(bookmarkOverviewSettingsProvider);
    expect(restored.layout, BookmarkOverviewLayout.grid);
    expect(restored.grouped, isTrue);
    expect(restored.showHoverPreview, isFalse);
    expect(storage.getString(LibraryStorageKeys.libraryViewMode), 'list');
    expect(storage.getBool(LibraryStorageKeys.libraryGrouped), isFalse);
  });

  test('保存失败保留当前布局和分组，后续重试继续成功', () async {
    final notifier = container.read(bookmarkOverviewSettingsProvider.notifier);
    storage.rejectWrites = true;
    await expectLater(
      notifier.setLayout(BookmarkOverviewLayout.grid),
      throwsA(isA<CacheException>()),
    );
    await expectLater(
      notifier.setGrouped(true),
      throwsA(isA<CacheException>()),
    );
    await expectLater(
      notifier.setShowHoverPreview(false),
      throwsA(isA<CacheException>()),
    );
    final unchanged = container.read(bookmarkOverviewSettingsProvider);
    expect(unchanged.layout, BookmarkOverviewLayout.masonry);
    expect(unchanged.grouped, isFalse);
    expect(unchanged.showHoverPreview, isTrue);
    expect(
      storage.getString(LibraryStorageKeys.bookmarkOverviewLayout),
      isNull,
    );
    expect(storage.getBool(LibraryStorageKeys.bookmarkOverviewGrouped), isNull);

    storage.rejectWrites = false;
    await Future.wait([
      notifier.setLayout(BookmarkOverviewLayout.grid),
      notifier.setGrouped(true),
    ]);
    expect(
      container.read(bookmarkOverviewSettingsProvider).layout,
      BookmarkOverviewLayout.grid,
    );
    expect(container.read(bookmarkOverviewSettingsProvider).grouped, isTrue);
  });

  test('缩略图大小拖动时仅预览，提交后独立恢复', () async {
    const key = LibraryStorageKeys.bookmarkOverviewThumbnailScale;
    final notifier = container.read(bookmarkOverviewSettingsProvider.notifier);

    notifier.previewThumbnailScale(1.5);
    expect(
      container.read(bookmarkOverviewSettingsProvider).thumbnailScale,
      1.5,
    );
    expect(storage.getDouble(key), isNull);
    final larger = notifier.saveThumbnailScale(1.5);
    final smaller = notifier.saveThumbnailScale(.75);
    expect(
      container.read(bookmarkOverviewSettingsProvider).thumbnailScale,
      .75,
    );
    await Future.wait([larger, smaller]);
    expect(storage.getDouble(key), .75);

    container.invalidate(bookmarkOverviewSettingsProvider);
    final restored = container.read(bookmarkOverviewSettingsProvider);
    expect(restored.thumbnailScale, .75);
    expect(restored.layout, BookmarkOverviewLayout.masonry);
    expect(restored.grouped, isFalse);
  });
}

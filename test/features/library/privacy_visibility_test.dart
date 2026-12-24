import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_settings.dart';

/// 隐私可见性回归测试：
/// 1. 锁定（默认）：漫画库 / 历史隐藏隐私漫画；隐私文件夹列表包含隐私漫画
/// 2. 解锁（密码验证通过）：漫画库 / 历史一并显示隐私漫画
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
  });

  Future<void> seedComics() async {
    await db.into(db.comics).insert(ComicsCompanion.insert(
          title: '普通漫画',
          sortKey: 'n',
          sourcePath: '/tmp/normal',
        ));
    await db.into(db.comics).insert(ComicsCompanion.insert(
          title: '隐私漫画',
          sortKey: 'p',
          sourcePath: '/tmp/private',
          isPrivate: const Value(true),
        ));
  }

  test('默认锁定：漫画库隐藏隐私漫画，隐私文件夹列表包含隐私漫画', () async {
    await seedComics();
    container.listen(libraryComicListProvider, (_, _) {});
    container.listen(privacyComicsProvider, (_, _) {});

    final library =
        await container.read(libraryComicListProvider.future);
    expect(library.map((i) => i.comic.title).toList(), ['普通漫画']);

    final privacy = await container.read(privacyComicsProvider.future);
    expect(privacy.map((i) => i.comic.title).toList(), ['隐私漫画']);
  });

  test('解锁后：漫画库 / 历史显示隐私漫画；重新锁定后再次隐藏', () async {
    await seedComics();
    // 隐私漫画也有阅读进度 + lastReadAt（进入历史）
    final privateId = await db.into(db.comics).insert(
          ComicsCompanion.insert(
            title: '隐私漫画2',
            sortKey: 'p2',
            sourcePath: '/tmp/private2',
            isPrivate: const Value(true),
            lastReadAt: Value(DateTime.now()),
          ),
        );
    await db.into(db.readingProgresses).insert(
          ReadingProgressesCompanion.insert(
            comicId: privateId,
            chapterId: const Value(null),
            page: const Value(1),
            updatedAt: Value(DateTime.now()),
          ),
        );
    container.listen(libraryComicListProvider, (_, _) {});
    container.listen(historyProvider, (_, _) {});

    // 解锁前：主列表隐藏隐私漫画
    final locked =
        await container.read(libraryComicListProvider.future);
    expect(locked.where((i) => i.comic.isPrivate), isEmpty);

    // 解锁（模拟密码验证通过）
    container.read(privacyFolderUnlockedProvider.notifier).unlock();
    final unlocked =
        await container.read(libraryComicListProvider.future);
    expect(unlocked.any((i) => i.comic.isPrivate), isTrue);

    final history = await container.read(historyProvider.future);
    expect(history.any((i) => i.comic.isPrivate), isTrue);

    // 重新锁定（进入文件页默认关闭）
    container.read(privacyFolderUnlockedProvider.notifier).lock();
    final relocked =
        await container.read(libraryComicListProvider.future);
    expect(relocked.where((i) => i.comic.isPrivate), isEmpty);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';

void main() {
  late AppDatabase db;
  late ReaderConfigLocalDataSource store;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = ReaderConfigLocalDataSource(db);
  });

  tearDown(() => db.close());

  test('两书两章独立存储完整 entry，重复添加幂等且 JSON 稳定排序', () async {
    await store.setPairingStart(1, 10, 'folder/page10.jpg', true);
    await store.setPairingStart(1, 10, 'folder/page02.jpg', true);
    await store.setPairingStart(1, 10, 'folder/page10.jpg', true);
    await store.setPairingStart(1, 11, 'page02.jpg', true);
    await store.setPairingStart(2, 10, 'other/page02.jpg', true);

    expect(await store.loadPairingStarts(1, 10), {
      'folder/page02.jpg',
      'folder/page10.jpg',
    });
    expect(await store.loadPairingStarts(1, 11), {'page02.jpg'});
    expect(await store.loadPairingStarts(2, 10), {'other/page02.jpg'});
    expect(await store.loadPairingStarts(2, 11), isEmpty);
    expect(
      await db.appSettingDao.get('reader_pairing_v1_1_10'),
      jsonEncode({
        'sourceKeys': ['folder/page02.jpg', 'folder/page10.jpg'],
      }),
    );
  });

  test('删除最后一个起点及章节重置移除键，不影响其他章节', () async {
    await store.setPairingStart(1, 10, 'page01.jpg', true);
    await store.setPairingStart(1, 11, 'page02.jpg', true);
    expect(await store.setPairingStart(1, 10, 'page01.jpg', false), isEmpty);
    expect(await db.appSettingDao.get('reader_pairing_v1_1_10'), isNull);

    await store.setPairingStart(1, 10, 'page03.jpg', true);
    await store.resetPairingStarts(1, 10);
    expect(await store.loadPairingStarts(1, 10), isEmpty);
    expect(await db.appSettingDao.get('reader_pairing_v1_1_10'), isNull);
    expect(await store.loadPairingStarts(1, 11), {'page02.jpg'});
  });

  test('快速添加删除重置按调用顺序执行，紧随的读取等待写入', () async {
    final writes = <Future<Object?>>[
      for (var index = 0; index < 20; index++)
        store.setPairingStart(1, 10, 'page$index.jpg', true),
      store.setPairingStart(1, 10, 'page4.jpg', false),
    ];
    final expected = {for (var index = 0; index < 20; index++) 'page$index.jpg'}
      ..remove('page4.jpg');
    expect(await store.loadPairingStarts(1, 10), expected);
    await Future.wait(writes);

    final reset = store.resetPairingStarts(1, 10);
    final afterReset = store.setPairingStart(1, 10, 'after-reset.jpg', true);
    final removed = store.setPairingStart(1, 10, 'after-reset.jpg', false);
    final finalWrite = store.setPairingStart(1, 10, 'final.jpg', true);
    expect(await store.loadPairingStarts(1, 10), {'final.jpg'});
    await Future.wait<Object?>([reset, afterReset, removed, finalWrite]);
  });

  test('损坏 JSON 和非法成员可降级，配置保存/重置互不影响', () async {
    const key = 'reader_pairing_v1_1_10';
    for (final raw in ['{broken', '[]', 'null', '{"sourceKeys":42}']) {
      await db.appSettingDao.set(key, raw);
      expect(await store.loadPairingStarts(1, 10), isEmpty);
    }
    await db.appSettingDao.set(
      key,
      jsonEncode({
        'sourceKeys': ['dir/page.jpg', '', 7, null, 'dir/page.jpg'],
      }),
    );
    expect(await store.loadPairingStarts(1, 10), {'dir/page.jpg'});
    await store.setPairingStart(1, 10, '', true);
    expect(await store.loadPairingStarts(1, 10), {'dir/page.jpg'});

    await store.save(const ReaderConfig(mode: ReaderMode.doublePage));
    await store.save(const ReaderConfig(autoCrop: true), comicId: 1);
    expect(await store.hasComicOverride(1), isTrue);
    await store.resetComic(1);
    expect(await store.hasComicOverride(1), isFalse);
    expect((await store.load(comicId: 1)).mode, ReaderMode.doublePage);
    expect(await store.loadPairingStarts(1, 10), {'dir/page.jpg'});
    await store.resetPairingStarts(1, 10);
    expect((await store.load()).mode, ReaderMode.doublePage);
  });

  test('存储失败传回调用方，失败后同一队列仍可继续', () async {
    await db.customStatement('''
      CREATE TRIGGER reject_pairing BEFORE INSERT ON app_settings
      WHEN NEW.key = 'reader_pairing_v1_1_10'
      BEGIN SELECT RAISE(FAIL, 'pairing write rejected'); END
    ''');
    final rejected = store.setPairingStart(1, 10, 'page01.jpg', true);
    final succeeded = store.setPairingStart(1, 11, 'page02.jpg', true);
    await expectLater(rejected, throwsA(anything));
    expect(await succeeded, {'page02.jpg'});
    expect(await store.loadPairingStarts(1, 10), isEmpty);
    await db.customStatement('DROP TRIGGER reject_pairing');
    expect(await store.setPairingStart(1, 10, 'page03.jpg', true), {
      'page03.jpg',
    });
    expect(await store.loadPairingStarts(1, 11), {'page02.jpg'});
  });

  test('重建数据源和关闭重开数据库保留章节起点', () async {
    final directory = Directory.systemTemp.createTempSync('reader_pairing_');
    final file = File('${directory.path}/settings.sqlite');
    final original = AppDatabase.forTesting(NativeDatabase(file));
    try {
      await ReaderConfigLocalDataSource(
        original,
      ).setPairingStart(4, 20, '卷一/第02页.jpg', true);
      expect(
        await ReaderConfigLocalDataSource(original).loadPairingStarts(4, 20),
        {'卷一/第02页.jpg'},
      );
    } finally {
      await original.close();
    }
    final reopened = AppDatabase.forTesting(NativeDatabase(file));
    try {
      expect(
        await ReaderConfigLocalDataSource(reopened).loadPairingStarts(4, 20),
        {'卷一/第02页.jpg'},
      );
    } finally {
      await reopened.close();
      directory.deleteSync(recursive: true);
    }
  });
}

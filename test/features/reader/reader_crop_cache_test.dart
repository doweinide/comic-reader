import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';

void main() {
  late AppDatabase db;
  late ReaderCropCacheLocalDataSource cache;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cache = ReaderCropCacheLocalDataSource(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('可持久化命中裁边结果', () async {
    await cache.saveRect(
      '/tmp/chapter.cbz',
      7,
      left: 0.1,
      top: 0.2,
      right: 0.9,
      bottom: 0.8,
    );

    final raw = await cache.loadRaw('/tmp/chapter.cbz', 7);
    expect(raw?['hit'], isTrue);
    expect(raw?['l'], 0.1);
    expect(raw?['t'], 0.2);
    expect(raw?['r'], 0.9);
    expect(raw?['b'], 0.8);
  });

  test('可持久化未命中结果以避免重复扫描', () async {
    await cache.saveMiss('/tmp/chapter.cbz', 8);

    final raw = await cache.loadRaw('/tmp/chapter.cbz', 8);
    expect(raw?['hit'], isFalse);
  });
}

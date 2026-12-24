import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode, seedComic;

const _tagName = '长篇_100%';

SyncEvent _event(
  String type,
  String key,
  int milliseconds,
  SyncOperation operation,
  Map<String, dynamic> payload, {
  String device = 'peer',
}) => SyncEvent(
  eventId: '$type-$key-$milliseconds-$device',
  deviceId: device,
  entityType: type,
  entityId: key,
  operation: operation,
  timestamp: DateTime.utc(2026).add(Duration(milliseconds: milliseconds)),
  payload: payload,
);

SyncEvent _favorite(int time, bool value, {String device = 'peer'}) => _event(
  'favorite',
  'book',
  time,
  SyncOperation.update,
  {'favorite': value},
  device: device,
);

SyncEvent _tag(int time, SyncOperation operation) =>
    _event('tag', _tagName, time, operation, {'name': _tagName});

SyncEvent _tagLink(String comic, int time, bool assigned) => _event(
  'comic_tag',
  SyncKeys.comicTagId(comic, _tagName),
  time,
  assigned ? SyncOperation.create : SyncOperation.delete,
  {'comicSyncKey': comic, 'tagName': _tagName, 'assigned': assigned},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<SyncNode> node(String id) async {
    final result = await createNode(id, withServer: false);
    addTearDown(result.close);
    return result;
  }

  test('补入同名来源时先保留待处理收藏，只对唯一匹配的书重放', () async {
    final desktop = await node('desktop');
    final service = desktop.syncService;
    await service.applyRemoteEvent(_favorite(20, true));
    final first = await seedComic(desktop.db, '/a/book');
    final second = await seedComic(desktop.db, '/b/book');
    await service.restoreProgress('book');
    expect((await desktop.db.comicDao.getById(first))!.favorite, isFalse);
    expect((await desktop.db.comicDao.getById(second))!.favorite, isFalse);
    await desktop.db.comicDao.remove(second);
    await service.restoreProgress('book');
    expect((await desktop.db.comicDao.getById(first))!.favorite, isTrue);
  });

  test('同一秒内取消收藏后，晚到的旧收藏不能覆盖', () async {
    final desktop = await node('desktop');
    final comic = await seedComic(desktop.db, '/books/book');
    final service = desktop.syncService;

    await service.applyRemoteEvent(_favorite(20, false, device: 'a'));
    await service.applyRemoteEvent(_favorite(10, true, device: 'z'));
    expect((await desktop.db.comicDao.getById(comic))!.favorite, isFalse);

    await service.applyRemoteEvent(_favorite(30, true, device: 'a'));
    expect((await desktop.db.comicDao.getById(comic))!.favorite, isTrue);
  });

  test('漫画后入库时，较旧的收藏事件不阻断较新的待应用事件', () async {
    final desktop = await node('desktop');
    final service = desktop.syncService;
    await service.applyRemoteEvent(_favorite(20, true));
    await service.applyRemoteEvent(_favorite(10, false));

    final comic = await seedComic(desktop.db, '/books/book');
    await service.restoreProgress('book');
    expect((await desktop.db.comicDao.getById(comic))!.favorite, isTrue);
  });

  test('标签删除与重建的结果和事件到达顺序无关', () async {
    final first = await node('first');
    final second = await node('second');
    final create = _tag(10, SyncOperation.create);
    final oldLink = _tagLink('book', 20, true);
    final delete = _tag(30, SyncOperation.delete);
    final recreate = _tag(40, SyncOperation.create);
    final newLink = _tagLink('another', 50, true);

    for (final (receiver, changes) in [
      (first, [create, oldLink, delete, newLink, recreate]),
      (second, [recreate, oldLink, newLink, delete, create]),
    ]) {
      final book = await seedComic(receiver.db, '/books/book');
      final another = await seedComic(receiver.db, '/books/another');
      for (final event in changes) {
        await receiver.syncService.applyRemoteEvent(event);
      }
      expect(await receiver.db.tagDao.getByName(_tagName), isNotNull);
      expect(await receiver.db.tagDao.getByComic(book), isEmpty);
      expect(
        (await receiver.db.tagDao.getByComic(another)).map((tag) => tag.name),
        [_tagName],
      );
    }
  });

  test('移除标签归属与删除标签都不会被晚到的旧指派撤销', () async {
    final desktop = await node('desktop');
    final comic = await seedComic(desktop.db, '/books/book');
    final service = desktop.syncService;

    await service.applyRemoteEvent(_tagLink('book', 30, false));
    expect(await desktop.db.tagDao.getByName(_tagName), isNull);
    await service.applyRemoteEvent(_tag(10, SyncOperation.create));
    await service.applyRemoteEvent(_tagLink('book', 20, true));
    expect(await desktop.db.tagDao.getByComic(comic), isEmpty);

    await service.applyRemoteEvent(_tag(50, SyncOperation.delete));
    await service.applyRemoteEvent(_tagLink('book', 40, true));
    await service.applyRemoteEvent(_tag(5, SyncOperation.create));
    expect(await desktop.db.tagDao.getByName(_tagName), isNull);

    await service.applyRemoteEvent(_tag(60, SyncOperation.create));
    await service.applyRemoteEvent(
      _event(
        'comic_tag',
        SyncKeys.comicTagId('book', _tagName),
        70,
        SyncOperation.create,
        const {'assigned': true},
      ),
    );
    expect((await desktop.db.tagDao.getByComic(comic)).map((tag) => tag.name), [
      _tagName,
    ]);
  });
}

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/library/data/services/comic_title_tags.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sync/metadata_sync_e2e_test.dart'
    show createNode, seedComic, SyncNode;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(SyncNode, ComicTitleTags)> library(String device) async {
    final node = await createNode(device, withServer: false);
    final sink = SyncEventSinkImpl(node.db, node.eventStore, node.identity);
    addTearDown(node.close);
    addTearDown(sink.dispose);
    return (node, ComicTitleTags(node.db, sink));
  }

  test('两种配对括号各生成一项，忽略重复、空白和不配对的括号', () {
    expect(ComicTitleTags.names('【 作 者 】[AuThOr][author] []【 】 【错] [残缺'), [
      '作 者',
      'AuThOr',
    ]);
  });

  test('旧书跨批补齐，监听新书与改名，保留手工分类和手动移除', () async {
    final (node, classifier) = await library('mobile');
    final db = node.db;
    final local = node.local();
    final keep = await local.insertTag('手动');
    final first = await seedComic(db, '/a', title: '【作家】[Édition]');
    await local.setComicTags(first, [keep.id]);
    for (var i = 0; i < 35; i++) {
      await seedComic(db, '/more/$i', title: '【作家】');
    }
    await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '[隐私]',
            sortKey: 'p',
            sourcePath: '/p',
            isPrivate: const Value(true),
          ),
        );
    final updates = StreamIterator(classifier.watch());
    addTearDown(updates.cancel);
    expect(await updates.moveNext(), isTrue);
    expect(
      (await db.tagDao.getByComic(first)).map((t) => t.name),
      unorderedEquals(['手动', '作家', 'Édition']),
    );
    expect(await db.tagDao.getByName('隐私'), isNull);
    final author = (await db.tagDao.getByName('作家'))!;
    expect(await db.tagDao.getComicIdsByTag(author.id), hasLength(36));

    await local.setComicTags(first, [keep.id]);
    final added = await seedComic(db, '/new', title: '[édition]【新类】');
    expect(await updates.moveNext(), isTrue);
    expect(
      (await db.tagDao.getByComic(added)).map((t) => t.name),
      unorderedEquals(['Édition', '新类']),
    );
    await (db.update(db.comics)..where((t) => t.id.equals(first))).write(
      const ComicsCompanion(title: Value('【作家】[Édition]【新类】')),
    );
    expect(await updates.moveNext(), isTrue);
    expect(
      (await db.tagDao.getByComic(first)).map((t) => t.name),
      unorderedEquals(['手动', '新类']),
    );
    await classifier.classifyPending();
    expect((await db.select(db.tags).get()).length, 4);
  });

  test('异名设备收到自动标签；旧设备的手工移除优先于新设备的自动分类', () async {
    final (a, classifyA) = await library('a');
    final (b, classifyB) = await library('b');
    final idA = await seedComic(a.db, '/a/book', title: '【作者】书');
    final idB = await seedComic(b.db, '/b/book', title: '书');
    final key = SyncKeys.comicTagId('book', '作者');
    await classifyA.classifyPending();
    final baseline = (await a.eventStore.latestFor('comic_tag', key))!;
    await b.syncService.applyRemoteEvent(baseline);
    expect((await b.db.tagDao.getByComic(idB)).single.name, '作者');
    await b.local().setComicTags(idB, []);
    final removal = (await b.eventStore.latestFor('comic_tag', key))!;
    await a.syncService.applyRemoteEvent(removal);
    expect(await a.db.tagDao.getByComic(idA), isEmpty);
    await (b.db.update(b.db.comics)..where((t) => t.id.equals(idB))).write(
      const ComicsCompanion(title: Value('【作者】另一个书名')),
    );
    await classifyB.classifyPending();
    expect(await b.db.tagDao.getByComic(idB), isEmpty);
  });
  test('新设备刚分出的标签仍服从另一端之前删除的标签', () async {
    final (old, _) = await library('old');
    final local = old.local();
    final removed = await local.insertTag('作者');
    await local.deleteTag(removed.id);
    final deletion = (await old.eventStore.latestFor('tag', '作者'))!;
    final (fresh, classifier) = await library('fresh');
    final book = await seedComic(fresh.db, '/books/book', title: '【作者】');
    await classifier.classifyPending();
    final link = (await fresh.eventStore.latestFor(
      'comic_tag',
      SyncKeys.comicTagId('book', '作者'),
    ))!;
    await seedComic(old.db, '/old/book');
    await old.syncService.applyRemoteEvent(link);
    expect(await old.db.tagDao.getByName('作者'), isNull);
    await fresh.syncService.applyRemoteEvent(deletion);
    expect(await fresh.db.tagDao.getByComic(book), isEmpty);
    await seedComic(fresh.db, '/books/another', title: '[作者]');
    await classifier.classifyPending();
    expect(await fresh.db.tagDao.getByName('作者'), isNull);
  });
}

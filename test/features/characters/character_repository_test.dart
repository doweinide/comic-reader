import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/characters/data/character_repository_impl.dart';
import 'package:flutter_starter/features/characters/domain/character_models.dart';

const _box = CharacterBox(left: 0.1, top: 0.2, width: 0.3, height: 0.4);
const _otherBox = CharacterBox(left: 0.6, top: 0.2, width: 0.3, height: 0.4);

Future<(int, int)> _seed(
  AppDatabase db,
  String title, {
  bool isPrivate = false,
}) async {
  final comic = await db
      .into(db.comics)
      .insert(
        ComicsCompanion.insert(
          title: title,
          sortKey: title,
          sourcePath: '/$title',
          isPrivate: Value(isPrivate),
        ),
      );
  final chapter = await db
      .into(db.chapters)
      .insert(
        ChaptersCompanion.insert(
          comicId: comic,
          title: '第一话',
          path: '/$title/1.cbz',
          sortKey: '1',
          pageCount: const Value(4),
        ),
      );
  return (comic, chapter);
}

CharacterDetectionAssignment _face({
  CharacterBox box = _box,
  double confidence = 0.95,
  int? groupId,
  String? newGroupKey,
  Uint8List? thumbnail,
}) => CharacterDetectionAssignment(
  box: box,
  embedding: Float32List.fromList(List.generate(768, (i) => (i + 1) / 1000)),
  confidence: confidence,
  groupId: groupId,
  newGroupKey: newGroupKey,
  thumbnail: thumbnail,
);

void main() {
  late AppDatabase db;
  late CharacterRepositoryImpl repository;
  late int comic;
  late int chapter;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = CharacterRepositoryImpl(db);
    (comic, chapter) = await _seed(db, '漫画');
  });

  tearDown(() async => db.close());

  Future<List<CharacterReference>> save(
    List<CharacterDetectionAssignment> detections, {
    int page = 0,
    String sourceKey = 'page-0.jpg',
    String sourceRevision = 'page-0-v1',
    String modelVersion = 'ccip-v1',
  }) => repository.savePage(
    comicId: comic,
    chapterId: chapter,
    page: page,
    sourceKey: sourceKey,
    sourceRevision: sourceRevision,
    modelVersion: modelVersion,
    detections: detections,
  );

  Future<bool> analyzed({
    int page = 0,
    String sourceKey = 'page-0.jpg',
    String sourceRevision = 'page-0-v1',
    String modelVersion = 'ccip-v1',
  }) async =>
      await repository.analyzedVersion(
        comicId: comic,
        chapterId: chapter,
        page: page,
        sourceKey: sourceKey,
        sourceRevision: sourceRevision,
      ) ==
      modelVersion;

  test('逐页提交更新出场数及新增角色，仅代表画面变化时替换头像', () async {
    final groups = StreamIterator(repository.watchGroups(comic));
    addTearDown(groups.cancel);
    final first = await save([
      _face(newGroupKey: 'a', thumbnail: Uint8List.fromList([1])),
    ]);
    expect(await groups.moveNext(), isTrue);
    final avatar = groups.current.single.cover!.thumbnail;
    expect(avatar, [1]);
    await save(
      [
        _face(groupId: first.single.groupId, confidence: .8),
        _face(
          box: _otherBox,
          newGroupKey: 'b',
          thumbnail: Uint8List.fromList([2]),
        ),
      ],
      page: 1,
      sourceKey: '1.jpg',
    );
    expect(await groups.moveNext(), isTrue);
    expect(groups.current.map((g) => g.appearanceCount), [2, 1]);
    expect(groups.current.first.cover!.thumbnail, same(avatar));
    expect(groups.current.last.cover!.thumbnail, [2]);
    await save(
      [
        _face(
          groupId: first.single.groupId,
          confidence: 1,
          thumbnail: Uint8List.fromList([3]),
        ),
      ],
      page: 2,
      sourceKey: '2.jpg',
    );
    expect(await groups.moveNext(), isTrue);
    expect(groups.current.first.cover!.thumbnail, [3]);
  });

  test('重分组只读取相同页的兼容特征，旧命名组仍可作为归属目标', () async {
    final group = await repository.createGroup(comic, name: '示例');
    await save([_face(groupId: group), _face(newGroupKey: 'new')]);
    final refs = await repository.getReferences(
      comic,
      'ccip-v1/groups-2',
      compatibleFeatureVersion: 'ccip-v1',
    );
    expect(refs.map((r) => r.groupId), [group]);
    Future<List<Object>?> cached(String revision, String version) =>
        repository.readDetections(
          comicId: comic,
          chapterId: chapter,
          page: 0,
          sourceKey: 'page-0.jpg',
          sourceRevision: revision,
          modelVersion: version,
        );
    expect(await cached('page-0-v1', 'ccip-v1'), hasLength(2));
    expect(await cached('page-0-v2', 'ccip-v1'), isNull);
    expect(await cached('page-0-v1', 'another-model'), isNull);
  });

  test('旧分组保留已命名代表，低置信自动结果不成为后续识别依据', () async {
    final group = await repository.createGroup(comic, name: '主角');
    await save([_face(groupId: group)], modelVersion: 'ccip-v1/groups-2');
    const current = 'ccip-v1/groups-3';
    await repository.prepareAnalysis(comic, current);
    await save(
      [_face(groupId: group, confidence: 0.55)],
      modelVersion: current,
      page: 1,
      sourceKey: '1.png',
    );
    final refs = await repository.getReferences(
      comic,
      current,
      compatibleFeatureVersion: 'ccip-v1',
    );
    expect(refs.single.groupId, group);
    expect(refs.single.manuallyAssigned, isTrue);
    expect(
      await repository.getReferences(
        comic,
        current,
        compatibleFeatureVersion: 'ccip-v2',
      ),
      isEmpty,
    );
  });

  test('没有检测到脸的页面也记录完成，只有版本变化才重新分析', () async {
    expect(await analyzed(), isFalse);
    expect(await save([]), isEmpty);
    expect(await analyzed(), isTrue);
    expect(await analyzed(sourceRevision: 'page-0-v2'), isFalse);
    expect(await analyzed(modelVersion: 'ccip-v2'), isFalse);
    expect(await repository.watchGroups(comic).first, isEmpty);
  });

  test('交错分析两本漫画各自从角色 1 开始，重排、命名和合并保留其他编号', () async {
    final (otherComic, otherChapter) = await _seed(db, '第二本');
    final first = (await save([_face(newGroupKey: 'a')])).single.groupId;
    final other = await repository.savePage(
      comicId: otherComic,
      chapterId: otherChapter,
      page: 0,
      sourceKey: '0.jpg',
      sourceRevision: 'other-v1',
      modelVersion: 'ccip-v1',
      detections: [
        _face(newGroupKey: 'a'),
        _face(newGroupKey: 'b'),
      ],
    );
    final next = await save(
      [
        _face(newGroupKey: 'b'),
        _face(box: _otherBox, newGroupKey: 'b'),
        _face(newGroupKey: 'c'),
      ],
      page: 1,
      sourceKey: '1.jpg',
    );
    final second = next.first.groupId;
    final third = next.last.groupId;
    // The most frequently seen role appears first in the album.
    expect((await repository.watchGroups(comic).first).map((g) => g.name), [
      '角色 2',
      '角色 1',
      '角色 3',
    ]);
    expect(
      (await repository.watchGroups(otherComic).first).map((g) => g.name),
      ['角色 1', '角色 2'],
    );
    expect(other.first.groupId, isNot(first));

    await repository.renameGroup(comic, second, '主角');
    await repository.mergeGroups(comic, first, second);
    final groups = await repository.watchGroups(comic).first;
    expect(
      {for (final g in groups) g.id: g.name},
      {second: '主角', third: '角色 3'},
    );

    await repository.clearComic(comic);
    await save([_face(newGroupKey: 'start-again')]);
    expect((await repository.watchGroups(comic).first).single.name, '角色 1');
    expect(
      (await repository.watchGroups(otherComic).first).map((g) => g.name),
      ['角色 1', '角色 2'],
    );
  });

  test('分组升级中断重开仍保留命名时的头像，其余画面可重新归类', () async {
    const nextVersion = 'ccip-v1/groups-2';
    final initial = await save([
      _face(newGroupKey: 'hero'),
      _face(box: _otherBox, newGroupKey: 'hero'),
    ]);
    final hero = initial.first.groupId;
    await repository.renameGroup(comic, hero, '主角');
    final others = await save(
      [
        _face(newGroupKey: 'automatic'),
        _face(box: _otherBox, newGroupKey: 'manual'),
      ],
      page: 1,
      sourceKey: '1.jpg',
      sourceRevision: '1-v1',
    );
    await repository.moveAppearance(comic, others.last.appearanceId, null);

    await repository.prepareAnalysis(comic, nextVersion);
    await save(
      [_face(groupId: hero, confidence: 1)],
      page: 2,
      sourceKey: '2.jpg',
      sourceRevision: '2-v1',
      modelVersion: nextVersion,
    );
    // Resume after a higher-confidence automatic face has joined the group.
    await repository.prepareAnalysis(comic, nextVersion);
    final savedCover = (await repository.watchGroups(comic).first)
        .singleWhere((group) => group.id == hero)
        .cover!;
    expect(savedCover.id, initial.first.appearanceId);
    final before = await repository.watchAppearances(comic).first;
    expect(
      before.where((face) => face.manuallyAssigned).map((face) => face.id),
      unorderedEquals([savedCover.id, others.last.appearanceId]),
    );
    expect(
      before.singleWhere((face) => face.id == others.last.appearanceId).groupId,
      isNull,
    );

    await save([_face(), _face(box: _otherBox)], modelVersion: nextVersion);
    final page = (await repository.watchAppearances(comic).first).where(
      (face) => face.page == 0,
    );
    expect(page.first.groupId, hero);
    expect(page.first.manuallyAssigned, isTrue);
    expect(page.last.groupId, isNull);
    expect(page.last.manuallyAssigned, isFalse);
  });

  test('同一物理页的多张脸可分组，页内同临时键只创建一个角色', () async {
    final references = await save([
      _face(newGroupKey: 'same-person'),
      _face(box: _otherBox, newGroupKey: 'same-person'),
    ]);
    final groups = await repository.watchGroups(comic).first;
    expect(groups, hasLength(1));
    expect(groups.single.appearanceCount, 2);
    expect(references, hasLength(2));
    expect(references.map((item) => item.groupId).toSet(), {groups.single.id});
    final appearances = await repository.watchAppearances(comic).first;
    expect(appearances, hasLength(2));
    expect(appearances.map((item) => item.page).toSet(), {0});
    expect(appearances.first.chapterPath, '/漫画/1.cbz');
  });

  test('人工移到待确认后重复分析原页不会自动归回，保存幂等', () async {
    await save([_face(newGroupKey: 'initial')]);
    final original = (await repository.watchAppearances(comic).first).single;
    await repository.moveAppearance(comic, original.id, null);
    await save([_face(newGroupKey: 'wrong-automatic-group')]);
    final current = (await repository.watchAppearances(comic).first).single;
    expect(current.id, original.id);
    expect(current.groupId, isNull);
    expect(current.manuallyAssigned, isTrue);
    expect(await repository.watchUnassignedCount(comic).first, 1);
    expect(await repository.getReferences(comic, 'ccip-v1'), isEmpty);
  });

  test('人工命名与归组保留；相同内容升级模型时匹配对应脸的修订', () async {
    await save([_face(newGroupKey: 'automatic')]);
    final original = (await repository.watchAppearances(comic).first).single;
    final target = await repository.createGroup(comic, name: '主角');
    await repository.moveAppearance(comic, original.id, target);
    await repository.renameGroup(comic, target, '  主角的新名字  ');
    await save([
      _face(newGroupKey: 'model-v2-choice'),
    ], modelVersion: 'ccip-v2');
    final current = (await repository.watchAppearances(comic).first).single;
    expect(current.groupId, target);
    expect(current.manuallyAssigned, isTrue);
    expect(current.modelVersion, 'ccip-v2');
    final group = (await repository.watchGroups(comic).first).singleWhere(
      (item) => item.id == target,
    );
    expect(group.name, '主角的新名字');
    expect(await repository.getReferences(comic, 'ccip-v1'), isEmpty);
    expect(await repository.getReferences(comic, 'ccip-v2'), hasLength(1));
  });

  test('真实内容变化不沿用原页的人物身份，零检测会清掉旧出现', () async {
    await save([_face(newGroupKey: 'old')]);
    final original = (await repository.watchAppearances(comic).first).single;
    await repository.moveAppearance(comic, original.id, null);
    await save([], sourceRevision: 'page-0-replaced');
    expect(await repository.watchAppearances(comic).first, isEmpty);
    expect(await analyzed(sourceRevision: 'page-0-replaced'), isTrue);
    expect(await analyzed(), isFalse);
  });

  test('非法跨书归组使整页事务失败，不留下新角色或完成记录', () async {
    final (otherComic, _) = await _seed(db, '另一本');
    final foreignGroup = await repository.createGroup(
      otherComic,
      name: '别人的角色',
    );
    await expectLater(
      save([
        _face(newGroupKey: 'must-roll-back'),
        _face(box: _otherBox, groupId: foreignGroup),
      ]),
      throwsA(anything),
    );
    expect(await analyzed(), isFalse);
    expect(await repository.watchGroups(comic).first, isEmpty);
    expect(await repository.watchAppearances(comic).first, isEmpty);
  });

  test('合并角色保留所有出现并锁定人工选择，禁止跨书合并和移动', () async {
    await save([
      _face(newGroupKey: 'a'),
      _face(box: _otherBox, newGroupKey: 'b'),
    ]);
    final groups = await repository.watchGroups(comic).first;
    expect(groups, hasLength(2));
    final target = groups.first.id;
    await repository.mergeGroups(comic, groups.last.id, target);
    final merged = await repository.watchGroups(comic).first;
    expect(merged, hasLength(1));
    expect(merged.single.appearanceCount, 2);
    final appearances = await repository.watchAppearances(comic).first;
    expect(appearances.map((item) => item.groupId).toSet(), {target});
    expect(appearances.every((item) => item.manuallyAssigned), isTrue);

    final (otherComic, _) = await _seed(db, '另一本');
    final otherGroup = await repository.createGroup(otherComic, name: '其他');
    await expectLater(
      repository.mergeGroups(comic, target, otherGroup),
      throwsA(anything),
    );
    await expectLater(
      repository.moveAppearance(comic, appearances.first.id, otherGroup),
      throwsA(anything),
    );
    expect(
      (await repository.watchGroups(comic).first).single.appearanceCount,
      2,
    );
  });

  test('批量改归属会去重并锁定人工选择，清理空的未命名角色', () async {
    await save([_face(newGroupKey: 'initial'), _face(box: _otherBox)]);
    final originals = await repository.watchAppearances(comic).first;
    final ids = originals.map((item) => item.id).toList();
    final target = await repository.createGroup(comic, name: '主角');

    await repository.moveAppearances(comic, [...ids, ids.first], target);
    final assigned = await repository
        .watchAppearances(comic, groupId: target)
        .first;
    expect(assigned.map((item) => item.id), orderedEquals(ids));
    expect(assigned.every((item) => item.manuallyAssigned), isTrue);
    expect((await repository.watchGroups(comic).first).single.id, target);

    await repository.moveAppearances(comic, ids, null);
    final review = await repository
        .watchAppearances(comic, unassignedOnly: true)
        .first;
    expect(review.map((item) => item.id), orderedEquals(ids));
    expect(review.every((item) => item.manuallyAssigned), isTrue);
    expect((await repository.watchGroups(comic).first).single.name, '主角');
    expect(await analyzed(), isTrue);
  });

  test('批量更新最后一批遇到其他漫画画面时回滚，修正后可重试', () async {
    const count = 1000;
    final target = await repository.createGroup(comic, name: '主角');
    final (otherComic, otherChapter) = await _seed(db, '其他漫画');
    await db.batch((batch) {
      batch.insertAll(db.characterAppearances, [
        for (var page = 0; page <= count; page++)
          CharacterAppearancesCompanion.insert(
            comicId: page == count ? otherComic : comic,
            chapterId: page == count ? otherChapter : chapter,
            page: page,
            sourceKey: '$page.png',
            sourceRevision: 'v1',
            modelVersion: 'ccip-v1',
            left: _box.left,
            top: _box.top,
            width: _box.width,
            height: _box.height,
            confidence: 0.95,
            embedding: Uint8List(4),
          ),
      ]);
    });
    final ids = (await repository.watchAppearances(comic, limit: count).first)
        .map((item) => item.id)
        .toList();
    final foreign =
        (await repository.watchAppearances(otherComic).first).single;

    await expectLater(
      repository.moveAppearances(comic, [...ids, foreign.id], target),
      throwsStateError,
    );
    expect(await repository.watchUnassignedCount(comic).first, count);
    expect(await repository.watchUnassignedCount(otherComic).first, 1);

    await repository.moveAppearances(comic, ids, target);
    expect(await repository.watchUnassignedCount(comic).first, 0);
    expect(
      (await repository.watchGroups(comic).first).single.appearanceCount,
      count,
    );
    expect(await repository.watchUnassignedCount(otherComic).first, 1);
  });

  test('新建角色和批量归组同事务，失效画面不会留下空角色', () async {
    await save([_face(), _face(box: _otherBox)]);
    final ids = (await repository.watchAppearances(comic).first)
        .map((item) => item.id)
        .toList();
    await expectLater(
      repository.createGroupWithAppearances(comic, '主角', [...ids, -1]),
      throwsStateError,
    );
    expect(await repository.watchGroups(comic).first, isEmpty);
    expect(await repository.watchUnassignedCount(comic).first, ids.length);

    await repository.createGroupWithAppearances(comic, ' 主角 ', ids);
    final group = (await repository.watchGroups(comic).first).single;
    expect(group.name, '主角');
    expect(group.appearanceCount, ids.length);
    expect(await repository.watchUnassignedCount(comic).first, 0);
  });

  test('特征采样按角色限额且仅返回当前模型版本', () async {
    await save([_face(newGroupKey: 'a')]);
    final group = (await repository.watchGroups(comic).first).single.id;
    for (var page = 1; page < 4; page++) {
      await save(
        [_face(groupId: group)],
        page: page,
        sourceKey: 'page-$page.jpg',
        sourceRevision: 'page-$page-v1',
      );
    }
    final refs = await repository.getReferences(
      comic,
      'ccip-v1',
      maxPerGroup: 2,
    );
    expect(refs, hasLength(2));
    expect(refs.every((item) => item.groupId == group), isTrue);
    expect(refs.first.embedding.length, 768);
    expect(refs.first.embedding.first, closeTo(0.001, 0.000001));
    expect(await repository.getReferences(comic, 'unavailable-model'), isEmpty);
  });

  test('历次比较复用已入选的向量，人工移动和内容替换立即生效', () async {
    final samples = await save([
      _face(newGroupKey: 'a', confidence: .9),
      _face(newGroupKey: 'a', confidence: .8),
      _face(newGroupKey: 'b'),
    ]);
    final a = samples.first.groupId;
    final b = samples.last.groupId;
    Future<List<CharacterReference>> refs(List<CharacterReference> previous) =>
        repository.getReferences(
          comic,
          'ccip-v1',
          maxPerGroup: 1,
          previous: previous,
        );
    final first = await refs([]);
    final same = await refs(first);
    expect(identical(first.first.embedding, same.first.embedding), isTrue);
    expect(identical(first.last.embedding, same.last.embedding), isTrue);
    await repository.moveAppearance(comic, samples[1].appearanceId, b);
    final moved = await refs(same);
    expect(moved.map((sample) => sample.appearanceId), [
      samples.first.appearanceId,
      samples[1].appearanceId,
    ]);
    expect(moved.last.manuallyAssigned, isTrue);
    expect(identical(moved.first.embedding, same.first.embedding), isTrue);

    await save([_face(groupId: a)], sourceRevision: 'new-content');
    final replaced = await refs(moved);
    expect(replaced.single.groupId, a);
    expect(replaced.single.appearanceId, isNot(samples.first.appearanceId));
    expect(
      identical(replaced.single.embedding, moved.first.embedding),
      isFalse,
    );
  });

  test('真实缩略图持久化并用于相册封面，特征读取只返回向量', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xffe94b68), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(8, 8);
    final thumbnail = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    await save([_face(newGroupKey: 'hero', thumbnail: thumbnail)]);

    final appearance = (await repository.watchAppearances(comic).first).single;
    final group = (await repository.watchGroups(comic).first).single;
    expect(appearance.thumbnail, orderedEquals(thumbnail));
    expect(group.cover!.thumbnail, orderedEquals(thumbnail));
    final references = await repository.getReferences(comic, 'ccip-v1');
    expect(references, hasLength(1));
    expect(references.single.embedding.length, 768);
    expect(references.single.embedding.lengthInBytes, 768 * 4);
    expect(references.single.embedding, orderedEquals(_face().embedding));
  });

  test('出现画面分页没有遗漏或重复，非法分页参数立即拒绝', () async {
    await save([
      for (var index = 0; index < 5; index++)
        _face(
          box: CharacterBox(
            left: index * 0.15,
            top: 0.2,
            width: 0.1,
            height: 0.2,
          ),
          newGroupKey: 'hero',
        ),
    ]);
    final first = await repository.watchAppearances(comic, limit: 2).first;
    final second = await repository
        .watchAppearances(comic, limit: 2, offset: 2)
        .first;
    final third = await repository
        .watchAppearances(comic, limit: 2, offset: 4)
        .first;
    expect(first, hasLength(2));
    expect(second, hasLength(2));
    expect(third, hasLength(1));
    final ids = [...first, ...second, ...third].map((item) => item.id).toList();
    expect(ids.toSet(), hasLength(5));
    expect(
      ids,
      orderedEquals(
        (await repository.watchAppearances(comic).first).map((item) => item.id),
      ),
    );
    expect(
      await repository.watchAppearances(comic, limit: 2, offset: 5).first,
      isEmpty,
    );
    expect(
      () => repository.watchAppearances(comic, limit: 0),
      throwsArgumentError,
    );
    expect(
      () => repository.watchAppearances(comic, limit: 1001),
      throwsArgumentError,
    );
    expect(
      () => repository.watchAppearances(comic, offset: -1),
      throwsArgumentError,
    );
  });

  test('稳定来源重排页码并删除消失的页，保留角色名称与人工选择', () async {
    await save([_face(newGroupKey: 'a')]);
    final original = (await repository.watchAppearances(comic).first).single;
    await repository.moveAppearance(comic, original.id, null);
    await save(
      [_face(newGroupKey: 'b')],
      page: 1,
      sourceKey: 'page-1.jpg',
      sourceRevision: 'page-1-v1',
    );
    await repository.reconcileChapter(
      comicId: comic,
      chapterId: chapter,
      pagesBySourceKey: {'page-0.jpg': 2},
    );
    final current = (await repository.watchAppearances(comic).first).single;
    expect(current.page, 2);
    expect(current.sourceKey, 'page-0.jpg');
    expect(current.groupId, isNull);
    expect(current.manuallyAssigned, isTrue);
    expect(await analyzed(page: 2), isTrue);
    expect(await analyzed(), isFalse);
    expect(
      await analyzed(
        page: 1,
        sourceKey: 'page-1.jpg',
        sourceRevision: 'page-1-v1',
      ),
      isFalse,
    );
  });

  test('分页可仅读取元数据，缩略图按书和画面 ID 分批读取', () async {
    final bytes = Uint8List.fromList([8, 6, 7]);
    await save([_face(thumbnail: bytes), _face(box: _otherBox)]);
    final metadata = await repository
        .watchAppearances(comic, includeThumbnails: false)
        .first;
    expect(metadata, hasLength(2));
    expect(metadata.every((a) => a.thumbnail == null), isTrue);
    final ids = metadata.map((a) => a.id).toList();
    final batch = await repository.readAppearanceThumbnails(comic, ids);
    expect(batch.keys, [ids.first]);
    expect(batch[ids.first], orderedEquals(bytes));
    final (other, _) = await _seed(db, '另一部');
    expect(await repository.readAppearanceThumbnails(other, ids), isEmpty);
    expect(await repository.readAppearanceThumbnails(comic, []), isEmpty);
  });

  test('隐私默认隔离，显式授权的仓库可读取与分析', () async {
    final (privateComic, privateChapter) = await _seed(
      db,
      '私有漫画',
      isPrivate: true,
    );
    final unlocked = CharacterRepositoryImpl(db, allowPrivate: true);
    await unlocked.savePage(
      comicId: privateComic,
      chapterId: privateChapter,
      page: 0,
      sourceKey: 'secret.jpg',
      sourceRevision: 'secret-v1',
      modelVersion: 'ccip-v1',
      detections: [
        _face(newGroupKey: 'secret', thumbnail: Uint8List.fromList([1])),
      ],
    );
    expect(await repository.watchGroups(privateComic).first, isEmpty);
    expect(await repository.watchAppearances(privateComic).first, isEmpty);
    expect(await repository.watchUnassignedCount(privateComic).first, 0);
    expect(await repository.getReferences(privateComic, 'ccip-v1'), isEmpty);
    expect(await unlocked.watchGroups(privateComic).first, hasLength(1));
    await expectLater(
      repository.createGroup(privateComic, name: '拒绝'),
      throwsA(anything),
    );
    final privateAppearance =
        (await unlocked.watchAppearances(privateComic).first).single;
    expect(
      await repository.readAppearanceThumbnails(privateComic, [
        privateAppearance.id,
      ]),
      isEmpty,
    );
    expect(
      await unlocked.readAppearanceThumbnails(privateComic, [
        privateAppearance.id,
      ]),
      hasLength(1),
    );
    await expectLater(
      repository.moveAppearances(privateComic, [privateAppearance.id], null),
      throwsStateError,
    );
    await expectLater(repository.clearComic(privateComic), throwsA(anything));
    final unchanged =
        (await unlocked.watchAppearances(privateComic).first).single;
    expect(unchanged.groupId, privateAppearance.groupId);
    expect(unchanged.manuallyAssigned, isFalse);
  });

  test('删除章节级联清理出现和页记录，删除漫画清理角色且不影响其他书', () async {
    await save([_face(newGroupKey: 'a')]);
    final (otherComic, _) = await _seed(db, '另一部');
    await repository.createGroup(otherComic, name: '保留');
    await (db.delete(db.chapters)..where((row) => row.id.equals(chapter))).go();
    expect(await repository.watchAppearances(comic).first, isEmpty);
    expect(await repository.getReferences(comic, 'ccip-v1'), isEmpty);
    await repository.prepareAnalysis(comic, 'ccip-v1');
    final leftovers = await (db.select(
      db.characterGroups,
    )..where((row) => row.comicId.equals(comic))).get();
    expect(leftovers, isEmpty);

    await (db.delete(db.comics)..where((row) => row.id.equals(comic))).go();
    expect(await repository.watchGroups(comic).first, isEmpty);
    expect((await repository.watchGroups(otherComic).first).single.name, '保留');
  });

  test('清理识别数据不会删除漫画、章节或阅读进度', () async {
    await save([_face(newGroupKey: 'a')]);
    await db
        .into(db.readingProgresses)
        .insert(
          ReadingProgressesCompanion.insert(
            comicId: comic,
            chapterId: Value(chapter),
            page: const Value(2),
          ),
        );
    await repository.clearComic(comic);
    expect(await repository.watchGroups(comic).first, isEmpty);
    expect(await repository.watchAppearances(comic).first, isEmpty);
    expect(await analyzed(), isFalse);
    expect(await db.comicDao.getById(comic), isNotNull);
    expect((await db.readingProgressDao.getByComic(comic))!.page, 2);
  });

  test('阈值内明显最佳角色才自动归组，竞争候选保留待确认', () {
    expect(matchCharacterGroup({1: 0.1, 2: 0.3}, threshold: 0.18), 1);
    expect(matchCharacterGroup({1: 0.1, 2: 0.11}, threshold: 0.18), isNull);
    expect(matchCharacterGroup({1: 0.2}, threshold: 0.18), isNull);
    expect(matchCharacterGroup({}, threshold: 0.18), isNull);
    expect(matchCharacterGroup({1: double.nan, 2: 0.12}, threshold: 0.18), 2);
    expect(matchCharacterGroup({1: 0.3, 2: 0.2, 3: 0.1}, threshold: 0.18), 3);
    expect(
      matchCharacterGroup({1: 0.3, 2: 0.1, 3: 0.1}, threshold: 0.18),
      isNull,
    );
  });
}

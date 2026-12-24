import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/result/result.dart';
import 'package:flutter_starter/features/characters/application/character_analysis_controller.dart';
import 'package:flutter_starter/features/characters/data/character_repository_impl.dart';
import 'package:flutter_starter/features/characters/domain/character_inference.dart';
import 'package:flutter_starter/features/characters/domain/character_models.dart';
import 'package:flutter_starter/features/characters/domain/character_repository.dart';
import 'package:flutter_starter/features/characters/presentation/providers/character_providers.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/repositories/chapter_repository.dart';
import 'package:flutter_starter/features/library/domain/repositories/comic_repository.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

const _box = CharacterBox(left: 0.1, top: 0.2, width: 0.3, height: 0.4);

DetectedCharacter _face(double value, {double confidence = 0.95}) =>
    DetectedCharacter(
      box: _box,
      confidence: confidence,
      embedding: Float32List.fromList([value]),
      thumbnail: Uint8List.fromList([1, 2, 3]),
    );

void main() {
  late _Fixture fixture;
  setUp(() => fixture = _Fixture());
  tearDown(() => fixture.controller.dispose());

  test('逐页检查点包含零检测，重跑跳过未变化页而重新分析变化页', () async {
    fixture.engine.onDetect = (bytes) async => switch (bytes.first) {
      2 => [],
      3 => [_face(0.3, confidence: 0.64)],
      _ => [_face(bytes.first / 10, confidence: 0.65)],
    };
    await fixture.controller.start(1);

    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.state.completedPages, 3);
    expect(fixture.state.detectedFaces, 2);
    expect(fixture.store.saved, hasLength(3));
    expect(fixture.store.referenceReads, 2);
    expect(fixture.store.saved.first.detections.single.newGroupKey, isNotNull);
    expect(fixture.store.saved[1].detections, isEmpty);
    final pending = fixture.store.saved.last.detections.single;
    expect(pending.groupId, isNull);
    expect(pending.newGroupKey, isNull);
    expect(fixture.reader.disposeCount, 1);
    expect(fixture.engine.closeCalls, 1);
    expect(
      fixture.store.saved.first.sourceRevision,
      sha256.convert(fixture.reader.pages.first).toString(),
    );

    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 3);
    expect(fixture.loader.loads, 1);
    expect(fixture.store.saved, hasLength(3));
    expect(fixture.store.referenceReads, 2);
    expect(fixture.state.completedPages, 3);

    fixture.reader.pages[1] = Uint8List.fromList([4, 5, 6]);
    final downloadCheckpoints = <int>[];
    fixture.controller.addListener((state) {
      if (state.phase == CharacterAnalysisPhase.downloading) {
        downloadCheckpoints.add(state.completedPages);
      }
    });
    await fixture.controller.start(1);
    expect(downloadCheckpoints, [1]);
    expect(fixture.engine.detectCalls, 4);
    expect(fixture.store.saved, hasLength(4));
    expect(fixture.store.referenceReads, 3);
    expect(fixture.store.saved.last.page, 1);
  });

  test('1200 页跨页使用已有角色，末页提交后重跑复用检查点', () async {
    const pageCount = 1200;
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final comic = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: '长篇',
            sortKey: '1',
            sourcePath: '/comic',
          ),
        );
    await db
        .into(db.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comic,
            title: '漫画',
            path: '/comic/1',
            sortKey: '1',
          ),
        );
    final store = CharacterRepositoryImpl(db);
    final controller = CharacterAnalysisController(
      characterRepository: () => store,
      comics: fixture.comics,
      chapters: _Chapters(),
      reader: fixture.reader,
      loader: fixture.loader,
      privacyUnlocked: () => false,
    );
    addTearDown(controller.dispose);
    late CharacterAnalysisState state;
    controller.addListener((value) => state = value);
    fixture.reader.pages
      ..clear()
      ..addAll(
        List.generate(
          pageCount,
          (page) => Uint8List.fromList([page % 4, page & 255, page >> 8]),
        ),
      );
    fixture.engine.onDetect = (bytes) async => [_face(bytes.first.toDouble())];
    await controller.start(comic);
    expect(
      state.phase,
      CharacterAnalysisPhase.completed,
      reason: state.message,
    );
    expect(state.completedPages, pageCount);
    expect(state.skippedPages, 0);
    final groups = await store.watchGroups(comic).first;
    expect(groups, hasLength(4));
    expect(groups.map((group) => group.appearanceCount), everyElement(300));
    final last = await store
        .watchAppearances(comic, offset: pageCount - 1)
        .first;
    expect(last.single.page, pageCount - 1);

    await controller.start(comic);
    expect(state.completedPages, pageCount);
    expect(fixture.engine.detectCalls, pageCount);
  });

  test('同轮相同页面只检测一次，逐页保存，换内容后不跨任务沿用结果', () async {
    fixture.reader.pages[2] = Uint8List.fromList(fixture.reader.pages.first);
    fixture.engine.onDetect = (bytes) async => [_face(bytes.first.toDouble())];
    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 2);
    expect(fixture.store.saved.map((p) => p.page), [0, 1, 2]);
    expect(fixture.store.referenceReads, 3);
    fixture.reader.pages[2] = Uint8List.fromList([2]);
    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 3);
    expect(fixture.store.saved.last.detections.single.embedding.first, 2);
  });

  test('中途失败保留已提交页面，重试仅补未完成页面', () async {
    var fail = true;
    fixture.engine.onDetect = (bytes) async {
      if (bytes.first == 2 && fail) throw StateError('test failure');
      return [];
    };
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.failed);
    expect(fixture.state.completedPages, 1);
    expect(fixture.store.saved.map((entry) => entry.page), [0]);
    expect(fixture.reader.disposeCount, 1);

    fail = false;
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.engine.detectCalls, 4);
    expect(fixture.store.saved.map((entry) => entry.page), [0, 1, 2]);
  });

  test('取消后迟到推理不写入，等引擎关闭后才允许开始下一任务', () async {
    final detectionStarted = Completer<void>();
    final detection = Completer<List<DetectedCharacter>>();
    final closing = Completer<void>();
    final closed = Completer<void>();
    fixture.engine.onDetect = (_) {
      detectionStarted.complete();
      return detection.future;
    };
    fixture.engine.onClose = () {
      closing.complete();
      return closed.future;
    };
    final running = fixture.controller.start(1);
    await detectionStarted.future;
    fixture.controller.cancel(comicId: 999);
    expect(fixture.state.stopping, isFalse);
    fixture.controller.cancel(comicId: 1);
    expect(fixture.state.stopping, isTrue);
    detection.complete([_face(0.2)]);
    await closing.future;
    expect(fixture.store.saved, isEmpty);
    expect(fixture.state.busy, isTrue);
    await fixture.controller.start(2);
    expect(fixture.loader.loads, 1);
    closed.complete();
    await running;
    expect(fixture.state.phase, CharacterAnalysisPhase.cancelled);
    expect(fixture.state.busy, isFalse);
    expect(fixture.reader.disposeCount, 1);

    fixture.engine.onDetect = (_) async => [];
    fixture.engine.onClose = null;
    await fixture.controller.start(1);
    expect(fixture.loader.loads, 2);
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
  });

  test('隐私在推理期间重新锁定，迟到结果不持久化', () async {
    fixture.comics.isPrivate = true;
    final started = Completer<void>();
    final detected = Completer<List<DetectedCharacter>>();
    fixture.engine.onDetect = (_) {
      started.complete();
      return detected.future;
    };
    final running = fixture.controller.start(1);
    await started.future;
    fixture.unlocked = false;
    detected.complete([_face(0.1)]);
    await running;
    expect(fixture.state.phase, CharacterAnalysisPhase.failed);
    expect(fixture.state.message, contains('锁定'));
    expect(fixture.store.saved, isEmpty);
    expect(fixture.engine.closeCalls, 1);
    expect(fixture.reader.disposeCount, 1);
  });

  test('初始后台任务等待恢复，不下载模型且不误报取消', () async {
    fixture.controller.dispose();
    fixture = _Fixture(initiallySuspended: true);
    final running = fixture.controller.start(1);
    await _eventTurn();
    expect(fixture.state.paused, isTrue);
    expect(fixture.state.busy, isTrue);
    expect(fixture.loader.loads, 0);
    expect(fixture.reader.readCount, 0);
    fixture.controller.setSuspended(false);
    await running.timeout(const Duration(seconds: 3));
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.state.paused, isFalse);
    expect(fixture.state.completedPages, 3);
    expect(fixture.loader.loads, 1);
  });

  test('进入后台暂停在途推理后的提交，恢复后从当前页继续', () async {
    final started = Completer<void>();
    final detected = Completer<List<DetectedCharacter>>();
    fixture.engine.onDetect = (_) {
      if (!started.isCompleted) {
        started.complete();
        return detected.future;
      }
      return Future.value([]);
    };
    final running = fixture.controller.start(1);
    await started.future;
    fixture.controller.setSuspended(true);
    detected.complete([_face(0.1)]);
    await _eventTurn();
    expect(fixture.state.paused, isTrue);
    expect(fixture.state.busy, isTrue);
    expect(fixture.store.saved, isEmpty);
    expect(fixture.reader.readCount, 1);
    expect(fixture.engine.closeCalls, 0);
    await fixture.controller.start(2);
    expect(fixture.loader.loads, 1);
    fixture.controller.setSuspended(false);
    await running.timeout(const Duration(seconds: 3));
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.state.completedPages, 3);
    expect(fixture.store.saved.map((entry) => entry.page), [0, 1, 2]);
    expect(fixture.engine.detectCalls, 3);
  });

  testWidgets('窗口失焦继续分析，应用隐藏后等待重新可见', (tester) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.runAsync(() async {
      final container = ProviderContainer(
        overrides: [
          characterRepositoryProvider.overrideWithValue(fixture.store),
          comicRepositoryProvider.overrideWithValue(fixture.comics),
          chapterRepositoryProvider.overrideWithValue(_Chapters()),
          readerEngineProvider.overrideWithValue(fixture.reader),
          characterInferenceLoaderProvider.overrideWithValue(fixture.loader),
        ],
      );
      final started = Completer<void>();
      final detected = Completer<List<DetectedCharacter>>();
      fixture.engine.onDetect = (_) {
        if (!started.isCompleted) started.complete();
        return detected.future;
      };
      final running = container
          .read(characterAnalysisProvider.notifier)
          .start(1);
      try {
        await Future.any([started.future, running]);
        expect(
          started.isCompleted,
          isTrue,
          reason: container.read(characterAnalysisProvider).message,
        );
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        expect(container.read(characterAnalysisProvider).paused, isFalse);
        expect(container.read(characterAnalysisProvider).stopping, isFalse);

        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        expect(container.read(characterAnalysisProvider).paused, isTrue);
        detected.complete([]);
        await _eventTurn();
        expect(fixture.store.saved, isEmpty);

        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await running.timeout(const Duration(seconds: 3));
        expect(container.read(characterAnalysisProvider).completedPages, 3);
        expect(fixture.loader.loads, 1);
      } finally {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        if (!detected.isCompleted) detected.complete([]);
        container.dispose();
      }
    });
  });

  test('暂停时明确停止能唤醒等待并关闭引擎，不等待回到前台', () async {
    final started = Completer<void>();
    final detected = Completer<List<DetectedCharacter>>();
    fixture.engine.onDetect = (_) {
      started.complete();
      return detected.future;
    };
    final running = fixture.controller.start(1);
    await started.future;
    fixture.controller.setSuspended(true);
    detected.complete([]);
    await _eventTurn();
    fixture.controller.cancel();
    await running.timeout(const Duration(seconds: 3));
    expect(fixture.state.phase, CharacterAnalysisPhase.cancelled);
    expect(fixture.state.paused, isFalse);
    expect(fixture.store.saved, isEmpty);
    expect(fixture.engine.closeCalls, 1);
    expect(fixture.reader.disposeCount, 1);
  });

  test('尚未开始的后台等待也可停止，恢复事件不会复活任务', () async {
    fixture.controller.setSuspended(true);
    final running = fixture.controller.start(1);
    await _eventTurn();
    fixture.controller.cancel();
    await running.timeout(const Duration(seconds: 3));
    fixture.controller.setSuspended(false);
    await _eventTurn();
    expect(fixture.state.phase, CharacterAnalysisPhase.cancelled);
    expect(fixture.loader.loads, 0);
    expect(fixture.reader.readCount, 0);
  });

  test('无关隐私会话锁定不打断公开漫画任务', () async {
    final started = Completer<void>();
    final detected = Completer<List<DetectedCharacter>>();
    fixture.engine.onDetect = (_) {
      if (!started.isCompleted) {
        started.complete();
        return detected.future;
      }
      return Future.value([]);
    };
    final running = fixture.controller.start(1);
    await started.future;
    fixture.unlocked = false;
    fixture.controller.privacyLocked();
    expect(fixture.state.stopping, isFalse);
    detected.complete([]);
    await running;
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.state.completedPages, 3);
  });

  test('私有任务后台暂停后锁定会终止，解锁不会自动恢复', () async {
    fixture.comics.isPrivate = true;
    final started = Completer<void>();
    final detected = Completer<List<DetectedCharacter>>();
    fixture.engine.onDetect = (_) {
      started.complete();
      return detected.future;
    };
    final running = fixture.controller.start(1);
    await started.future;
    fixture.controller.setSuspended(true);
    detected.complete([_face(0.1)]);
    await _eventTurn();
    fixture.unlocked = false;
    fixture.controller.privacyLocked();
    await running.timeout(const Duration(seconds: 3));
    expect(fixture.state.phase, CharacterAnalysisPhase.cancelled);
    expect(fixture.state.message, contains('锁定'));
    expect(fixture.store.saved, isEmpty);
    expect(fixture.engine.closeCalls, 1);
    fixture.unlocked = true;
    fixture.controller.setSuspended(false);
    await _eventTurn();
    expect(fixture.state.phase, CharacterAnalysisPhase.cancelled);
    expect(fixture.loader.loads, 1);
  });

  test('不支持的单页只记跳过，正常页继续并在重试时只补该页', () async {
    var unsupported = true;
    fixture.engine.onDetect = (bytes) async {
      if (bytes.first == 2 && unsupported) {
        throw const CharacterPageException('此页像素过大');
      }
      return [];
    };
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.state.completedPages, 2);
    expect(fixture.state.skippedPages, 1);
    expect(fixture.state.message, contains('跳过 1 页'));
    expect(fixture.store.saved.map((entry) => entry.page), [0, 2]);
    unsupported = false;
    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 4);
    expect(fixture.state.completedPages, 3);
    expect(fixture.state.skippedPages, 0);
    expect(fixture.store.saved.map((entry) => entry.page), [0, 2, 1]);
  });

  test('整章都是不可分析页面时报告失败且不写完成检查点', () async {
    fixture.engine.onDetect = (_) async =>
        throw const CharacterPageException('图片解码失败');
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.failed);
    expect(fixture.state.completedPages, 0);
    expect(fixture.state.skippedPages, 3);
    expect(fixture.store.saved, isEmpty);
    expect(fixture.reader.readCount, 3);
    expect(fixture.reader.disposeCount, 1);
  });

  for (final readError in <Object>[
    const FileSystemException('page missing'),
    RangeError.index(2, [1]),
    StateError('missing archive entry'),
  ]) {
    test('单页读取 ${readError.runtimeType} 可跳过，后续页和重试仍有效', () async {
      fixture.reader.onRead = (index) async {
        if (index == 1) throw readError;
        return fixture.reader.pages[index];
      };
      await fixture.controller.start(1);
      expect(fixture.state.phase, CharacterAnalysisPhase.completed);
      expect(fixture.state.completedPages, 2);
      expect(fixture.state.skippedPages, 1);
      expect(fixture.store.saved.map((entry) => entry.page), [0, 2]);
      expect(fixture.engine.detectCalls, 2);
      fixture.reader.onRead = null;
      await fixture.controller.start(1);
      expect(fixture.state.skippedPages, 0);
      expect(fixture.state.completedPages, 3);
      expect(fixture.engine.detectCalls, 3);
    });
  }

  test('推理系统的普通格式异常不会被当成坏图吞掉', () async {
    fixture.engine.onDetect = (bytes) async {
      if (bytes.first == 2) throw const FormatException('invalid model tensor');
      return [];
    };
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.failed);
    expect(fixture.state.skippedPages, 0);
    expect(fixture.state.completedPages, 1);
    expect(fixture.engine.detectCalls, 2);
    expect(fixture.store.saved.map((entry) => entry.page), [0]);
  });

  test('数据库提交失败停止整轮，不当成坏图继续且不标记完成', () async {
    fixture.store.failPage = 1;
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.failed);
    expect(fixture.state.completedPages, 1);
    expect(fixture.state.skippedPages, 0);
    expect(fixture.store.saved.map((entry) => entry.page), [0]);
    expect(fixture.reader.readCount, 2);
    fixture.store.failPage = null;
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.store.saved.map((entry) => entry.page), [0, 1, 2]);
  });

  test('页面枚举失败保留整轮失败语义，不触发逐页错误降级', () async {
    fixture.reader.enumerationError = const FileSystemException(
      'archive unavailable',
    );
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.failed);
    expect(fixture.state.skippedPages, 0);
    expect(fixture.store.saved, isEmpty);
    expect(fixture.reader.readCount, 0);
    expect(fixture.reader.disposeCount, 1);
  });

  test('旧分组重跑复用原图内容相同的特征，变化页仍重新检测', () async {
    final firstFace = _face(0.1);
    fixture.store.saved.add((
      page: 0,
      sourceKey: '0.png',
      sourceRevision: await characterPageRevision(fixture.reader.pages[0]),
      modelVersion: fixture.loader.modelVersion,
      detections: [
        CharacterDetectionAssignment(
          box: firstFace.box,
          confidence: firstFace.confidence,
          embedding: firstFace.embedding,
          thumbnail: firstFace.thumbnail,
        ),
      ],
    ));
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.engine.detectCalls, 2);
    expect(
      fixture.store.saved[1].detections.single.embedding,
      firstFace.embedding,
    );
    expect(
      fixture.store.saved[1].modelVersion,
      isNot(fixture.loader.modelVersion),
    );
    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 2);
    expect(fixture.loader.loads, 1);
  });

  test('仅升级已知无脸页面的分组检查点时不加载模型', () async {
    for (var i = 0; i < fixture.reader.pages.length; i++) {
      fixture.store.saved.add((
        page: i,
        sourceKey: '$i.png',
        sourceRevision: await characterPageRevision(fixture.reader.pages[i]),
        modelVersion: fixture.loader.modelVersion,
        detections: [],
      ));
    }
    await fixture.controller.start(1);
    expect(fixture.state.phase, CharacterAnalysisPhase.completed);
    expect(fixture.state.completedPages, 3);
    expect(fixture.loader.loads, 0);
    expect(fixture.engine.detectCalls, 0);
    expect(fixture.store.saved.skip(3).map((entry) => entry.page), [0, 1, 2]);
  });

  test('groups-2 结果直接重分组，内容改变时必须重新检测', () async {
    final face = _face(0.1);
    fixture.store.saved.add((
      page: 0,
      sourceKey: '0.png',
      sourceRevision: await characterPageRevision(fixture.reader.pages.first),
      modelVersion: '${fixture.loader.modelVersion}/groups-2',
      detections: [
        CharacterDetectionAssignment(
          box: face.box,
          confidence: face.confidence,
          embedding: face.embedding,
        ),
      ],
    ));
    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 2);
    expect(fixture.store.saved[1].modelVersion, endsWith('/groups-3'));
    expect(fixture.store.saved[1].detections.single.newGroupKey, isNotNull);
    fixture.reader.pages[0] = Uint8List.fromList([9]);
    await fixture.controller.start(1);
    expect(fixture.engine.detectCalls, 3);
  });

  test('较弱的脸仅在人工样本或两个自动样本明确支持时归入，不能新建组', () async {
    CharacterReference ref(
      int id,
      int group,
      double value, {
      bool manual = false,
    }) => CharacterReference(
      appearanceId: id,
      groupId: group,
      embedding: _face(value).embedding,
      manuallyAssigned: manual,
    );
    final matches = await assignCharacters(
      [
        for (final value in [0.12, 0.5, 0.8, 1.4, 1.81, 2.12])
          _face(value, confidence: 0.54),
      ],
      [
        ref(1, 1, 0.1, manual: true),
        ref(2, 2, 0.49),
        ref(3, 2, 0.52),
        ref(4, 3, 0.8),
        ref(5, 4, 1.8, manual: true),
        ref(6, 5, 1.82, manual: true),
        ref(7, 6, 2.27, manual: true),
      ],
      fixture.engine,
      CharacterCancellation(),
    );
    expect(matches.map((m) => m.groupId), [1, 2, null, null, null, null]);
    expect(matches.every((m) => m.newGroupKey == null), isTrue);
  });

  test('人工样本距离很小时要求绝对差和相对差同时足够', () async {
    final refs = [
      for (var i = 1; i <= 2; i++)
        CharacterReference(
          appearanceId: i,
          groupId: i,
          embedding: _face(i.toDouble()).embedding,
          manuallyAssigned: true,
        ),
    ];
    for (final (first, second, expected) in [
      (0.024, 0.046, 1),
      (0.024, 0.039, null),
      (0.004, 0.01, null),
      (0.05, 0.09, null),
    ]) {
      fixture.engine.onDistances = (_, _) async => [first, second];
      final result = await assignCharacters(
        [_face(0.1, confidence: 0.5)],
        refs,
        fixture.engine,
        CharacterCancellation(),
      );
      expect(result.single.groupId, expected);
    }
  });

  test('多人页分批打分，保留顺序与跨批临时组，不使用尚未判定的样本', () async {
    final faces = [
      _face(0.1, confidence: 0.5),
      for (var i = 0; i < 33; i++) _face(i % 2 == 0 ? 0.1 : 0.9),
    ];
    final matches = await assignCharacters(
      faces,
      [],
      fixture.engine,
      CharacterCancellation(),
    );
    expect(fixture.engine.batchSizes, [16, 16, 2]);
    expect(matches.first.newGroupKey, isNull);
    expect(matches[1].newGroupKey, isNot(matches[2].newGroupKey));
    for (var i = 1; i < matches.length; i++) {
      expect(matches[i].newGroupKey, matches[i.isOdd ? 1 : 2].newGroupKey);
      expect(matches[i].embedding, same(faces[i].embedding));
    }
  });

  test('单个错误自动样本或与人工样本冲突时留待确认', () async {
    for (final manual in [true, false]) {
      final references = [
        CharacterReference(
          appearanceId: 1,
          groupId: 10,
          embedding: _face(0.1).embedding,
          manuallyAssigned: manual,
        ),
        CharacterReference(
          appearanceId: 2,
          groupId: 10,
          embedding: _face(0.9).embedding,
        ),
      ];
      final result = await assignCharacters(
        [_face(0.9)],
        references,
        fixture.engine,
        CharacterCancellation(),
      );
      expect(result.single.groupId, isNull);
      expect(result.single.newGroupKey, isNull);
    }
  });

  test('页内重复角色复用临时组，明显不同角色创建独立组', () async {
    final assignments = await assignCharacters(
      [_face(0.1), _face(0.11), _face(0.7)],
      [],
      fixture.engine,
      CharacterCancellation(),
    );
    expect(assignments[0].newGroupKey, isNotNull);
    expect(assignments[1].newGroupKey, assignments[0].newGroupKey);
    expect(assignments[2].newGroupKey, isNot(assignments[0].newGroupKey));
    expect(assignments.every((entry) => entry.groupId == null), isTrue);
  });

  test('明显最佳已有组自动归入，竞争组、阈值边缘与低置信度待确认', () async {
    final references = [
      CharacterReference(
        appearanceId: 1,
        groupId: 10,
        embedding: Float32List.fromList([0.1]),
      ),
      CharacterReference(
        appearanceId: 2,
        groupId: 20,
        embedding: Float32List.fromList([0.4]),
      ),
    ];
    final result = await assignCharacters(
      [_face(0.1), _face(0.25), _face(0.59), _face(0.4, confidence: 0.3)],
      references,
      fixture.engine,
      CharacterCancellation(),
    );
    expect(result.first.groupId, 10);
    for (final pending in result.skip(1)) {
      expect(pending.groupId, isNull);
      expect(pending.newGroupKey, isNull);
    }
  });

  test('推理相似度数量或数值异常时拒绝提交归组结果', () async {
    final references = [
      CharacterReference(
        appearanceId: 1,
        groupId: 10,
        embedding: Float32List.fromList([0.1]),
      ),
    ];
    fixture.engine.onDistances = (_, _) async => [];
    await expectLater(
      assignCharacters(
        [_face(0.1)],
        references,
        fixture.engine,
        CharacterCancellation(),
      ),
      throwsFormatException,
    );
    fixture.engine.onDistances = (_, _) async => [double.nan];
    await expectLater(
      assignCharacters(
        [_face(0.1)],
        references,
        fixture.engine,
        CharacterCancellation(),
      ),
      throwsFormatException,
    );
  });
}

class _Fixture {
  _Fixture({bool initiallySuspended = false}) {
    controller = CharacterAnalysisController(
      characterRepository: () => store,
      comics: comics,
      chapters: _Chapters(),
      reader: reader,
      loader: loader,
      privacyUnlocked: () => unlocked,
      initiallySuspended: initiallySuspended,
    );
    controller.addListener((value) => state = value);
  }
  final store = _Characters();
  final comics = _Comics();
  final reader = _Reader();
  final engine = _Inference();
  late final loader = _Loader(engine);
  late final CharacterAnalysisController controller;
  late CharacterAnalysisState state;
  var unlocked = true;
}

typedef _SavedPage = ({
  int page,
  String sourceKey,
  String sourceRevision,
  String modelVersion,
  List<CharacterDetectionAssignment> detections,
});

class _Characters implements CharacterRepository {
  final saved = <_SavedPage>[];
  int? failPage;
  int referenceReads = 0;
  @override
  Future<void> prepareAnalysis(int comicId, String modelVersion) async {}

  @override
  Future<String?> analyzedVersion({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
  }) async => saved.reversed
      .where(
        (entry) =>
            entry.sourceKey == sourceKey &&
            entry.sourceRevision == sourceRevision,
      )
      .firstOrNull
      ?.modelVersion;

  @override
  Future<List<DetectedCharacter>?> readDetections({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
  }) async => [
    for (final face
        in saved
            .lastWhere(
              (entry) =>
                  entry.sourceKey == sourceKey &&
                  entry.sourceRevision == sourceRevision &&
                  entry.modelVersion == modelVersion,
            )
            .detections)
      DetectedCharacter(
        box: face.box,
        embedding: face.embedding,
        confidence: face.confidence,
        thumbnail: face.thumbnail,
      ),
  ];
  @override
  Future<List<CharacterReference>> getReferences(
    int comicId,
    String modelVersion, {
    int maxPerGroup = 3,
    String? compatibleFeatureVersion,
    List<CharacterReference> previous = const [],
  }) async {
    referenceReads++;
    return [];
  }

  @override
  Future<void> reconcileChapter({
    required int comicId,
    required int chapterId,
    required Map<String, int> pagesBySourceKey,
  }) async {}
  @override
  Future<List<CharacterReference>> savePage({
    required int comicId,
    required int chapterId,
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
    required List<CharacterDetectionAssignment> detections,
  }) async {
    if (page == failPage) throw StateError('database unavailable');
    saved.add((
      page: page,
      sourceKey: sourceKey,
      sourceRevision: sourceRevision,
      modelVersion: modelVersion,
      detections: detections,
    ));
    return [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Comics implements ComicRepository {
  var isPrivate = false;
  @override
  Future<Result<Comic?>> getComic(int id) async => Result.success(
    Comic(
      id: id,
      title: '漫画',
      sortKey: '1',
      sourcePath: '/comic',
      isPrivate: isPrivate,
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Chapters implements ChapterRepository {
  @override
  Future<Result<List<Chapter>>> getChapters(int comicId) async =>
      Result.success([
        Chapter(
          id: 1,
          comicId: comicId,
          title: '第 1 章',
          path: '/comic/1',
          sortKey: '1',
          pageCount: 3,
        ),
      ]);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reader implements ReaderEngine {
  final pages = [
    for (var i = 1; i <= 3; i++) Uint8List.fromList([i]),
  ];
  int disposeCount = 0;
  int readCount = 0;
  Future<Uint8List> Function(int index)? onRead;
  Object? enumerationError;
  @override
  ComicSource sourceFor(String chapterPath) => _Source(this);
}

class _Source implements ComicSource {
  _Source(this.reader);
  final _Reader reader;
  @override
  Future<List<PageEntry>> getPages(String chapterPath) async {
    if (reader.enumerationError != null) throw reader.enumerationError!;
    return [
      for (var i = 0; i < reader.pages.length; i++)
        PageEntry(index: i, name: '$i.png'),
    ];
  }

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    reader.readCount++;
    return reader.onRead != null
        ? reader.onRead!(pageIndex)
        : reader.pages[pageIndex];
  }

  @override
  Future<void> dispose() async {
    reader.disposeCount++;
  }
}

class _Loader implements CharacterInferenceLoader {
  _Loader(this.engine);
  final _Inference engine;
  int loads = 0;
  @override
  String get modelVersion => 'test-ccip-1';
  @override
  Future<CharacterInference> load({
    required CharacterCancellation cancellation,
    required void Function(int received, int total) onDownload,
  }) async {
    loads++;
    cancellation.check();
    onDownload(1, 1);
    return engine;
  }
}

class _Inference implements CharacterInference {
  Future<List<DetectedCharacter>> Function(Uint8List)? onDetect;
  Future<List<double>> Function(Float32List, List<Float32List>)? onDistances;
  Future<void> Function()? onClose;
  int detectCalls = 0;
  int closeCalls = 0;
  @override
  double get matchThreshold => 0.18;
  @override
  Future<List<DetectedCharacter>> detect(Uint8List bytes) async {
    detectCalls++;
    return onDetect != null ? await onDetect!(bytes) : [];
  }

  final batchSizes = <int>[];
  @override
  Future<List<List<double>>> distanceRows(
    List<Float32List> queries,
    List<Float32List> references,
  ) async {
    batchSizes.add(queries.length);
    return [
      for (final query in queries)
        if (onDistances != null)
          await onDistances!(query, references)
        else
          [
            for (final reference in references)
              (query.first - reference.first).abs(),
          ],
    ];
  }

  @override
  Future<void> close() async {
    closeCalls++;
    await onClose?.call();
  }
}

Future<void> _eventTurn() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

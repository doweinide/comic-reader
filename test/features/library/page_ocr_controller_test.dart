import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/page_ocr_schema.dart';
import 'package:flutter_starter/features/library/data/local/page_ocr_store.dart';
import 'package:flutter_starter/features/library/domain/contracts/page_ocr_exchange.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/reader_engine.dart';
import 'package:flutter_test/flutter_test.dart';

class _Reader implements ReaderEngine {
  _Reader({this.pageCount = 3});
  final int pageCount;
  final reads = <int>[];
  final sources = <_Source>[];

  @override
  ComicSource sourceFor(String chapterPath) {
    final source = _Source(reads, pageCount);
    sources.add(source);
    return source;
  }
}

class _Source implements ComicSource {
  _Source(this.reads, this.pageCount);
  final int pageCount;
  final List<int> reads;
  int closes = 0;

  @override
  Future<List<PageEntry>> getPages(String chapterPath) async => List.generate(
    pageCount,
    (index) => PageEntry(index: index, name: '$index.png'),
  );

  @override
  Future<Uint8List> readPage(String chapterPath, int pageIndex) async {
    reads.add(pageIndex);
    return Uint8List.fromList([pageIndex]);
  }

  @override
  Future<void> dispose() async {
    closes++;
  }
}

void main() {
  late AppDatabase db;
  late PageOcrStore store;
  late _Reader reader;
  late List<PageOcrIndexState> states;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = PageOcrStore(db);
    reader = _Reader();
    states = [];
    await db.customStatement(
      "INSERT INTO comics(id,title,sort_key,source_path) VALUES(1,'漫画','1','/demo')",
    );
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(4,1,'第一话','a.cbz','1',3)",
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path,file_hash) VALUES(4,'a.cbz',?)",
      ['sha256-file:${'a' * 64}'],
    );
  });

  tearDown(() => db.close());

  PageOcrIndexController worker(
    Future<String> Function(Uint8List) recognize, {
    bool initiallyEnabled = false,
    void Function()? onLocalWrite,
    Stream<void>? catalogChanges,
    Future<bool> Function(bool)? persist,
  }) {
    final controller = PageOcrIndexController(
      store: store,
      reader: reader,
      recognize: recognize,
      initiallyEnabled: initiallyEnabled,
      catalogChanges: catalogChanges,
      onLocalWrite: onLocalWrite,
      persist: persist,
      restore: () async {},
      version: (_, _) async {},
      invalidate: (_) {},
    );
    controller.addListener(states.add);
    addTearDown(controller.dispose);
    return controller;
  }

  test('本地识别按批通知同步，重试失败和重复扫描不产生通知', () async {
    var writes = 0;
    var fails = false;
    final controller = worker((_) async {
      if (fails) throw PlatformException(code: 'OCR_PAGE');
      return '原諒你個頭';
    }, onLocalWrite: () => writes++);
    await controller.start();
    await controller.start();
    expect(writes, 1);
    await controller.pause();
    const target = (comicId: 1, chapterId: 4, page: 1);
    await controller.refreshPage(target);
    expect(writes, 2);
    fails = true;
    await expectLater(
      controller.refreshPage(target),
      throwsA(isA<PlatformException>()),
    );
    expect(writes, 2);
  });

  test('已暂停的上一版索引在继续后逐页更新，跨列的简体台词可找到原页', () async {
    final chapter = (await store.pendingChaptersAfter(0)).single;
    await db.transaction(() async {
      await db.customStatement(
        '''INSERT INTO page_ocr_chapters(chapter_id,revision,algorithm,page_count,document_start)
           VALUES(?,?,2,3,1)''',
        [chapter.id, chapter.revision],
      );
      for (var page = 0; page < 3; page++) {
        await insertPageOcrDocument(db, chapter.id, page, '旧版结果', algorithm: 2);
      }
    });
    final controller = worker(
      (bytes) async => bytes.single == 1 ? '原諒\n妳個頭啊！！' : '',
      initiallyEnabled: false,
    );
    controller.suspend();
    controller.resume();
    expect(reader.reads, isEmpty);
    expect((await store.search('旧版结果')).length, 3);
    expect(await store.search('原谅你个头啊'), isEmpty);
    await controller.start();
    final hit = (await store.search('原谅你个头啊')).single;
    expect((hit.chapterId, hit.page), (chapter.id, 1));
    expect(hit.snippet, contains('原諒妳個頭啊'));
    expect(await store.pendingChaptersAfter(0), isEmpty);
    await controller.start();
    expect(reader.reads, [0, 1, 2]);
  });

  test('坏页下次单独重试，空白页和成功结果保留检查点', () async {
    var damaged = true;
    final controller = worker((bytes) async {
      if (bytes.single == 1 && damaged) {
        throw PlatformException(code: 'OCR_PAGE', message: '图片格式无法解码');
      }
      return bytes.single == 0 ? '' : '台词第${bytes.single + 1}页';
    });

    await controller.start();
    expect(states.last.failed, 1);
    expect(states.last.lastFailure, '第 2 页 · 图片格式无法解码');
    expect(states.last.error, isNull);
    expect(await store.completedInRange(4, 0, 3), {0, 2});
    expect((await store.search('台词')).single.page, 2);
    damaged = false;
    await controller.start();

    expect(reader.reads, [0, 1, 2, 1]);
    expect(states.last.lastFailure, isNull);
    expect((await store.coverage()).pendingChapters, 0);
    expect((await store.search('台词')).map((hit) => hit.page), [1, 2]);
    expect(reader.sources.map((source) => source.closes), [1, 1]);
  });

  test('全库重识重新读取已完成页和空白页，暂停后从新检查点继续', () async {
    var rebuilding = false;
    final entered = Completer<void>();
    final result = Completer<String>();
    final controller = worker((bytes) async {
      final page = bytes.single;
      if (!rebuilding) return page == 2 ? '' : '原来台词';
      if (page == 1 && !entered.isCompleted) {
        entered.complete();
        return result.future;
      }
      return '新台词';
    });
    await controller.start();
    expect((await store.coverage()).indexedPages, 3);

    rebuilding = true;
    final restarting = controller.restart();
    await entered.future;
    expect((await store.coverage()).indexedPages, 1);
    expect((await store.search('原来台词')).single.page, 1);
    expect((await store.search('新台词')).single.page, 0);

    await controller.pause();
    result.complete('迟到台词');
    await restarting;
    await controller.start();

    expect(reader.reads, [0, 1, 2, 0, 1, 1, 2]);
    expect((await store.coverage()).indexedPages, 3);
    expect(await store.search('原来台词'), isEmpty);
    expect(await store.search('迟到台词'), isEmpty);
    expect((await store.search('新台词')).map((hit) => hit.page), [0, 1, 2]);
  });

  test('识别进行中启动全库重识时旧任务退出，重复触发只重置一次', () async {
    final entered = Completer<void>();
    final result = Completer<String>();
    final controller = worker((bytes) async {
      if (bytes.single == 1 && !entered.isCompleted) {
        entered.complete();
        return result.future;
      }
      return '当前台词';
    });
    final initial = controller.start();
    await entered.future;
    final restarting = controller.restart();
    final repeated = controller.restart();
    result.complete('旧任务结果');
    await Future.wait([initial, restarting, repeated]);

    expect(reader.reads, [0, 1, 0, 1, 2]);
    expect((await store.coverage()).indexedPages, 3);
    expect(await store.search('旧任务结果'), isEmpty);
  });

  test('暂停全库时仅重识指定页，同时替换原文与 FTS 且保留其他页', () async {
    final edition = (await store.pendingChaptersAfter(0)).single;
    await store.beginChapter(edition, 3);
    await store.savePage(edition, 1, '旧版错误');
    await store.savePage(edition, 2, '保留末页');
    var failing = true;
    final preferences = <bool>[];
    final controller = worker(
      (_) async {
        if (failing) {
          throw PlatformException(code: 'OCR_PAGE', message: '无法读取图像');
        }
        return '原諒妳個頭啊';
      },
      persist: (value) async {
        preferences.add(value);
        return true;
      },
    );
    const target = (comicId: 1, chapterId: 4, page: 1);
    await expectLater(
      controller.refreshPage(target),
      throwsA(isA<PlatformException>()),
    );
    expect((await store.search('旧版错误')).single.page, 1);
    failing = false;
    final refresh = controller.refreshPage(target);
    expect(identical(refresh, controller.refreshPage(target)), isTrue);
    await refresh;
    expect(reader.reads, [1, 1]);
    expect(await store.search('旧版错误'), isEmpty);
    expect((await store.search('原谅你个头啊')).single.snippet, '原諒妳個頭啊');
    expect((await store.search('保留末页')).single.page, 2);
    expect((await store.coverage()).indexedPages, 2);
    expect(states.last.enabled, isFalse);
    expect(preferences, isEmpty);
  });

  test('手动结果与后台扫描同时识别同一页时不会被覆盖', () async {
    final entered = Completer<void>();
    final manual = Completer<String>();
    var busy = false;
    final controller = worker((_) async {
      expect(busy, isFalse);
      busy = true;
      try {
        if (!entered.isCompleted) {
          entered.complete();
          return await manual.future;
        }
        return '批量结果';
      } finally {
        busy = false;
      }
    });
    final refresh = controller.refreshPage((comicId: 1, chapterId: 4, page: 1));
    await entered.future;
    final scanning = controller.start();
    manual.complete('指定原页台词');
    await Future.wait([refresh, scanning]);
    expect((await store.search('指定原页台词')).single.page, 1);
    expect((await store.search('批量结果')).map((hit) => hit.page), [0, 2]);
    expect((await store.coverage()).indexedPages, 3);
  });

  test('扫描过程中同步到的台词立即可查，队列跳过这页并继续余下原页', () async {
    final entered = Completer<void>();
    final finish = Completer<String>();
    final controller = worker((bytes) async {
      if (bytes.single == 0) {
        entered.complete();
        return finish.future;
      }
      expect(bytes.single, 2);
      return '本机末页';
    });
    final edition = (await store.pendingChaptersAfter(0)).single;
    final scanning = controller.start();
    await entered.future;
    expect(
      await store.importOcrPages(
        PageOcrEdition(revision: edition.revision, pageCount: 3),
        {
          1: const PageOcrRecord(
            algorithm: PageOcrStore.algorithm,
            text: '来自另一台设备',
          ),
        },
      ),
      1,
    );
    expect((await store.search('另一台设备')).single.page, 1);
    finish.complete('本机首页');
    await scanning;
    expect(reader.reads, [0, 2]);
    expect((await store.coverage()).indexedPages, 3);
    expect(states.last.failed, 0);
  });

  test('单页识别中转为隐私后保留旧结果，私有页不能重新读取', () async {
    final edition = (await store.pendingChaptersAfter(0)).single;
    await store.beginChapter(edition, 3);
    await store.savePage(edition, 0, '旧版文字');
    final entered = Completer<void>();
    final text = Completer<String>();
    final controller = worker((_) async {
      entered.complete();
      return text.future;
    });
    const target = (comicId: 1, chapterId: 4, page: 0);
    final refresh = controller.refreshPage(target);
    await entered.future;
    await db.customStatement('UPDATE comics SET is_private=1 WHERE id=1');
    text.complete('私密文字');
    await expectLater(refresh, throwsA(isA<PlatformException>()));
    await expectLater(
      controller.refreshPage(target),
      throwsA(isA<PlatformException>()),
    );
    expect(reader.reads, [0]);
    await db.customStatement('UPDATE comics SET is_private=0 WHERE id=1');
    expect((await store.search('旧版文字')).single.page, 0);
    expect(await store.search('私密文字'), isEmpty);
  });

  test('旧手机逐页返回相同错误，校验图也失败时停止并允许恢复', () async {
    reader = _Reader(pageCount: 8);
    var broken = true;
    var probes = 0;
    final controller = worker((bytes) async {
      if (bytes.length > 1) {
        expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
        probes++;
      }
      if (broken) throw PlatformException(code: 'OCR_PAGE', message: '模块初始化异常');
      return '已恢复';
    });
    await controller.start();
    expect(reader.reads, [0, 1, 2]);
    expect(probes, 1);
    expect(states.last.failed, 3);
    expect(states.last.error, contains('模块初始化异常'));
    expect((await store.coverage()).indexedPages, 0);

    broken = false;
    await controller.start();
    expect(states.last.error, isNull);
    expect((await store.coverage()).indexedPages, 8);
  });

  test('连续坏图时校验图能处理便继续识别，本机校验图从不进入搜索', () async {
    reader = _Reader(pageCount: 6);
    var probes = 0;
    final controller = worker((bytes) async {
      if (bytes.length > 1) {
        probes++;
        return '引擎校验专用';
      }
      if (bytes.single < 5) {
        throw PlatformException(code: 'OCR_ENGINE', message: '无法运行图像推理');
      }
      return '末页对白';
    });
    await controller.start();
    expect(probes, 1);
    expect(reader.reads, [0, 1, 2, 3, 4, 5]);
    expect(states.last.failed, 5);
    expect(states.last.error, isNull);
    expect((await store.search('末页对白')).single.page, 5);
    expect(await store.search('引擎校验专用'), isEmpty);
  });

  test('本机缺少引擎时终止本轮并释放来源，页仍可重试', () async {
    final controller = worker((_) async {
      throw PlatformException(code: 'OCR_UNAVAILABLE', message: '语言包未安装');
    });
    await controller.start();
    expect(states.last.running, isFalse);
    expect(states.last.error, contains('语言包'));
    expect((await store.coverage()).indexedPages, 0);
    expect(reader.reads, [0]);
    expect(reader.sources.single.closes, 1);
  });

  test('自动识别遇到不可用引擎后书库变化不会再次读图，手动重试可完成', () async {
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final failed = Completer<void>();
    var unavailable = true;
    final controller = worker(
      (_) async {
        if (unavailable) throw PlatformException(code: 'OCR_UNAVAILABLE');
        return '台词';
      },
      initiallyEnabled: true,
      catalogChanges: changes.stream,
    );
    controller.addListener((state) {
      if (state.error != null && !failed.isCompleted) failed.complete();
    });
    await failed.future;
    changes.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(reader.reads, [0]);
    unavailable = false;
    await controller.start();
    expect(reader.reads, [0, 0, 1, 2]);
    expect(await store.completedInRange(4, 0, 3), {0, 1, 2});
  });

  test('书库变更与应用恢复都尊重暂停偏好，继续后只补未完成页', () async {
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final entered = Completer<void>();
    final result = Completer<String>();
    final saved = <bool>[];
    final controller = worker(
      (bytes) async {
        if (bytes.single == 1 && !entered.isCompleted) {
          entered.complete();
          return result.future;
        }
        return '漫画';
      },
      initiallyEnabled: true,
      catalogChanges: changes.stream,
      persist: (enabled) async {
        saved.add(enabled);
        return true;
      },
    );
    await entered.future;
    await controller.pause();
    controller.suspend();
    controller.resume();
    changes.add(null);
    result.complete('过期');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(states.last.enabled, isFalse);
    expect(reader.reads, [0, 1]);
    await controller.start();
    expect(saved, [false, true]);
    expect(reader.reads, [0, 1, 1, 2]);
    expect(await store.search('过期'), isEmpty);
  });

  test('识别过程中新增较早编号的章节也会补入索引', () async {
    final started = Completer<void>();
    final last = Completer<String>();
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    worker(
      (bytes) async {
        if (bytes.single == 2 && !started.isCompleted) {
          started.complete();
          return last.future;
        }
        return '文字';
      },
      initiallyEnabled: true,
      catalogChanges: changes.stream,
    );
    await started.future;
    await db.customStatement(
      "INSERT INTO chapters(id,comic_id,title,path,sort_key,page_count) VALUES(2,1,'序章','pre.cbz','0',3)",
    );
    await db.customStatement(
      "INSERT INTO file_references(chapter_id,path,file_hash) VALUES(2,'pre.cbz',?)",
      ['sha256-file:${'b' * 64}'],
    );
    changes.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final finished = store
        .watch(store.coverage)
        .firstWhere((coverage) => coverage.indexedPages == 6);
    last.complete('最后一页');
    await finished.timeout(const Duration(seconds: 5));
    expect(reader.reads, [0, 1, 2, 0, 1, 2]);
  });

  test('暂停期间已经提交的页保留，恢复时忽略迟到的识别结果', () async {
    final started = Completer<void>();
    final response = Completer<String>();
    final controller = worker((bytes) async {
      if (bytes.single == 1 && !started.isCompleted) {
        started.complete();
        return response.future;
      }
      return '台词第${bytes.single + 1}页';
    });
    final first = controller.start();
    await started.future;
    controller.pause();
    expect(states.last.running, isFalse);
    expect((await store.coverage()).indexedPages, 1);
    final second = controller.start();
    response.complete('迟到的结果');
    await Future.wait([first, second]);

    expect(await store.search('迟到的结果'), isEmpty);
    expect((await store.coverage()).indexedPages, 3);
    expect(reader.reads, [0, 1, 1, 2]);
    expect(reader.sources.map((source) => source.closes), [1, 1]);
  });

  test('识别中的章节被设为隐私时丢弃结果且不再读取后续页', () async {
    final started = Completer<void>();
    final response = Completer<String>();
    final controller = worker((_) async {
      started.complete();
      return response.future;
    });
    final scan = controller.start();
    await started.future;
    await db.customStatement('UPDATE comics SET is_private=1 WHERE id=1');
    response.complete('私密台词');
    await scan;
    expect(reader.reads, [0]);
    expect(reader.sources.single.closes, 1);
    expect((await store.coverage()).totalPages, 0);
    await db.customStatement('UPDATE comics SET is_private=0 WHERE id=1');
    expect(await store.search('私密台词'), isEmpty);
    expect(await store.completedInRange(4, 0, 3), isEmpty);
  });
}

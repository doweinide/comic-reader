import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_page_preloader.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_page_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_session.dart';

ReaderSession _session({int page = 0, bool crop = false}) => ReaderSession(
  chapters: const [
    Chapter(id: 1, comicId: 1, title: '第一章', path: '/book', sortKey: '1'),
  ],
  chapterIndex: 0,
  pageIndex: page,
  pages: [for (var i = 0; i < 100; i++) PageEntry(index: i, name: '$i.png')],
  config: ReaderConfig(mode: ReaderMode.continuous, autoCrop: crop),
);

void main() {
  late ReaderPagePreloader preloader;
  late ProviderContainer container;
  final bytes = <int>[];
  final sizes = <int>[];
  final crops = <int>[];
  final published = <int>[];
  final blocked = <int, Completer<void>>{};

  setUp(() {
    bytes.clear();
    sizes.clear();
    crops.clear();
    published.clear();
    blocked.clear();
    container = ProviderContainer(
      overrides: [
        pageBytesProvider.overrideWith((_, key) async {
          bytes.add(key.$2);
          await blocked[key.$2]?.future;
          return Uint8List(1);
        }),
        pageDimensionsProvider.overrideWith((_, key) async {
          sizes.add(key.$2);
          await blocked[key.$2]?.future;
          return const Size(80, 120);
        }),
        autoCropRectProvider.overrideWith((_, key) async {
          crops.add(key.$2);
          return null;
        }),
      ],
    );
    preloader = container.read(
      Provider(
        (ref) => ReaderPagePreloader(ref, (key, _) => published.add(key.$2)),
      ),
    );
  });

  tearDown(() {
    preloader.reset();
    container.dispose();
  });

  test('封面展开时只准备可见页，结束后预读最新窗口', () async {
    preloader.setCoverOpening(true);
    final old = preloader.around(_session(), direction: 1, window: 3);
    final state = _session(page: 30, crop: true);
    final current = preloader.around(state, direction: 1, window: 3);
    await old;
    await preloader.visible(state, 30);
    expect(bytes, isEmpty);
    expect(sizes, [30]);
    expect(crops, [30]);
    preloader.setCoverOpening(false);
    await current;
    expect(bytes, [31, 29, 32, 28]);
  });

  test('开书途中退出丢弃预读，不在合书时恢复旧任务', () async {
    preloader.setCoverOpening(true);
    final pending = preloader.around(_session(), direction: 1, window: 3);
    preloader.reset();
    preloader.setCoverOpening(false);
    await pending;
    expect(bytes, isEmpty);
    expect(sizes, isEmpty);
  });

  test('慢读取期间连续跳页只保留最后一屏，当前页不排在后台任务后面', () async {
    blocked[1] = Completer();
    blocked[2] = Completer();
    final first = preloader.around(
      _session(crop: true),
      direction: 1,
      window: 3,
    );
    expect(bytes, [1, 2]);
    final middle = preloader.around(
      _session(page: 30),
      direction: 1,
      window: 3,
    );
    final latest = _session(page: 80);
    final last = preloader.around(latest, direction: -1, window: 3);
    await preloader.visible(latest, 80);
    expect(published, [80]);
    expect(bytes, [1, 2]);
    for (final gate in blocked.values) {
      gate.complete();
    }
    await Future.wait([first, middle, last]);
    expect(bytes, [1, 2, 79, 81, 78, 82]);
    expect(sizes, unorderedEquals([for (var i = 73; i <= 87; i++) i]));
    expect(crops, isEmpty);
  });

  test('退出或更换来源后不发布旧尺寸、不启动旧裁边，同路径仍可重新测量', () async {
    final state = _session(crop: true);
    blocked[0] = Completer();
    final pending = preloader.visible(state, 0);
    preloader.reset();
    blocked[0]!.complete();
    await pending;
    expect(published, isEmpty);
    expect(crops, isEmpty);
    container.invalidate(pageDimensionsProvider(('/book', 0)));
    await preloader.visible(state, 0);
    expect(published, [0]);
    expect(crops, [0]);
    expect(sizes, [0, 0]);
  });

  test('连续切换当前页后，迟到的尺寸不再触发旧页裁边', () async {
    blocked[0] = Completer();
    final old = preloader.visible(_session(crop: true), 0);
    await preloader.visible(_session(page: 30, crop: true), 30);
    blocked[0]!.complete();
    await old;
    expect(crops, [30]);
  });

  test('回看先补最近两页，停稳后补齐反向，重复预热不重复发布', () async {
    final state = _session(page: 5);
    await preloader.scroll(state, 5, backward: true, ahead: 2);
    expect(sizes, [4, 3]);
    await preloader.scroll(state, 5, backward: true, ahead: 5, behind: 2);
    await preloader.scroll(state, 5, backward: true, ahead: 5, behind: 2);
    expect(sizes, [4, 3, 2, 1, 0, 6, 7]);
    expect(published, sizes);
    expect(bytes, isEmpty);
  });
}

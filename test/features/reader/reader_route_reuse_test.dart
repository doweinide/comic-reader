import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reader_page.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';

import '../../helpers/forui_test_app.dart';

class _Controller extends ReaderController {
  final events = <String>[];
  Completer<void>? saveGate;
  int? activeComic;
  @override
  ReaderSession build() {
    super.build();
    return const ReaderSession(error: '模拟阅读');
  }

  @override
  Future<void> open(
    int comicId, {
    int? initialChapterId,
    int? initialPage,
    Bookmark? initialBookmark,
  }) async {
    activeComic = comicId;
    events.add('open:$comicId:${initialPage ?? 0}');
    state = ReaderSession(error: '模拟阅读$comicId');
  }

  @override
  Future<void> onExit() async {
    final id = activeComic;
    events.add('saving:$id');
    await saveGate?.future;
    events.add('saved:$id');
  }
}

void main() {
  late _Controller controller;
  late ProviderContainer container;
  setUp(() {
    controller = _Controller();
    container = ProviderContainer(
      overrides: [readerControllerProvider.overrideWith(() => controller)],
    );
  });
  tearDown(() => container.dispose());

  Future<void> show(WidgetTester tester, int id, {int? page}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: ReaderPage(
            key: const ValueKey('same-reader-route'),
            comicId: id,
            initialPage: page,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('同一个Reader路由复用时先保存旧书，快速连续打开只进入最新目标', (tester) async {
    await show(tester, 1);
    expect(controller.events, ['open:1:0']);
    controller.saveGate = Completer<void>();
    await show(tester, 2);
    expect(controller.events, ['open:1:0', 'saving:1']);
    await show(tester, 3);
    expect(controller.events.where((e) => e.startsWith('open:')), ['open:1:0']);
    controller.saveGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(controller.activeComic, 3);
    expect(controller.events, isNot(contains('open:2:0')));
    expect(
      controller.events.indexOf('saved:1'),
      lessThan(controller.events.indexOf('open:3:0')),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('同书定位参数改变会重开，普通重建不重复打开', (tester) async {
    await show(tester, 1);
    await show(tester, 1);
    expect(controller.events, ['open:1:0']);
    await show(tester, 1, page: 9);
    expect(controller.events, ['open:1:0', 'saving:1', 'saved:1', 'open:1:9']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('等待保存时关闭阅读器，不再启动已离开的目标', (tester) async {
    await show(tester, 1);
    controller.saveGate = Completer<void>();
    await show(tester, 2);
    await tester.pumpWidget(const SizedBox());
    controller.saveGate!.complete();
    await tester.pump();
    await tester.pump();
    expect(controller.events, isNot(contains('open:2:0')));
    expect(controller.events.where((e) => e == 'saving:1').length, 1);
  });
}

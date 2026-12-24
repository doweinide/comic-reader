import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/page_image.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_error.dart';

import '../../helpers/forui_test_app.dart';

const _path = '/broken-page';
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
);

class _ErrorController extends ReaderController {
  bool broken = true;
  int retries = 0;
  @override
  ReaderSession build() => const ReaderSession(
    chapters: [
      Chapter(id: 1, comicId: 1, title: '错误页', path: _path, sortKey: '0'),
    ],
    chapterIndex: 0,
    pages: [
      PageEntry(index: 0, name: '0.png'),
      PageEntry(index: 1, name: '1.png'),
    ],
    spreads: [
      [0],
      [0],
      [1],
    ],
    spreadIndexByPage: [0, 2],
    spreadParts: [
      ReadingPagePart.left,
      ReadingPagePart.right,
      ReadingPagePart.full,
    ],
    pageIndex: 0,
    pagePart: ReadingPagePart.left,
    renderWindowStart: 0,
    renderWindowEnd: 1,
  );
  @override
  Future<void> retryPage(String path, int pageIndex) async {
    retries++;
    broken = false;
    ref.invalidate(pageBytesProvider((path, pageIndex)));
  }

  @override
  void setPage(int pageIndex, {bool animateScroll = false}) {
    state = state.copyWith(
      pageIndex: pageIndex,
      pagePart: ReadingPagePart.full,
    );
  }
}

void main() {
  late _ErrorController controller;
  late ProviderContainer container;

  Future<void> pumpImages(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> show(WidgetTester tester, {required bool corruptImage}) async {
    controller = _ErrorController();
    container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(() => controller),
        pageBytesProvider.overrideWith((ref, key) async {
          if (controller.broken && key.$2 == 0) {
            if (corruptImage) return Uint8List.fromList([1, 2, 3, 4]);
            throw StateError('source unavailable');
          }
          return _png;
        }),
        pageDimensionsProvider.overrideWith(
          (ref, key) async => const Size(4, 2),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => SizedBox(
                width: 320,
                height: 500,
                child: PageImage(
                  chapterPath: _path,
                  pageIndex: ref.watch(readerControllerProvider).pageIndex,
                  config: const ReaderConfig(),
                  zoomed: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await pumpImages(tester);
  }

  testWidgets(
    'source read error is visible even with unknown dimensions and can retry',
    (tester) async {
      await show(tester, corruptImage: false);
      expect(find.text('第 1 页无法读取'), findsOneWidget);
      expect(find.text('重试本页'), findsOneWidget);
      await tester.tap(find.text('重试本页'));
      await pumpImages(tester);
      expect(controller.retries, 1);
      expect(find.byType(ReaderPageError), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    },
  );

  testWidgets(
    'decoder failures show retry actions instead of an uncaught image exception',
    (tester) async {
      await show(tester, corruptImage: true);
      expect(find.text('第 1 页图片无法解码'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('重试本页'));
      await pumpImages(tester);
      expect(controller.retries, 1);
      expect(find.byType(ReaderPageError), findsNothing);
      await tester.pumpWidget(const SizedBox());
      container.dispose();
    },
  );

  testWidgets('skip advances past all halves of a broken physical page', (
    tester,
  ) async {
    await show(tester, corruptImage: false);
    await tester.tap(find.text('跳过本页'));
    await pumpImages(tester);
    expect(container.read(readerControllerProvider).pageIndex, 1);
    expect(
      container.read(readerControllerProvider).pagePart,
      ReadingPagePart.full,
    );
    expect(find.byType(ReaderPageError), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}

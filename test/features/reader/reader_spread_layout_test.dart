import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_config.dart';
import 'package:flutter_starter/features/reader/domain/entities/reader_spread_layout.dart';

void main() {
  group('ReaderSpreadLayout', () {
    test('空章节和无效页数没有分组或页码索引', () {
      for (final count in [0, -1]) {
        final layout = ReaderSpreadLayout.build(
          pageCount: count,
          doublePage: true,
        );
        expect(layout.spreads, isEmpty);
        expect(layout.spreadIndexByPage, isEmpty);
      }
    });

    test('单页布局不受封面和横图规则影响', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 4,
        doublePage: false,
        coverAlone: false,
        widePages: {1, 2},
        pairingStarts: {1, 2, 3},
      );
      expect(layout.spreads, [
        [0],
        [1],
        [2],
        [3],
      ]);
      expect(layout.spreadIndexByPage, [0, 1, 2, 3]);
    });

    test('封面独立时仅剩余页两两配对，偶数尾页独立', () {
      final layout = ReaderSpreadLayout.build(pageCount: 6, doublePage: true);
      expect(layout.spreads, [
        [0],
        [1, 2],
        [3, 4],
        [5],
      ]);
      expect(layout.spreadIndexByPage, [0, 1, 1, 2, 2, 3]);
      expect(ReaderSpreadLayout.build(pageCount: 5, doublePage: true).spreads, [
        [0],
        [1, 2],
        [3, 4],
      ]);
    });

    test('封面可参与配对，奇数尾页独立', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 5,
        doublePage: true,
        coverAlone: false,
      );
      expect(layout.spreads, [
        [0, 1],
        [2, 3],
        [4],
      ]);
      expect(layout.spreadIndexByPage, [0, 0, 1, 1, 2]);
      expect(
        ReaderSpreadLayout.build(
          pageCount: 4,
          doublePage: true,
          coverAlone: false,
        ).spreads,
        [
          [0, 1],
          [2, 3],
        ],
      );
    });

    test('横图独占，不跨过横图配对竖图', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 9,
        doublePage: true,
        widePages: {2, 3, 6},
      );
      expect(layout.spreads, [
        [0],
        [1],
        [2],
        [3],
        [4, 5],
        [6],
        [7, 8],
      ]);
      expect(layout.spreadIndexByPage, [0, 1, 2, 3, 4, 4, 5, 6, 6]);
    });

    test('封面本身为横图时仍独立，无效横图索引不影响分组', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 5,
        doublePage: true,
        coverAlone: false,
        widePages: {-1, 0, 5, 100},
      );
      expect(layout.spreads, [
        [0],
        [1, 2],
        [3, 4],
      ]);
    });

    test('单页章节在各种规则下只出现一次', () {
      for (final coverAlone in [false, true]) {
        final layout = ReaderSpreadLayout.build(
          pageCount: 1,
          doublePage: true,
          coverAlone: coverAlone,
          widePages: {0},
        );
        expect(layout.spreads, [
          [0],
        ]);
        expect(layout.spreadIndexByPage, [0]);
      }
    });

    test('从组内第二页重新配对，仅拆开跨边界组并保留完整前缀', () {
      final original = ReaderSpreadLayout.build(pageCount: 9, doublePage: true);
      final adjusted = ReaderSpreadLayout.build(
        pageCount: 9,
        doublePage: true,
        pairingStarts: {4},
      );
      expect(adjusted.spreads, [
        [0],
        [1, 2],
        [3],
        [4, 5],
        [6, 7],
        [8],
      ]);
      final prefix = original.spreads
          .where((spread) => spread.last < 4)
          .toList();
      expect(adjusted.spreads.take(prefix.length), prefix);
      expect(adjusted.spreadIndexByPage[4], 3);
    });

    test('多个手动锚点分别开启新分组，相邻锚点之间不跨界配对', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 9,
        doublePage: true,
        pairingStarts: {2, 5, 6},
      );
      expect(layout.spreads, [
        [0],
        [1],
        [2, 3],
        [4],
        [5],
        [6, 7],
        [8],
      ]);
    });

    test('封面与横图独占优先，手动锚点不能强制横图参与双页', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 10,
        doublePage: true,
        widePages: {2, 5},
        pairingStarts: {0, 2, 4, 5, 8},
      );
      expect(layout.spreads, [
        [0],
        [1],
        [2],
        [3],
        [4],
        [5],
        [6, 7],
        [8, 9],
      ]);
      expect(
        ReaderSpreadLayout.build(
          pageCount: 4,
          doublePage: true,
          coverAlone: false,
          pairingStarts: {0},
        ).spreads,
        [
          [0, 1],
          [2, 3],
        ],
      );
    });

    test('末页锚点独立成组，零页及越界锚点不会改变其他分组', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 7,
        doublePage: true,
        pairingStarts: {-10, 0, 6, 7, 100},
      );
      expect(layout.spreads, [
        [0],
        [1, 2],
        [3, 4],
        [5],
        [6],
      ]);
      expect(
        ReaderSpreadLayout.build(
          pageCount: 0,
          doublePage: true,
          pairingStarts: {-1, 0, 1},
        ).spreads,
        isEmpty,
      );
      expect(
        ReaderSpreadLayout.build(
          pageCount: 1,
          doublePage: true,
          pairingStarts: {0},
        ).spreads,
        [
          [0],
        ],
      );
    });

    test('小章节所有横图和锚点组合都不丢页、不重复、不跨手动边界', () {
      for (var pageCount = 0; pageCount <= 4; pageCount++) {
        for (var wideMask = 0; wideMask < 1 << pageCount; wideMask++) {
          final widePages = <int>{
            for (var page = 0; page < pageCount; page++)
              if (wideMask & (1 << page) != 0) page,
          };
          for (var anchorMask = 0; anchorMask < 1 << pageCount; anchorMask++) {
            final anchors = <int>{
              for (var page = 0; page < pageCount; page++)
                if (anchorMask & (1 << page) != 0) page,
            };
            for (final doublePage in [false, true]) {
              for (final coverAlone in [false, true]) {
                final layout = ReaderSpreadLayout.build(
                  pageCount: pageCount,
                  doublePage: doublePage,
                  coverAlone: coverAlone,
                  widePages: widePages,
                  pairingStarts: anchors,
                );
                expect(layout.spreads.expand((spread) => spread), [
                  for (var page = 0; page < pageCount; page++) page,
                ]);
                for (final (index, spread) in layout.spreads.indexed) {
                  expect(
                    spread.length,
                    inInclusiveRange(1, doublePage ? 2 : 1),
                  );
                  for (final page in spread) {
                    expect(layout.spreadIndexByPage[page], index);
                    if (widePages.contains(page) || (coverAlone && page == 0)) {
                      expect(spread, hasLength(1));
                    }
                    if (doublePage && anchors.contains(page)) {
                      expect(spread.first, page);
                    }
                  }
                }
              }
            }
          }
        }
      }
    });

    test('各种横图组合中每页恰好一次且反向索引准确', () {
      for (var pageCount = 0; pageCount <= 7; pageCount++) {
        for (var mask = 0; mask < 1 << pageCount; mask++) {
          final widePages = <int>{
            for (var page = 0; page < pageCount; page++)
              if (mask & (1 << page) != 0) page,
          };
          for (final doublePage in [false, true]) {
            for (final coverAlone in [false, true]) {
              final layout = ReaderSpreadLayout.build(
                pageCount: pageCount,
                doublePage: doublePage,
                coverAlone: coverAlone,
                widePages: widePages,
              );
              expect(layout.spreads.expand((spread) => spread), [
                for (var page = 0; page < pageCount; page++) page,
              ]);
              for (final (index, spread) in layout.spreads.indexed) {
                expect(spread.length, inInclusiveRange(1, doublePage ? 2 : 1));
                for (final page in spread) {
                  expect(layout.spreadIndexByPage[page], index);
                  if (widePages.contains(page) || (coverAlone && page == 0)) {
                    expect(spread, hasLength(1));
                  }
                }
              }
            }
          }
        }
      }
    });
  });

  group('横图拆分', () {
    test('LTR依次显示左半和右半，保留同一个物理页码', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 3,
        doublePage: false,
        splitWidePages: true,
        direction: ReadingDirection.ltr,
        widePages: {1},
      );
      expect(layout.spreads, [
        [0],
        [1],
        [1],
        [2],
      ]);
      expect(layout.spreadParts, [
        ReadingPagePart.full,
        ReadingPagePart.left,
        ReadingPagePart.right,
        ReadingPagePart.full,
      ]);
      expect(layout.spreadIndexByPage, [0, 1, 3]);
    });

    test('默认RTL先右后左，上下方向先左后右', () {
      for (final direction in [
        ReadingDirection.rtl,
        ReadingDirection.vertical,
      ]) {
        final layout = ReaderSpreadLayout.build(
          pageCount: 1,
          doublePage: false,
          splitWidePages: true,
          direction: direction,
          widePages: {0},
        );
        expect(
          layout.spreadParts,
          direction == ReadingDirection.rtl
              ? [ReadingPagePart.right, ReadingPagePart.left]
              : [ReadingPagePart.left, ReadingPagePart.right],
        );
        expect(layout.spreads, [
          [0],
          [0],
        ]);
      }
      expect(
        ReaderSpreadLayout.build(
          pageCount: 1,
          doublePage: false,
          splitWidePages: true,
          widePages: {0},
        ).spreadParts,
        [ReadingPagePart.right, ReadingPagePart.left],
      );
    });

    test('连续横图各自拆分，不被封面或手动配对边界合并', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 3,
        doublePage: false,
        splitWidePages: true,
        widePages: {0, 1},
        pairingStarts: {1, 2},
      );
      expect(layout.spreads, [
        [0],
        [0],
        [1],
        [1],
        [2],
      ]);
      expect(layout.spreadParts, [
        ReadingPagePart.right,
        ReadingPagePart.left,
        ReadingPagePart.right,
        ReadingPagePart.left,
        ReadingPagePart.full,
      ]);
      expect(layout.spreadIndexByPage, [0, 2, 4]);
    });

    test('双页布局忽略拆分开关并保留横图和手动边界规则', () {
      final original = ReaderSpreadLayout.build(
        pageCount: 8,
        doublePage: true,
        widePages: {2, 5},
        pairingStarts: {4},
      );
      final layout = ReaderSpreadLayout.build(
        pageCount: 8,
        doublePage: true,
        splitWidePages: true,
        widePages: {2, 5},
        pairingStarts: {4},
      );
      expect(layout.spreads, original.spreads);
      expect(layout.spreadIndexByPage, original.spreadIndexByPage);
      expect(layout.spreadParts, hasLength(layout.spreads.length));
      expect(layout.spreadParts, everyElement(ReadingPagePart.full));
      expect(layout.spreads, [
        [0],
        [1],
        [2],
        [3],
        [4],
        [5],
        [6, 7],
      ]);
    });

    test('按物理页和部位定位，缺失部位回到该页第一屏', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 4,
        doublePage: false,
        splitWidePages: true,
        widePages: {2},
      );
      expect(layout.spreadIndexByPage, [0, 1, 2, 4]);
      expect(layout.spreadIndexFor(2, ReadingPagePart.right), 2);
      expect(layout.spreadIndexFor(2, ReadingPagePart.left), 3);
      expect(layout.spreadIndexFor(2, ReadingPagePart.full), 2);
      expect(layout.spreadIndexFor(1, ReadingPagePart.left), 1);
      expect(layout.spreadIndexFor(3, ReadingPagePart.right), 4);
      expect(layout.spreadIndexFor(-1, ReadingPagePart.full), 0);
      expect(layout.spreadIndexFor(4, ReadingPagePart.left), 0);
    });

    test('空章节、无横图及默认关闭拆分时仍使用完整页', () {
      final empty = ReaderSpreadLayout.build(
        pageCount: 0,
        doublePage: false,
        splitWidePages: true,
        widePages: {-1, 0, 1},
      );
      expect(empty.spreads, isEmpty);
      expect(empty.spreadParts, isEmpty);
      expect(empty.spreadIndexFor(0, ReadingPagePart.left), 0);
      for (final enabled in [false, true]) {
        final layout = ReaderSpreadLayout.build(
          pageCount: 2,
          doublePage: false,
          splitWidePages: enabled,
          widePages: {-1, 2},
        );
        expect(layout.spreads, [
          [0],
          [1],
        ]);
        expect(layout.spreadParts, everyElement(ReadingPagePart.full));
      }
      expect(
        ReaderSpreadLayout.build(
          pageCount: 1,
          doublePage: false,
          widePages: {0},
        ).spreadParts,
        [ReadingPagePart.full],
      );
    });

    test('屏幕部位列表不可变', () {
      final layout = ReaderSpreadLayout.build(
        pageCount: 1,
        doublePage: false,
        splitWidePages: true,
        widePages: {0},
      );
      expect(
        () => layout.spreadParts.add(ReadingPagePart.full),
        throwsUnsupportedError,
      );
      expect(() => layout.spreads.first.add(1), throwsUnsupportedError);
      expect(() => layout.spreadIndexByPage[0] = 1, throwsUnsupportedError);
    });

    test('各横图组合恰好覆盖左右两半，其他页只出现整页一次', () {
      for (var count = 0; count <= 5; count++) {
        for (var mask = 0; mask < 1 << count; mask++) {
          final widePages = <int>{
            for (var page = 0; page < count; page++)
              if (mask & (1 << page) != 0) page,
          };
          for (final direction in [
            ReadingDirection.ltr,
            ReadingDirection.rtl,
          ]) {
            final layout = ReaderSpreadLayout.build(
              pageCount: count,
              doublePage: false,
              splitWidePages: true,
              direction: direction,
              widePages: widePages,
            );
            expect(layout.spreadParts, hasLength(layout.spreads.length));
            for (var page = 0; page < count; page++) {
              final frames = [
                for (var frame = 0; frame < layout.spreads.length; frame++)
                  if (layout.spreads[frame].contains(page)) frame,
              ];
              expect(frames, hasLength(widePages.contains(page) ? 2 : 1));
              expect(layout.spreadIndexByPage[page], frames.first);
              if (widePages.contains(page)) {
                expect(
                  {for (final frame in frames) layout.spreadParts[frame]},
                  {ReadingPagePart.left, ReadingPagePart.right},
                );
              } else {
                expect(layout.spreadParts[frames.single], ReadingPagePart.full);
              }
            }
          }
        }
      }
    });
  });

  group('双页配置', () {
    test('拆分开关默认关闭并可独立复制和往返保存', () {
      expect(const ReaderConfig().splitWidePages, isFalse);
      expect(ReaderConfig.fromJson({}).splitWidePages, isFalse);
      final config = const ReaderConfig(
        direction: ReadingDirection.ltr,
      ).copyWith(splitWidePages: true);
      final restored = ReaderConfig.fromJson(config.toJson());
      expect(restored.splitWidePages, isTrue);
      expect(restored.direction, ReadingDirection.ltr);
      expect(restored.copyWith(autoCrop: true).splitWidePages, isTrue);
      expect(restored.copyWith(splitWidePages: false).splitWidePages, isFalse);
      expect(
        ReaderConfig.fromJson(
          restored.copyWith(splitWidePages: false).toJson(),
        ).splitWidePages,
        isFalse,
      );
    });

    test('新增模式和封面规则可以往返保存，copyWith保留其他字段', () {
      for (final mode in [ReaderMode.doublePage, ReaderMode.adaptive]) {
        final config = const ReaderConfig(
          direction: ReadingDirection.ltr,
          pageTurnAnimMs: 250,
          shortcutZoomScale: 4,
        ).copyWith(mode: mode, coverAlone: false);
        final restored = ReaderConfig.fromJson(config.toJson());
        expect(restored.mode, mode);
        expect(restored.coverAlone, isFalse);
        expect(restored.direction, ReadingDirection.ltr);
        expect(restored.pageTurnAnimMs, 250);
        expect(restored.shortcutZoomScale, 4);
        expect(config.copyWith(autoCrop: true).coverAlone, isFalse);
        expect(ReaderConfig.defaultFitFor(mode), PageFit.screen);
        expect(mode.label, isNotEmpty);
      }
    });

    test('旧双页配置恢复双页，旧条漫和连续双页仍兼容为连续滚动', () {
      expect(ReaderConfig.fromJson({}).shortcutZoomScale, 2.5);
      expect(
        ReaderConfig.fromJson({'shortcutZoomScale': 8}).shortcutZoomScale,
        2.5,
      );
      expect(
        ReaderConfig.fromJson({'mode': 'doublePage'}).mode,
        ReaderMode.doublePage,
      );
      for (final mode in ['continuousDouble', 'webtoon']) {
        expect(
          ReaderConfig.fromJson({'mode': mode}).mode,
          ReaderMode.continuous,
        );
      }
      expect(ReaderConfig.fromJson({}).coverAlone, isTrue);
      expect(
        ReaderConfig.fromJson({'mode': 'futureMode'}).mode,
        ReaderMode.single,
      );
      expect(ReaderConfig.fromJson({'mode': 'single'}).mode, ReaderMode.single);
      expect(ReaderConfig.defaultFitFor(ReaderMode.continuous), PageFit.width);
    });
  });
}

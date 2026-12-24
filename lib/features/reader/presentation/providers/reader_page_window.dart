import 'dart:math' as math;

import '../../domain/entities/reader_config.dart';

/// 根据阅读方向决定渲染范围及相邻页的预取顺序。
abstract final class ReaderPageWindow {
  static const continuousRadius = 5;

  /// 拖动时只向运动方向补尺寸，停稳后再兼顾反向回看。
  static Iterable<int> scrollAhead({
    required int center,
    required int pageCount,
    required bool backward,
    required int ahead,
    required int behind,
  }) sync* {
    final step = backward ? -1 : 1;
    for (final (direction, count) in [(step, ahead), (-step, behind)]) {
      for (var i = 1; i <= count; i++) {
        final page = center + i * direction;
        if (page < 0 || page >= pageCount) break;
        yield page;
      }
    }
  }

  static List<int> preloadPlan({
    required int center,
    required int pageCount,
    required int baseWindow,
    required bool isVerticalScroll,
    required int direction,
  }) {
    // 前后窗口等宽：回看（向上）与前进（向下）采用同一套预加载窗口，
    // 只按方向镜像。此前 leading=1/trailing=5 会让回看方向只预加载 1 页
    // 前方内容，页尺寸解码滞后，行高跳变把视口弹回后一页。
    final leadingWindow = isVerticalScroll ? continuousRadius : baseWindow;
    final trailingWindow = isVerticalScroll ? continuousRadius : baseWindow + 1;
    final forward = direction >= 0;
    final ahead = <int>[];
    final behind = <int>[];

    final primaryCount = forward ? trailingWindow : leadingWindow;
    final secondaryCount = forward ? leadingWindow : trailingWindow;
    for (var offset = 1; offset <= primaryCount; offset++) {
      final page = center + (forward ? offset : -offset);
      if (page >= 0 && page < pageCount) ahead.add(page);
    }
    for (var offset = 1; offset <= secondaryCount; offset++) {
      final page = center + (forward ? -offset : offset);
      if (page >= 0 && page < pageCount) behind.add(page);
    }

    final ordered = <int>[];
    final rounds = math.max(ahead.length, behind.length);
    for (var i = 0; i < rounds; i++) {
      if (i < ahead.length) ordered.add(ahead[i]);
      if (i < behind.length) ordered.add(behind[i]);
    }
    return ordered;
  }

  static ({int renderStart, int renderEnd, List<int> preloadPages}) build({
    required int center,
    required int pageCount,
    required ReaderConfig config,
    required int direction,
  }) {
    if (pageCount <= 0) {
      return (renderStart: 0, renderEnd: -1, preloadPages: const <int>[]);
    }
    // 渲染窗口前后等宽，与预加载窗口对齐：回看（向上）方向不再只覆盖
    // 3 页前方，避免即将进入视口的页被提前踢出渲染窗口。
    final before = config.isVerticalScroll ? continuousRadius : 1;
    final after = config.isVerticalScroll ? continuousRadius : 2;

    final renderStart = math.max(0, center - before);
    final renderEnd = math.min(pageCount - 1, center + after);
    final preload = preloadPlan(
      center: center,
      pageCount: pageCount,
      baseWindow: config.isVerticalScroll ? 4 : 3,
      isVerticalScroll: config.isVerticalScroll,
      direction: direction,
    );
    return (
      renderStart: renderStart,
      renderEnd: renderEnd,
      preloadPages: preload,
    );
  }
}

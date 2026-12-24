import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/reader_config.dart';
import '../providers/reader_controller.dart';
import '../reader_scroll_physics.dart';
import 'continuous_scroll.dart';
import 'single_page_view.dart';

/// 阅读内容：按模式分发
///
/// 只订阅模式与章节身份：页码 / 渲染窗口变化不应让整个内容树重建，
/// 各视图自行 watch 所需字段。
class ReaderContent extends ConsumerWidget {
  const ReaderContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(
      readerControllerProvider.select((s) => s.config.mode),
    );
    final chapterId = ref.watch(
      readerControllerProvider.select((s) => s.currentChapter?.id),
    );
    // Flutter 默认不接受鼠标拖动。阅读内容显式启用原生拖动，
    // 由 Scrollable 负责帧调度、手势仲裁与惯性，避免依赖逐帧 jumpTo 兜底。
    return ValueListenableBuilder<bool>(
      valueListenable: readerMousePanActive,
      builder: (context, mousePanning, child) {
        final behavior = ScrollConfiguration.of(context);
        return ScrollConfiguration(
          behavior: behavior.copyWith(
            dragDevices: {
              ...behavior.dragDevices.where(
                (kind) => kind != PointerDeviceKind.mouse,
              ),
              if (!mousePanning) PointerDeviceKind.mouse,
            },
          ),
          child: child!,
        );
      },
      child: switch (mode) {
        ReaderMode.single ||
        ReaderMode.doublePage ||
        ReaderMode.adaptive => const SinglePageView(),
        ReaderMode.continuous => LayoutBuilder(
          builder: (context, constraints) => ContinuousScroll(
            key: ValueKey(chapterId),
            viewportSize: constraints.biggest,
            crossAxisCount: 1,
            spacing: 0,
          ),
        ),
      },
    );
  }
}

import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/app/theme/app_theme.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import '../../../library/domain/entities/bookmark.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../domain/entities/reader_config.dart';
import '../bars/reader_chrome.dart';
import '../widgets/reader_opening_frame.dart';

export 'package:flutter_starter/features/reader/presentation/reader_image_utils.dart'
    show
        kReaderMinDecodePhysicalPx,
        readerDecodeSizeFor,
        readerImageDecodePixelRatio,
        readerImageProvider;
export 'package:flutter_starter/features/reader/presentation/widgets/favorite_page_overlay.dart';

import 'package:flutter_starter/features/reader/presentation/bars/reader_bottom_bar.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_top_bar.dart';
import 'package:flutter_starter/features/reader/presentation/views/reader_content.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/keyboard_shortcuts.dart';

/// 阅读器页（Phase 4 + Phase 5）
///
/// - 模式：单页 / 双页 / 自动双页 / 连续滚动
/// - 方向：LTR / RTL / 上下（点击区域自动镜像）
/// - Fit：Screen / Width / Height / Original / Smart（竖图 fitWidth、横图 contain）
/// - 图片处理：旋转 90°、Auto Crop 白边、手动四边裁切（双指捏合缩放）
/// - 手势：三区域点击 / 双击 / 长按收藏菜单（与右键一致）
/// - 键盘：方向键 / Space / PageUp / PageDown / Home / End
/// - 配置层级：全局默认 + 漫画级覆盖（面板可切换 / 重置）
class ReaderPage extends ConsumerStatefulWidget {
  const ReaderPage({
    super.key,
    required this.comicId,
    this.initialChapterId,
    this.allowLoadingExit = false,
    this.initialPage,
    this.initialBookmark,
    this.locationRequest,
  });

  final int? comicId;

  /// 定位跳转（详情页喜欢页缩略图点击）：优先于历史进度
  final int? initialChapterId;
  final bool allowLoadingExit;
  final int? initialPage;
  final Bookmark? initialBookmark;
  final Object? locationRequest;

  @override
  ConsumerState<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends ConsumerState<ReaderPage> {
  bool _didRequestExit = false;
  bool _savingBeforeOpen = false;
  late final ReaderController _readerController;
  int _openRevision = 0;
  Future<void> _saveBeforeOpen = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _readerController = ref.read(readerControllerProvider.notifier);
    _requestOpen(saveCurrent: false);
  }

  @override
  void didUpdateWidget(covariant ReaderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.comicId != widget.comicId ||
        oldWidget.initialChapterId != widget.initialChapterId ||
        oldWidget.initialPage != widget.initialPage ||
        oldWidget.initialBookmark != widget.initialBookmark ||
        oldWidget.locationRequest != widget.locationRequest) {
      _requestOpen(saveCurrent: true);
    }
  }

  void _requestOpen({required bool saveCurrent}) {
    final request = ++_openRevision;
    final comicId = widget.comicId;
    final chapterId = widget.initialChapterId;
    final page = widget.initialPage;
    final bookmark = widget.initialBookmark;
    _savingBeforeOpen = saveCurrent && comicId != null;
    if (comicId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || request != _openRevision) return;
      _saveBeforeOpen = _saveBeforeOpen.then((_) async {
        if (!mounted || request != _openRevision) return;
        try {
          if (saveCurrent) {
            _didRequestExit = true;
            // onExit invalidates any older in-flight chapter load immediately;
            // waiting for that load first could block the newer document forever.
            await _readerController.onExit();
          }
          if (!mounted || request != _openRevision) return;
          _didRequestExit = false;
          unawaited(
            _readerController.open(
              comicId,
              initialChapterId: chapterId,
              initialPage: page,
              initialBookmark: bookmark,
            ),
          );
        } catch (error) {
          if (mounted && request == _openRevision) {
            _didRequestExit = false;
            AppToast.error(context, '保存阅读进度失败：$error');
          }
        } finally {
          if (mounted && request == _openRevision && _savingBeforeOpen) {
            setState(() => _savingBeforeOpen = false);
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _openRevision++;
    if (!_didRequestExit) {
      _didRequestExit = true;
      unawaited(_readerController.onExit());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 只订阅影响页面骨架的字段：连续滚动时 pageIndex / 渲染窗口
    // 每次滑动都会改 session，整棵 watch 会让 Scaffold 整树重建。
    final loadingEmpty = ref.watch(
      readerControllerProvider.select((s) => s.loading && s.pages.isEmpty),
    );
    final error = ref.watch(readerControllerProvider.select((s) => s.error));
    final menuVisible = ref.watch(
      readerControllerProvider.select((s) => s.menuVisible),
    );

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_didRequestExit) {
          _didRequestExit = true;
          unawaited(_readerController.onExit());
        }
      },
      child: Theme(
        data: AppTheme.dark(),
        child: AppUiTheme(
          child: Scaffold(
            backgroundColor: const Color(0xFF101115),
            body: _ReaderBody(
              loadingEmpty: loadingEmpty || _savingBeforeOpen,
              allowLoadingExit: widget.allowLoadingExit,
              error: error,
              menuVisible: menuVisible,
              comicId: widget.comicId,
            ),
          ),
        ),
      ),
    );
  }
}

/// 阅读页主体：就绪 / 错误 / 正常内容树。
class _ReaderBody extends ConsumerWidget {
  const _ReaderBody({
    required this.loadingEmpty,
    required this.allowLoadingExit,
    required this.error,
    required this.menuVisible,
    required this.comicId,
  });

  final bool loadingEmpty;
  final bool allowLoadingExit;
  final String? error;
  final bool menuVisible;
  final int? comicId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (comicId == null) {
      ReaderOpeningFrame.maybeOf(context)?.onReady();
      return const _ReaderMessageView(message: '无效的漫画 ID');
    }
    // 页面数据未就绪（章节解析中 / 尺寸预热中）都显示加载态，
    // 避免渲染空列表造成纯黑屏（用户会误以为页面丢失）。
    if (loadingEmpty) {
      const spinner = Center(child: UiLoading());
      if (!allowLoadingExit) return spinner;
      return Stack(
        children: [
          spinner,
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: ReaderControlButton(
                icon: const Icon(AppIcons.arrowLeft),
                label: '取消加载',
                onPressed: () => context.pop(),
              ),
            ),
          ),
        ],
      );
    }
    if (error != null) {
      ReaderOpeningFrame.maybeOf(context)?.onReady();
      return _ReaderMessageView(
        message: error!,
        onRetry: () =>
            ref.read(readerControllerProvider.notifier).retryOpen(comicId!),
      );
    }

    return KeyboardShortcuts(
      child: Stack(
        children: [
          const ReaderContent(),
          if (menuVisible) ...[
            const _ReaderSideNavigation(),
            const ReaderTopBar(),
            const ReaderBottomBar(),
          ] else
            const _ReaderHiddenControls(),
          // 不再叠加中心 200×200 GestureDetector：
          // 它与下层滚动列表抢同一指针，慢速小位移会被判成 tap
          // （开关菜单）而不是拖动，表现为「慢慢滑不动、要用力划才动」。
          // 中心点按切换菜单已由 TapZones 的 center 区处理；
          // 双击识别器在 none 映射下也不再注册，tap 可即时生效。
        ],
      ),
    );
  }
}

/// 消息视图（错误 / 空章节）
class _ReaderMessageView extends StatelessWidget {
  const _ReaderMessageView({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UiSelectionArea(
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                UiButton.ghost(
                  onPressed: () => context.pop(),
                  child: const Text('返回'),
                ),
                if (onRetry != null)
                  UiButton.ghost(onPressed: onRetry, child: const Text('重试')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 沉浸时只显示页码。触区没有菜单动作时，页码也可恢复控制栏。
class _ReaderHiddenControls extends ConsumerWidget {
  const _ReaderHiddenControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inset = readerChromeInset(MediaQuery.sizeOf(context).width);
    final (page, count, hasMenuGesture) = ref.watch(
      readerControllerProvider.select(
        (s) => (
          s.displayPageIndex,
          s.pages.length,
          s.config.gestures.hasMenuGesture,
        ),
      ),
    );
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xC214151A),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          '${count == 0 ? 0 : page + 1} / $count',
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xCCBBBBBB),
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(right: inset, bottom: inset),
        child: Align(
          alignment: Alignment.bottomRight,
          child: hasMenuGesture
              ? IgnorePointer(child: badge)
              : Tooltip(
                  message: '显示阅读控制栏',
                  child: InkWell(
                    onTap: () => ref
                        .read(readerControllerProvider.notifier)
                        .toggleMenu(),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      child: Align(
                        alignment: Alignment.bottomRight,
                        widthFactor: 1,
                        heightFactor: 1,
                        child: badge,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _ReaderSideNavigation extends ConsumerWidget {
  const _ReaderSideNavigation();

  @override
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < readerWideWidth) {
        return const SizedBox.shrink();
      }
      final inset = readerChromeInset(constraints.maxWidth);
      final rtl = ref.watch(
        readerControllerProvider.select(
          (s) => s.config.direction == ReadingDirection.rtl,
        ),
      );
      final controller = ref.read(readerControllerProvider.notifier);
      return Stack(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(left: inset),
              child: _ReaderSideButton(
                icon: AppIcons.chevronLeft,
                label: rtl ? '下一页' : '上一页',
                onPressed: () =>
                    rtl ? controller.nextPage() : controller.previousPage(),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: EdgeInsets.only(right: inset),
              child: _ReaderSideButton(
                icon: AppIcons.chevronRight,
                label: rtl ? '上一页' : '下一页',
                onPressed: () =>
                    rtl ? controller.previousPage() : controller.nextPage(),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _ReaderSideButton extends StatefulWidget {
  const _ReaderSideButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_ReaderSideButton> createState() => _ReaderSideButtonState();
}

class _ReaderSideButtonState extends State<_ReaderSideButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: AnimatedOpacity(
      duration: const Duration(milliseconds: 160),
      opacity: _hovered ? 1 : .8,
      child: ReaderGlass(
        padding: EdgeInsets.zero,
        child: ReaderControlButton(
          size: 40,
          height: 48,
          icon: Icon(widget.icon, size: 20),
          label: widget.label,
          onPressed: widget.onPressed,
        ),
      ),
    ),
  );
}

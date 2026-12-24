import 'dart:async';
import 'package:flutter/gestures.dart'
    show
        EagerGestureRecognizer,
        kLongPressTimeout,
        kTouchSlop,
        kPrimaryButton,
        kSecondaryButton,
        PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/secondary_touch_gesture.dart';
import '../../../library/presentation/widgets/page_ocr_text_dialog.dart';
import '../../domain/entities/reader_config.dart';
import '../../domain/entities/reader_gesture.dart';
import '../providers/reader_controller.dart';
import '../reader_debug_log.dart';
import 'reader_bookmarks.dart';
import 'reader_bookmark_drag.dart' show readerPageColorSample;
import 'reader_bookmark_gesture.dart';

typedef _FavoritePageTarget = ({
  int comicId,
  int chapterId,
  String chapterPath,
  String chapterTitle,
  bool canViewPageText,
  int pageIndex,
  String? sourceKey,
});

/// 三/六区域点击、自定义分界 + 双击/长按（翻页动作随 RTL 镜像）
///
/// - 手机默认可在双击第二次按下时拖出选区，双击也可映射其他动作。
/// - 默认触屏长按后可拖动选区，原地松手打开与右键相同的菜单。
///   有效双页菜单提供配对校正。
///   自定义长按沿用 Listener 定时器，以保留映射动作与慢滑。
class TapZones extends ConsumerStatefulWidget {
  const TapZones({
    super.key,
    required this.child,
    this.pageAtPosition,
    this.viewportBookmarkGesture,
  });

  final Widget child;

  /// Continuous reading owns the pointer even after this row is recycled.
  final GlobalKey<ReaderBookmarkGestureState>? viewportBookmarkGesture;

  /// 整屏触区中命中的物理页；双页提供映射，导航使用整屏三/六区。
  final int Function(Offset localPosition, Size size)? pageAtPosition;

  @override
  ConsumerState<TapZones> createState() => _TapZonesState();
}

class _TapZonesState extends ConsumerState<TapZones> {
  final _menu = UiPopoverController();
  late final _localBookmarkGesture = GlobalKey<ReaderBookmarkGestureState>();
  Offset _menuPosition = Offset.zero;
  _FavoritePageTarget? _menuTarget;
  Future<int?> Function()? _menuColorSample;
  int _colorRequest = 0;
  bool _menuFavorited = false;
  bool _menuShowPairing = false;
  bool _menuHasPairingStart = false;
  Offset? _doubleTapLocal;
  Timer? _longPressTimer;
  Offset? _downLocal;
  int _pointerId = -1;
  bool _longPressFired = false;
  final _activePointers = <int>{};
  bool _multiplePointers = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _menu.dispose();
    super.dispose();
  }

  void _cancelLongPress() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    // 只订阅手势映射与方向：连续滚动每次页码提交都会改 session，
    // 若整棵 watch session，视口内所有 TapZones 会一齐重建。
    final gestures = ref.watch(
      readerControllerProvider.select((s) => s.config.gestures),
    );
    final isRtl = ref.watch(
      readerControllerProvider.select(
        (s) => s.config.direction == ReadingDirection.rtl,
      ),
    );

    // 页面、章节、配置及工具栏状态变化都使旧菜单失效；listen 不重建内容。
    ref.listen(
      readerControllerProvider.select(
        (s) => (
          s.currentChapter?.id,
          s.currentChapter?.path,
          s.comic?.isPrivate,
          s.displayPageIndex,
          s.config,
          s.menuVisible,
          s.zoomed,
          s.loading,
          s.spreads,
          s.isPreviewing,
          s.usesDoublePage,
          s.pairingStartPages,
        ),
      ),
      (_, _) {
        _cancelLongPress();
        _colorRequest++;
        _menu.hide();
      },
    );

    final target = _menuTarget;
    final gesture = widget.viewportBookmarkGesture ?? _localBookmarkGesture;
    final menu = UiContextMenu(
      controller: _menu,
      anchor: UiGlobalAnchor(_menuPosition),
      items: [
        if (target != null) ...[
          UiMenuItem(
            leading: AppHeartIcon(filled: _menuFavorited, size: 16),
            child: Text(
              _menuFavorited
                  ? '移除第 ${target.pageIndex + 1} 页书签'
                  : '添加第 ${target.pageIndex + 1} 页书签',
            ),
            onPressed: () => unawaited(
              _setFavoritePageWithUndo(context, target, !_menuFavorited),
            ),
          ),
          if (_menuFavorited) ...[
            UiMenuItem(
              leading: const Icon(AppIcons.plus),
              child: const Text('再添加一个书签'),
              onPressed: () =>
                  unawaited(_setFavoritePageWithUndo(context, target, true)),
            ),
            UiMenuItem(
              leading: const Icon(AppIcons.bookMarked),
              child: Text('编辑第 ${target.pageIndex + 1} 页书签'),
              onPressed: () => unawaited(
                showReaderBookmarkEditor(
                  context,
                  ref,
                  comicId: target.comicId,
                  chapterId: target.chapterId,
                  page: target.pageIndex,
                ),
              ),
            ),
          ],
          if (_menuColorSample case final sample?)
            UiMenuItem(
              dividerBefore: true,
              leading: const Icon(AppIcons.pageColors),
              child: const Text('取色找图'),
              onPressed: () => unawaited(_searchFromColor(sample)),
            ),
          if (target.canViewPageText)
            UiMenuItem(
              dividerBefore: _menuColorSample == null,
              leading: const Icon(AppIcons.pageText),
              child: const Text('查看本页台词'),
              onPressed: () => unawaited(
                showPageOcrTextDialog(
                  context,
                  comicId: target.comicId,
                  chapterId: target.chapterId,
                  chapterTitle: target.chapterTitle,
                  page: target.pageIndex,
                ),
              ),
            ),
          if (_menuShowPairing)
            UiMenuItem(
              dividerBefore: true,
              leading: const Icon(AppIcons.bookOpen),
              child: Text(
                _menuHasPairingStart
                    ? '清除此页配对校正'
                    : '从第 ${target.pageIndex + 1} 页重新配对',
              ),
              onPressed: () => unawaited(
                _setPairingStart(context, target, !_menuHasPairingStart),
              ),
            ),
        ],
      ],
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: (e) {
          gesture.currentState?.handleSignal(e);
          _colorRequest++;
          _menu.hide();
        },
        onPointerDown: (e) {
          _colorRequest++;
          _menu.hide();
          _activePointers.add(e.pointer);
          _cancelLongPress();
          if (_activePointers.length == 1) _multiplePointers = false;
          if (_activePointers.length > 1) _multiplePointers = true;
          _pointerId = -1;
          void showMenu(Offset point) {
            if (mounted) _showFavoritePageMenu(context, ref, point);
          }

          if (e.kind == PointerDeviceKind.mouse &&
              e.buttons == kSecondaryButton &&
              !_multiplePointers) {
            gesture.currentState?.press(e, context, showMenu);
            return;
          }
          if (e.buttons != kPrimaryButton || _multiplePointers) {
            return;
          }
          _longPressFired = false;
          if (secondaryTouchDeviceKinds.contains(e.kind)) {
            final bookmarkGesture = gesture.currentState;
            if (bookmarkGesture?.pressInSelectionMode(e, context) == true) {
              return;
            }
            if (gestures.doubleTap == ReaderAction.none &&
                bookmarkGesture?.pressAfterTap(e, context) == true) {
              return;
            }
            if (gestures.longPressMenu) {
              bookmarkGesture?.prepareTouch(e, context, showMenu);
              return;
            }
          }
          _pointerId = e.pointer;
          _downLocal = e.localPosition;
          _longPressTimer = Timer(kLongPressTimeout, () {
            _longPressTimer = null;
            if (!mounted || _pointerId != e.pointer) return;
            if (gesture.currentState?.blocksTouchMotion(e.pointer) == true) {
              return;
            }
            _longPressFired = true;
            _pointerId = -1;
            if (gestures.longPressMenu) {
              _showFavoritePageMenu(context, ref, e.position);
            } else {
              unawaited(
                _executeActionAt(context, gestures.longPress, e.localPosition),
              );
            }
          });
        },
        onPointerMove: (e) {
          if (e.pointer != _pointerId || _downLocal == null) return;
          if ((e.localPosition - _downLocal!).distance > kTouchSlop) {
            _cancelLongPress();
            _menu.hide();
          }
        },
        onPointerUp: (e) {
          _activePointers.remove(e.pointer);
          if (e.pointer != _pointerId) return;
          _pointerId = -1;
          _cancelLongPress();
        },
        onPointerCancel: (e) {
          _activePointers.remove(e.pointer);
          if (e.pointer != _pointerId) return;
          _pointerId = -1;
          _cancelLongPress();
        },
        child: GestureDetector(
          // opaque：页面处于 loading 占位符（无命中内容的空心布局）时
          // 也要能接收点击，否则唤醒/加载期间点击中心会完全失效。
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            if (_multiplePointers) return;
            if (_longPressFired) {
              _longPressFired = false;
              return;
            }
            final size = context.size!;
            final zone = gestures.zoneAt(
              details.localPosition.dx / size.width,
              details.localPosition.dy / size.height,
            );
            final action = gestures.actionFor(zone).forDirection(isRtl: isRtl);
            final zoneLabel = switch (zone) {
              TapZone.left => '左侧',
              TapZone.center => '中间',
              TapZone.right => '右侧',
              TapZone.topLeft => '左上',
              TapZone.topCenter => '中上',
              TapZone.topRight => '右上',
              TapZone.bottomLeft => '左下',
              TapZone.bottomCenter => '中下',
              TapZone.bottomRight => '右下',
            };
            final actionLabel = switch (action) {
              ReaderAction.nextPage => '下一页',
              ReaderAction.previousPage => '上一页',
              ReaderAction.nextChapter => '下一章',
              ReaderAction.previousChapter => '上一章',
              ReaderAction.toggleMenu => '菜单',
              ReaderAction.toggleZoom => '缩放',
              ReaderAction.favoritePage => '书签',
              ReaderAction.none => '无操作',
            };
            void executeTap() {
              if (!mounted) return;
              readerDebugLog('点按$zoneLabel → $actionLabel');
              unawaited(
                _executeActionAt(context, action, details.localPosition),
              );
            }

            if (gestures.doubleTap == ReaderAction.none &&
                gesture.currentState?.deferTouchTap(details, executeTap) ==
                    true) {
              return;
            }
            executeTap();
          },
          // 双击映射为 none 时不要注册识别器：DoubleTap 会占住手势竞技场
          // 等待第二次点击，慢速拖动起手容易被拖成「先等一下才滚动」。
          onDoubleTapDown: gestures.doubleTap == ReaderAction.none
              ? null
              : (details) => _doubleTapLocal = details.localPosition,
          onDoubleTap: gestures.doubleTap == ReaderAction.none
              ? null
              : () => unawaited(
                  _executeActionAt(
                    context,
                    gestures.doubleTap,
                    _doubleTapLocal ?? Offset.zero,
                  ),
                ),
          onSecondaryTapUp: (details) {
            if (details.kind != PointerDeviceKind.mouse && !_multiplePointers) {
              _showFavoritePageMenu(context, ref, details.globalPosition);
            }
          },
          child: RawGestureDetector(
            // InteractiveViewer 也会识别鼠标平移。框选期间只独占鼠标右键。
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            gestures: {
              EagerGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    () => EagerGestureRecognizer(
                      supportedDevices: const {PointerDeviceKind.mouse},
                      allowedButtonsFilter: (buttons) =>
                          buttons == kSecondaryButton,
                    ),
                    (_) {},
                  ),
            },
            child: widget.child,
          ),
        ),
      ),
    );
    return widget.viewportBookmarkGesture == null
        ? ReaderBookmarkGesture(key: gesture, child: menu)
        : menu;
  }

  /// 按命中页冻结收藏与配对目标，避免异步操作落到后来翻到的页面。
  void _showFavoritePageMenu(
    BuildContext context,
    WidgetRef ref,
    Offset position,
  ) {
    final session = ref.read(readerControllerProvider);
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(position);
    final target = _targetAt(local, box.size);
    if (target == null) return;
    setState(() {
      _menuPosition = position;
      _menuTarget = target;
      _menuColorSample = readerPageColorSample(
        context,
        box,
        local,
        target.pageIndex,
      );
      _colorRequest++;
      _menuFavorited = session.favoritePages.contains((
        target.chapterPath,
        target.pageIndex,
      ));
      _menuHasPairingStart = session.pairingStartPages.contains(
        target.pageIndex,
      );
      _menuShowPairing = _canChangePairing(session, target);
    });
    _menu.show();
  }

  Future<void> _searchFromColor(Future<int?> Function() sample) async {
    final request = ++_colorRequest;
    int? rgb;
    try {
      rgb = await sample();
    } catch (_) {
      // The decoded image can be replaced while the menu is open.
    }
    if (!mounted ||
        request != _colorRequest ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    if (rgb == null) {
      AppToast.error(context, '无法读取该位置的颜色，请重试');
      return;
    }
    // Keep a single reader session when the gallery opens another original page.
    context.pushReplacement(AppRoutes.pageSearchPath(rgb: rgb));
  }

  _FavoritePageTarget? _targetAt(Offset position, Size size) {
    final session = ref.read(readerControllerProvider);
    final chapter = session.currentChapter;
    if (chapter == null || session.loading) return null;
    final page =
        widget.pageAtPosition?.call(position, size) ?? session.displayPageIndex;
    if (page < 0 ||
        (session.pages.isNotEmpty && page >= session.pages.length)) {
      return null;
    }
    return (
      comicId: chapter.comicId,
      chapterId: chapter.id,
      chapterPath: chapter.path,
      chapterTitle: chapter.title,
      canViewPageText: session.comic?.isPrivate == false,
      pageIndex: page,
      sourceKey: page < session.pages.length
          ? session.pages[page].sourceKey
          : null,
    );
  }

  bool _canChangePairing(ReaderSession session, _FavoritePageTarget target) {
    if (!session.usesDoublePage ||
        session.isPreviewing ||
        target.sourceKey == null) {
      return false;
    }
    if (session.pairingStartPages.contains(target.pageIndex)) return true;
    if (target.pageIndex <= 0 || session.widePages.contains(target.pageIndex)) {
      return false;
    }
    final size = ref
        .read(pageDimensionsProvider((target.chapterPath, target.pageIndex)))
        .valueOrNull;
    // 未识别的页面不猜测版式，已有校正始终可移除。
    return size != null && size.width > 0 && size.height >= size.width;
  }

  Future<void> _setPairingStart(
    BuildContext context,
    _FavoritePageTarget target,
    bool enabled,
  ) async {
    final sourceKey = target.sourceKey;
    if (sourceKey == null) return;
    try {
      await ref
          .read(readerControllerProvider.notifier)
          .setPairingStartAt(
            comicId: target.comicId,
            chapterId: target.chapterId,
            sourceKey: sourceKey,
            enabled: enabled,
          );
      if (!context.mounted) return;
      AppToast.success(
        context,
        enabled ? '已从第 ${target.pageIndex + 1} 页重新配对' : '已清除此页配对校正',
      );
    } catch (_) {
      if (context.mounted) AppToast.error(context, '保存配对校正失败，请重试');
    }
  }

  Future<void> _executeActionAt(
    BuildContext context,
    ReaderAction action,
    Offset position,
  ) async {
    final controller = ref.read(readerControllerProvider.notifier);
    if (action != ReaderAction.favoritePage) {
      await controller.executeAction(action);
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final target = _targetAt(position, box.size);
    if (target == null) return;
    final favorited = ref.read(readerControllerProvider).favoritePages.contains(
      (target.chapterPath, target.pageIndex),
    );
    await _setFavoritePageWithUndo(context, target, !favorited);
  }

  /// 操作和撤销均绑定命中时的书/章/页，翻页后不转向新的当前页。
  Future<void> _setFavoritePageWithUndo(
    BuildContext context,
    _FavoritePageTarget target,
    bool favorite,
  ) async {
    await setReaderBookmarkWithUndo(
      context,
      ref,
      comicId: target.comicId,
      chapterId: target.chapterId,
      page: target.pageIndex,
      marked: favorite,
    );
  }
}

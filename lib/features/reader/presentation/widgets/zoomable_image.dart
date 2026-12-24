import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../domain/entities/reader_config.dart';
import '../reader_debug_log.dart';
import '../reader_key_bindings.dart';
import '../reader_scroll_physics.dart';
import 'reader_bookmark_gesture.dart';

/// 缩放容器：移动端双指捏合（任意方向）和桌面端滚轮快捷键
///
/// - 移动端：用**原始指针**（Listener）跟踪双指间距实现缩放，任意方向
///   的双指放大 / 缩小都生效；捏合进行中通过 [readerListScrollFrozen]
///   冻结外层滚动，保证锚点固定。连续模式松手后恢复单指纵向滚动，
///   横向可平移放大图；分页模式放大后由 IV 平移。双击动作由上层处理。
/// - 桌面端：InteractiveViewer 关闭捏合手势，由设置决定滚轮缩放键位。
///   锚点跟随光标，放大后可拖动平移。
/// - 缩放还原：倍率回到 1x 时强制贴回 identity，避免残留平移在画布
///   边缘（尤其是右侧）露出黑边；倍率 > 1 时钳制平移范围。
class ZoomableImage extends StatefulWidget {
  const ZoomableImage({
    super.key,
    required this.zoomed,
    this.shortcutZoomScale = ReaderConfig.defaultShortcutZoomScale,
    this.scrollVertically = false,
    required Widget this.child,
  }) : builder = null;

  const ZoomableImage.builder({
    super.key,
    required this.zoomed,
    this.shortcutZoomScale = ReaderConfig.defaultShortcutZoomScale,
    this.scrollVertically = false,
    required this.builder,
  }) : child = null;

  final bool zoomed;
  final double shortcutZoomScale;

  /// 连续阅读时移动端单指上下滚动列表，左右平移放大图片。
  final bool scrollVertically;
  final Widget? child;

  /// 将真实手势倍率传给图片解码层，而不是仅放大已有位图。
  final Widget Function(BuildContext context, double scale)? builder;

  @override
  State<ZoomableImage> createState() => ZoomableImageState();
}

class ZoomableImageState extends State<ZoomableImage> {
  final TransformationController _controller = TransformationController();

  static const double _maxScale = 6;

  /// 低于该倍率视为已还原，直接贴 identity（消除亚像素残差黑边）
  static const double _identityScaleEpsilon = 1.02;

  static bool get _isDesktop => switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    _ => false,
  };

  /// 双指捏合跟踪（移动端）：pointerId → 本地坐标
  final Map<int, Offset> _pointers = {};
  double? _pinchStartDistance;
  double _pinchStartScale = 1;
  bool _pinching = false;
  bool _holdsZoomFreeze = false;
  bool _holdsMousePan = false;
  bool _mouseInside = false;

  @override
  void initState() {
    super.initState();
    // 缩放值变化时重建（panEnabled 依赖当前倍率）
    if (widget.zoomed) {
      _controller.value = _shortcutZoomMatrix();
    }
    _controller.addListener(_handleMatrixChanged);
  }

  @override
  void dispose() {
    if (_pinching) {
      _pinching = false;
      _releaseZoomFreezeIfNeeded();
    }
    _releaseZoomFreezeIfNeeded();
    if (_holdsMousePan) {
      _holdsMousePan = false;
      releaseReaderMousePan();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ZoomableImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollVertically != oldWidget.scrollVertically) {
      _syncZoomFreeze();
    }
    if (widget.zoomed != oldWidget.zoomed ||
        (widget.zoomed &&
            widget.shortcutZoomScale != oldWidget.shortcutZoomScale)) {
      _controller.value = _shortcutZoomMatrix();
    }
  }

  Matrix4 _shortcutZoomMatrix() {
    final scale = widget.zoomed ? widget.shortcutZoomScale : 1.0;
    return Matrix4.identity()..scaleByDouble(scale, scale, 1, 1);
  }

  int _decodeBucket(double scale) => scale <= 1
      ? 1
      : scale <= 2
      ? 2
      : scale <= 4
      ? 4
      : 6;

  int _builtDecodeBucket = 1;
  bool _builtPanEnabled = false;

  void _handleMatrixChanged() {
    _syncZoomFreeze();
    final scale = _controller.value.getMaxScaleOnAxis();
    // InteractiveViewer 自己监听矩阵并更新变换；平移和同档捏合无需
    // 重建图片、重新 resolve ImageProvider 或重新布局整棵图片子树。
    if (mounted &&
        (_decodeBucket(scale) != _builtDecodeBucket ||
            _isEffectivelyZoomed != _builtPanEnabled)) {
      setState(() {});
    }
  }

  bool get _isEffectivelyZoomed =>
      _controller.value.getMaxScaleOnAxis() >= _identityScaleEpsilon;

  void _syncZoomFreeze() {
    // 桌面端只让出鼠标拖动，避免列表先于 IV 的慢速平移赢下手势；
    // 不冻结 ScrollPhysics，普通滚轮仍能翻阅。
    if (_isDesktop) {
      // 只仲裁光标当前命中的页面，缓存中的放大页不能挡住其他页拖动。
      final shouldHold = _isEffectivelyZoomed && _mouseInside;
      if (shouldHold != _holdsMousePan) {
        _holdsMousePan = shouldHold;
        shouldHold ? acquireReaderMousePan() : releaseReaderMousePan();
      }
      return;
    }
    final shouldHold =
        _pinching || (!widget.scrollVertically && _isEffectivelyZoomed);
    if (shouldHold && !_holdsZoomFreeze) {
      _holdsZoomFreeze = true;
      acquireReaderListFreeze();
    } else if (!shouldHold && _holdsZoomFreeze) {
      _releaseZoomFreezeIfNeeded();
    }
  }

  void _releaseZoomFreezeIfNeeded() {
    if (!_holdsZoomFreeze) return;
    _holdsZoomFreeze = false;
    releaseReaderListFreeze();
  }

  // ---------------- 移动端：双指捏合缩放（原始指针，任意方向） ----------------

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) {
      final pts = _pointers.values.toList();
      _pinchStartDistance = (pts[0] - pts[1]).distance;
      _pinchStartScale = _controller.value.getMaxScaleOnAxis();
      readerDebugLog('双指捏合开始，倍率=${_pinchStartScale.toStringAsFixed(2)}');
      if (!_pinching) {
        _pinching = true;
        _syncZoomFreeze();
      }
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pointers.containsKey(event.pointer)) return;
    final previous = _pointers[event.pointer]!;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length < 2 &&
        (!widget.scrollVertically || !_isEffectivelyZoomed)) {
      return;
    }
    final selection = context
        .findAncestorStateOfType<ReaderBookmarkGestureState>();
    if (selection?.blocksTouchMotion(event.pointer) == true) return;
    if (_pointers.length < 2) {
      // 纵向留给原生列表，横向在原始指针层平移，避免 IV 抢走
      // 整个单指手势。变换仍由同一控制器渲染，不重挂图片。
      final matrix = _controller.value.clone();
      matrix.setEntry(
        0,
        3,
        matrix.getTranslation().x + event.localPosition.dx - previous.dx,
      );
      _controller.value = _clampedMatrix(matrix, matrix.getMaxScaleOnAxis());
      return;
    }
    final startDistance = _pinchStartDistance;
    if (startDistance == null || startDistance == 0) return;
    final pts = _pointers.values.toList();
    final distance = (pts[0] - pts[1]).distance;
    final focal = (pts[0] + pts[1]) / 2;
    final target = (_pinchStartScale * distance / startDistance).clamp(
      1.0,
      _maxScale,
    );
    _applyScaleAround(target, focal);
  }

  void _onPointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_pointers.length < 2 && _pinching) {
      _pinchStartDistance = null;
      _pinching = false;
      final scale = _controller.value.getMaxScaleOnAxis();
      readerDebugLog('双指捏合结束，倍率=${scale.toStringAsFixed(2)}');
      // 捏合收尾：接近 1x 时贴回画布，避免残留平移留下黑边
      if (!_isEffectivelyZoomed) {
        _controller.value = Matrix4.identity();
      }
      // 连续模式恢复列表滚动；分页放大时仍交给 IV 平移。
      _syncZoomFreeze();
    }
  }

  /// 以 [focal]（本地坐标）为锚点把当前矩阵缩放到 [scale]
  void _applyScaleAround(double scale, Offset focal) {
    final target = scale.clamp(1.0, _maxScale);
    if (target < _identityScaleEpsilon) {
      _controller.value = Matrix4.identity();
      return;
    }
    final current = _controller.value;
    final translation = current.getTranslation();
    final currentScale = current.getMaxScaleOnAxis();
    if (currentScale == 0) return;
    final scene = (focal - Offset(translation.x, translation.y)) / currentScale;
    final next = Matrix4.identity()
      ..scaleByDouble(target, target, 1.0, 1.0)
      ..setEntry(0, 3, focal.dx - scene.dx * target)
      ..setEntry(1, 3, focal.dy - scene.dy * target);
    _controller.value = _clampedMatrix(next, target);
  }

  /// 桌面端使用设置中的滚轮快捷键，向上放大、向下缩小。
  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    if (!matchesReaderZoomWheel(context)) return;
    // 通过信号解析器独占该事件，避免外层滚动列表同时消费
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      event.respond(allowPlatformDefault: false);
      _mouseInside = true;
      final current = _controller.value;
      final scale = current.getMaxScaleOnAxis();
      final factor = math.exp(
        -event.scrollDelta.dy / kDefaultMouseScrollToScaleFactor,
      );
      final target = (scale * factor).clamp(1.0, _maxScale);
      if ((target - scale).abs() < 0.001 && target >= _identityScaleEpsilon) {
        return;
      }

      readerDebugLog(
        '滚轮缩放 ${scale.toStringAsFixed(2)}→${target.toStringAsFixed(2)}',
      );

      // 还原到 1x：直接贴 identity，绝不能带残留平移（右侧黑边根因）
      if (target < _identityScaleEpsilon) {
        final t = current.getTranslation();
        if (scale > 1.0 + 0.001 || t.x != 0 || t.y != 0) {
          _controller.value = Matrix4.identity();
        }
        return;
      }

      // 光标处的场景点在缩放前后保持不动
      final translation = current.getTranslation();
      final sceneFocal =
          (event.localPosition - Offset(translation.x, translation.y)) / scale;
      final next = Matrix4.identity()
        ..scaleByDouble(target, target, 1.0, 1.0)
        ..setEntry(0, 3, event.localPosition.dx - sceneFocal.dx * target)
        ..setEntry(1, 3, event.localPosition.dy - sceneFocal.dy * target);
      _controller.value = _clampedMatrix(next, target);
    });
  }

  /// 钳制平移，保证缩放后的画面始终盖住 InteractiveViewer 视口。
  ///
  /// InteractiveViewer constrained 模式下 child 在 1x 时铺满视口，
  /// 平移合法范围为 `viewport * (1 - scale) .. 0`；直接改
  /// TransformationController 会绕过它自带的边界钳制，必须自己收口。
  Matrix4 _clampedMatrix(Matrix4 matrix, double scale) {
    final size = context.size;
    if (size == null || size.isEmpty) return matrix;
    final t = matrix.getTranslation();
    final minX = size.width * (1.0 - scale);
    final minY = size.height * (1.0 - scale);
    final tx = t.x.clamp(math.min(0.0, minX), math.max(0.0, minX)).toDouble();
    final ty = t.y.clamp(math.min(0.0, minY), math.max(0.0, minY)).toDouble();
    if ((tx - t.x).abs() < 0.01 && (ty - t.y).abs() < 0.01) return matrix;
    return Matrix4.identity()
      ..scaleByDouble(scale, scale, 1.0, 1.0)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
  }

  @override
  Widget build(BuildContext context) {
    final scale = _controller.value.getMaxScaleOnAxis();
    _builtDecodeBucket = _decodeBucket(scale);
    _builtPanEnabled = _isEffectivelyZoomed;
    final image = widget.builder?.call(context, scale) ?? widget.child!;
    // 始终保留容器和图片 Element：临时插入 IV 会卸载 Image，
    // gaplessPlayback 因而失效，升级解码期间会露出阅读器黑底。
    final child = IgnorePointer(
      // 1x 和移动端连续模式跳过 IV 手势，单指纵向留给列表。
      // 外层 Listener 接收捏合/横向平移/修饰键滚轮，图片保持挂载。
      ignoring: !_builtPanEnabled || (!_isDesktop && widget.scrollVertically),
      child: InteractiveViewer(
        transformationController: _controller,
        maxScale: _maxScale,
        minScale: 1,
        scaleEnabled: false,
        panEnabled:
            _builtPanEnabled && (_isDesktop || !widget.scrollVertically),
        child: RepaintBoundary(child: image),
      ),
    );

    return MouseRegion(
      onEnter: _isDesktop
          ? (_) {
              _mouseInside = true;
              _syncZoomFreeze();
            }
          : null,
      onExit: _isDesktop
          ? (_) {
              _mouseInside = false;
              _syncZoomFreeze();
            }
          : null,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: _isDesktop ? _handlePointerSignal : null,
        onPointerDown: _isDesktop ? null : _onPointerDown,
        onPointerMove: _isDesktop ? null : _onPointerMove,
        onPointerUp: _isDesktop ? null : _onPointerEnd,
        onPointerCancel: _isDesktop ? null : _onPointerEnd,
        child: child,
      ),
    );
  }
}

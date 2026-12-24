import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../../shared/shortcuts/app_shortcuts.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/secondary_touch_gesture.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../providers/library_settings.dart';
import 'comic_grid_layout.dart';
import 'shelf_touch_drag.dart';

/// Stable item identities are separate from the cards that paint them.
class ShelfSection {
  ShelfSection({
    required this.scope,
    required List<int> ids,
    Map<int, int>? positions,
    this.id,
    this.name,
    this.onOpen,
  }) : _slots = _ShelfSlots(ids, positions);

  final String scope;
  final int? id;
  final String? name;
  final VoidCallback? onOpen;
  final _ShelfSlots _slots;
  bool get flat => name == null;
}

class _ShelfSlots {
  _ShelfSlots(this.ids, [this._positions]);
  final Map<int, int>? _positions;
  final List<int> ids;
  late final indexById =
      _positions ?? {for (var i = 0; i < ids.length; i++) ids[i]: i};
}

typedef ShelfDropCallback =
    Future<void> Function(
      int id,
      ShelfSection from,
      ShelfSection to,
      List<int> ids,
    );

/// A single lazy viewport owns hit testing, FLIP motion, previews and edge scroll.
/// The caller supplies ordered IDs and only persists a completed drop.
class ReorderableShelf extends StatefulWidget {
  const ReorderableShelf({
    super.key,
    required this.sections,
    required this.view,
    required this.itemBuilder,
    required this.onDrop,
    this.header,
    this.footerSliver,
    this.horizontalPadding = 0,
    this.bottomPadding = 0,
    this.gridMetricsBuilder,
    this.canDrag,
    this.dragContext,
    this.itemWrapper,
    this.touchDrag = true,
    this.thumbnailScale = 1,
    this.fitWidth = false,
  });

  ReorderableShelf.flat({
    super.key,
    required String scope,
    required List<int> ids,
    required this.view,
    required this.itemBuilder,
    required Future<void> Function(List<int> ids) onReorder,
    this.header,
    this.footerSliver,
    this.horizontalPadding = 0,
    this.bottomPadding = 0,
    this.gridMetricsBuilder,
    this.canDrag,
    this.dragContext,
    this.itemWrapper,
    this.touchDrag = true,
    this.thumbnailScale = 1,
    this.fitWidth = false,
  }) : sections = [ShelfSection(scope: scope, ids: ids)],
       onDrop = ((_, _, _, order) => onReorder(order));

  final List<ShelfSection> sections;
  final LibraryViewMode view;
  final Widget Function(int id, int index) itemBuilder;
  final ShelfDropCallback onDrop;
  final Widget? header, footerSliver;
  final double horizontalPadding, bottomPadding;
  final double thumbnailScale;
  final bool fitWidth;
  final ComicGridMetrics Function(BuildContext, double)? gridMetricsBuilder;
  final bool Function(int id)? canDrag;
  final bool touchDrag;
  final Object? dragContext;
  final Widget Function(int id, Widget draggable)? itemWrapper;

  @override
  State<ReorderableShelf> createState() => _ReorderableShelfState();
}

class _ShelfDrag {
  const _ShelfDrag(this.id, this.group, this.owner);
  final int id;
  final ShelfSection group;
  final _ReorderableShelfState owner;
}

class _ReorderableShelfState extends State<ReorderableShelf>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _viewport = GlobalKey();
  late final Ticker _scrollTicker;
  Duration? _lastTick;
  double _scrollVelocity = 0;
  _ShelfDrag? _drag;
  int? _pressedPointer;
  final _activeTouches = <int>{};
  int? _onlyTouch;
  final _feedbackOpacity = ValueNotifier(0.0);
  _ShelfSlots? _preview;
  bool _saving = false;
  String? _hoveredScope;
  (String, int)? _previewSlot;

  @override
  void initState() {
    super.initState();
    _scrollTicker = createTicker(_scrollOnTick);
  }

  @override
  void didUpdateWidget(covariant ReorderableShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    final drag = _drag;
    if (drag == null) return;
    final source = widget.sections
        .where((s) => s.scope == drag.group.scope)
        .firstOrNull;
    if (widget.view != oldWidget.view ||
        widget.thumbnailScale != oldWidget.thumbnailScale ||
        widget.fitWidth != oldWidget.fitWidth ||
        widget.dragContext != oldWidget.dragContext ||
        oldWidget.touchDrag != widget.touchDrag ||
        source == null ||
        !listEquals(source._slots.ids, drag.group._slots.ids) ||
        !(widget.canDrag?.call(drag.id) ?? true)) {
      _cancelDrag();
    }
  }

  bool _onKey(KeyEvent event) {
    if (_drag == null ||
        _saving ||
        event is! KeyDownEvent ||
        !AppShortcutScope.of(context).matchesKey(
          AppShortcut.cancelShelfDrag,
          event,
          Theme.of(context).platform,
        )) {
      return false;
    }
    setState(_cancelDrag);
    return true;
  }

  void _cancelDrag() {
    final pointer = _pressedPointer;
    _finishDrag();
    if (pointer != null) GestureBinding.instance.cancelPointer(pointer);
  }

  @override
  void dispose() {
    if (_drag != null) _cancelDrag();
    _feedbackOpacity.dispose();
    _scrollTicker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollOnTick(Duration elapsed) {
    final previous = _lastTick;
    _lastTick = elapsed;
    if (previous == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    final offset =
        (position.pixels +
                _scrollVelocity * (elapsed - previous).inMicroseconds / 1000000)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (offset != position.pixels) _scroll.jumpTo(offset);
  }

  void _updateScroll(DragUpdateDetails details) {
    if (_drag == null || _saving) return;
    final box = _viewport.currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    final y = box.globalToLocal(details.globalPosition).dy;
    const edge = 64.0;
    _scrollVelocity = y < edge
        ? -700 * ((edge - y) / edge).clamp(0, 1)
        : y > box.size.height - edge
        ? 700 * ((y - box.size.height + edge) / edge).clamp(0, 1)
        : 0;
    if (_scrollVelocity == 0) {
      _scrollTicker.stop();
      _lastTick = null;
    } else if (!_scrollTicker.isActive) {
      _lastTick = null;
      _scrollTicker.start();
    }
  }

  void _finishDrag() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _feedbackOpacity.value = 0;
    _pressedPointer = null;
    _scrollTicker.stop();
    _lastTick = null;
    _drag = null;
    _hoveredScope = null;
    _previewSlot = null;
    _preview = null;
  }

  void _touchDown(PointerDownEvent event) {
    if (!secondaryTouchDeviceKinds.contains(event.kind)) return;
    _onlyTouch = _activeTouches.isEmpty ? event.pointer : null;
    _activeTouches.add(event.pointer);
    if (_activeTouches.length > 1 && _drag != null && !_saving) {
      // The thumbnail pinch still needs both pointers that the drag used.
      setState(_finishDrag);
    }
  }

  void _touchEnded(PointerEvent event) {
    _activeTouches.remove(event.pointer);
    if (_onlyTouch == event.pointer) _onlyTouch = null;
  }

  bool _isOnlyTouch(int pointer) => _onlyTouch == pointer;

  _ShelfSlots _ordered(ShelfSection group) => _drag?.group.scope == group.scope
      ? (_preview ?? group._slots)
      : group._slots;

  bool _canAccept(DragTargetDetails<_ShelfDrag> details) =>
      !_saving && identical(details.data.owner, this) && _drag == details.data;
  void _previewSwap(
    _ShelfDrag drag,
    ShelfSection group,
    int targetId,
    int slot,
  ) {
    if (_saving || _drag != drag || drag.group.scope != group.scope) return;
    if (_previewSlot == (group.scope, slot)) return;
    _previewSlot = (group.scope, slot);
    final current = _ordered(group);
    final from = current.indexById[drag.id];
    final to = current.indexById[targetId];
    if (from == null || to == null || from == to) return;
    setState(() {
      // Only the drag owns this copy. Keep the section order intact for cancel.
      final preview = _preview ??= _ShelfSlots(List.of(current.ids));
      preview.ids[from] = targetId;
      preview.ids[to] = drag.id;
      preview.indexById[targetId] = from;
      preview.indexById[drag.id] = to;
    });
  }

  Future<void> _accept(
    _ShelfDrag drag,
    ShelfSection group, {
    int? beforeId,
  }) async {
    if (_saving || _drag != drag) return;
    final order = List.of(_ordered(group).ids);
    final movingGroup = drag.group.scope != group.scope;
    if (movingGroup) {
      order.remove(drag.id);
      final index = beforeId == null ? -1 : order.indexOf(beforeId);
      order.insert(index < 0 ? order.length : index, drag.id);
    }

    if (!movingGroup && _preview == null) return;
    setState(() => _saving = true);
    try {
      await widget.onDrop(drag.id, drag.group, group, order);
    } catch (error) {
      if (mounted) AppToast.error(context, '整理失败：$error');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _finishDrag();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    double? previousWidth;
    Widget? viewport;
    return LayoutBuilder(
      builder: (_, constraints) {
        // A bottom bar changes the available height without changing any
        // card geometry. Let the existing viewport lay out the new region.
        if (previousWidth == constraints.maxWidth) return viewport!;
        previousWidth = constraints.maxWidth;
        final contentWidth =
            (constraints.maxWidth - widget.horizontalPadding * 2).clamp(
              0.0,
              double.infinity,
            );
        final metrics =
            widget.gridMetricsBuilder?.call(context, contentWidth) ??
            ComicGridMetrics.forWidth(
              context,
              contentWidth,
              widget.view,
              thumbnailScale: widget.thumbnailScale,
              fitWidth: widget.fitWidth,
            );
        final delegate = metrics.delegate;
        final columns = delegate.crossAxisCount;
        final width = metrics.tileWidth;
        final height = delegate.mainAxisExtent!;
        final gap = delegate.crossAxisSpacing;
        final rowGap = delegate.mainAxisSpacing;
        final grid = (
          contentWidth: contentWidth,
          columns: columns,
          tileSize: Size(width, height),
          spacing: Size(gap, rowGap),
        );
        var top = 0.0;
        final slivers = <Widget>[
          if (widget.header case final header?)
            SliverToBoxAdapter(child: header),
        ];
        for (final group in widget.sections) {
          final ordered = _ordered(group);
          final items = ordered.ids;
          final groupTop = top;
          if (!group.flat) top += 44;
          final contentTop = top;
          final rows = (items.length / columns).ceil();
          // Vacant cells in the last row accept a cross-group drop at the end.
          final fillLastRow =
              !group.flat && _drag != null && _drag!.group.scope != group.scope;
          final section = SliverMainAxisGroup(
            key: group.flat ? ValueKey(group.scope) : null,
            slivers: [
              if (!group.flat)
                SliverToBoxAdapter(child: _groupTarget(group, items.length)),
              if (items.isEmpty && !group.flat)
                SliverToBoxAdapter(child: _groupTarget(group, 0, empty: true))
              else
                SliverPadding(
                  padding: EdgeInsetsDirectional.only(
                    end: metrics.endPaddingFor(contentWidth),
                  ),
                  sliver: SliverGrid(
                    gridDelegate: delegate,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        if (index >= items.length) {
                          return _groupTarget(
                            group,
                            items.length,
                            vacant: true,
                          );
                        }
                        final item = items[index];
                        final x = index % columns * (width + gap);
                        final visualX =
                            Directionality.of(context) == TextDirection.rtl
                            ? contentWidth - width - x
                            : x;
                        return _ShelfMotion(
                          key: ValueKey(item),
                          grid: grid,
                          dragging:
                              _drag?.id == item &&
                              _drag?.group.scope == group.scope,
                          position: Offset(
                            visualX,
                            contentTop + index ~/ columns * (height + rowGap),
                          ),
                          duration: reducedMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 240),
                          child: _wrappedTarget(
                            group,
                            item,
                            Size(width, height),
                            index,
                          ),
                        );
                      },
                      childCount: fillLastRow ? rows * columns : items.length,
                      findChildIndexCallback: (key) => key is ValueKey<int>
                          ? ordered.indexById[key.value]
                          : null,
                    ),
                  ),
                ),
            ],
          );
          if (group.flat) {
            slivers.add(section);
          } else {
            final colors = Theme.of(context).colorScheme;
            final active = _hoveredScope == group.scope;
            slivers.add(
              DecoratedSliver(
                key: ValueKey(group.scope),
                position: DecorationPosition.foreground,
                decoration: active
                    ? BoxDecoration(
                        color: colors.primary.withValues(alpha: .055),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: colors.primary),
                      )
                    : const BoxDecoration(),
                sliver: section,
              ),
            );
            slivers.add(
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 10),
                  child: Divider(height: 1, color: colors.outlineVariant),
                ),
              ),
            );
          }
          top =
              groupTop +
              (group.flat ? 0 : 44) +
              (rows == 0 ? 52 : rows * (height + rowGap) - rowGap) +
              29;
        }
        if (widget.footerSliver case final footer?) slivers.add(footer);
        if (widget.bottomPadding > 0) {
          slivers.add(
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
          );
        }
        return viewport = Stack(
          children: [
            Positioned.fill(
              child: ShelfTouchRegion(
                isOnlyTouch: _isOnlyTouch,
                child: Listener(
                  onPointerDown: _touchDown,
                  onPointerUp: _touchEnded,
                  onPointerCancel: _touchEnded,
                  child: CustomScrollView(
                    scrollCacheExtent: thumbnailGalleryCacheExtent,
                    key: _viewport,
                    controller: _scroll,
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          horizontal: widget.horizontalPadding,
                        ),
                        sliver: SliverMainAxisGroup(slivers: slivers),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_drag case final drag?)
              Positioned(
                top: 0,
                left: 0,
                child: Builder(
                  builder: (context) {
                    if (ModalRoute.isCurrentOf(context) == false) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && identical(_drag, drag)) {
                          setState(_cancelDrag);
                        }
                      });
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            if (_saving)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(minHeight: 2),
              ),
          ],
        );
      },
    );
  }

  void _hoverGroup(ShelfSection group) {
    if (!group.flat && _hoveredScope != group.scope) {
      setState(() => _hoveredScope = group.scope);
    }
  }

  void _leaveGroup(ShelfSection group) {
    if (mounted && _hoveredScope == group.scope) {
      setState(() => _hoveredScope = null);
    }
  }

  Widget _groupTarget(
    ShelfSection group,
    int count, {
    bool empty = false,
    bool vacant = false,
  }) {
    return DragTarget<_ShelfDrag>(
      onWillAcceptWithDetails: _canAccept,
      onMove: (_) => _hoverGroup(group),
      onLeave: (_) => _leaveGroup(group),
      onAcceptWithDetails: (details) => _accept(details.data, group),
      builder: (context, candidates, rejected) {
        if (vacant) return const SizedBox.expand();
        final colors = Theme.of(context).colorScheme;
        final active = _hoveredScope == group.scope;
        return Container(
          key: ValueKey(
            empty ? 'shelf-empty-${group.scope}' : 'shelf-group-${group.scope}',
          ),
          height: empty ? 52 : 44,
          padding: EdgeInsetsDirectional.only(start: empty ? 8 : 0, end: 8),
          alignment: Alignment.centerLeft,
          child: empty
              ? Text(
                  active ? '松开移入「${group.name}」' : '拖动漫画到这里',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                )
              : Row(
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 9,
                        children: [
                          Flexible(
                            child: Text(
                              group.name!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            active ? '松开移入' : '$count 本',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!active && group.onOpen != null) ...[
                      const SizedBox(width: 8),
                      UiButton.ghost(
                        size: UiControlSize.compact,
                        trailing: const Icon(AppIcons.chevronRight, size: 13),
                        foregroundColor: colors.onSurfaceVariant,
                        onPressed: group.onOpen,
                        child: const Text(
                          '查看全部',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ],
                ),
        );
      },
    );
  }

  Widget _wrappedTarget(ShelfSection group, int id, Size size, int slot) {
    final draggable = _bookTarget(group, id, size, slot);
    return widget.itemWrapper?.call(id, draggable) ?? draggable;
  }

  Widget _bookTarget(ShelfSection group, int id, Size size, int slot) {
    final card = widget.itemBuilder(id, slot);
    if (!(widget.canDrag?.call(id) ?? true)) return card;
    final payload = _ShelfDrag(id, group, this);
    return DragTarget<_ShelfDrag>(
      onWillAcceptWithDetails: _canAccept,
      onMove: (details) {
        if (details.data.group.scope != group.scope) {
          _hoverGroup(group);
        } else {
          _previewSwap(details.data, group, id, slot);
        }
      },
      onLeave: (_) => _leaveGroup(group),
      onAcceptWithDetails: (details) =>
          _accept(details.data, group, beforeId: id),
      builder: (context, candidates, rejected) {
        return _ShelfDraggable(
          touchDrag: widget.touchDrag,
          key: ValueKey('shelf-book-${group.scope}-$id'),
          payload: payload,
          enabled:
              !_saving &&
              (_drag == null ||
                  (_drag!.id == id && _drag!.group.scope == group.scope)),
          size: size,
          onStarted: () => setState(() {
            HardwareKeyboard.instance.addHandler(_onKey);
            _drag = payload;
            _feedbackOpacity.value = 1;
            _preview = null;
            _previewSlot = null;
          }),
          onUpdate: _updateScroll,
          onEnded: () {
            // 接收回调先捕获预览，保存时保留到数据更新完成。
            if (!mounted ||
                _drag?.id != id ||
                _drag?.group.scope != group.scope) {
              return;
            }
            _scrollTicker.stop();
            _lastTick = null;
            if (!_saving) setState(_finishDrag);
          },
          child: card,
        );
      },
    );
  }
}

/// 按指针区分输入；平板外接鼠标同样直接拖，触控滚动不抢手势。
class _ShelfDraggable extends StatelessWidget {
  const _ShelfDraggable({
    super.key,
    required this.payload,
    required this.touchDrag,
    required this.size,
    required this.enabled,
    required this.onStarted,
    required this.onUpdate,
    required this.onEnded,
    required this.child,
  });
  final bool touchDrag;
  final _ShelfDrag payload;
  final Size size;
  final bool enabled;
  final VoidCallback onStarted;
  final ValueChanged<DragUpdateDetails> onUpdate;
  final VoidCallback onEnded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final feedback = FadeTransition(
      opacity: Animation<double>.fromValueListenable(
        payload.owner._feedbackOpacity,
      ),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(6),
        child: SizedBox.fromSize(
          size: size,
          child: Opacity(opacity: 0.94, child: child),
        ),
      ),
    );
    final placeholder = Opacity(
      opacity: 0.2,
      child: IgnorePointer(child: child),
    );
    Widget draggable({required bool touch, required Widget content}) =>
        _DeviceShelfDraggable(
          touch: touch,
          data: payload,
          maxSimultaneousDrags: enabled ? 1 : 0,
          onDragStarted: onStarted,
          onDragUpdate: onUpdate,
          onDragEnd: (_) => onEnded(),
          feedback: feedback,
          childWhenDragging: placeholder,
          child: content,
        );
    return Listener(
      onPointerDown: (event) {
        if (enabled &&
            payload.owner._drag == null &&
            event.buttons == kPrimaryButton) {
          payload.owner._pressedPointer = event.pointer;
        }
      },
      child: draggable(
        touch: false,
        content: touchDrag ? draggable(touch: true, content: child) : child,
      ),
    );
  }
}

// 两种识别器同时在场，第一次按下就按设备处理，不依赖先 hover/rebuild。
class _DeviceShelfDraggable extends Draggable<_ShelfDrag> {
  const _DeviceShelfDraggable({
    required this.touch,
    required super.child,
    required super.feedback,
    super.data,
    super.maxSimultaneousDrags,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    super.childWhenDragging,
  });
  final bool touch;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) {
    if (touch) {
      return ShelfTouchDragGestureRecognizer(
        onDragStart: (position) =>
            data?.owner._onlyTouch != null ? onStart(position) : null,
      );
    }
    return ShelfMouseDragGestureRecognizer()..onStart = onStart;
  }
}

/// FLIP：布局立即到新位置，绘制从旧位置平移到新位置；命中使用新槽位。
class _ShelfMotion extends StatefulWidget {
  const _ShelfMotion({
    super.key,
    required this.grid,
    required this.position,
    required this.duration,
    required this.child,
    required this.dragging,
  });
  final ({double contentWidth, int columns, Size tileSize, Size spacing}) grid;
  final bool dragging;
  final Offset position;
  final Duration duration;
  final Widget child;
  @override
  State<_ShelfMotion> createState() => _ShelfMotionState();
}

class _ShelfMotionState extends State<_ShelfMotion>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.dragging;
  late final AnimationController _controller;
  Offset _from = Offset.zero;

  Offset get _offset => Offset.lerp(
    _from,
    Offset.zero,
    Curves.easeOutCubic.transform(_controller.value),
  )!;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant _ShelfMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dragging != widget.dragging) updateKeepAlive();
    _controller.duration = widget.duration;
    if (oldWidget.grid != widget.grid || widget.duration == Duration.zero) {
      // Viewport changes already place each tile in its correct grid slot.
      if (_controller.isAnimating) _controller.value = 1;
    } else if (oldWidget.position != widget.position) {
      _from = _offset + oldWidget.position - widget.position;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: _offset,
        transformHitTests: false,
        child: child,
      ),
    );
  }
}

import 'dart:ui' show FontFeature, FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/settings/presentation/providers/performance_settings_provider.dart';
import '../../shared/widgets/app_page_layout.dart'
    show appCompactNavigationWidth;
import '../diagnostics/frame_rate_tracker.dart';

/// Above the app Navigator, so routes, dialogs and immersive reading share it.
class AppPerformanceOverlay extends ConsumerWidget {
  const AppPerformanceOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(frameRateOverlayEnabledProvider);
    // Keep the content at the same element position when toggling diagnostics.
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (enabled) const Positioned.fill(child: _DraggableFrameRateOverlay()),
      ],
    );
  }
}

class _DraggableFrameRateOverlay extends StatefulWidget {
  const _DraggableFrameRateOverlay();

  @override
  State<_DraggableFrameRateOverlay> createState() =>
      _DraggableFrameRateOverlayState();
}

class _DraggableFrameRateOverlayState
    extends State<_DraggableFrameRateOverlay> {
  final _panelKey = GlobalKey();
  FractionalOffset? _dragPosition;
  FractionalOffset get _position =>
      _dragPosition ??
      (MediaQuery.sizeOf(context).width > appCompactNavigationWidth
          ? FractionalOffset.centerRight
          : FractionalOffset.topRight);
  bool _dragging = false;

  void _move(DragUpdateDetails details, Size availableSize) {
    final panel = _panelKey.currentContext?.findRenderObject() as RenderBox?;
    if (panel == null || !panel.hasSize) return;
    final travelWidth = availableSize.width - panel.size.width;
    final travelHeight = availableSize.height - panel.size.height;
    // Store a fraction of the usable travel, so resizing/rotation and text
    // scaling keep the whole panel within the safe area without a second frame.
    setState(() {
      _dragPosition = FractionalOffset(
        travelWidth > 0
            ? (_position.dx + details.delta.dx / travelWidth).clamp(0.0, 1.0)
            : _position.dx,
        travelHeight > 0
            ? (_position.dy + details.delta.dy / travelHeight).clamp(0.0, 1.0)
            : _position.dy,
      );
    });
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SafeArea(
      minimum: const EdgeInsets.all(8),
      child: LayoutBuilder(
        builder: (context, constraints) => Align(
          alignment: _position,
          child: MouseRegion(
            cursor: _dragging
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: GestureDetector(
              key: const ValueKey('frame-rate-overlay-drag-target'),
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => setState(() => _dragging = true),
              onPanUpdate: (details) => _move(details, constraints.biggest),
              onPanEnd: (_) => setState(() => _dragging = false),
              onPanCancel: () => setState(() => _dragging = false),
              child: FittedBox(
                key: _panelKey,
                fit: BoxFit.scaleDown,
                child: const RepaintBoundary(child: _FrameRatePanel()),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _FrameRatePanel extends StatefulWidget {
  const _FrameRatePanel();

  @override
  State<_FrameRatePanel> createState() => _FrameRatePanelState();
}

class _FrameRatePanelState extends State<_FrameRatePanel>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  FrameRateTracker? _tracker;
  bool _sampling = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateSampling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted && _updateSampling()) setState(() {});
  }

  @override
  void didChangeMetrics() {
    // Window resizing only changes the panel's placement. A display refresh
    // rate change still needs a new tracker even when the FlutterView is stable.
    if (mounted && _updateSampling()) setState(() {});
  }

  bool _updateSampling() {
    final state = WidgetsBinding.instance.lifecycleState;
    final active =
        (state == null || state == AppLifecycleState.resumed) &&
        TickerMode.valuesOf(context).enabled;
    if (!active) {
      final changed = _sampling;
      _stop();
      return changed;
    }
    final reportedRate = View.of(context).display.refreshRate;
    final rate = reportedRate.isFinite && reportedRate > 0
        ? reportedRate
        : 60.0;
    if (_sampling && _tracker?.refreshRate == rate) return false;
    _stop();
    _tracker = FrameRateTracker(refreshRate: rate);
    _sampling = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    // Continuous vsync sampling is intentional while this diagnostic is on.
    // It avoids interpreting a static, on-demand Flutter page as 0 FPS.
    _ticker.start();
    return true;
  }

  void _onTick(Duration _) {
    if (_tracker!.recordVsync(
      SchedulerBinding.instance.currentSystemFrameTimeStamp,
    )) {
      setState(() {});
    }
  }

  void _onTimings(List<FrameTiming> timings) {
    if (_sampling) _tracker!.recordTimings(timings);
  }

  void _stop() {
    if (!_sampling) return;
    _sampling = false;
    _ticker.stop();
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    _stop();
    _ticker.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracker = _tracker;
    final fps = tracker?.fps;
    final rate = tracker?.refreshRate ?? 60;
    final budget = 1000 / rate;
    final slow =
        (tracker?.buildMilliseconds ?? 0) > budget ||
        (tracker?.rasterMilliseconds ?? 0) > budget ||
        (tracker?.maximumFrameIntervalMilliseconds ?? 0) > budget * 1.5;
    final delayed = (tracker?.totalMilliseconds ?? 0) > budget;
    final color = fps == null
        ? Colors.white
        : slow || fps < rate * 0.8
        ? const Color(0xffff7a82)
        : delayed || fps < rate * 0.95
        ? const Color(0xffffd17a)
        : const Color(0xff8ce6ae);
    String milliseconds(double? value) => value?.toStringAsFixed(1) ?? '—';

    return Container(
      key: const ValueKey('frame-rate-overlay'),
      constraints: const BoxConstraints(maxWidth: 224),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xe61a1c23),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.labelSmall!.copyWith(
          color: const Color(0xffd1d4dc),
          fontSize: 11,
          height: 1.4,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '调度 FPS ${fps?.toStringAsFixed(0) ?? '—'} / ${rate.toStringAsFixed(0)} Hz',
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
            Text(
              '最低 ${tracker?.minimumFps?.toStringAsFixed(0) ?? '—'} · 慢帧 ${tracker?.slowFrames ?? 0}',
            ),
            Text(
              'UI ${milliseconds(tracker?.buildMilliseconds)} / 光栅 ${milliseconds(tracker?.rasterMilliseconds)} ms',
            ),
            Text(
              '最长间隔 ${milliseconds(tracker?.maximumFrameIntervalMilliseconds)} ms',
            ),
            Text(
              '帧延迟 ${milliseconds(tracker?.totalMilliseconds)} ms · 超时 ${tracker?.highLatencyFrames ?? 0}',
            ),
            Text(
              !_sampling
                  ? '已暂停'
                  : kDebugMode
                  ? 'Debug · 非屏幕呈现帧率'
                  : '峰值耗时 · 非屏幕呈现帧率',
              style: const TextStyle(color: Color(0xffa1a6b4), fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:math' as math;
import 'dart:ui';

/// Small, bounded diagnostics for Flutter's frame scheduling and engine work.
/// Scheduling FPS is not the display compositor's actual presentation rate.
class FrameRateTracker {
  FrameRateTracker({required double refreshRate})
    : refreshRate = refreshRate.isFinite && refreshRate > 0 ? refreshRate : 60;

  final double refreshRate;
  static const sampleInterval = Duration(milliseconds: 500);

  double? fps;
  double? minimumFps;
  double? buildMilliseconds;
  double? rasterMilliseconds;
  double? maximumFrameIntervalMilliseconds;
  double? totalMilliseconds;
  int slowFrames = 0;
  int highLatencyFrames = 0;
  int? _firstVsync;
  int? _windowStart;
  int? _lastVsync;
  int? _lastTimingVsync;
  int _intervals = 0;
  int _maximumInterval = 0;

  /// Uses the unadjusted engine timestamp, shared with FrameTiming.vsyncStart.
  /// Returns true only when the small overlay needs a new display sample.
  bool recordVsync(Duration timestamp) {
    final now = timestamp.inMicroseconds;
    if (_lastVsync != null && now <= _lastVsync!) return false;
    if (_lastVsync != null) {
      _maximumInterval = math.max(_maximumInterval, now - _lastVsync!);
    }
    _lastVsync = now;
    _firstVsync ??= now;
    if (_windowStart == null) {
      _windowStart = now;
      return false;
    }
    _intervals++;
    final elapsed = now - _windowStart!;
    if (elapsed < sampleInterval.inMicroseconds) return false;
    fps = math.min(refreshRate, _intervals * 1000000 / elapsed);
    minimumFps = math.min(minimumFps ?? fps!, fps!);
    maximumFrameIntervalMilliseconds = _maximumInterval / 1000;
    _maximumInterval = 0;
    _windowStart = now;
    _intervals = 0;
    return true;
  }

  /// Release builds deliver batches about once a second. Measure each frame,
  /// never callback arrival intervals, and exclude frames from before resume.
  void recordTimings(List<FrameTiming> timings) {
    if (_firstVsync == null) return;
    int? maximumBuild;
    int? maximumRaster;
    int? maximumTotal;
    final budgetMicroseconds = 1000000 / refreshRate;
    for (final frame in timings) {
      final vsync = frame.timestampInMicroseconds(FramePhase.vsyncStart);
      if (vsync < _firstVsync! ||
          (_lastTimingVsync != null && vsync <= _lastTimingVsync!)) {
        continue;
      }
      _lastTimingVsync = vsync;
      final build = frame.buildDuration.inMicroseconds;
      final raster = frame.rasterDuration.inMicroseconds;
      maximumBuild = math.max(maximumBuild ?? 0, build);
      maximumRaster = math.max(maximumRaster ?? 0, raster);
      final total = frame.totalSpan.inMicroseconds;
      maximumTotal = math.max(maximumTotal ?? 0, total);
      // UI and raster stages are pipelined; adding them mislabels smooth frames.
      if (build > budgetMicroseconds || raster > budgetMicroseconds) {
        slowFrames++;
      }
      // Pipeline queuing can delay a frame even when both stages fit the budget.
      // This ends at raster completion, not physical display presentation.
      if (total > budgetMicroseconds) highLatencyFrames++;
    }
    if (maximumBuild != null) buildMilliseconds = maximumBuild / 1000;
    if (maximumRaster != null) rasterMilliseconds = maximumRaster / 1000;
    if (maximumTotal != null) totalMilliseconds = maximumTotal / 1000;
  }
}

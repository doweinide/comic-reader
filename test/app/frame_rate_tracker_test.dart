import 'dart:ui';

import 'package:flutter_starter/app/diagnostics/frame_rate_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

FrameTiming timing(
  int vsync, {
  int build = 1000,
  int raster = 1000,
  int wait = 0,
}) => FrameTiming(
  vsyncStart: vsync,
  buildStart: vsync + wait,
  buildFinish: vsync + wait + build,
  rasterStart: vsync + wait + build,
  rasterFinish: vsync + wait + build + raster,
  rasterFinishWallTime: vsync + wait + build + raster,
);

void main() {
  for (final hz in [60, 90, 120]) {
    test('$hz Hz 使用真实帧间隔，长停顿进入最低帧率', () {
      final tracker = FrameRateTracker(refreshRate: hz.toDouble());
      tracker.recordVsync(Duration.zero);
      for (var i = 1; i <= hz; i++) {
        tracker.recordVsync(Duration(microseconds: (i * 1000000 / hz).round()));
      }
      expect(tracker.fps, closeTo(hz, 0.01));
      expect(tracker.recordVsync(const Duration(seconds: 2)), isTrue);
      expect(tracker.fps, closeTo(1, 0.01));
      expect(tracker.minimumFps, closeTo(1, 0.01));
      expect(tracker.maximumFrameIntervalMilliseconds, 1000);
    });
  }

  test('慢帧按屏幕预算和独立流水线阶段判断，批次取峰值', () {
    final sixty = FrameRateTracker(refreshRate: 60)..recordVsync(Duration.zero);
    final oneTwenty = FrameRateTracker(refreshRate: 120)
      ..recordVsync(Duration.zero);
    final frames = [
      timing(0, build: 10000, raster: 10000),
      timing(20000, build: 18000, raster: 19000),
    ];
    sixty.recordTimings(frames);
    oneTwenty.recordTimings(frames);
    expect(sixty.slowFrames, 1);
    expect(oneTwenty.slowFrames, 2);
    expect(sixty.buildMilliseconds, 18);
    expect(sixty.rasterMilliseconds, 19);
    sixty.recordTimings([timing(40000, build: 3000, raster: 4000)]);
    expect(sixty.slowFrames, 1);
    expect(sixty.buildMilliseconds, 3);
    expect(sixty.rasterMilliseconds, 4);
  });

  test('恢复前旧批次和重复时序不污染本次采样，无回调不清零', () {
    final tracker = FrameRateTracker(refreshRate: 60);
    tracker.recordTimings([timing(0, build: 99000)]);
    tracker.recordVsync(const Duration(seconds: 2));
    tracker.recordTimings([
      timing(1000000, build: 99000),
      timing(2000000, build: 20000),
    ]);
    tracker.recordTimings([timing(2000000, build: 20000)]);
    tracker.recordTimings([]);
    expect(tracker.slowFrames, 1);
    expect(tracker.buildMilliseconds, 20);
  });

  test('采样不因重复/倒序时间戳虚增，刷新率未知回退 60 Hz', () {
    final tracker = FrameRateTracker(refreshRate: double.nan);
    expect(tracker.refreshRate, 60);
    tracker.recordVsync(const Duration(seconds: 1));
    expect(tracker.recordVsync(const Duration(seconds: 1)), isFalse);
    expect(tracker.recordVsync(Duration.zero), isFalse);
    expect(tracker.recordVsync(const Duration(milliseconds: 1500)), isTrue);
    expect(tracker.fps, 2);
  });

  test('调度满帧、UI 和光栅都未超预算时仍识别排队延迟', () {
    final tracker = FrameRateTracker(refreshRate: 60)
      ..recordVsync(Duration.zero);
    for (var i = 1; i <= 60; i++) {
      tracker.recordVsync(Duration(microseconds: (i * 1000000 / 60).round()));
    }
    tracker.recordTimings([timing(0, build: 2000, raster: 3000, wait: 25000)]);
    expect(tracker.fps, closeTo(60, 0.01));
    expect(tracker.slowFrames, 0);
    expect(tracker.totalMilliseconds, 30);
    expect(tracker.highLatencyFrames, 1);
    tracker.recordTimings([timing(0, wait: 25000)]);
    expect(tracker.highLatencyFrames, 1);
    tracker.recordTimings([timing(20000)]);
    expect(tracker.totalMilliseconds, 2);
    expect(tracker.highLatencyFrames, 1);
  });

  test('平均帧率不能掩盖单帧长间隔，下一采样窗口不沿用旧峰值', () {
    final tracker = FrameRateTracker(refreshRate: 60)
      ..recordVsync(Duration.zero);
    for (var i = 1; i <= 28; i++) {
      tracker.recordVsync(Duration(microseconds: (i * 1000000 / 60).round()));
    }
    tracker.recordVsync(const Duration(milliseconds: 500));
    expect(tracker.fps, 58);
    expect(tracker.maximumFrameIntervalMilliseconds, closeTo(33.333, 0.001));
    for (var i = 31; i <= 60; i++) {
      tracker.recordVsync(Duration(microseconds: (i * 1000000 / 60).round()));
    }
    expect(tracker.fps, 60);
    expect(tracker.maximumFrameIntervalMilliseconds, closeTo(16.667, 0.001));
  });
}

import 'dart:async';

import 'package:flutter/material.dart';

import 'reader_debug_log.dart';

/// 程序翻页动画曲线（左右点击 / 快捷键；单页 PageView 与连续滚动共用）
const Curve readerPageTurnCurve = Curves.easeOutCubic;

/// 阅读页内共享的「冻结列表滚动」状态。
///
/// 双指捏合进行中冻结列表，避免缩放锚点随内容漂移。
/// 移动端连续阅读在捏合结束后恢复纵向滚动，仅横向平移放大图；
/// 分页放大时仍冻结外层翻页，由 InteractiveViewer 平移画面。
/// 当前阅读器同一时刻只有一个实例，用全局 Notifier 跨 widget 共享。
final ValueNotifier<bool> readerListScrollFrozen = ValueNotifier<bool>(false);

/// 正有手指按在阅读页上（拖动会话进行中）。
///
/// 停稳后的预热/预解码若与下一段慢滑重叠，会占满 UI 线程导致断触；
/// 重活循环应检查并在手指落下后尽快退出。
final ValueNotifier<bool> readerDragActive = ValueNotifier<bool>(false);

/// 光标命中的桌面放大图优先接收鼠标平移；只停用列表鼠标拖动，保留滚轮。
final ValueNotifier<bool> readerMousePanActive = ValueNotifier<bool>(false);
int _readerMousePanTokens = 0;

void acquireReaderMousePan() => _updateReaderMousePanTokens(1);

void releaseReaderMousePan() => _updateReaderMousePanTokens(-1);

void _updateReaderMousePanTokens(int delta) {
  _readerMousePanTokens += delta;
  assert(_readerMousePanTokens >= 0);
  // 页面可能在 build/dispose 中变更倍率；延后通知祖先，避免构建中 setState。
  scheduleMicrotask(() {
    readerMousePanActive.value = _readerMousePanTokens > 0;
  });
}

int _readerListFreezeTokens = 0;

void acquireReaderListFreeze() {
  _readerListFreezeTokens++;
  readerListScrollFrozen.value = true;
}

void releaseReaderListFreeze() {
  if (_readerListFreezeTokens == 0) return;
  _readerListFreezeTokens--;
  if (_readerListFreezeTokens == 0) {
    readerListScrollFrozen.value = false;
  }
}

/// 捏合期间冻结列表滚动的 ScrollPhysics。
///
/// 进行中的拖动 / 惯性通过 [applyPhysicsToUserOffset] /
/// [createBallisticSimulation] 一并掐掉，避免第二指落下后列表还在滑。
class PinchAwareScrollPhysics extends ScrollPhysics {
  const PinchAwareScrollPhysics({super.parent});

  @override
  PinchAwareScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      PinchAwareScrollPhysics(parent: buildParent(ancestor));

  bool get _frozen => readerListScrollFrozen.value;

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) {
    if (_frozen) {
      readerDebugLog('列表滚动被冻结，忽略本次拖动');
      return false;
    }
    return super.shouldAcceptUserOffset(position);
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      _frozen ? 0.0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => _frozen ? null : super.createBallisticSimulation(position, velocity);
}

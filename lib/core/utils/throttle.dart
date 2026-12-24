import 'dart:async';

/// 节流工具
///
/// 在指定时长内只执行第一次调用，常用于按钮防重复点击、滚动事件。
///
/// ```dart
/// final throttle = Throttle(milliseconds: 1000);
/// throttle.run(() => submit());
/// ```
class Throttle {
  Throttle({this.milliseconds = 1000});

  final int milliseconds;
  Timer? _timer;
  bool _isRunning = false;

  /// 执行任务（冷却期内调用将被忽略）
  void run(void Function() action) {
    if (_isRunning) return;
    _isRunning = true;
    action();
    _timer = Timer(Duration(milliseconds: milliseconds), () {
      _isRunning = false;
    });
  }

  /// 重置冷却状态，允许立即再次执行
  void reset() {
    _timer?.cancel();
    _isRunning = false;
  }

  /// 是否在冷却中
  bool get isRunning => _isRunning;

  /// 释放资源
  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

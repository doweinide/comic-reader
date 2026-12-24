import 'dart:async';

/// 防抖工具
///
/// 在指定时长内多次调用只执行最后一次，常用于搜索输入。
///
/// ```dart
/// final debouncer = Debouncer(milliseconds: 500);
/// debouncer.run(() => search(keyword));
/// ```
class Debouncer {
  Debouncer({this.milliseconds = 500});

  final int milliseconds;
  Timer? _timer;

  /// 执行任务（取消之前的待执行任务）
  void run(void Function() action) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: milliseconds), action);
  }

  /// 立即取消待执行任务
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  /// 是否有任务待执行
  bool get isActive => _timer?.isActive ?? false;

  /// 释放资源
  void dispose() => cancel();
}

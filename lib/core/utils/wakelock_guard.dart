import 'package:wakelock_plus/wakelock_plus.dart';

import 'logger.dart';

/// 屏幕常亮引用计数（传输 / 校验 / 合并期间保持亮屏）
///
/// 多入口（runPending 队列 + 单任务 transfer）可重叠持有；
/// 仅最后一路 release 时真正关闭。测试 / 无插件通道静默降级。
class WakelockGuard {
  WakelockGuard._();

  static int _refs = 0;

  static Future<void> acquire() async {
    _refs++;
    if (_refs == 1) await _apply(true);
  }

  static Future<void> release() async {
    if (_refs <= 0) return;
    _refs--;
    if (_refs == 0) await _apply(false);
  }

  /// 测试重置（避免用例间串扰）
  static void reset() => _refs = 0;

  static Future<void> _apply(bool enable) async {
    try {
      await WakelockPlus.toggle(enable: enable);
    } catch (e) {
      AppLogger.d('Wakelock 不可用（$enable）：$e');
    }
  }
}

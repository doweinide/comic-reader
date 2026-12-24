import 'package:flutter/foundation.dart';

/// 阅读器调试日志（控制台，logcat / flutter logs 过滤 `[reader]`）。
///
/// 排查期打开；定位后把 [readerDebugLogEnabled] 改回 `kDebugMode`。
bool readerDebugLogEnabled = true;

/// 打一条阅读器调试日志
void readerDebugLog(String message) {
  if (!readerDebugLogEnabled) return;
  debugPrint('[reader] $message');
}

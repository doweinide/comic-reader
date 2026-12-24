import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:window_manager/window_manager.dart';

import '../core/constants/app_constants.dart';
import '../core/storage/local_storage.dart';
import '../core/utils/logger.dart';

/// 桌面窗口几何持久化（Phase 7：窗口大小保存 / 最大化状态）
///
/// - 启动时恢复上次窗口位置与尺寸
/// - 移动 / 缩放结束后防抖保存（500ms）
/// - 最小化状态不保存（避免记录异常 bounds）
///
/// 桌面端专用；Web / 移动端 / 测试环境为 no-op。
class WindowGeometry with WindowListener {
  WindowGeometry(this._storage);

  final LocalStorage _storage;
  Timer? _saveDebounce;
  bool _initialized = false;

  /// 桌面端且非测试环境才启用
  static bool get supported =>
      !kIsWeb &&
      (Platform.isMacOS || Platform.isWindows || Platform.isLinux) &&
      Platform.environment['FLUTTER_TEST'] != 'true';

  /// 恢复上次几何信息并开始跟踪变化
  Future<void> restoreAndTrack() async {
    if (!supported || _initialized) return;
    try {
      await windowManager.ensureInitialized();
      _initialized = true;
      windowManager.addListener(this);

      final raw = _storage.getString(StorageKeys.windowGeometry);
      final bounds = _parse(raw);
      if (bounds != null) {
        await windowManager.setBounds(bounds);
      }
      AppLogger.i('窗口几何恢复完成${bounds != null ? '：$raw' : '（首次启动）'}');
    } catch (e) {
      // 插件通道不可用（测试 / 异常环境）静默降级
      AppLogger.w('窗口几何初始化跳过', e);
    }
  }

  /// 解析 "left,top,width,height"
  Rect? _parse(String? raw) {
    if (raw == null) return null;
    final parts = raw.split(',').map(double.tryParse).toList();
    if (parts.length != 4 || parts.any((v) => v == null || !v.isFinite)) {
      return null;
    }
    final rect = Rect.fromLTWH(parts[0]!, parts[1]!, parts[2]!, parts[3]!);
    // 非法尺寸防御
    if (rect.width < 200 || rect.height < 200) return null;
    return rect;
  }

  Future<void> _save() async {
    try {
      if (await windowManager.isMinimized()) return;
      final bounds = await windowManager.getBounds();
      final raw =
          '${bounds.left},${bounds.top},${bounds.width},${bounds.height}';
      await _storage.setString(StorageKeys.windowGeometry, raw);
    } catch (_) {
      // 保存失败不影响使用
    }
  }

  @override
  void onWindowMove() => _scheduleSave();

  @override
  void onWindowResize() => _scheduleSave();

  @override
  void onWindowClose() {
    // 关闭时立即落盘（防抖可能还未触发）
    _saveDebounce?.cancel();
    unawaited(_save());
  }

  void _scheduleSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 500), _save);
  }

  /// 停止跟踪（App 退出时调用）
  void dispose() {
    _saveDebounce?.cancel();
    if (_initialized) {
      windowManager.removeListener(this);
    }
  }
}

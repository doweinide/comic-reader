import 'dart:io' show Platform, PathAccessException;

import 'package:flutter/services.dart';

/// macOS 沙盒授权持久化（Security-Scoped Bookmark）
///
/// macOS 沙盒下系统面板授予的目录访问权仅限当前进程；
/// 本服务通过原生通道（`comic_reader/scoped_bookmark`）：
/// - [saveBookmark]：添加根目录时（授权窗口内）持久化授权
/// - [startAccessing]：App 启动时恢复访问权
/// - [removeBookmark]：删除根目录时清理
///
/// 非 macOS 平台与测试环境（无原生 handler）静默降级为 no-op。
class SecurityScopedAccess {
  SecurityScopedAccess._();

  static const MethodChannel _channel = MethodChannel(
    'comic_reader/scoped_bookmark',
  );

  static bool get _supported => Platform.isMacOS;

  /// 生成并持久化 bookmark（须在授权有效期内调用，即选择目录后立即）
  static Future<bool> saveBookmark(String path) async {
    if (!_supported) return true;
    try {
      return await _channel.invokeMethod<bool>('saveBookmark', {
            'path': path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 恢复路径访问权（App 启动时对全部根目录调用）
  static Future<bool> startAccessing(String path) async {
    if (!_supported) return true;
    try {
      return await _channel.invokeMethod<bool>('startAccessing', {
            'path': path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 删除 bookmark（移除根目录时清理）
  static Future<void> removeBookmark(String path) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('removeBookmark', {'path': path});
    } catch (_) {
      // 忽略
    }
  }

  /// 判断异常是否为沙盒权限错误（用于 UI 提示重新授权）
  static bool isPermissionError(Object error) =>
      error is PathAccessException &&
      error.osError?.errorCode == 1; // errno EPERM: Operation not permitted
}

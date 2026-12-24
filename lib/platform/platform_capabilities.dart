import 'package:flutter/foundation.dart';

/// 平台能力抽象
///
/// Feature 层禁止直接调用 `Platform` / `defaultTargetPlatform` 判断平台，
/// 统一通过 [platformCapabilitiesProvider] 注入使用（测试时可 override）。
///
/// 四端能力矩阵（Phase 1 基线，后续 Phase 按需细化）：
///
/// | 能力                 | Windows | macOS | iOS  | Android |
/// |---------------------|---------|-------|------|---------|
/// | 任意目录访问          | ✓       | ✓     | 沙盒 | SAF     |
/// | 文件监听             | ✓       | ✓     | ✗    | ✗       |
/// | 拖拽导入             | ✓       | ✓     | ✗    | ✗       |
/// | mDNS / Bonjour 发现  | ✓       | ✓     | ✓    | ✓       |
/// | 后台同步             | ✓       | ✓     | 受限 | 受限    |
abstract class PlatformCapabilities {
  const PlatformCapabilities();

  /// 是否桌面端（Windows / macOS / Linux）
  bool get isDesktop;

  /// 是否移动端（iOS / Android）
  bool get isMobile;

  /// 是否支持任意文件系统目录访问（桌面端）
  bool get supportsAnyDirectoryAccess;

  /// 是否支持文件系统变化监听（Phase 2 文件监控）
  bool get supportsFileWatching;

  /// 是否支持拖拽导入（Phase 7）
  bool get supportsDragAndDrop;

  /// 是否支持多窗口（Phase 7）
  bool get supportsMultiWindow;

  /// 是否支持 mDNS / Bonjour 设备发现（Phase 8）
  bool get supportsBonjour;

  /// 能否在应用退到后台后继续执行已开始的同步。
  bool get supportsBackgroundSync;
}

/// 桌面端能力（Windows / macOS / Linux）
class DesktopCapabilities extends PlatformCapabilities {
  const DesktopCapabilities();

  @override
  bool get isDesktop => true;

  @override
  bool get isMobile => false;

  @override
  bool get supportsAnyDirectoryAccess => true;

  @override
  bool get supportsFileWatching => true;

  @override
  bool get supportsDragAndDrop => true;

  @override
  bool get supportsMultiWindow => true;

  @override
  bool get supportsBonjour => true;

  @override
  bool get supportsBackgroundSync => true;
}

/// 移动端能力（iOS / Android）
class MobileCapabilities extends PlatformCapabilities {
  const MobileCapabilities();

  @override
  bool get isDesktop => false;

  @override
  bool get isMobile => true;

  @override
  bool get supportsAnyDirectoryAccess => false; // iOS 沙盒 / Android SAF

  @override
  bool get supportsFileWatching => false;

  @override
  bool get supportsDragAndDrop => false;

  @override
  bool get supportsMultiWindow => false;

  @override
  bool get supportsBonjour => true;

  @override
  bool get supportsBackgroundSync => true; // 时限与调度由系统决定。
}

/// 根据当前平台创建能力描述
PlatformCapabilities createPlatformCapabilities() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
    case TargetPlatform.macOS:
    case TargetPlatform.linux:
      return const DesktopCapabilities();
    case TargetPlatform.iOS:
    case TargetPlatform.android:
    case TargetPlatform.fuchsia:
      return const MobileCapabilities();
  }
}

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

/// macOS 原生交通灯所在区域；Flutter 的桌面 SafeArea 不提供此留白。
const unifiedMacTitleBarInset = 32.0;

/// 紧凑侧栏为原生按钮组及左右内距保留的宽度。
const unifiedMacCompactSidebarWidth = 92.0;

/// 与 MainFlutterWindow 的原生标题栏配置配套，测试可显式启用。
final unifiedMacTitleBarProvider = Provider<bool>(
  (ref) =>
      !kIsWeb &&
      Platform.isMacOS &&
      Platform.environment['FLUTTER_TEST'] != 'true',
);

/// 页头空白用于拖窗；前景文字、按钮优先命中。
Widget buildWindowDragArea(Widget child) => Stack(
  fit: StackFit.passthrough,
  children: [
    const Positioned.fill(child: DragToMoveArea(child: SizedBox.expand())),
    child,
  ],
);

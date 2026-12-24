import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'platform_capabilities.dart';

/// 平台能力 Provider
///
/// Feature 层统一通过 `ref.watch(platformCapabilitiesProvider)` 获取平台能力，
/// 禁止直接依赖平台实现（dart:io、Platform 等）。
export 'platform_capabilities.dart';

final platformCapabilitiesProvider = Provider<PlatformCapabilities>((ref) {
  return createPlatformCapabilities();
});

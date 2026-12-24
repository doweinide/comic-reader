import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/logger.dart';
import '../../../../platform/platform_providers.dart';
import '../../data/services/library_file_watcher.dart';
import 'library_providers.dart';
import 'scan_controller.dart';

/// 文件监听器实例（随容器生命周期）
final libraryFileWatcherProvider = Provider<LibraryFileWatcher>((ref) {
  final watcher = LibraryFileWatcher();
  ref.onDispose(watcher.dispose);
  return watcher;
});

/// 桌面端：根目录文件变化 → 自动增量扫描（Phase 7 文件监听）
///
/// - 仅 [PlatformCapabilities.supportsFileWatching] 平台启用
/// - 根目录新增 / 启用 → 开始监听；删除 / 禁用 → 停止监听
/// - 变化防抖 5s 后触发增量扫描（扫描器内部保证同一时间只有一个任务）
///
/// 在 [App] 中 watch 一次即常驻。
final libraryAutoRescanProvider = Provider<bool>((ref) {
  final capabilities = ref.watch(platformCapabilitiesProvider);
  if (!capabilities.supportsFileWatching) return false;

  // 保持扫描控制器存活（FilesPage 关闭时也能完成自动扫描）
  final scanNotifier = ref.watch(scanControllerProvider.notifier);
  final watcher = ref.watch(libraryFileWatcherProvider);
  final scanner = ref.watch(libraryScannerProvider);

  ref.listen(libraryRootsProvider, (previous, next) {
    final roots = (next.valueOrNull ?? const [])
        .where((root) => root.enabled && !scanner.ownsIndexFor(root.path))
        .toList();
    final activeIds = roots.map((r) => r.id).toSet();

    // 已移除 / 已禁用的根目录停止监听
    for (final id in watcher.watchedIds.toList()) {
      if (!activeIds.contains(id)) watcher.unwatch(id);
    }

    // 新增 / 启用的根目录开始监听
    for (final root in roots) {
      if (watcher.watchedPath(root.id) != root.path) {
        watcher.watch(root, (changed) {
          AppLogger.i('检测到目录变化，自动扫描：${changed.name}');
          scanNotifier.scan(changed);
        });
      }
    }
  }, fireImmediately: true);

  return true;
});

/// Mobile providers do not expose directory watch streams. Recheck authorized
/// roots after returning to the foreground and serialize through ScanController.
final libraryResumeRescanProvider = Provider<bool>((ref) {
  if (!ref.watch(platformCapabilitiesProvider).isMobile) return false;
  final scanner = ref.watch(scanControllerProvider.notifier);
  var disposed = false;
  Future<void> rescan() async {
    try {
      final roots = await ref.read(libraryRootsProvider.future);
      for (final root in roots.where((root) => root.enabled)) {
        if (disposed) return;
        await scanner.scan(root);
      }
    } catch (error, stack) {
      if (!disposed) AppLogger.w('返回前台后检查书库失败', error, stack);
    }
  }

  final listener = AppLifecycleListener(onResume: () => unawaited(rescan()));
  ref.onDispose(() {
    disposed = true;
    listener.dispose();
  });
  return true;
});

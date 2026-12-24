import 'dart:async';
import 'dart:io';

import '../../domain/entities/library_root.dart';

/// 漫画库根目录文件监听（Phase 7：文件监听 → 自动增量扫描）
///
/// 基于 dart:io `Directory.watch(recursive: true)`
/// （macOS FSEvents / Windows ReadDirectoryChangesW / Linux inotify）。
///
/// - 每个根目录独立防抖（默认 5s）：批量下载 / 解压场景合并为一次扫描
/// - 目录被移除 / 权限丢失时自动停止监听
/// - 移动端不支持（由 PlatformCapabilities.supportsFileWatching 控制）
class LibraryFileWatcher {
  final Map<int, StreamSubscription<FileSystemEvent>> _subscriptions = {};
  final Map<int, Timer> _debounces = {};
  final Map<int, LibraryRoot> _roots = {};
  final Map<int, int> _generations = {};
  bool _disposed = false;
  final Future<bool> Function(String) _directoryExists;
  final Stream<FileSystemEvent> Function(String) _events;

  /// 防抖窗口：事件静默该时长后才触发回调
  final Duration debounce;

  LibraryFileWatcher({
    this.debounce = const Duration(seconds: 5),
    Future<bool> Function(String)? directoryExists,
    Stream<FileSystemEvent> Function(String)? events,
  }) : _directoryExists =
           directoryExists ?? ((path) => Directory(path).exists()),
       _events = events ?? ((path) => Directory(path).watch(recursive: true));

  /// 当前正在监听的根目录 id
  Iterable<int> get watchedIds => _roots.keys;
  String? watchedPath(int id) => _roots[id]?.path;

  /// 监听根目录；变化静默 [debounce] 后回调 [onChanged]
  Future<void> watch(
    LibraryRoot root,
    void Function(LibraryRoot) onChanged,
  ) async {
    if (_disposed) return;
    unwatch(root.id);
    _roots[root.id] = root;
    final generation = _generations[root.id]!;
    bool current() => !_disposed && _generations[root.id] == generation;
    try {
      final exists = await _directoryExists(root.path);
      if (!current()) return;
      if (!exists) {
        unwatch(root.id);
        return;
      }
      final sub = _events(root.path).listen(
        (_) => _schedule(root, onChanged, generation),
        onError: (Object _) {
          if (current()) unwatch(root.id);
        },
        onDone: () {
          if (current()) unwatch(root.id);
        },
        cancelOnError: true,
      );
      if (!current()) {
        await sub.cancel();
        return;
      }
      _subscriptions[root.id] = sub;
    } catch (_) {
      if (current()) unwatch(root.id);
    }
  }

  void _schedule(
    LibraryRoot root,
    void Function(LibraryRoot) onChanged,
    int generation,
  ) {
    if (_disposed || _generations[root.id] != generation) return;
    _debounces[root.id]?.cancel();
    _debounces[root.id] = Timer(debounce, () {
      _debounces.remove(root.id);
      if (!_disposed && _generations[root.id] == generation) onChanged(root);
    });
  }

  /// 停止监听指定根目录
  void unwatch(int rootId) {
    _generations[rootId] = (_generations[rootId] ?? 0) + 1;
    _subscriptions.remove(rootId)?.cancel();
    _debounces.remove(rootId)?.cancel();
    _roots.remove(rootId);
  }

  /// 释放全部监听
  void dispose() {
    _disposed = true;
    for (final id in _roots.keys.toList()) {
      unwatch(id);
    }
  }
}

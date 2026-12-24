import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/security_scoped_access.dart';
import '../../../../core/utils/logger.dart';
import '../../domain/entities/chapter.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/library_root.dart';
import '../../application/models/scan_models.dart';
import '../../application/usecases/scan_library.dart';
import 'library_providers.dart';
// ============================================================
// 数据流 Provider
// ============================================================

/// 启动时恢复全部根目录的沙盒访问权（macOS bookmark）
///
/// 在 [App] 中 watch 触发一次；无 bookmark 的根目录（旧数据）
/// 需到文件页「重新授权」。
final restoreScopedAccessProvider = FutureProvider<int>((ref) async {
  final rootsResult = await ref.watch(libraryRootRepositoryProvider).getRoots();
  var restored = 0;
  for (final root in rootsResult.dataOrNull ?? const <LibraryRoot>[]) {
    if (await SecurityScopedAccess.startAccessing(root.path)) {
      restored++;
    }
  }
  if (rootsResult.dataOrNull?.isNotEmpty == true && restored == 0) {
    AppLogger.w('没有任何根目录恢复沙盒授权（可能需要重新授权）');
  }
  return restored;
});

/// 根目录列表（响应式）
final libraryRootsProvider = StreamProvider<List<LibraryRoot>>((ref) {
  return ref.watch(libraryRootRepositoryProvider).watchRoots();
});

/// 单本漫画（响应式：收藏 / 元数据变化自动推送，详情页使用）
final comicByIdProvider = StreamProvider.autoDispose.family<Comic?, int>((
  ref,
  comicId,
) {
  return ref.watch(comicRepositoryProvider).watchComic(comicId);
});

/// 漫画章节（响应式，详情页使用）
final chaptersByComicProvider = StreamProvider.autoDispose
    .family<List<Chapter>, int>((ref, comicId) {
      return ref.watch(chapterRepositoryProvider).watchChapters(comicId);
    });

// ============================================================
// 扫描状态
// ============================================================

/// 扫描会话状态（同一时间只允许一个扫描任务）
class ScanSession {
  const ScanSession({
    this.rootId,
    this.rootName,
    this.progress,
    this.completed,
  });

  /// 正在扫描的根目录 id（null 表示空闲）
  final int? rootId;
  final String? rootName;
  final ScanProgress? progress;

  /// 最近一次完成的结果
  final ScanResult? completed;

  bool get isScanning =>
      progress != null &&
      progress!.phase != ScanPhase.completed &&
      progress!.phase != ScanPhase.failed &&
      progress!.phase != ScanPhase.canceled;

  ScanSession copyWith({
    int? rootId,
    String? rootName,
    ScanProgress? progress,
    ScanResult? completed,
    bool clearRoot = false,
    bool clearCompleted = false,
  }) => ScanSession(
    rootId: clearRoot ? null : (rootId ?? this.rootId),
    rootName: clearRoot ? null : (rootName ?? this.rootName),
    progress: progress ?? this.progress,
    completed: clearCompleted ? null : (completed ?? this.completed),
  );
}

/// 扫描控制器：触发扫描 / 取消 / 暴露进度
class ScanController extends AutoDisposeNotifier<ScanSession> {
  StreamSubscription<ScanProgress>? _subscription;
  Completer<void>? _activeCompletion;
  final _pending = <int, (LibraryRoot, Completer<void>)>{};
  bool _running = false;
  bool _disposed = false;
  Future<void> _postScanTail = Future<void>.value();
  LibraryScanner? _activeScanner;

  /// Index completion is separate from serialized cover/hash maintenance.
  Future<void> get postScanTasks => _postScanTail;

  @override
  ScanSession build() {
    ref.onDispose(() {
      _disposed = true;
      _activeScanner?.cancel();
      _cancelPending();
      final completion = _activeCompletion;
      unawaited(
        (_subscription?.cancel() ?? Future<void>.value()).whenComplete(() {
          if (completion != null && !completion.isCompleted) {
            completion.complete();
          }
        }),
      );
    });
    return const ScanSession();
  }

  /// 添加根目录并立即扫描
  Future<void> addRootAndScan(LibraryRoot root) => _start(root);

  /// 扫描指定根目录
  Future<void> scan(LibraryRoot root) => _start(root);

  Future<void> _start(LibraryRoot root) {
    if (_disposed) return Future<void>.value();
    if (_running) {
      return _pending
          .putIfAbsent(root.id, () => (root, Completer<void>()))
          .$2
          .future;
    }
    return _runQueued(root);
  }

  Future<void> _runQueued(LibraryRoot root) async {
    _running = true;
    try {
      await _scanNow(root);
    } finally {
      _running = false;
      _activeCompletion = null;
      if (!_disposed && _pending.isNotEmpty) {
        final next = _pending.remove(_pending.keys.first)!;
        unawaited(
          _start(next.$1).then(
            (_) {
              if (!next.$2.isCompleted) next.$2.complete();
            },
            onError: (Object error, StackTrace stack) {
              if (!next.$2.isCompleted) next.$2.completeError(error, stack);
            },
          ),
        );
      }
    }
  }

  Future<void> _scanNow(LibraryRoot root) async {
    final scanner = ref.read(libraryScannerProvider);
    _activeScanner = scanner;
    state = ScanSession(rootId: root.id, rootName: root.name);

    final completer = Completer<void>();
    _activeCompletion = completer;
    _subscription = scanner
        .scan(root)
        .listen(
          (progress) {
            if (_disposed) return;
            if (progress.phase == ScanPhase.completed) {
              state = state.copyWith(
                progress: progress,
                completed: progress.result,
              );
              // 后台任务：封面缩略图 + 文件 Hash（不阻塞 UI）
              _postScanTail = _postScanTail.then((_) => _runPostScanTasks());
              unawaited(_postScanTail);
            } else if (progress.phase == ScanPhase.failed) {
              AppLogger.w('扫描失败: ${progress.error}');
              state = state.copyWith(progress: progress);
            } else {
              state = state.copyWith(progress: progress);
            }
          },
          onError: (Object e, StackTrace s) {
            AppLogger.e('扫描异常', e, s);
            if (!_disposed) {
              state = state.copyWith(
                progress: ScanProgress(
                  phase: ScanPhase.failed,
                  rootPath: root.path,
                  error: e.toString(),
                ),
              );
            }
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            if (!_disposed) state = state.copyWith(clearRoot: true);
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );
    return completer.future;
  }

  /// 扫描完成后台任务：封面缩略图 + 文件 Hash
  ///
  /// 先串行更新封面，再回到缺少摘要的批次。
  Future<void> _runPostScanTasks() async {
    if (_disposed) return;
    try {
      final identity = ref.read(libraryIndexIdentityProvider);
      final thumbnails = ref.read(thumbnailServiceProvider);
      var afterId = 0;
      var processed = 0;
      final missingHashBatches = <int>[];
      while (!_disposed) {
        final books = await identity.maintenanceBatchAfter(afterId);
        if (_disposed || books.isEmpty) break;
        if (books.any(
          (book) => book.chapters.any((entry) => entry.fingerprint == null),
        )) {
          missingHashBatches.add(afterId);
        }
        for (final book in books) {
          if (_disposed) return;
          final first = book.chapters.firstOrNull;
          final fingerprint = first?.fingerprint;
          final refresh =
              fingerprint != null && fingerprint != book.coverFingerprint;
          final bool generated;
          try {
            if (!refresh && await thumbnails.exists(book.comic.id)) continue;
            if (_disposed) return;
            generated = await thumbnails.generate(
              book.comic,
              first?.chapter,
              force: refresh,
            );
          } catch (error, stack) {
            AppLogger.w('扫描后封面处理失败（comicId=${book.comic.id}）', error, stack);
            continue;
          }
          if (_disposed) return;
          if (!generated) continue;
          ref.invalidate(comicThumbnailProvider(book.comic.id));
          if (refresh) {
            await identity.saveCoverFingerprint(
              book.comic,
              first!.chapter,
              fingerprint,
            );
          }
        }
        afterId = books.last.comic.id;
        processed += books.length;
      }
      for (final cursor in missingHashBatches) {
        if (_disposed) return;
        final books = await identity.maintenanceBatchAfter(cursor);
        for (final book in books) {
          for (final entry in book.chapters) {
            if (_disposed) return;
            if (entry.fingerprint == null) {
              await identity.fillMissingFingerprint(
                entry.chapter,
                isCancelled: () => _disposed,
              );
            }
          }
        }
      }
      if (_disposed) return;
      AppLogger.i('扫描后任务完成：$processed 本漫画');
    } catch (e, s) {
      AppLogger.w('扫描后任务失败（不影响索引）', e, s);
    }
  }

  void _cancelPending() {
    for (final queued in _pending.values) {
      if (!queued.$2.isCompleted) queued.$2.complete();
    }
    _pending.clear();
  }

  /// 取消当前扫描
  void cancel() {
    _activeScanner?.cancel();
    _cancelPending();
    final completion = _activeCompletion;
    unawaited(
      (_subscription?.cancel() ?? Future<void>.value()).whenComplete(() {
        if (completion != null && !completion.isCompleted) {
          completion.complete();
        }
      }),
    );
    _subscription = null;
    final last = state.progress;
    state = state.copyWith(
      progress: ScanProgress(
        phase: ScanPhase.canceled,
        rootPath: last?.rootPath ?? '',
      ),
      clearRoot: true,
    );
  }
}

/// 扫描会话 Provider
final scanControllerProvider =
    AutoDisposeNotifierProvider<ScanController, ScanSession>(
      ScanController.new,
    );

import 'dart:async';

import '../../../../core/result/result.dart';
import '../../../../platform/platform_file_bridge.dart';

class SystemFileImportResult {
  const SystemFileImportResult(this.comicIds, this.errors);
  final List<int> comicIds;
  final List<String> errors;
}

/// Serializes cold/hot native document events through the normal import use case.
/// Native copies are released only after import has completed or reported failure.
class SystemFileImportQueue {
  SystemFileImportQueue({required this.bridge, required this.open});
  final PlatformFileBridge bridge;
  final Future<Result<int>> Function(PlatformOpenFile file) open;
  final _results = StreamController<SystemFileImportResult>.broadcast();
  Stream<SystemFileImportResult> get results => _results.stream;
  StreamSubscription<void>? _subscription;
  final _completed = <String>{};
  bool _running = false;
  bool _again = false;
  bool _closed = false;

  void start() {
    if (_closed) return;
    _subscription ??= bridge.filesChanged.listen((_) => unawaited(drain()));
    unawaited(drain());
  }

  Future<void> drain() async {
    if (_closed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        final files = await bridge.takePendingFiles();
        if (_closed) return;
        final imported = <int>{};
        final errors = <String>[];
        for (final file in files) {
          if (_closed) break;
          if (_completed.contains(file.id)) continue;
          try {
            if (file.error != null) {
              errors.add(file.error!);
            } else {
              final result = await open(file);
              if (result.dataOrNull case final id?) {
                imported.add(id);
              } else {
                errors.add(result.failureOrNull?.displayMessage ?? '无法导入所选文件');
              }
            }
          } catch (error) {
            errors.add('系统文件导入失败：$error');
          } finally {
            _completed.add(file.id);
            try {
              await bridge.complete(file.id);
            } catch (_) {
              // No source file is removed; a native temporary copy may remain.
            }
          }
        }
        if (!_closed && (imported.isNotEmpty || errors.isNotEmpty)) {
          _results.add(SystemFileImportResult(imported.toList(), errors));
        }
      } while (_again && !_closed);
    } catch (error) {
      if (!_closed) {
        _results.add(SystemFileImportResult(const [], ['无法读取系统打开请求：$error']));
      }
    } finally {
      _running = false;
    }
  }

  Future<void> dispose() async {
    _closed = true;
    await _subscription?.cancel();
    await _results.close();
  }
}

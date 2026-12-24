import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'router/app_router.dart';
import '../core/result/result.dart';
import '../core/error/failures.dart';
import '../platform/platform_file_bridge.dart';
import '../shared/widgets/app_toast.dart';
import '../features/library/presentation/providers/library_providers.dart';
import '../features/files/application/system_file_import_queue.dart';

final systemFileImportResultsProvider = StreamProvider<SystemFileImportResult>((
  ref,
) {
  final importer = ref.watch(openComicFileProvider);
  final queue = SystemFileImportQueue(
    bridge: ref.watch(platformFileBridgeProvider),
    open: (file) async {
      final result = await importer(file.path, originalPath: file.originalPath);
      final comic = result.dataOrNull;
      if (comic?.isPrivate == true) {
        return Result.failure(const UnknownFailure(message: '请从隐私文件夹解锁后阅读此漫画'));
      }
      return comic == null
          ? Result.failure(result.failureOrNull!)
          : Result.success(comic.id);
    },
  );
  ref.onDispose(() => unawaited(queue.dispose()));
  Future.microtask(queue.start);
  return queue.results;
});

/// App composition owns routing and feedback; the queue owns import sequencing.
class SystemFileOpenListener extends ConsumerWidget {
  const SystemFileOpenListener({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(systemFileImportResultsProvider, (previous, next) {
      final result = next.valueOrNull;
      if (result == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (result.comicIds.length == 1) {
          ref.read(goRouterProvider).go('/reader/${result.comicIds.single}');
        } else if (result.comicIds.isNotEmpty) {
          ref.read(goRouterProvider).go('/library');
          AppToast.success(context, '已导入 ${result.comicIds.length} 本漫画');
        }
        if (result.errors.isNotEmpty) {
          AppToast.error(
            context,
            result.errors.length == 1
                ? result.errors.single
                : '${result.errors.length} 个文件导入失败：${result.errors.first}',
          );
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    return child;
  }
}

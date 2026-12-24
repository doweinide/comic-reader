import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/platform_file_bridge.dart';
import '../../../../shared/widgets/app_toast.dart';

Future<void> openCurrentLibraryLocation(
  BuildContext context,
  WidgetRef ref,
  String path,
) async {
  try {
    final opened = await ref
        .read(platformFileBridgeProvider)
        .openSourceFolder(path);
    if (opened) return;
  } catch (_) {
    // The directory may have moved or lost its authorization.
  }
  if (context.mounted) {
    AppToast.error(context, '无法打开当前书库位置，请检查目录和访问权限。');
  }
}

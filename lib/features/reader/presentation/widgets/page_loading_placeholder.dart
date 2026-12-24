import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_ui.dart';

class PageLoadingPlaceholder extends StatelessWidget {
  const PageLoadingPlaceholder({super.key, this.size, this.child});

  final Size? size;

  /// 自定义占位内容。错误视图可传入文字以保持页高。
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final body =
        child ?? const Center(child: UiLoading(size: UiLoadingSize.large));

    if (size == null || size!.width <= 0 || size!.height <= 0) {
      return SizedBox(width: double.infinity, height: 300, child: child);
    }

    final screenWidth = MediaQuery.sizeOf(context).width;

    final height = screenWidth * size!.height / size!.width;

    return SizedBox(width: double.infinity, height: height, child: body);
  }
}

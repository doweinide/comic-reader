import 'package:flutter/material.dart';

/// 与应用打包图标共用资源的导航标识。
class AppBrandMark extends StatelessWidget {
  const AppBrandMark({super.key, this.size = 26});
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .22),
      child: Image.asset(
        'assets/icon/comicReader.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
        excludeFromSemantics: true,
      ),
    );
  }
}

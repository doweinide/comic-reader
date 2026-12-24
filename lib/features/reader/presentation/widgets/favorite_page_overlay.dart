import 'package:flutter/material.dart';
import 'package:flutter_starter/shared/widgets/app_heart_icon.dart';

/// 已喜欢页内容容器：内容 + 右上角角标。
///
/// 内容必须是非定位子节点：Stack 全为 Positioned 子节点时会取
/// constraints.biggest 作为自身尺寸，而滚动模式的行由内容定高
/// （高度无界），直接触发 size.isFinite 断言——布局异常连发、
/// 页面渲染成黑块。passthrough 让内容拿到与未包装时完全相同的
/// 约束，各阅读模式渲染不变。
class FavoritePageOverlay extends StatelessWidget {
  const FavoritePageOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        const Positioned(top: 10, right: 10, child: _FavoritePageBadge()),
      ],
    );
  }
}

/// 已喜欢页角标（当前页右上角小爱心）
class _FavoritePageBadge extends StatelessWidget {
  const _FavoritePageBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const AppHeartIcon(filled: true, size: 14, color: Colors.white),
    );
  }
}

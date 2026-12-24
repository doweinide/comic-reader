import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';

/// Reveals an explicit delete action without dismissing the device on swipe.
class SyncDeviceSwipeAction extends StatefulWidget {
  const SyncDeviceSwipeAction({
    super.key,
    required this.deviceName,
    required this.onDelete,
    required this.title,
    this.subtitle,
    this.leading,
    this.action,
    this.showMore = true,
  });

  final String deviceName;
  final Future<void> Function() onDelete;
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final Widget? action;
  final bool showMore;

  @override
  State<SyncDeviceSwipeAction> createState() => _SyncDeviceSwipeActionState();
}

class _SyncDeviceSwipeActionState extends State<SyncDeviceSwipeAction>
    with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  bool _confirming = false;
  bool _deleting = false;

  bool get _busy => _confirming || _deleting;

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy) return;
    _confirming = true;
    final confirmed = await AppDialog.confirm(
      context,
      title: '删除设备',
      content: '移除「${widget.deviceName}」并解除配对？本机漫画和阅读数据会保留。',
      confirmText: '删除',
      isDestructive: true,
    );
    if (!mounted) return;
    _confirming = false;
    if (!confirmed) return;

    setState(() => _deleting = true);
    try {
      await widget.onDelete();
      if (mounted) _reveal.reverse();
    } catch (_) {
      if (mounted) AppToast.error(context, '删除设备失败，请重试');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final actionWidth = math.min(
        constraints.maxWidth / 2,
        math.max(88.0, MediaQuery.textScalerOf(context).scale(14) * 2 + 40),
      );
      final colors = context.theme.colors;
      final stackAction =
          constraints.maxWidth <
          340 * MediaQuery.textScalerOf(context).scale(1);
      final row = AppContentRow(
        leading: widget.leading,
        title: widget.title,
        subtitle: stackAction && widget.action != null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?widget.subtitle,
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: widget.action,
                  ),
                ],
              )
            : widget.subtitle,
        trailing: stackAction ? null : widget.action,
        hoverActions: widget.showMore
            ? Semantics(
                label: '${widget.deviceName} 的更多操作',
                child: FTooltip(
                  tipBuilder: (_, _) => const Text('更多设备操作'),
                  child: UiIconButton.ghost(
                    key: const ValueKey('sync-device-more'),
                    enabled: !_busy,
                    size: UiControlSize.prominent,
                    icon: const Icon(AppIcons.more, size: 18),
                    onPressed: () => _reveal.value == 0
                        ? _reveal.forward()
                        : _reveal.reverse(),
                  ),
                ),
              )
            : null,
      );
      return AnimatedBuilder(
        animation: _reveal,
        child: row,
        builder: (context, row) => ClipRRect(
          borderRadius: AppContentRow.defaultRadius,
          clipBehavior: _reveal.isDismissed ? Clip.none : Clip.antiAlias,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: actionWidth,
                    height: double.infinity,
                    child: ExcludeFocus(
                      excluding: _reveal.value < .99 || _busy,
                      child: ExcludeSemantics(
                        excluding: _reveal.value < .99,
                        child: IgnorePointer(
                          ignoring: _reveal.value < .99 || _busy,
                          child: UiButton.destructive(
                            key: const ValueKey('sync-device-delete'),
                            enabled: !_busy,
                            height: 0,
                            borderRadius: BorderRadius.zero,
                            onPressed: _delete,
                            child: _deleting
                                ? const UiLoading(size: UiLoadingSize.small)
                                : const Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(AppIcons.trash, size: 18),
                                      SizedBox(height: 4),
                                      Text('删除'),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(-actionWidth * _reveal.value, 0),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: _busy ? null : (_) => _reveal.stop(),
                  onHorizontalDragUpdate: _busy
                      ? null
                      : (details) => _reveal.value =
                            (_reveal.value - details.delta.dx / actionWidth)
                                .clamp(0, 1),
                  onHorizontalDragEnd: _busy
                      ? null
                      : (details) {
                          final velocity = details.primaryVelocity ?? 0;
                          if (velocity < -250 ||
                              (velocity <= 250 && _reveal.value >= .45)) {
                            _reveal.forward();
                          } else {
                            _reveal.reverse();
                          }
                        },
                  onHorizontalDragCancel: _busy
                      ? null
                      : () => _reveal.reverse(),
                  onTap: _reveal.value > 0 ? () => _reveal.reverse() : null,
                  child: ColoredBox(color: colors.card, child: row),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

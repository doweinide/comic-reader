import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/thumbnail_scale_provider.dart';
import 'app_icons.dart';
import 'app_slider.dart';
import 'app_toast.dart';
import 'forui_controls.dart';
import 'thumbnail_layout_control.dart';

class ThumbnailSizeControl extends StatelessWidget {
  const ThumbnailSizeControl({
    super.key,
    required this.scale,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double scale;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  void _step(double current, double delta) {
    final next = normalizeThumbnailScale(current + delta);
    onChanged(next);
    onChangeEnd(next);
  }

  @override
  Widget build(BuildContext context) {
    final size = thumbnailControlSize(context);
    final current = normalizeThumbnailScale(scale);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        MergeSemantics(
          child: Tooltip(
            message: '缩小缩略图',
            child: UiIconButton.ghost(
              size: size,
              icon: const Icon(AppIcons.minus),
              onPressed: current > minThumbnailScale
                  ? () => _step(current, -thumbnailScaleStep)
                  : null,
            ),
          ),
        ),
        Flexible(
          child: SizedBox(
            width: 90,
            height: size.extent,
            child: Semantics(
              label: '缩略图大小',
              child: AppSlider(
                value: current,
                min: minThumbnailScale,
                max: maxThumbnailScale,
                divisions: 12,
                label: '${(current * 100).round()}%',
                showTooltip: false,
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
          ),
        ),
        MergeSemantics(
          child: Tooltip(
            message: '放大缩略图',
            child: UiIconButton.ghost(
              size: size,
              icon: const Icon(AppIcons.plus),
              onPressed: current < maxThumbnailScale
                  ? () => _step(current, thumbnailScaleStep)
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

/// Connects the size slider to local preferences for one display region.
class PersistentThumbnailSizeControl extends ConsumerWidget {
  const PersistentThumbnailSizeControl({super.key, required this.storageKey});

  final String storageKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preference = thumbnailScaleProvider(storageKey);
    final scale = ref.watch(preference);
    final notifier = ref.read(preference.notifier);
    return ThumbnailSizeControl(
      scale: scale,
      onChanged: notifier.preview,
      onChangeEnd: (value) async {
        try {
          await notifier.save(value);
        } catch (_) {
          if (context.mounted) AppToast.error(context, '未能保存缩略图大小');
        }
      },
    );
  }
}

import 'package:flutter/material.dart';

import '../../domain/entities/comic_list_item.dart';

class ComicReadingProgressBar extends StatelessWidget {
  const ComicReadingProgressBar({super.key, required this.item});

  final ComicListItem item;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fraction = item.readingFraction ?? (item.hasRead ? null : 0.0);
    final percentage = fraction == null
        ? '—'
        : '${(fraction * 100).round().clamp(0, fraction < 1 ? 99 : 100)}%';
    final fontSize = MediaQuery.textScalerOf(context).scale(10);
    return Semantics(
      label: '全书阅读进度',
      value: fraction == null ? '未知' : percentage,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 给 100% 预留同一列，极小缩略图仍留出可辨认的进度轨道。
          final labelWidth = (fontSize * 2.9).clamp(
            0.0,
            constraints.maxWidth * .65,
          );
          return Row(
            spacing: 5,
            children: [
              Expanded(
                child: LinearProgressIndicator(
                  value: fraction ?? 0,
                  minHeight: 3,
                  borderRadius: BorderRadius.circular(2),
                  backgroundColor: colors.outlineVariant,
                  color: colors.primary,
                  trackGap: 0,
                  stopIndicatorRadius: 0,
                ),
              ),
              SizedBox(
                width: labelWidth,
                height: fontSize * 1.2,
                child: FittedBox(
                  alignment: AlignmentDirectional.centerEnd,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    percentage,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.2,
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

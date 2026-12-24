import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/settings_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../domain/entities/reader_cache_budget.dart';
import '../providers/reader_cache_providers.dart';

class ReaderCacheControls extends ConsumerWidget {
  const ReaderCacheControls({super.key});

  static String label(ReaderCachePreset preset) => switch (preset) {
    ReaderCachePreset.compact => '节省',
    ReaderCachePreset.balanced => '均衡',
    ReaderCachePreset.large => '充裕',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preset = ref.watch(readerCachePresetProvider);
    final budget = ref.watch(readerCacheBudgetProvider);
    const mib = ReaderCacheBudget.mebibyte;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsChoice<ReaderCachePreset>(
          '缓存预算',
          value: preset,
          values: ReaderCachePreset.values,
          labelOf: label,
          onChanged: (value) async {
            try {
              await ref
                  .read(readerCachePresetProvider.notifier)
                  .setPreset(value);
            } catch (error) {
              if (context.mounted) AppToast.error(context, '保存缓存预算失败：$error');
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final (name, bytes) in [
                ('页面', budget.memoryBytes),
                ('位图', budget.bitmapBytes),
                ('磁盘', budget.diskBytes),
              ])
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '$name '),
                      TextSpan(
                        text: '${bytes ~/ mib}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const TextSpan(text: ' MiB'),
                    ],
                  ),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Text(
            '只限制保留缓存，当前图片、原图解码及文件临时副本另计。',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.6),
          ),
        ),
      ],
    );
  }
}

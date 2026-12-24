import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_switch_row.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import '../../domain/entities/reader_config.dart';
import '../providers/reader_color_preview.dart';
import '../providers/reader_controller.dart';
import 'reader_color_editor.dart';
import 'reader_input_settings.dart';
import 'reader_cache_controls.dart';
import 'reader_settings_shared.dart';

const _rowPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 6);

/// 阅读画面上的紧凑设置浮层；详细编辑仍复用全局设置的真实配置链路。
class ReaderSettingsPanel extends ConsumerStatefulWidget {
  const ReaderSettingsPanel({super.key, this.onOpenAllSettings});

  final VoidCallback? onOpenAllSettings;

  @override
  ConsumerState<ReaderSettingsPanel> createState() =>
      _ReaderSettingsPanelState();
}

class _ReaderSettingsPanelState extends ConsumerState<ReaderSettingsPanel> {
  ({int comicId, String chapterPath, bool hasOverride})? _colorScope;
  StateController<ReaderColorPreview?>? _preview;

  @override
  void dispose() {
    final preview = _preview;
    if (preview != null && preview.mounted) {
      final draft = preview.state;
      // The dialog can be removed during the widget tree's finalization.
      scheduleMicrotask(() {
        if (preview.mounted && identical(preview.state, draft)) {
          preview.state = null;
        }
      });
    }
    super.dispose();
  }

  void _closeColorEditor() {
    if (_preview case final preview? when preview.mounted) {
      preview.state = null;
    }
    _preview = null;
    setState(() => _colorScope = null);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(readerControllerProvider);
    final controller = ref.read(readerControllerProvider.notifier);
    final config = session.config;
    final colors = context.theme.colors;
    final comicId = session.comic?.id;
    final chapterPath = session.currentChapter?.path;

    if (_colorScope case final scope?) {
      return ReaderColorEditor(
        scopeLabel: scope.hasOverride ? '仅本书' : '全局默认',
        initial: config.colorTuning,
        onPreview: (tuning) {
          final preview = ref.read(readerColorPreviewProvider.notifier);
          _preview = preview;
          preview.state = (chapterPath: scope.chapterPath, tuning: tuning);
        },
        onCancel: _closeColorEditor,
        onApply: (tuning) async {
          final current = ref.read(readerControllerProvider);
          if (current.comic?.id != scope.comicId ||
              current.hasComicConfig != scope.hasOverride) {
            _closeColorEditor();
            AppToast.error(context, '阅读设置已切换，请重新打开色彩调校');
            return;
          }
          if (tuning != current.config.colorTuning) {
            await controller.updateConfig(
              current.config.copyWith(colorTuning: tuning),
            );
          }
          if (mounted) _closeColorEditor();
        },
      );
    }

    void edit(
      String title,
      Widget Function(ReaderConfig, ValueChanged<ReaderConfig>) builder,
    ) {
      showReaderSettingsEditor(
        context,
        title: title,
        builder: (_) => Consumer(
          builder: (context, ref, _) => builder(
            ref.watch(readerControllerProvider).config,
            (next) =>
                ref.read(readerControllerProvider.notifier).updateConfig(next),
          ),
        ),
      );
    }

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '阅读设置',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.foreground,
                ),
              ),
            ),
            UiIconButton.ghost(
              icon: const Icon(AppIcons.close, size: 17),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: colors.background.withValues(alpha: .35),
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            children: [
              for (final (scope, text, selected) in [
                (ConfigScope.comic, '仅本书', session.hasComicConfig),
                (ConfigScope.global, '全局默认', !session.hasComicConfig),
              ])
                Expanded(
                  child: UiButton.ghost(
                    size: UiControlSize.compact,
                    borderRadius: BorderRadius.circular(6),
                    backgroundColor: selected
                        ? colors.primary.withValues(alpha: .13)
                        : Colors.transparent,
                    foregroundColor: selected
                        ? colors.primary
                        : colors.mutedForeground,
                    onPressed: () {
                      if (selected) return;
                      if (scope == ConfigScope.global) {
                        controller.resetToGlobalConfig();
                      } else {
                        controller.updateConfig(config, scope: scope);
                      }
                    },
                    child: Text(text),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ReaderModeOptions(
          compact: true,
          mode: config.mode,
          onChanged: (value) => controller.updateConfig(
            config.copyWith(
              mode: value,
              fit: ReaderConfig.defaultFitFor(value),
            ),
          ),
        ),
        const SizedBox(height: 6),
        ReaderChoiceRow<ReadingDirection>(
          contentPadding: _rowPadding,
          title: const Text('阅读方向'),
          value: config.direction,
          values: const [
            ReadingDirection.rtl,
            ReadingDirection.ltr,
            ReadingDirection.vertical,
          ],
          labelOf: readerDirectionLabel,
          onChanged: (value) =>
              controller.updateConfig(config.copyWith(direction: value)),
        ),
        ReaderChoiceRow<PageFit>(
          contentPadding: _rowPadding,
          title: const Text('页面适配'),
          value: config.fit,
          values: PageFit.values,
          labelOf: readerPageFitLabel,
          onChanged: (value) =>
              controller.updateConfig(config.copyWith(fit: value)),
        ),
        ReaderChoiceRow<double>(
          contentPadding: _rowPadding,
          title: const Text('快捷放大倍率'),
          value: config.shortcutZoomScale,
          values: ReaderConfig.shortcutZoomScales,
          labelOf: readerZoomScaleLabel,
          onChanged: (value) => controller.updateConfig(
            config.copyWith(shortcutZoomScale: value),
          ),
        ),
        AppContentRow(
          contentPadding: _rowPadding,
          leading: const Icon(AppIcons.pageColors, size: 16),
          title: const Text('色彩调校'),
          trailing: Text(
            config.colorTuning.isOriginal ? '原图' : '已调校',
            style: TextStyle(fontSize: 12, color: colors.mutedForeground),
          ),
          onTap: comicId == null || chapterPath == null
              ? null
              : () => setState(
                  () => _colorScope = (
                    comicId: comicId,
                    chapterPath: chapterPath,
                    hasOverride: session.hasComicConfig,
                  ),
                ),
        ),
        _toggle(
          '封面单独显示',
          config.coverAlone,
          (value) =>
              controller.updateConfig(config.copyWith(coverAlone: value)),
        ),
        _toggle(
          '拆分横向跨页',
          config.splitWidePages,
          (value) =>
              controller.updateConfig(config.copyWith(splitWidePages: value)),
        ),
        _toggle(
          '自动裁白边',
          config.autoCrop,
          (value) => controller.updateConfig(config.copyWith(autoCrop: value)),
        ),
        if ((config.mode == ReaderMode.doublePage ||
                config.mode == ReaderMode.adaptive) &&
            session.currentChapter != null)
          AppContentRow(
            contentPadding: _rowPadding,
            title: Text('本章配对校正 ${session.pairingCorrectionCount} 处'),
            trailing: UiButton.ghost(
              size: UiControlSize.compact,
              onPressed:
                  session.pairingCorrectionCount == 0 ||
                      session.loading ||
                      session.isPreviewing
                  ? null
                  : () async {
                      final chapter = session.currentChapter!;
                      try {
                        await controller.resetChapterPairing(
                          comicId: chapter.comicId,
                          chapterId: chapter.id,
                        );
                        if (context.mounted) {
                          AppToast.success(context, '已重置该章配对');
                        }
                      } catch (_) {
                        if (context.mounted) {
                          AppToast.error(context, '重置配对失败，请重试');
                        }
                      }
                    },
              child: const Text('重置本章配对'),
            ),
          ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              child: _link(
                '裁切',
                AppIcons.crop,
                () => edit(
                  '图片裁切',
                  (value, save) => CropMarginsEditor(
                    margins: value.margins,
                    onChanged: (margins) =>
                        save(value.copyWith(margins: margins)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _link(
                '手势',
                AppIcons.hand,
                () => edit(
                  '触区与手势',
                  (value, save) => ReaderGestureSettings(
                    mapping: value.gestures,
                    onChanged: (mapping) =>
                        save(value.copyWith(gestures: mapping)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _link(
                '键位',
                AppIcons.key,
                () => edit(
                  '键盘与外接输入',
                  (value, save) => ReaderKeyboardSettings(
                    mapping: value.keyboard,
                    isRtl: value.direction == ReadingDirection.rtl,
                    onChanged: (mapping) =>
                        save(value.copyWith(keyboard: mapping)),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Divider(height: 1, color: colors.border),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _link(
              '翻页动画',
              AppIcons.sliders,
              () => edit(
                '翻页动画',
                (value, save) => PageTurnAnimDurationTile(
                  milliseconds: value.pageTurnAnimMs,
                  onChanged: (ms) => save(value.copyWith(pageTurnAnimMs: ms)),
                ),
              ),
            ),
            _link(
              '缓存',
              AppIcons.layers,
              () => showReaderSettingsEditor(
                context,
                title: '阅读缓存',
                builder: (_) => const ReaderCacheControls(),
              ),
            ),
            if (session.hasComicConfig)
              UiButton.ghost(
                size: UiControlSize.compact,
                onPressed: controller.resetToGlobalConfig,
                child: const Text('恢复全局设置'),
              ),
            UiButton.ghost(
              size: UiControlSize.compact,
              onPressed: () async {
                try {
                  await controller.clearPageCache();
                  if (context.mounted) Navigator.pop(context);
                } catch (error) {
                  if (context.mounted) AppToast.error(context, '清理缓存失败：$error');
                }
              },
              child: const Text('清空页面缓存'),
            ),
            if (widget.onOpenAllSettings != null)
              UiButton.ghost(
                size: UiControlSize.compact,
                foregroundColor: colors.primary,
                trailing: const Icon(AppIcons.chevronRight, size: 13),
                onPressed: widget.onOpenAllSettings,
                child: const Text('全部设置'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _toggle(String title, bool value, ValueChanged<bool> onChanged) =>
      AppSwitchRow(
        contentPadding: _rowPadding,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        title: Text(title, style: const TextStyle(fontSize: 12)),
        value: value,
        onChanged: onChanged,
      );

  Widget _link(String text, IconData icon, VoidCallback onPressed) =>
      UiButton.outline(
        size: UiControlSize.compact,
        leading: Icon(icon, size: 14),
        onPressed: onPressed,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      );
}

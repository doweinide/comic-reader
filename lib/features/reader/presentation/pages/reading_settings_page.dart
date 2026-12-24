import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_switch_row.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';

import '../../../../shared/extensions/context_extension.dart';
import '../../domain/entities/reader_color_tuning.dart';
import '../../domain/entities/reader_config.dart';
import '../providers/reader_controller.dart';
import '../settings/reader_cache_controls.dart';
import '../settings/reader_color_editor.dart';
import '../settings/reader_input_settings.dart';
import '../settings/reader_settings_shared.dart';

/// 全局阅读偏好；复杂编辑器在独立弹窗中保留完整配置能力。
class ReadingSettingsPage extends ConsumerStatefulWidget {
  const ReadingSettingsPage({super.key});

  @override
  ConsumerState<ReadingSettingsPage> createState() =>
      _ReadingSettingsPageState();
}

class _ReadingSettingsPageState extends ConsumerState<ReadingSettingsPage> {
  static const _rowPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 10);

  final _config = ValueNotifier<ReaderConfig?>(null);
  late final StreamSubscription<({ReaderConfig config, bool hasComicOverride})>
  _subscription;
  int _pendingWrites = 0;
  int _mutation = 0;

  @override
  void initState() {
    super.initState();
    _subscription = ref.read(readerConfigLocalProvider).watch().listen((saved) {
      if (_pendingWrites == 0) _config.value = saved.config;
    });
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    _config.dispose();
    super.dispose();
  }

  Future<void> _save(ReaderConfig Function(ReaderConfig) update) async {
    final current = _config.value;
    if (current == null) return;
    final store = ref.read(readerConfigLocalProvider);
    final next = update(current);
    _pendingWrites++;
    _mutation++;
    _config.value = next;
    try {
      await store.save(next);
    } catch (error) {
      if (mounted) context.showSnackBar('保存阅读偏好失败：$error');
    } finally {
      if (--_pendingWrites == 0 && mounted) {
        final mutation = _mutation;
        final saved = await store.load();
        if (mounted && mutation == _mutation) _config.value = saved;
      }
    }
  }

  void _edit(String title, Widget Function(ReaderConfig) buildEditor) {
    showReaderSettingsEditor(
      context,
      title: title,
      builder: (_) => ValueListenableBuilder(
        valueListenable: _config,
        builder: (context, config, _) => buildEditor(config!),
      ),
    );
  }

  Future<void> _editColors(ReaderColorTuning initial) async {
    final tuning = await showUiDialog<ReaderColorTuning>(
      context: context,
      builder: (dialogContext) => UiDialog.custom(
        constraints: BoxConstraints(
          maxWidth: 410,
          maxHeight: MediaQuery.sizeOf(dialogContext).height * .75,
        ),
        child: ReaderColorEditor(
          initial: initial,
          scopeLabel: '全局默认',
          onApply: (tuning) async => Navigator.pop(dialogContext, tuning),
          onCancel: () => Navigator.pop(dialogContext),
        ),
      ),
    );
    if (mounted && tuning != null && tuning != _config.value?.colorTuning) {
      await _save((current) => current.copyWith(colorTuning: tuning));
    }
  }

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: '阅读偏好',
    backRoute: AppRoutes.settings,
    body: ValueListenableBuilder(
      valueListenable: _config,
      builder: (context, config, _) => config == null
          ? const Center(child: UiLoading())
          : AppPageList(
              topPadding: 8,
              maxContentWidth: 760,
              children: [
                SettingsGroup(
                  title: '页面与方向',
                  child: Column(
                    children: [
                      SettingsChoice<ReaderMode>(
                        '阅读模式',
                        value: config.mode,
                        values: ReaderMode.values,
                        labelOf: (mode) => mode.label,
                        onChanged: (mode) => _save(
                          (current) => current.copyWith(
                            mode: mode,
                            fit: ReaderConfig.defaultFitFor(mode),
                          ),
                        ),
                      ),
                      SettingsChoice<ReadingDirection>(
                        '阅读方向',
                        value: config.direction,
                        values: ReadingDirection.values,
                        labelOf: readerDirectionLabel,
                        onChanged: (value) => _save(
                          (current) => current.copyWith(direction: value),
                        ),
                      ),
                      SettingsChoice<PageFit>(
                        '页面适配',
                        value: config.fit,
                        values: PageFit.values,
                        labelOf: readerPageFitLabel,
                        onChanged: (value) =>
                            _save((current) => current.copyWith(fit: value)),
                      ),
                      SettingsChoice<double>(
                        '快捷放大倍率',
                        value: config.shortcutZoomScale,
                        values: ReaderConfig.shortcutZoomScales,
                        labelOf: readerZoomScaleLabel,
                        onChanged: (value) => _save(
                          (current) =>
                              current.copyWith(shortcutZoomScale: value),
                        ),
                      ),
                      _toggle(
                        '封面单独显示',
                        '双页时首张独立，其余竖页配对。',
                        config.coverAlone,
                        (value) => _save(
                          (current) => current.copyWith(coverAlone: value),
                        ),
                      ),
                      _toggle(
                        '拆分横向跨页',
                        '单页模式按阅读方向显示左右半页。',
                        config.splitWidePages,
                        (value) => _save(
                          (current) => current.copyWith(splitWidePages: value),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _note('自动双页随窗口切换；横图独占。双页、连续滚动或旋转时不拆图。'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SettingsGroup(
                  title: '图片显示',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _toggle(
                        '自动裁白边',
                        null,
                        config.autoCrop,
                        (value) => _save(
                          (current) => current.copyWith(autoCrop: value),
                        ),
                      ),
                      SettingsLink(
                        '手动边距',
                        subtitle:
                            '左 ${(config.margins.left * 100).round()}% · 上 ${(config.margins.top * 100).round()}% · 右 ${(config.margins.right * 100).round()}% · 下 ${(config.margins.bottom * 100).round()}%',
                        onTap: () => _edit(
                          '手动边距',
                          (value) => CropMarginsEditor(
                            margins: value.margins,
                            onChanged: (margins) => _save(
                              (current) => current.copyWith(margins: margins),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _note('四边各可裁切 0–25%，仅影响显示，不修改原图。'),
                      SettingsLink(
                        '色彩调校',
                        subtitle: config.colorTuning.isOriginal ? '原图' : '已调校',
                        onTap: () => _editColors(config.colorTuning),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SettingsGroup(
                  title: '翻页与输入',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsChoice<int>(
                        '翻页动画时长',
                        value: PageTurnAnimDurationTile.effectiveDuration(
                          config.pageTurnAnimMs,
                        ),
                        values: PageTurnAnimDurationTile.options,
                        labelOf: PageTurnAnimDurationTile.labelOf,
                        onChanged: (value) => _save(
                          (current) => current.copyWith(pageTurnAnimMs: value),
                        ),
                      ),
                      SettingsLink(
                        '触区与手势',
                        onTap: () => _edit(
                          '触区与手势',
                          (value) => ReaderGestureSettings(
                            mapping: value.gestures,
                            onChanged: (mapping) => _save(
                              (current) => current.copyWith(gestures: mapping),
                            ),
                          ),
                        ),
                      ),
                      SettingsLink(
                        '键盘与外接输入',
                        onTap: () => _edit(
                          '键盘与外接输入',
                          (value) => ReaderKeyboardSettings(
                            mapping: value.keyboard,
                            isRtl: value.direction == ReadingDirection.rtl,
                            onChanged: (mapping) => _save(
                              (current) => current.copyWith(keyboard: mapping),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _note('默认翻页触区与方向键随阅读方向调整；自定义组合键按指定动作执行。'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SettingsGroup(
                  title: '阅读缓存',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const ReaderCacheControls(),
                      SettingsLink(
                        '清空页面缓存',
                        subtitle: '清理页面和书签主色缓存，保留漫画与阅读记录',
                        onTap: _clearCache,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    ),
  );

  Future<void> _clearCache() async {
    try {
      await ref.read(readerControllerProvider.notifier).clearPageCache();
      if (mounted) context.showSnackBar('已清空页面缓存');
    } catch (error) {
      if (mounted) context.showSnackBar('清理缓存失败：$error');
    }
  }

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );

  Widget _toggle(
    String title,
    String? subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) => AppSwitchRow(
    contentPadding: _rowPadding,
    borderRadius: const BorderRadius.all(Radius.circular(8)),
    title: Text(
      title,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 15),
    ),
    subtitle: subtitle == null ? null : Text(subtitle),
    value: value,
    onChanged: onChanged,
  );
}

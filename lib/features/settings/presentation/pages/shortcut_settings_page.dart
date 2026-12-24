import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/route_names.dart';
import '../../../../shared/shortcuts/app_shortcuts.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/settings_layout.dart';
import '../../../reader/domain/entities/reader_config.dart';
import '../../../reader/domain/entities/reader_keyboard.dart';
import '../../../reader/presentation/providers/reader_controller.dart';
import '../../../reader/presentation/settings/reader_input_settings.dart';

final _globalReaderConfigProvider = StreamProvider.autoDispose<ReaderConfig>(
  (ref) => ref
      .watch(readerConfigLocalProvider)
      .watch()
      .map((snapshot) => snapshot.config),
);

class ShortcutSettingsPage extends ConsumerStatefulWidget {
  const ShortcutSettingsPage({super.key});

  @override
  ConsumerState<ShortcutSettingsPage> createState() =>
      _ShortcutSettingsPageState();
}

class _ShortcutSettingsPageState extends ConsumerState<ShortcutSettingsPage> {
  bool _saving = false;

  Future<void> _write(Future<void> Function() update, {String? success}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await update();
      if (mounted && success != null) AppToast.success(context, success);
    } catch (_) {
      if (mounted) AppToast.error(context, '未能保存快捷键，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setReaderKeyboard(ReaderKeyboardMapping keyboard) {
    final store = ref.read(readerConfigLocalProvider);
    return _write(() => store.saveGlobalKeyboard(keyboard));
  }

  Future<void> _restoreDefaults() {
    final store = ref.read(readerConfigLocalProvider);
    final shortcuts = ref.read(appShortcutsProvider.notifier);
    return _write(() async {
      await store.saveGlobalKeyboard(const ReaderKeyboardMapping());
      await shortcuts.reset();
    }, success: '已恢复默认快捷键');
  }

  Future<void> _editShortcut(
    AppShortcut action,
    TargetPlatform platform,
  ) async {
    final shortcuts = ref.read(appShortcutsProvider);
    final binding = await showUiDialog<AppShortcutBinding>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _ShortcutCaptureDialog(
        action: action,
        platform: platform,
        conflictFor: (binding) =>
            shortcuts.conflictFor(action, binding, platform),
      ),
    );
    if (!mounted || binding == null) return;
    final notifier = ref.read(appShortcutsProvider.notifier);
    await _write(
      () => notifier.setBinding(action, binding, platform: platform),
    );
  }

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final shortcuts = ref.watch(appShortcutsProvider);
    final readerConfig = ref.watch(_globalReaderConfigProvider);
    final groups = {for (final action in AppShortcut.values) action.group};
    return SettingsScaffold(
      title: '快捷键',
      backRoute: AppRoutes.settings,
      body: AppPageList(
        maxContentWidth: 760,
        topPadding: 8,
        children: [
          SettingsGroup(
            child: SettingsLink(
              '恢复默认快捷键',
              key: const ValueKey('restore-shortcuts'),
              subtitle: '应用快捷键与全局阅读键位',
              onTap: _saving ? null : _restoreDefaults,
            ),
          ),
          for (final group in groups) ...[
            const SizedBox(height: 16),
            SettingsGroup(
              title: group,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final action in AppShortcut.values)
                    if (action.group == group)
                      SettingsLink(
                        action.label,
                        key: ValueKey('shortcut-${action.name}'),
                        value: shortcuts.labelFor(action, platform),
                        onTap: _saving
                            ? null
                            : () => _editShortcut(action, platform),
                      ),
                  if (group == AppShortcut.readerZoomWheel.group)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: readerConfig.when(
                        data: (config) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            Text(
                              '全局阅读键位。单书键位可在阅读器内单独设置。',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            ExcludeFocus(
                              excluding: _saving,
                              child: IgnorePointer(
                                ignoring: _saving,
                                child: ReaderKeyboardSettings(
                                  mapping: config.keyboard,
                                  isRtl:
                                      config.direction == ReadingDirection.rtl,
                                  onChanged: _setReaderKeyboard,
                                ),
                              ),
                            ),
                          ],
                        ),
                        loading: () => const Center(child: UiLoading()),
                        error: (_, _) => UiButton.ghost(
                          onPressed: () =>
                              ref.invalidate(_globalReaderConfigProvider),
                          child: const Text('读取阅读键位失败，点此重试'),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ShortcutCaptureDialog extends StatefulWidget {
  const _ShortcutCaptureDialog({
    required this.action,
    required this.platform,
    required this.conflictFor,
  });

  final AppShortcut action;
  final TargetPlatform platform;
  final AppShortcut? Function(AppShortcutBinding) conflictFor;

  @override
  State<_ShortcutCaptureDialog> createState() => _ShortcutCaptureDialogState();
}

class _ShortcutCaptureDialogState extends State<_ShortcutCaptureDialog> {
  AppShortcutBinding? _modifiers;
  String? _error;
  bool _finished = false;

  bool get _wheel =>
      widget.action == AppShortcut.thumbnailZoomWheel ||
      widget.action == AppShortcut.readerZoomWheel;

  void _accept(AppShortcutBinding? binding) {
    if (_finished || !mounted || binding == null) return;
    final conflict = widget.conflictFor(binding);
    if (conflict != null) {
      setState(() => _error = '该组合已用于「${conflict.label}」');
      return;
    }
    _finished = true;
    Navigator.pop(context, binding);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (widget.action.modifierOnly) {
      if (isShortcutModifier(event.logicalKey)) {
        final modifiers = AppShortcutBinding.captureModifiers();
        if (event is KeyDownEvent) _modifiers = modifiers;
        if (event is KeyUpEvent && modifiers == null) {
          _accept(_modifiers);
          _modifiers = null;
        }
      }
    } else if (event is KeyDownEvent) {
      _accept(AppShortcutBinding.capture(event, platform: widget.platform));
    }
    return KeyEventResult.handled;
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final modifiers = AppShortcutBinding.captureModifiers();
    if (modifiers == null) {
      setState(() => _error = '请按住修饰键再滚动');
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _accept(modifiers),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: _wheel ? _onSignal : null,
        child: UiDialog(
          title: Text(widget.action.label),
          constraints: const BoxConstraints(maxWidth: 420),
          description: Text(
            _wheel
                ? '按住要使用的修饰键，可以滚动鼠标滚轮或松开按键来保存。'
                : widget.action.modifierOnly
                ? '按住要使用的修饰键，松开后保存。'
                : '按下新的按键或组合键。',
          ),
          actions: [
            UiButton.ghost(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
          ],
          child: _error == null
              ? null
              : Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
        ),
      ),
    ),
  );
}

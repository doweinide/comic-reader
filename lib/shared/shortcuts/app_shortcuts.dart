import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error/exceptions.dart';
import '../../core/storage/storage_providers.dart';

enum AppShortcut {
  openSearch('通用', '打开搜索'),
  closeSearch('搜索', '关闭搜索'),
  searchMoveUp('搜索', '选中上方结果'),
  searchMoveDown('搜索', '选中下方结果'),
  searchMoveLeft('搜索', '选中左侧结果'),
  searchMoveRight('搜索', '选中右侧结果'),
  thumbnailZoomIn('缩略图', '放大缩略图'),
  thumbnailZoomOut('缩略图', '缩小缩略图'),
  thumbnailZoomWheel('缩略图', '滚轮缩放缩略图', '滚轮'),
  readerZoomWheel('阅读器', '滚轮缩放漫画页', '滚轮'),
  cancelShelfDrag('书架整理', '取消拖动排序'),
  characterSelectAll('角色整理', '全选画面'),
  characterCancelSelection('角色整理', '取消选择或框选'),
  characterToggleSelection('角色整理', '反选画面', '点击或框选'),
  characterExtendSelection('角色整理', '扩展选择范围', '点击或框选');

  const AppShortcut(this.group, this.label, [this.modifierSuffix]);

  final String group;
  final String label;
  final String? modifierSuffix;

  bool get modifierOnly => modifierSuffix != null;

  bool get _overlapsOtherKeyboardScopes =>
      this == openSearch || this == thumbnailZoomIn || this == thumbnailZoomOut;

  bool get _defaultAcceptsOtherModifiers =>
      this == cancelShelfDrag || this == characterCancelSelection;

  List<AppShortcutBinding> _defaults(TargetPlatform platform) {
    final mac = platform == TargetPlatform.macOS;
    return switch (this) {
      openSearch => [
        if (mac)
          const AppShortcutBinding(key: LogicalKeyboardKey.keyK, meta: true),
        const AppShortcutBinding(key: LogicalKeyboardKey.keyK, control: true),
        if (!mac)
          const AppShortcutBinding(key: LogicalKeyboardKey.keyK, meta: true),
      ],
      closeSearch || cancelShelfDrag || characterCancelSelection => [
        const AppShortcutBinding(key: LogicalKeyboardKey.escape),
      ],
      searchMoveUp => [
        const AppShortcutBinding(key: LogicalKeyboardKey.arrowUp),
      ],
      searchMoveDown => [
        const AppShortcutBinding(key: LogicalKeyboardKey.arrowDown),
      ],
      searchMoveLeft => [
        const AppShortcutBinding(key: LogicalKeyboardKey.arrowLeft),
      ],
      searchMoveRight => [
        const AppShortcutBinding(key: LogicalKeyboardKey.arrowRight),
      ],
      thumbnailZoomIn => _zoomKeys(true, mac),
      thumbnailZoomOut => _zoomKeys(false, mac),
      thumbnailZoomWheel => [
        if (mac) const AppShortcutBinding(alt: true),
        if (!mac) const AppShortcutBinding(control: true),
      ],
      readerZoomWheel => [
        if (mac) const AppShortcutBinding(alt: true),
        const AppShortcutBinding(control: true),
        const AppShortcutBinding(meta: true),
      ],
      characterSelectAll => [
        if (mac)
          const AppShortcutBinding(key: LogicalKeyboardKey.keyA, meta: true),
        const AppShortcutBinding(key: LogicalKeyboardKey.keyA, control: true),
        if (!mac)
          const AppShortcutBinding(key: LogicalKeyboardKey.keyA, meta: true),
      ],
      characterToggleSelection => [
        if (mac) const AppShortcutBinding(meta: true),
        const AppShortcutBinding(control: true),
        if (!mac) const AppShortcutBinding(meta: true),
      ],
      characterExtendSelection => [const AppShortcutBinding(shift: true)],
    };
  }

  static List<AppShortcutBinding> _zoomKeys(bool increase, bool mac) => [
    for (final alt in [if (mac) true, false])
      for (final shift in const [false, true]) ...[
        AppShortcutBinding(
          key: increase ? LogicalKeyboardKey.add : LogicalKeyboardKey.minus,
          physicalKey: alt
              ? (increase
                    ? PhysicalKeyboardKey.equal
                    : PhysicalKeyboardKey.minus)
              : null,
          control: !alt,
          alt: alt,
          shift: shift,
        ),
        if (increase && !alt)
          AppShortcutBinding(
            key: LogicalKeyboardKey.equal,
            control: true,
            shift: shift,
          ),
        AppShortcutBinding(
          key: increase
              ? LogicalKeyboardKey.numpadAdd
              : LogicalKeyboardKey.numpadSubtract,
          control: !alt,
          alt: alt,
          shift: shift,
        ),
      ],
  ];
}

class AppShortcutBinding {
  const AppShortcutBinding({
    this.key,
    this.physicalKey,
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
  });

  final LogicalKeyboardKey? key;
  final PhysicalKeyboardKey? physicalKey;
  final bool control, alt, shift, meta;

  bool _matchesModifiers(
    HardwareKeyboard keyboard, {
    bool allowExtra = false,
  }) =>
      (allowExtra && !control || control == keyboard.isControlPressed) &&
      (allowExtra && !alt || alt == keyboard.isAltPressed) &&
      (allowExtra && !shift || shift == keyboard.isShiftPressed) &&
      (allowExtra && !meta || meta == keyboard.isMetaPressed);

  bool _matchesKey(
    KeyEvent event,
    HardwareKeyboard state, {
    bool allowExtra = false,
  }) =>
      key != null &&
      (event.logicalKey == key || event.physicalKey == physicalKey) &&
      _matchesModifiers(state, allowExtra: allowExtra);

  static AppShortcutBinding? capture(
    KeyEvent event, {
    required TargetPlatform platform,
  }) {
    if (event is! KeyDownEvent || isShortcutModifier(event.logicalKey)) {
      return null;
    }
    final keyboard = HardwareKeyboard.instance;
    final usePhysical =
        platform == TargetPlatform.macOS && keyboard.isAltPressed;
    final key = usePhysical
        ? switch (event.physicalKey) {
            PhysicalKeyboardKey.equal when keyboard.isShiftPressed =>
              LogicalKeyboardKey.add,
            PhysicalKeyboardKey.equal => LogicalKeyboardKey.equal,
            PhysicalKeyboardKey.minus => LogicalKeyboardKey.minus,
            _ => event.logicalKey,
          }
        : event.logicalKey;
    return AppShortcutBinding(
      key: key,
      physicalKey: usePhysical ? event.physicalKey : null,
      control: keyboard.isControlPressed,
      alt: keyboard.isAltPressed,
      shift: keyboard.isShiftPressed,
      meta: keyboard.isMetaPressed,
    );
  }

  static AppShortcutBinding? captureModifiers() {
    final keyboard = HardwareKeyboard.instance;
    final binding = AppShortcutBinding(
      control: keyboard.isControlPressed,
      alt: keyboard.isAltPressed,
      shift: keyboard.isShiftPressed,
      meta: keyboard.isMetaPressed,
    );
    return binding._hasModifier ? binding : null;
  }

  bool get _hasModifier => control || alt || shift || meta;

  bool _sameModifiers(AppShortcutBinding other) =>
      control == other.control &&
      alt == other.alt &&
      shift == other.shift &&
      meta == other.meta;

  bool _conflicts(AppShortcutBinding other, {required bool allowExtra}) =>
      (allowExtra
          ? (!other.control || control) &&
                (!other.alt || alt) &&
                (!other.shift || shift) &&
                (!other.meta || meta)
          : _sameModifiers(other)) &&
      (key == other.key ||
          (physicalKey != null && physicalKey == other.physicalKey));

  String label(TargetPlatform platform) => [
    if (control) 'Ctrl',
    if (alt) platform == TargetPlatform.macOS ? 'Option' : 'Alt',
    if (shift) 'Shift',
    if (meta) platform == TargetPlatform.macOS ? '⌘' : 'Meta',
    if (key case final key?)
      switch (key) {
        LogicalKeyboardKey.escape => 'Esc',
        LogicalKeyboardKey.arrowUp => '↑',
        LogicalKeyboardKey.arrowDown => '↓',
        LogicalKeyboardKey.arrowLeft => '←',
        LogicalKeyboardKey.arrowRight => '→',
        _ => key.keyLabel,
      },
  ].join(' + ');

  Map<String, Object> _toJson() => {
    if (key case final key?) 'key': key.keyId,
    if (physicalKey case final key?) 'physicalKey': key.usbHidUsage,
    if (control) 'control': true,
    if (alt) 'alt': true,
    if (shift) 'shift': true,
    if (meta) 'meta': true,
  };

  static AppShortcutBinding? _fromJson(Object? value, AppShortcut action) {
    if (value is! Map) return null;
    final keyId = value['key'];
    final physicalKeyId = value['physicalKey'];
    if (!action.modifierOnly && (keyId is! int || keyId <= 0)) return null;
    final binding = AppShortcutBinding(
      key: action.modifierOnly ? null : LogicalKeyboardKey(keyId as int),
      physicalKey:
          !action.modifierOnly && physicalKeyId is int && physicalKeyId > 0
          ? PhysicalKeyboardKey(physicalKeyId)
          : null,
      control: value['control'] == true,
      alt: value['alt'] == true,
      shift: value['shift'] == true,
      meta: value['meta'] == true,
    );
    return action.modifierOnly && !binding._hasModifier ? null : binding;
  }
}

bool isShortcutModifier(LogicalKeyboardKey key) => const [
  LogicalKeyboardKey.control,
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.alt,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.altGraph,
  LogicalKeyboardKey.shift,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.meta,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
].contains(key);

class AppShortcutSettings {
  const AppShortcutSettings() : _overrides = const {};
  AppShortcutSettings._(Map<AppShortcut, AppShortcutBinding> overrides)
    : _overrides = Map.unmodifiable(overrides);

  final Map<AppShortcut, AppShortcutBinding> _overrides;

  List<AppShortcutBinding> _bindings(
    AppShortcut action,
    TargetPlatform platform,
  ) => switch (_overrides[action]) {
    final binding? => [binding],
    null => action._defaults(platform),
  };

  bool matchesKey(
    AppShortcut action,
    KeyEvent event,
    TargetPlatform platform,
  ) =>
      (event is KeyDownEvent || event is KeyRepeatEvent) &&
      _bindings(action, platform).any(
        (binding) => binding._matchesKey(
          event,
          HardwareKeyboard.instance,
          allowExtra: _allowsExtraModifiers(action),
        ),
      );

  bool _allowsExtraModifiers(AppShortcut action) =>
      action._defaultAcceptsOtherModifiers && !_overrides.containsKey(action);

  bool matchesModifiers(
    AppShortcut action,
    TargetPlatform platform, {
    bool allowExtra = false,
  }) =>
      action.modifierOnly &&
      _bindings(action, platform).any(
        (binding) => binding._matchesModifiers(
          HardwareKeyboard.instance,
          allowExtra: allowExtra,
        ),
      );

  String labelFor(AppShortcut action, TargetPlatform platform) {
    final chord = _bindings(action, platform).first.label(platform);
    return action.modifierSuffix == null
        ? chord
        : '$chord + ${action.modifierSuffix}';
  }

  AppShortcut? conflictFor(
    AppShortcut action,
    AppShortcutBinding binding,
    TargetPlatform platform,
  ) => AppShortcut.values.where((other) {
    if (other == action || action.modifierOnly != other.modifierOnly) {
      return false;
    }
    final overlap =
        other.group == action.group ||
        other._overlapsOtherKeyboardScopes ||
        action._overlapsOtherKeyboardScopes;
    return overlap &&
        _bindings(other, platform).any(
          (existing) => binding._conflicts(
            existing,
            allowExtra: _allowsExtraModifiers(other),
          ),
        );
  }).firstOrNull;

  static AppShortcutSettings _load(String? raw) {
    if (raw == null) return const AppShortcutSettings();
    try {
      final values = jsonDecode(raw);
      if (values is! Map) return const AppShortcutSettings();
      return AppShortcutSettings._({
        for (final action in AppShortcut.values)
          action: ?AppShortcutBinding._fromJson(values[action.name], action),
      });
    } on FormatException {
      return const AppShortcutSettings();
    }
  }
}

final appShortcutsProvider =
    NotifierProvider<AppShortcutsNotifier, AppShortcutSettings>(
      AppShortcutsNotifier.new,
    );

class AppShortcutsNotifier extends Notifier<AppShortcutSettings> {
  static const _storageKey = 'app_shortcuts_v1';
  Future<void> _pendingWrite = Future<void>.value();
  int _generation = 0;

  @override
  AppShortcutSettings build() {
    final storage = ref.watch(localStorageProvider);
    ref.onDispose(() => _generation++);
    return AppShortcutSettings._load(storage.getString(_storageKey));
  }

  Future<void> setBinding(
    AppShortcut action,
    AppShortcutBinding binding, {
    TargetPlatform? platform,
  }) => _write((current) {
    if (action.modifierOnly != (binding.key == null) ||
        (action.modifierOnly && !binding._hasModifier)) {
      throw ArgumentError.value(binding, 'binding', '快捷键类型不匹配');
    }
    final conflict = current.conflictFor(
      action,
      binding,
      platform ?? defaultTargetPlatform,
    );
    if (conflict != null) {
      throw CacheException(message: '此组合已用于「${conflict.label}」');
    }
    return AppShortcutSettings._({...current._overrides, action: binding});
  });

  Future<void> reset() => _write((_) => const AppShortcutSettings());

  Future<void> _write(AppShortcutSettings Function(AppShortcutSettings) next) {
    final storage = ref.read(localStorageProvider);
    final generation = _generation;
    final result = _pendingWrite.then((_) async {
      if (generation != _generation) return;
      final updated = next(state);
      final saved = await (updated._overrides.isEmpty
          ? storage.remove(_storageKey)
          : storage.setString(
              _storageKey,
              jsonEncode({
                for (final entry in updated._overrides.entries)
                  entry.key.name: entry.value._toJson(),
              }),
            ));
      if (!saved) throw const CacheException(message: '保存快捷键失败');
      if (generation == _generation) state = updated;
    });
    _pendingWrite = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Provides live app bindings to input widgets, including those outside a
/// feature's ProviderScope. Standalone widgets use the platform defaults.
class AppShortcutScope extends InheritedWidget {
  const AppShortcutScope({
    super.key,
    required this.settings,
    required super.child,
  });

  final AppShortcutSettings settings;

  static AppShortcutSettings of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppShortcutScope>()
          ?.settings ??
      const AppShortcutSettings();

  @override
  bool updateShouldNotify(AppShortcutScope oldWidget) =>
      settings != oldWidget.settings;
}

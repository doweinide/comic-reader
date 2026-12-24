import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/shortcuts/app_shortcuts.dart';
import '../domain/entities/reader_gesture.dart';
import '../domain/entities/reader_keyboard.dart';

bool matchesReaderZoomWheel(BuildContext context) => AppShortcutScope.of(
  context,
).matchesModifiers(AppShortcut.readerZoomWheel, Theme.of(context).platform);

List<ReaderKeyBinding> readerKeyBindings(
  ReaderKeyboardMapping mapping, {
  required bool isRtl,
}) {
  final defaults = [
    ReaderKeyBinding(
      keyId: LogicalKeyboardKey.arrowLeft.keyId,
      action: ReaderAction.previousPage.forDirection(isRtl: isRtl),
    ),
    ReaderKeyBinding(
      keyId: LogicalKeyboardKey.arrowRight.keyId,
      action: ReaderAction.nextPage.forDirection(isRtl: isRtl),
    ),
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.pageDown,
    ])
      ReaderKeyBinding(keyId: key.keyId, action: ReaderAction.nextPage),
    for (final key in [LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.pageUp])
      ReaderKeyBinding(keyId: key.keyId, action: ReaderAction.previousPage),
    ReaderKeyBinding(
      keyId: LogicalKeyboardKey.home.keyId,
      action: ReaderAction.previousChapter,
    ),
    ReaderKeyBinding(
      keyId: LogicalKeyboardKey.end.keyId,
      action: ReaderAction.nextChapter,
    ),
  ];
  final result = {for (final binding in defaults) binding.chord: binding};
  for (final binding in mapping.overrides) {
    result[binding.chord] = binding;
  }
  return result.values.toList(growable: false);
}

ReaderKeyBinding readerBindingForEvent(
  KeyEvent event, {
  ReaderAction action = ReaderAction.none,
}) {
  final keyboard = HardwareKeyboard.instance;
  return ReaderKeyBinding(
    keyId: event.logicalKey.keyId,
    action: action,
    control: keyboard.isControlPressed,
    shift: keyboard.isShiftPressed,
    alt: keyboard.isAltPressed,
    meta: keyboard.isMetaPressed,
  );
}

bool isReaderModifier(LogicalKeyboardKey key) => {
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
}.contains(key);

String readerKeyLabel(ReaderKeyBinding binding) {
  final key = LogicalKeyboardKey.findKeyByKeyId(binding.keyId);
  final label = key == LogicalKeyboardKey.space
      ? 'Space'
      : key?.keyLabel ?? 'Key ${binding.keyId}';
  return [
    if (binding.control) 'Ctrl',
    if (binding.alt) 'Alt',
    if (binding.shift) 'Shift',
    if (binding.meta) '⌘ / Meta',
    label,
  ].join(' + ');
}

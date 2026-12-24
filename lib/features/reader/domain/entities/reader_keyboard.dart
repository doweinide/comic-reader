import 'reader_gesture.dart';

/// 纯数据键位；keyId 使用 Flutter 的稳定 logicalKey ID，不依赖 Flutter 类型。
class ReaderKeyBinding {
  const ReaderKeyBinding({
    required this.keyId,
    required this.action,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  final int keyId;
  final ReaderAction action;
  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  String get chord => '$keyId:$control:$shift:$alt:$meta';

  ReaderKeyBinding withAction(ReaderAction action) => ReaderKeyBinding(
    keyId: keyId,
    action: action,
    control: control,
    shift: shift,
    alt: alt,
    meta: meta,
  );

  Map<String, dynamic> toJson() => {
    'keyId': keyId,
    'action': action.name,
    'control': control,
    'shift': shift,
    'alt': alt,
    'meta': meta,
  };

  static ReaderKeyBinding? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['keyId'];
    if (id is! int || id <= 0) return null;
    final action = ReaderAction.values.where((a) => a.name == value['action']);
    if (action.isEmpty) return null;
    return ReaderKeyBinding(
      keyId: id,
      action: action.first,
      control: value['control'] == true,
      shift: value['shift'] == true,
      alt: value['alt'] == true,
      meta: value['meta'] == true,
    );
  }
}

/// 缺少的组合继续使用默认键位；none 可显式禁用默认组合。
class ReaderKeyboardMapping {
  const ReaderKeyboardMapping({this.overrides = const []});

  final List<ReaderKeyBinding> overrides;

  ReaderKeyboardMapping set(ReaderKeyBinding binding) => ReaderKeyboardMapping(
    overrides: [
      for (final current in overrides)
        if (current.chord != binding.chord) current,
      binding,
    ],
  );

  Map<String, dynamic> toJson() => {
    'overrides': [for (final binding in overrides) binding.toJson()],
  };

  factory ReaderKeyboardMapping.fromJson(Map<String, dynamic> json) {
    final data = json['overrides'];
    var mapping = const ReaderKeyboardMapping();
    if (data is List) {
      for (final value in data) {
        final binding = ReaderKeyBinding.fromJson(value);
        if (binding != null) mapping = mapping.set(binding);
      }
    }
    return mapping;
  }
}

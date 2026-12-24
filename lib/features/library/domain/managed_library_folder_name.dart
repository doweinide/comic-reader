import 'dart:convert';

final _invalidCharacter = RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]');
final _reservedName = RegExp(
  r'^(?:CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[1-9¹²³]|LPT[1-9¹²³])$',
  caseSensitive: false,
);

/// Validates the name of a portable library folder after trimming outer space.
String? validateManagedLibraryFolderName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '请输入书库名称';
  if (trimmed.endsWith('.') || _invalidCharacter.hasMatch(trimmed)) {
    return '书库名称不能包含路径分隔符、非法字符或以句点结尾';
  }
  final basename = trimmed.split('.').first.trimRight();
  if (_reservedName.hasMatch(basename)) return '书库名称不能使用系统保留名称';
  if (utf8.encode(trimmed).length > 255) return '书库名称过长';
  return null;
}

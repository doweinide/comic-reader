import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

typedef ImageFileSave =
    Future<String?> Function({
      required String dialogTitle,
      required String name,
      required String extension,
      required Uint8List bytes,
    });

Future<String?> saveImageFile({
  required String dialogTitle,
  required String name,
  required String extension,
  required Uint8List bytes,
}) => FilePicker.saveFile(
  dialogTitle: dialogTitle,
  fileName: name,
  type: FileType.custom,
  allowedExtensions: [extension],
  bytes: bytes,
);

String safeImageFileTitle(String value) {
  final clean = value
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  final short = String.fromCharCodes(clean.runes.take(80));
  return short.isEmpty ? 'comic' : short;
}

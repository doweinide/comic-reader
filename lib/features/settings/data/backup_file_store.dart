import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../domain/library_backup.dart';

/// The system picker owns access to the chosen document. No grants are backed up.
class BackupFileStore {
  Future<bool> save(LibraryBackup backup) async {
    final date = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    final path = await FilePicker.saveFile(
      dialogTitle: '导出漫画元数据备份',
      fileName: 'comic-reader-backup-$date.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: Uint8List.fromList(utf8.encode(backup.encode())),
    );
    return path != null;
  }

  Future<LibraryBackup?> pick() async {
    final result = await FilePicker.pickFiles(
      dialogTitle: '选择漫画元数据备份',
      type: FileType.custom,
      allowedExtensions: ['json'],
      withReadStream: true,
    );
    if (result == null) return null;
    final file = result.files.single;
    if (file.size > LibraryBackup.maxBytes) {
      throw const FormatException('备份超过 32 MiB 限制');
    }
    final stream =
        file.readStream ??
        (file.path == null || file.path!.startsWith('content://')
            ? null
            : File(file.path!).openRead());
    if (stream == null) throw const FileSystemException('无法读取所选备份');
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > LibraryBackup.maxBytes) {
        throw const FormatException('备份超过 32 MiB 限制');
      }
      bytes.add(chunk);
    }
    return LibraryBackup.parse(utf8.decode(bytes.takeBytes()));
  }
}

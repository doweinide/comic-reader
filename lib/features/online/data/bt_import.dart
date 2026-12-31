import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';

import '../../../core/error/exceptions.dart';
import '../../files/domain/contracts/archive_import_service.dart';
import '../../files/domain/contracts/file_system_service.dart';
import '../../files/domain/entities/file_entry.dart';
import '../../files/domain/utils/comic_file_rules.dart';
import 'bt_catalog.dart';
import 'online_http.dart';
import 'qbittorrent.dart';

Future<Uint8List?> pickBtTorrent() async {
  final result = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['torrent'],
    withReadStream: true,
    withData: false,
    dialogTitle: '选择种子文件',
  );
  if (result == null) return null;
  final file = result.files.single;
  const invalid = ParseException(message: '请选择 8 MB 以内的 .torrent 文件');
  if (file.size > maxTorrentBytes ||
      !file.name.toLowerCase().endsWith('.torrent')) {
    throw invalid;
  }
  final stream =
      file.readStream ??
      (file.bytes != null
          ? Stream.value(file.bytes!)
          : file.path != null
          ? File(file.path!).openRead()
          : null);
  if (stream == null) throw invalid;
  final data = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    if (data.length + chunk.length > maxTorrentBytes) throw invalid;
    data.add(chunk);
  }
  return data.takeBytes();
}

/// The server's save_path is never a local capability. Only open a file
/// explicitly picked on this device, or an archive in a fresh temp directory.
class BtImport {
  BtImport(this.client, this.fs, this.archives);

  final QBittorrent client;
  final FileSystemService fs;
  final ArchiveImportService archives;
  static const _mismatch = ParseException(message: '文件名或大小与所选卷不符，请核对文件');
  static const _notReady = ParseException(message: '卷尚未完整下载或任务已变更，请刷新后重试');
  static const _maxPage = 32 * 1024 * 1024;

  Future<int?> open(
    BtTask task,
    BtVolume selected, {
    required CancelToken token,
    required void Function(double) progress,
    required Future<int> Function(String) import,
  }) async {
    final latest = await client.current(task);
    final catalog = await client.files(latest);
    final volume = catalog.volumes
        .where((v) => v.key == selected.key)
        .firstOrNull;
    if (!latest.canRead ||
        volume == null ||
        !volume.ready ||
        volume.path != selected.path ||
        volume.size != selected.size ||
        volume.images != selected.images) {
      throw _notReady;
    }
    if (volume.images && volume.files.any((file) => file.size > _maxPage)) {
      throw const ParseException(message: '散图单页不能超过 32 MB');
    }
    if (token.isCancelled) return null;
    final local = <String, String>{};
    if (!client.direct) {
      if (!volume.images) {
        final paths = await archives.pickArchives();
        if (paths.isEmpty || token.isCancelled) return null;
        final file = paths.length == 1 ? await fs.stat(paths.single) : null;
        if (file == null ||
            file.name != volume.files.single.name ||
            file.size != volume.size) {
          throw _mismatch;
        }
        return token.isCancelled ? null : await import(file.path);
      }
      final folder = await fs.pickDirectory();
      if (folder == null || token.isCancelled) return null;
      final entries = await fs.listDirectory(folder);
      final pages = {for (final f in volume.files) f.name: f.size};
      for (final entry in entries) {
        if (entry.type != FileEntryType.directory &&
            pages[entry.name] == entry.size) {
          if (local.containsKey(entry.name)) throw _mismatch;
          local[entry.name] = entry.path;
        }
      }
      if (local.length != volume.files.length) throw _mismatch;
    }

    var transferred = 0;
    final clock = Stopwatch()..start();
    Stream<List<int>> read(BtFile file) async* {
      if (token.isCancelled) throw _notReady;
      final stream = client.direct
          ? await client.download(latest, file, token)
          : Stream.value(await fs.readFile(local[file.name]!));
      var count = 0;
      await for (final bytes in stream) {
        count += bytes.length;
        if (token.isCancelled || count > file.size) throw _mismatch;
        yield bytes;
        transferred += bytes.length;
        if (clock.elapsedMilliseconds >= 120 || transferred == volume.size) {
          progress(transferred / volume.size);
          clock.reset();
        }
      }
      if (count != file.size) throw _mismatch;
    }

    final dir = await Directory.systemTemp.createTemp('comic-bt-');
    try {
      final path = '${dir.path}/${_name(volume)}';
      if (volume.images) {
        // Fixed times and stable page names preserve archive identity on reimport.
        final encoder = ZipFileEncoder()
          ..create(path, modified: DateTime(2000));
        try {
          var page = 0;
          for (final file in volume.files) {
            final bytes = BytesBuilder(copy: false);
            await read(file).forEach(bytes.add);
            final extension = file.name.split('.').last.toLowerCase();
            final name = '${(++page).toString().padLeft(5, '0')}.$extension';
            encoder.addArchiveFile(
              ArchiveFile.bytes(
                name,
                OnlineHttp.checkedImage(bytes.takeBytes()),
              )..compression = CompressionType.none,
            );
          }
        } finally {
          await encoder.close();
        }
      } else {
        final output = await File(path).open(mode: FileMode.write);
        try {
          await for (final chunk in read(volume.files.single)) {
            await output.writeFrom(chunk);
          }
        } finally {
          await output.close();
        }
      }
      return token.isCancelled ? null : await import(path);
    } finally {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  String _name(BtVolume volume) {
    final base = volume.path.replaceAll('\\', '/').split('/').last;
    final extension = volume.images
        ? '.cbz'
        : '.${ComicFileRules.archiveExtension(base)}';
    var title = volume.images
        ? base
        : ComicFileRules.stripArchiveExtension(base);
    title = title.replaceAll(RegExp(r'[\x00-\x1f\x7f:*?"<>|]'), '_').trim();
    title = String.fromCharCodes(
      title.runes.take(56),
    ).replaceFirst(RegExp(r'^[. ]+'), '');
    if (title.isEmpty ||
        RegExp(
          r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)',
          caseSensitive: false,
        ).hasMatch(title)) {
      title = '漫画卷-${volume.key}';
    }
    return '$title$extension';
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/files/domain/utils/comic_file_rules.dart';

const _filesChannel = MethodChannel('comic_reader/files');

Future<String?> pickMacOSDirectory({
  required String title,
  String? initialDirectory,
}) => _filesChannel.invokeMethod<String>('pickDirectory', {
  'title': title,
  'initialDirectory': ?initialDirectory,
});

Future<List<String>> pickMacOSImportDirectories() async =>
    await _filesChannel.invokeListMethod<String>('pickImportDirectories', {
      'title': '选择漫画文件夹',
    }) ??
    const [];

/// Renames a directory within its parent without replacing any target entry.
Future<void> renameManagedDirectory({
  required String source,
  required String destination,
}) async {
  if (source.contains('\x00') || destination.contains('\x00')) {
    throw const FileSystemException('书库目录路径无效');
  }
  final from = Directory(source).absolute;
  final to = Directory(destination).absolute;
  if (from.parent.path != to.parent.path) {
    throw const FileSystemException('书库目录必须在原父目录下改名');
  }
  if (Platform.isMacOS) {
    try {
      await _filesChannel.invokeMethod<void>('renameManagedDirectory', {
        'source': from.path,
        'destination': to.path,
      });
      return;
    } on MissingPluginException {
      // An older Runner can still host updated Dart code after hot reload.
      // Use the same no-replace Darwin syscall without a channel round trip.
    } on PlatformException catch (error) {
      final errno = error.details;
      if (errno is int) {
        _throwPosixDirectoryRenameError(to.path, errno, error.message ?? '');
      }
      throw FileSystemException(error.message ?? '无法重命名书库目录', to.path);
    }
  }
  final sourceType = await FileSystemEntity.type(from.path, followLinks: false);
  if (sourceType != FileSystemEntityType.directory) {
    if (sourceType == FileSystemEntityType.notFound && Platform.isMacOS) {
      // type() conflates access failures with missing files.
      await from.resolveSymbolicLinks();
    }
    throw FileSystemException('找不到书库目录', from.path);
  }
  if (Platform.isWindows) {
    // Dart's Windows directory rename rejects an occupied destination.
    await from.rename(to.path);
    return;
  }
  if (Platform.isMacOS || Platform.isLinux) {
    _renamePosixDirectory(from.path, to.path);
    return;
  }
  throw UnsupportedError('当前平台不支持安全重命名书库目录');
}

Never _throwPosixDirectoryRenameError(
  String destination,
  int errno,
  String detail,
) {
  final error = OSError(detail, errno);
  switch (errno) {
    case 1 || 13:
      throw PathAccessException(destination, error, '没有书库父目录的写入权限');
    case 17:
      throw PathExistsException(destination, error, '已存在同名文件或文件夹');
    default:
      throw FileSystemException('无法重命名书库目录', destination, error);
  }
}

void _renamePosixDirectory(String source, String destination) {
  final macOS = Platform.isMacOS;
  final libc = ffi.DynamicLibrary.process();
  final symbol = macOS ? 'renamex_np' : 'renameat2';
  if (!libc.providesSymbol(symbol)) {
    throw UnsupportedError('当前系统不支持安全重命名书库目录');
  }
  final int Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>) rename;
  if (macOS) {
    const noReplace = 0x00000004; // RENAME_EXCL
    final renameExclusive = libc
        .lookupFunction<_RenameExclusiveNative, _RenameExclusive>(symbol);
    rename = (from, to) => renameExclusive(from, to, noReplace);
  } else {
    const workingDirectory = -100; // AT_FDCWD
    const noReplace = 1; // RENAME_NOREPLACE
    final renameAt = libc.lookupFunction<_RenameAtNative, _RenameAt>(symbol);
    rename = (from, to) =>
        renameAt(workingDirectory, from, workingDirectory, to, noReplace);
  }
  final errorLocation = libc
      .lookupFunction<
        ffi.Pointer<ffi.Int> Function(),
        ffi.Pointer<ffi.Int> Function()
      >(macOS ? '__error' : '__errno_location');
  final oldName = utf8.encode('$source\x00');
  final newName = utf8.encode('$destination\x00');
  final length = oldName.length + newName.length;
  final names = _allocate(length);
  if (names == ffi.nullptr) {
    throw FileSystemException('无法分配书库路径缓冲区', destination);
  }
  try {
    names.asTypedList(length)
      ..setAll(0, oldName)
      ..setAll(oldName.length, newName);
    final errno = errorLocation();
    final result = rename(names, names + oldName.length);
    if (result != 0) {
      _throwPosixDirectoryRenameError(destination, errno.value, '');
    }
  } finally {
    _release(names);
  }
}

final _allocate = ffi.DynamicLibrary.process()
    .lookupFunction<
      ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr),
      ffi.Pointer<ffi.Uint8> Function(int)
    >('malloc');
final _release = ffi.DynamicLibrary.process()
    .lookupFunction<
      ffi.Void Function(ffi.Pointer<ffi.Uint8>),
      void Function(ffi.Pointer<ffi.Uint8>)
    >('free');

// Darwin 的 timeval 由 time_t 和 suseconds_t 组成，数组步长由原生对齐决定。
final class _DarwinTimeval extends ffi.Struct {
  @ffi.Long()
  external int seconds;

  @ffi.Int32()
  external int micros;

  void setTime(DateTime value) {
    final us = value.microsecondsSinceEpoch;
    micros = us % Duration.microsecondsPerSecond;
    seconds = (us - micros) ~/ Duration.microsecondsPerSecond;
  }
}

final _setDarwinTimes = ffi.DynamicLibrary.process()
    .lookupFunction<
      ffi.Int Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<_DarwinTimeval>),
      int Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<_DarwinTimeval>)
    >('utimes');

/// 文件清单按毫秒比较。Darwin 上 Dart 的 setLastModified 会丢弃小数秒，
/// 使刚接收的图片在下一轮被反复下载。只处理本机托管目录里的文件。
Future<void> setSyncedFileTime(File file, DateTime modified) async {
  if (!(Platform.isMacOS || Platform.isIOS) ||
      modified.millisecondsSinceEpoch % 1000 == 0) {
    return file.setLastModified(modified);
  }
  final path = file.absolute.path;
  if (path.contains('\x00')) throw const FileSystemException('文件路径无效');
  final accessed = (await file.stat()).accessed;
  final name = utf8.encode('$path\x00');
  final offset = 2 * ffi.sizeOf<_DarwinTimeval>();
  final buffer = _allocate(offset + name.length);
  if (buffer == ffi.nullptr) throw FileSystemException('无法分配文件时间缓冲区', path);
  try {
    final times = buffer.cast<_DarwinTimeval>();
    times[0].setTime(accessed);
    times[1].setTime(modified);
    final filename = buffer + offset;
    filename.asTypedList(name.length).setAll(0, name);
    if (_setDarwinTimes(filename, times) != 0) {
      throw FileSystemException('无法保留文件修改时间', path);
    }
  } finally {
    _release(buffer);
  }
}

typedef _RenameExclusiveNative =
    ffi.Int Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.Pointer<ffi.Uint8>,
      ffi.UnsignedInt,
    );
typedef _RenameExclusive =
    int Function(ffi.Pointer<ffi.Uint8>, ffi.Pointer<ffi.Uint8>, int);
typedef _RenameAtNative =
    ffi.Int Function(
      ffi.Int,
      ffi.Pointer<ffi.Uint8>,
      ffi.Int,
      ffi.Pointer<ffi.Uint8>,
      ffi.UnsignedInt,
    );
typedef _RenameAt =
    int Function(int, ffi.Pointer<ffi.Uint8>, int, ffi.Pointer<ffi.Uint8>, int);

/// A native copy whose temporary access remains valid until [complete].
class PlatformOpenFile {
  const PlatformOpenFile({
    required this.id,
    required this.path,
    this.originalPath,
    this.error,
  });
  final String id;
  final String path;
  final String? originalPath;
  final String? error;
}

abstract class PlatformFileBridge {
  Stream<void> get filesChanged;
  Future<List<PlatformOpenFile>> takePendingFiles();
  Future<void> complete(String id);

  /// True means a system sharing sheet was presented, not that a recipient sent it.
  Future<bool> shareFile(String path, {required String mimeType});

  /// Show the comic directory, or the containing directory for an archive.
  Future<bool> openSourceFolder(String path);
  Future<void> dispose();
}

/// Windows supplies document paths through its existing Dart entrypoint arguments.
final platformLaunchArgumentsProvider = Provider<List<String>>(
  (ref) => const [],
);

final platformFileBridgeProvider = Provider<PlatformFileBridge>((ref) {
  final bridge = MethodChannelPlatformFileBridge(
    launchArguments: ref.watch(platformLaunchArgumentsProvider),
  );
  ref.onDispose(() => unawaited(bridge.dispose()));
  return bridge;
});

class MethodChannelPlatformFileBridge implements PlatformFileBridge {
  MethodChannelPlatformFileBridge({
    this.channel = _filesChannel,
    List<String> launchArguments = const [],
  }) {
    for (final (index, argument) in launchArguments.indexed) {
      final uri = Uri.tryParse(argument);
      final path = uri?.scheme == 'file' ? uri!.toFilePath() : argument;
      if (path.startsWith('-')) continue;
      if (ComicFileRules.isArchivePath(path)) {
        _launchFiles.add(PlatformOpenFile(id: 'launch-$index', path: path));
      }
    }
    channel.setMethodCallHandler((call) async {
      if (call.method == 'filesChanged' && !_closed) _changes.add(null);
    });
  }

  final MethodChannel channel;
  final _changes = StreamController<void>.broadcast();
  final List<PlatformOpenFile> _launchFiles = [];
  bool _closed = false;

  @override
  Stream<void> get filesChanged => _changes.stream;

  @override
  Future<List<PlatformOpenFile>> takePendingFiles() async {
    List<dynamic> raw;
    try {
      raw = await channel.invokeListMethod<dynamic>('takePendingFiles') ?? [];
    } on MissingPluginException {
      raw = [];
    }
    return [
      ..._launchFiles,
      for (final item in raw)
        if (item is Map && item['id'] is String && item['path'] is String)
          PlatformOpenFile(
            id: item['id'] as String,
            path: item['path'] as String,
            originalPath: item['originalPath'] as String?,
            error: item['error'] as String?,
          ),
    ];
  }

  @override
  Future<void> complete(String id) async {
    if (id.startsWith('launch-')) {
      _launchFiles.removeWhere((file) => file.id == id);
      return;
    }
    await channel.invokeMethod<void>('complete', {'id': id});
  }

  @override
  Future<bool> shareFile(String path, {required String mimeType}) async {
    try {
      return await channel.invokeMethod<bool>('shareFile', {
            'path': path,
            'mimeType': mimeType,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openSourceFolder(String path) async {
    if (Platform.isLinux) {
      if (!path.startsWith('/')) return false;
      final type = await FileSystemEntity.type(path);
      if (type != FileSystemEntityType.directory &&
          type != FileSystemEntityType.file) {
        return false;
      }
      final directory = type == FileSystemEntityType.directory
          ? path
          : File(path).parent.path;
      return (await Process.run('xdg-open', [directory])).exitCode == 0;
    }
    try {
      return await channel.invokeMethod<bool>('openSourceFolder', {
            'path': path,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> dispose() async {
    _closed = true;
    channel.setMethodCallHandler(null);
    await _changes.close();
  }
}

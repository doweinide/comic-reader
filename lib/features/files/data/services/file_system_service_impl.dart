import 'dart:io' as io;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../../../../core/utils/logger.dart';
import '../../../../platform/platform_file_bridge.dart';
import '../../domain/contracts/file_system_service.dart';
import '../../domain/entities/file_entry.dart';
import '../../domain/utils/comic_file_rules.dart';

/// [FileSystemService] 基于 dart:io 的实现
///
/// 覆盖 Windows / macOS / iOS / Android（dart:io 四端可用）：
/// - 桌面端：任意路径读写 + 目录监听
/// - Android：SAF Uri 适配与持久化授权 Phase 7 深化
/// - iOS：仅 App 沙盒目录可写（系统限制）
class FileSystemServiceImpl
    implements
        FileSystemService,
        FileIdentityComparison,
        SourceFileDeletion,
        DirectoryImportPicker,
        DirectoryPickerWithInitialLocation {
  const FileSystemServiceImpl({this.includeLinks = true});

  final bool includeLinks;

  /// 图片扩展名（与扫描器策略保持一致；SAF 实现复用）
  static const imageExtensions = ComicFileRules.imageExtensions;
  static const archiveExtensions = ComicFileRules.archiveExtensions;

  @override
  bool get supportsWatching => !_isMobilePlatform;

  bool get _isMobilePlatform =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> exists(String path) async =>
      await io.FileSystemEntity.type(path) != io.FileSystemEntityType.notFound;

  @override
  Future<void> deleteSource(String path) async {
    final type = await io.FileSystemEntity.type(path, followLinks: false);
    if (type == io.FileSystemEntityType.directory) {
      await io.Directory(path).delete(recursive: true);
    } else if (type == io.FileSystemEntityType.link) {
      await io.Link(path).delete();
    } else {
      await io.File(path).delete();
    }
  }

  @override
  Future<bool> samePhysicalFile(String first, String second) async {
    try {
      return await io.FileSystemEntity.identical(first, second);
    } on io.FileSystemException {
      return false;
    }
  }

  @override
  Future<bool> isDirectory(String path) async =>
      await io.FileSystemEntity.type(path, followLinks: true) ==
      io.FileSystemEntityType.directory;

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async {
    final dir = io.Directory(path);
    final entities = await dir.list(followLinks: false).toList();
    final entries = <FileEntry>[];

    for (final entity in entities) {
      if (!includeLinks && entity is io.Link) continue;
      // 注意：Directory.uri 以 / 结尾，pathSegments.last 是空串，
      // 目录名必须从 path 取（否则扫描器把目录漫画标题写成空字符串）
      final name = _baseNameOf(entity.path);
      final isDir = entity is io.Directory;

      int size = 0;
      DateTime? modifiedAt;
      if (includeMetadata && entity is io.File) {
        try {
          final stat = await entity.stat();
          size = stat.size;
          modifiedAt = stat.modified;
        } catch (_) {
          // 文件被占用 / 已删除：保留条目，size 为 0
        }
      }

      entries.add(
        FileEntry(
          name: name,
          path: entity.path,
          type: _entryType(name, isDir),
          size: size,
          modifiedAt: modifiedAt,
        ),
      );
    }

    // 名称稳定排序（扫描器内部再做自然排序）
    entries.sort((a, b) => a.name.compareTo(b.name));
    return entries;
  }

  @override
  Future<FileEntry?> stat(String path) async {
    final type = await io.FileSystemEntity.type(path, followLinks: true);
    if (type == io.FileSystemEntityType.notFound) return null;

    final name = _baseNameOf(path);
    if (type == io.FileSystemEntityType.directory) {
      final stat = await io.Directory(path).stat();
      return FileEntry(
        name: name,
        path: path,
        type: FileEntryType.directory,
        modifiedAt: stat.modified,
      );
    }
    final file = io.File(path);
    final stat = await file.stat();
    return FileEntry(
      name: name,
      path: path,
      type: _entryType(name, false),
      size: stat.size,
      modifiedAt: stat.modified,
    );
  }

  @override
  Stream<FileChange> watch(String path) {
    if (!supportsWatching) {
      throw UnsupportedError('当前平台不支持目录监听');
    }
    return io.Directory(path).watch(recursive: true).map((event) {
      final type = switch (event.type) {
        io.FileSystemEvent.create => FileChangeType.created,
        io.FileSystemEvent.delete => FileChangeType.deleted,
        io.FileSystemEvent.move => FileChangeType.moved,
        _ => FileChangeType.modified,
      };
      return FileChange(type: type, path: event.path);
    });
  }

  @override
  Future<String?> pickDirectory() => _pickDirectory();

  @override
  Future<String?> pickDirectoryBeside(String directoryPath) =>
      _pickDirectory(initialDirectory: io.Directory(directoryPath).parent.path);

  Future<String?> _pickDirectory({String? initialDirectory}) async {
    const title = '选择漫画目录';
    try {
      if (io.Platform.isMacOS) {
        return await pickMacOSDirectory(
          title: title,
          initialDirectory: initialDirectory,
        );
      }
      return await FilePicker.getDirectoryPath(
        dialogTitle: title,
        initialDirectory: initialDirectory,
      );
    } catch (e, s) {
      AppLogger.w('目录选择失败', e, s);
      return null;
    }
  }

  @override
  Future<List<String>> pickImportDirectories() async {
    if (io.Platform.isMacOS) return pickMacOSImportDirectories();
    return [?await pickDirectory()];
  }

  @override
  Future<Uint8List> readFile(String path) => io.File(path).readAsBytes();

  @override
  Future<String> cacheFile(String path) async => path;

  FileEntryType _entryType(String name, bool isDir) {
    if (isDir) return FileEntryType.directory;
    final ext = _extensionOf(name);
    if (imageExtensions.contains(ext)) return FileEntryType.image;
    if (ComicFileRules.isArchivePath(name)) return FileEntryType.archive;
    return FileEntryType.file;
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  /// 路径基名（兼容 POSIX / 与 Windows \ 分隔符）
  static String _baseNameOf(String path) {
    final normalized = path.replaceAll('\\', '/');
    return normalized.split('/').last;
  }
}

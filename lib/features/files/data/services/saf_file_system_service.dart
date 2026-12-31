import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/logger.dart';
import '../../domain/contracts/file_system_service.dart';
import '../../domain/entities/file_entry.dart';
import '../../domain/utils/comic_file_rules.dart';
import 'file_system_service_impl.dart';

/// [FileSystemService] Android SAF 实现（Phase 7）
///
/// Android 10+（Scoped Storage）下 dart:io 无法列出共享存储目录，
/// 统一走 SAF（Storage Access Framework）：
/// - 选目录：ACTION_OPEN_DOCUMENT_TREE + takePersistableUriPermission（重启保留授权）
/// - 列目录 / 元数据：DocumentsContract 查询（原生通道 `comic_reader/saf`）
/// - 读文件：ContentResolver 字节流
/// - ZIP 等大文件：拷贝到应用缓存目录获得随机读能力（[cacheFile]）
///
/// 非 content:// 路径（应用沙盒内）回落 dart:io 实现。
class SafFileSystemService
    implements
        FileSystemService,
        FileContentHashing,
        FileContentSampleHashing,
        SourceFileDeletion {
  SafFileSystemService([FileSystemService? fallback])
    : _fallback = fallback ?? const FileSystemServiceImpl();

  final FileSystemService _fallback;

  static const MethodChannel _channel = MethodChannel('comic_reader/saf');

  /// 是否为 SAF 文档 Uri
  static bool isSafPath(String path) => path.startsWith('content://');

  @override
  bool get supportsWatching => false; // SAF 无目录监听

  // ---------------- SAF 路径 ----------------

  @override
  Future<String?> pickDirectory() async {
    try {
      return await _channel.invokeMethod<String>('pickDirectory');
    } on PlatformException catch (e) {
      AppLogger.w('SAF 目录选择失败', e);
      return null;
    } on MissingPluginException {
      // 通道未注册（测试 / 桌面环境）回落 file_picker
      return _fallback.pickDirectory();
    }
  }

  @override
  Future<bool> exists(String path) async {
    if (!isSafPath(path)) return _fallback.exists(path);
    return await _statMap(path) != null;
  }

  @override
  Future<void> deleteSource(String path) async {
    if (isSafPath(path)) {
      await _channel.invokeMethod<void>('deleteSource', {'uri': path});
      return;
    }
    final fallback = _fallback;
    if (fallback is! SourceFileDeletion) throw UnsupportedError('当前来源不支持删除');
    await (fallback as SourceFileDeletion).deleteSource(path);
  }

  @override
  Future<bool> isDirectory(String path) async {
    if (!isSafPath(path)) return _fallback.isDirectory(path);
    final info = await _statMap(path);
    return info?['isDirectory'] == true;
  }

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async {
    if (!isSafPath(path)) {
      return _fallback.listDirectory(path, includeMetadata: includeMetadata);
    }
    final rows = await _channel.invokeListMethod<Map>('list', {'uri': path});
    final entries = <FileEntry>[];
    for (final row in rows ?? const <Map>[]) {
      final map = Map<String, dynamic>.from(row.cast<String, dynamic>());
      final name = map['name'] as String? ?? '';
      if (name.isEmpty) continue;
      final isDir = map['isDirectory'] == true;
      final modifiedMs = map['lastModified'] as int? ?? 0;
      entries.add(
        FileEntry(
          name: name,
          path: map['uri'] as String? ?? path,
          type: _entryType(name, isDir),
          size: map['size'] as int? ?? 0,
          modifiedAt: modifiedMs > 0
              ? DateTime.fromMillisecondsSinceEpoch(modifiedMs)
              : null,
        ),
      );
    }
    entries.sort((a, b) => a.name.compareTo(b.name));
    return entries;
  }

  @override
  Future<FileEntry?> stat(String path) async {
    if (!isSafPath(path)) return _fallback.stat(path);
    final map = await _statMap(path);
    if (map == null) return null;
    final name = map['name'] as String? ?? path.split('/').last;
    final modifiedMs = map['lastModified'] as int? ?? 0;
    return FileEntry(
      name: name,
      path: path,
      type: _entryType(name, map['isDirectory'] == true),
      size: map['size'] as int? ?? 0,
      modifiedAt: modifiedMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(modifiedMs)
          : null,
    );
  }

  @override
  Stream<FileChange> watch(String path) {
    if (!isSafPath(path)) return _fallback.watch(path);
    throw UnsupportedError('SAF 不支持目录监听');
  }

  @override
  Future<Uint8List> readFile(String path) async {
    if (!isSafPath(path)) return _fallback.readFile(path);
    final bytes = await _channel.invokeMethod<Uint8List>('readFile', {
      'uri': path,
    });
    return bytes ?? Uint8List(0);
  }

  @override
  Future<String> cacheFile(String path) async {
    if (!isSafPath(path)) return _fallback.cacheFile(path);
    final cached = await _channel.invokeMethod<String>('cacheFile', {
      'uri': path,
    });
    if (cached == null) {
      throw StateError('SAF 缓存失败：$path');
    }
    return cached;
  }

  @override
  Future<String> contentSha256(String path) async {
    if (!isSafPath(path)) {
      final local = await _fallback.cacheFile(path);
      return (await sha256.bind(File(local).openRead()).first).toString();
    }
    // 原生流式读取并刷新随机读快照，避免 URI+size+mtime 相同但内容
    // 已变化时仍对旧缓存校验，后续下载亦会读到新快照。
    final hash = await _channel.invokeMethod<String>('hashFile', {'uri': path});
    if (hash == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw StateError('SAF 内容校验失败：$path');
    }
    return hash;
  }

  @override
  Future<ContentSampleHash> contentSampleSha256(String path) async {
    if (!isSafPath(path)) {
      throw ArgumentError.value(path, 'path', '仅支持 SAF 文档路径');
    }
    final result = await _channel.invokeMethod<Map>('sampleHashFile', {
      'uri': path,
    });
    if (result == null) throw UnsupportedError('此文档不支持随机读取');
    final map = result.cast<String, dynamic>();
    final hash = map['hash'] as String?;
    if (hash == null || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
      throw StateError('SAF 内容抽样失败：$path');
    }
    return (hash: hash, sampled: map['sampled'] == true);
  }

  // ---------------- 内部 ----------------

  Future<Map<String, dynamic>?> _statMap(String uri) async {
    try {
      final result = await _channel.invokeMethod<Map>('stat', {'uri': uri});
      return result == null
          ? null
          : Map<String, dynamic>.from(result.cast<String, dynamic>());
    } on PlatformException catch (e) {
      AppLogger.w('SAF stat 失败：$uri', e);
      return null;
    }
  }

  /// 与 [FileSystemServiceImpl] 一致的类型推断
  FileEntryType _entryType(String name, bool isDir) {
    if (isDir) return FileEntryType.directory;
    final ext = _extensionOf(name);
    if (FileSystemServiceImpl.imageExtensions.contains(ext)) {
      return FileEntryType.image;
    }
    if (ComicFileRules.isArchivePath(name)) {
      return FileEntryType.archive;
    }
    return FileEntryType.file;
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }
}

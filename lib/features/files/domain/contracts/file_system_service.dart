import 'dart:typed_data';

import '../entities/file_entry.dart';

/// 可选内容校验能力：文档提供者必须读取当前内容，不能以元数据缓存
/// 代替内容 Hash。独立于随机读缓存，不要求测试替身及其他文件源实现。
abstract interface class FileContentHashing {
  Future<String> contentSha256(String path);
}

typedef ContentSampleHash = ({String hash, bool sampled});

/// 可选的内容抽样能力，用于压缩包的快速同步比对。
abstract interface class FileContentSampleHashing {
  Future<ContentSampleHash> contentSampleSha256(String path);
}

/// Optional physical identity comparison for case-only renames or hard links.
/// Paths must never be lowercased to guess filesystem identity.
abstract interface class FileIdentityComparison {
  Future<bool> samePhysicalFile(String first, String second);
}

/// Deletes the exact, user-confirmed source. Directory deletion includes its
/// contents. Read-only providers must report failure to the caller.
abstract interface class SourceFileDeletion {
  Future<void> deleteSource(String path);
}

abstract interface class DirectoryImportPicker {
  Future<List<String>> pickImportDirectories();
}

abstract interface class DirectoryPickerWithInitialLocation {
  /// Starts selection in the parent of an already selected directory.
  Future<String?> pickDirectoryBeside(String directoryPath);
}

/// 平台无关的文件系统服务契约
///
/// 实现策略（Phase 7 深度适配）：
/// - Windows / macOS：直接路径 IO + 目录监听
/// - Android：SAF（Storage Access Framework）文档 Uri
/// - iOS：App 沙盒目录 + Files App 导入
///
/// Feature 层禁止直接使用 dart:io，统一通过此契约访问文件系统。
abstract class FileSystemService {
  /// 当前平台是否支持目录变化监听
  bool get supportsWatching;

  /// 路径是否存在
  Future<bool> exists(String path);

  /// 是否为目录
  Future<bool> isDirectory(String path);

  /// 列出目录内容（单层）
  ///
  /// [includeMetadata] 为 false 时可跳过 size / mtime 等昂贵信息采集，
  /// 适合阅读器这类只关心文件名和类型的高频目录遍历。
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  });

  /// 获取文件 / 目录信息
  Future<FileEntry?> stat(String path);

  /// 监听目录变化（仅桌面端支持，见 [supportsWatching]）
  Stream<FileChange> watch(String path);

  /// 调起系统目录选择器，返回用户选择的目录路径
  Future<String?> pickDirectory();

  /// 读取整个文件字节（图片页等中小文件）
  Future<Uint8List> readFile(String path);

  /// 返回可随机读的本地文件路径
  ///
  /// 普通路径原样返回；SAF（content://）等需拷贝到本地缓存
  /// （ZIP/CBZ 等需要随机访问的大文件走此入口）。
  Future<String> cacheFile(String path);
}

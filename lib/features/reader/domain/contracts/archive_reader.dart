import 'dart:typed_data';

/// 压缩包读取契约（ZIP / CBZ）
///
/// Phase 6 实现。关键要求：
/// - 随机读取单个 entry（非完整解压）
/// - 大文件流式读取
/// - **必须做 Zip Path Traversal 防护**（拒绝 `../` 等恶意路径）
abstract class ArchiveReader {
  /// 列出压缩包内所有图片 entry（已过滤目录、隐藏文件、非图片）
  Future<List<String>> listEntries(String archivePath);

  /// 读取指定 entry 的字节
  Future<Uint8List> readEntry(String archivePath, String entryName);

  /// 关闭指定压缩包的句柄缓存
  Future<void> close(String archivePath);
}

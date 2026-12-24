import 'comic_source.dart';

/// 阅读器引擎契约
///
/// Reader 的核心编排器，蓝图结构：
/// ```text
/// ReaderEngine
/// ├── Source Adapter（FolderSource / ZipSource / CbzSource / RemoteSource）
/// ├── Page Manager
/// ├── Cache Manager
/// ├── Preload Manager
/// └── Reading Controller
/// ```
/// Phase 4 实现基础能力（单页 / 连续滚动 / 进度保存），
/// Phase 5 扩展 Perfect Viewer 高级能力（双页 / Webtoon / 裁切 / 手势映射）。
abstract class ReaderEngine {
  /// 根据章节路径获取合适的数据源
  ///
  /// 按路径形态分发：
  /// - `.zip` / `.cbz` → ArchiveSource
  /// - 其他 → FolderSource
  ComicSource sourceFor(String chapterPath);
}

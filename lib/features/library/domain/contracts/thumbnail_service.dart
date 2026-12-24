import '../entities/chapter.dart';
import '../entities/comic.dart';

/// 封面缩略图服务契约
///
/// UI / Application 层只依赖本接口；实现见
/// `data/services/thumbnail_service_impl.dart`。
/// 后续替换缓存策略、磁盘布局或并发模型时不影响调用方。
abstract interface class ThumbnailService {
  /// 缩略图目标宽度（实现可据此选择解码采样尺寸）
  static const int thumbnailWidth = 320;

  /// 用于展示的缩略图路径（可回退旧缓存，不保证文件已存在）
  Future<String> pathFor(int comicId);

  /// 当前版本的缩略图是否已生成
  Future<bool> exists(int comicId);

  /// 为漫画生成缩略图；已存在则跳过，[force] 强制重建
  ///
  /// [firstChapter] 用于 ZIP / CBZ 读取首页（coverPath 为空时）。
  Future<bool> generate(
    Comic comic,
    Chapter? firstChapter, {
    bool force = false,
  });

  /// 后台批量生成（扫描完成后调用），返回成功数量
  Future<int> generateForLibrary(
    List<Comic> comics,
    Map<int, Chapter> firstChapters,
  );

  /// 清空全部缩略图缓存
  Future<void> clearAll();
}

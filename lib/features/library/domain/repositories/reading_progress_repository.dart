import 'package:flutter_starter/core/result/result.dart';

import '../entities/reading_progress.dart';

/// 阅读进度仓库契约
abstract class ReadingProgressRepository {
  /// 获取漫画的当前阅读进度
  Future<Result<ReadingProgress?>> getProgress(int comicId);

  /// 保存进度（阅读器自动保存 / 退出保存 / 定时保存）
  Future<Result<void>> saveProgress(ReadingProgress progress);

  /// 清除进度（重新从头阅读）
  Future<Result<void>> clearProgress(int comicId);
}

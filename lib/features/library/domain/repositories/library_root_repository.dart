import 'package:flutter_starter/core/result/result.dart';

import '../entities/library_root.dart';

/// 漫画库根目录仓库契约
///
/// Phase 2：LibraryRoot 的增删改查 + 启用禁用 + 扫描时间记录。
abstract class LibraryRootRepository {
  /// 全部根目录
  Future<Result<List<LibraryRoot>>> getRoots();

  /// 响应式监听（Files 页 Root 列表使用）
  Stream<List<LibraryRoot>> watchRoots();

  /// 添加根目录（重复路径返回失败）
  Future<Result<LibraryRoot>> addRoot(String path, {String? name});

  /// 更新根目录（名称 / 启用状态）
  Future<Result<void>> updateRoot(LibraryRoot root);

  /// 删除根目录（可选：是否同时删除其下漫画索引）
  Future<Result<void>> removeRoot(int id, {bool deleteIndex = true});

  /// 记录扫描完成时间
  Future<Result<void>> markScanned(int id);
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Drift 数据库
///
/// 自动创建并管理生命周期，无需在 bootstrap 中 override。
/// 通过 `ref.watch(appDatabaseProvider)` 获取实例。
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

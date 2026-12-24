/// API 端点路径集中管理
///
/// 在此处统一定义所有接口路径，便于维护与重构。
class ApiEndpoints {
  const ApiEndpoints._();

  // ---------------- Product（示例） ----------------
  static const String products = '/products';
  static String product(int id) => '/products/$id';
  static const String categories = '/products/categories';

  // ---------------- 在此追加新模块端点 ----------------
}

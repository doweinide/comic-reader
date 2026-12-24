/// Produces a shareable reason from an error at the file, HTTP or database
/// boundary. Those errors can contain request headers, SAF URIs and filenames.
String syncDiagnosticError(String error) {
  // Only copy matches from fixed vocabularies and numeric system error codes.
  final codes = RegExp(
    r'\b(?:HTTP[ :=]{1,3}[1-5]\d\d|errno\s{0,2}=\s{0,2}-?\d{1,5}|SQLITE_(?:FULL|BUSY|READONLY|CONSTRAINT|IOERR|CORRUPT|LOCKED|CANTOPEN))\b',
    caseSensitive: false,
  ).allMatches(error).map((match) => match[0]!).toSet();
  final operation = _operations.where(error.contains).firstOrNull;
  final detail = _reasons.where(error.contains).firstOrNull;
  final lower = error.toLowerCase();
  final systemCause = _systemReasons.entries
      .where(
        (entry) => error.contains(entry.value) || lower.contains(entry.key),
      )
      .firstOrNull;
  final reason = detail ?? systemCause?.value ?? '未分类错误';
  return [
    if (operation != null && operation != reason) operation,
    reason,
    ...codes.take(3),
  ].join(' · ');
}

const _operations = [
  '继续对端文件传输',
  '请求对端接收漫画',
  '查询对端文件规划',
  '查询上传进度',
  '校验设备连接',
  '读取阅读进度',
  '推送同步数据',
  '读取漫画库',
  '读取漫画清单',
  '计算文件 Hash',
  '拉取同步数据',
  '交换页面颜色索引',
  '交换页面台词索引',
  '交换颜色索引',
  '查看对端文件任务',
  '通知对端同步状态',
];

const _reasons = [
  '等待设备重新连接后自动续传',
  '连接提前中断',
  '设备离线或无访问令牌',
  '设备未配对或令牌无效',
  '设备未配对',
  '隐私密码错误',
  '隐私漫画需要密码',
  '未启用漫画文件同步',
  '当前网络不满足同步条件',
  '无法确认当前网络',
  '同步版本不一致',
  '需将两台设备更新',
  '对端响应格式无效',
  '本地文件不存在',
  '文件不存在',
  '完整性校验失败',
  '无法验证远端文件内容',
  '远端未提供有效的 SHA-256 内容摘要',
  'Hash 计算失败',
  '不安全的文件名或目录名',
  '无法选择写入来源',
  '多个同名漫画来源',
  '多本公开漫画的来源同名',
  '章节来源类型不同',
  '偏移不一致',
  '书签写入失败',
  '阅读数据写入失败',
  '合并入库失败',
  '对端返回的文件任务数无效',
  '接收端无法规划漫画文件',
  '同步游标无效',
  '事件分页重复',
  '无法连接对端',
  '连接中断',
  '连接超时',
  '发送超时',
  '响应超时',
  '超时',
  '对端已无本次文件规划记录',
  '对端文件核对记录已失效',
  '文件规划标识无效',
  '文件校验标识无效',
  '对端规划漫画文件失败',
  '对端同步阅读数据失败',
  '传输已中断',
  '文件任务暂不可用',
  '同步已取消',
  '同步失败',
];

const _systemReasons = {
  'timed out': '超时',
  'timeout': '超时',
  'no space left': '存储空间不足',
  'permission denied': '文件访问被拒绝',
  'no such file': '文件不存在',
  'connection refused': '对端拒绝连接',
  'connection reset': '连接被重置',
  'socketexception': '网络连接异常',
  'filesystemexception': '文件读写异常',
  'formatexception': '数据格式异常',
  'sqliteexception': '数据库操作失败',
};

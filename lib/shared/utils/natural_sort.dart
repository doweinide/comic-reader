/// 自然排序（Natural Sort / 数字感知排序）
///
/// 解决字符串排序的经典问题：
/// ```text
/// 字典序（错误）：Chapter 1, Chapter 10, Chapter 2
/// 自然序（正确）：Chapter 1, Chapter 2, ..., Chapter 10
/// ```
///
/// 原理：将文件名中的数字段提取并左侧补零到固定位数，
/// 生成可被 SQL `ORDER BY` 正确排序的 sortKey，同时兼容
/// 小数章节号（1.5）与前缀（Vol. / 第x话 / [Scan]）。
library;

final RegExp _numberPattern = RegExp(r'\d+(?:\.\d+)?');

/// 数字段补零宽度（可容纳千亿级数字，覆盖章节/卷号场景）
const int _padWidth = 10;

/// 生成自然排序键
///
/// ```dart
/// naturalSortKey('Chapter 10')  // 'chapter 0000000010'
/// naturalSortKey('第2话')       // '第0000000002话'
/// naturalSortKey('Vol.1.5')    // 'vol.0000000001.0000000005'
/// ```
String naturalSortKey(String input) {
  final lower = input.toLowerCase();
  final buffer = StringBuffer();
  var start = 0;

  for (final match in _numberPattern.allMatches(lower)) {
    buffer.write(lower.substring(start, match.start));
    final number = match.group(0)!;
    final dotIndex = number.indexOf('.');
    if (dotIndex == -1) {
      buffer.write(number.padLeft(_padWidth, '0'));
    } else {
      // 小数章节号（如 1.5）：整数段与小数段分别补零
      buffer
        ..write(number.substring(0, dotIndex).padLeft(_padWidth, '0'))
        ..write('.')
        ..write(number.substring(dotIndex + 1).padLeft(_padWidth, '0'));
    }
    start = match.end;
  }
  buffer.write(lower.substring(start));
  return buffer.toString();
}

/// 自然排序比较器（内存中比较两个名称时使用）
int naturalCompare(String a, String b) =>
    naturalSortKey(a).compareTo(naturalSortKey(b));

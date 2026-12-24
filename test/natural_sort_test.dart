import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/shared/utils/natural_sort.dart';

void main() {
  group('naturalSortKey', () {
    test('数字段按数值排序而非字典序', () {
      final names = ['Chapter 10', 'Chapter 2', 'Chapter 1'];
      final sorted = names..sort(naturalCompare);
      expect(sorted, ['Chapter 1', 'Chapter 2', 'Chapter 10']);
    });

    test('Vol 系列正确排序', () {
      final names = ['Vol.10.cbz', 'Vol.02.cbz', 'Vol.1.cbz'];
      final sorted = names..sort(naturalCompare);
      expect(sorted, ['Vol.1.cbz', 'Vol.02.cbz', 'Vol.10.cbz']);
    });

    test('大数字段', () {
      final names = ['第100话', '第20话', '第3话'];
      final sorted = names..sort(naturalCompare);
      expect(sorted, ['第3话', '第20话', '第100话']);
    });

    test('小数章节号：1 < 1.5 < 2', () {
      final names = ['2', '1.5', '1'];
      final sorted = names..sort(naturalCompare);
      expect(sorted, ['1', '1.5', '2']);
    });

    test('大小写不敏感', () {
      expect(naturalSortKey('ABC2'), naturalSortKey('abc2'));
    });

    test('纯文本无数字保持原序', () {
      expect(naturalSortKey('abc'), 'abc');
    });

    test('scan 前缀不干扰排序', () {
      final names = ['[Scan] 10', '[Scan] 2'];
      final sorted = names..sort(naturalCompare);
      expect(sorted, ['[Scan] 2', '[Scan] 10']);
    });
  });
}

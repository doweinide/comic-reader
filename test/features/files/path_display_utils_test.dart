import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/files/domain/utils/path_display_utils.dart';

void main() {
  group('PathDisplayUtils', () {
    test('普通路径直接显示', () {
      expect(
        PathDisplayUtils.displayPath('/storage/emulated/0/Comics/海贼王'),
        '/storage/emulated/0/Comics/海贼王',
      );
    });

    test('SAF tree uri 正确解码中文和日文目录', () {
      const path =
          'content://com.android.externalstorage.documents/tree/primary%3AComics%2F漫画%2Fマンガ';
      expect(PathDisplayUtils.displayPath(path), '/Comics/漫画/マンガ');
      expect(PathDisplayUtils.defaultRootName(path), 'マンガ');
    });

    test('SAF document uri 正确解码子目录', () {
      const path =
          'content://com.android.externalstorage.documents/tree/primary%3AComics/document/primary%3AComics%2F漫画%2Fマンガ%2F第01话';
      expect(PathDisplayUtils.displayPath(path), '/Comics/漫画/マンガ/第01话');
    });
  });
}

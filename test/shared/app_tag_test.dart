import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/app_tag.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../helpers/forui_test_app.dart';

void main() {
  testWidgets('窄屏长标签不溢出，选择与删除保持独立', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    const label = '一段很长的中文搜索历史与标签名称用于验证窄屏下依然能够正常选择和移除';
    var selected = 0;
    var deleted = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: withForuiTheme,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              children: [
                AppTag(
                  label: const Text(label),
                  onPressed: () => selected++,
                  onDeleted: () => deleted++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(AppTag)).width, lessThanOrEqualTo(296));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(deleted, 0);
    await tester.tap(find.byType(UiIconButton));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(deleted, 1);
    expect(tester.takeException(), isNull);
  });
}

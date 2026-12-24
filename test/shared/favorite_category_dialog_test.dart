import 'package:flutter_starter/shared/widgets/app_ui.dart';
import '../helpers/forui_test_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/library/domain/entities/comic_collection.dart';
import 'package:flutter_starter/features/library/presentation/widgets/favorite_category_dialog.dart';

/// 收藏分类选择对话框测试：默认「喜欢」/ 已有分类 / 新建分类
void main() {
  final collections = [
    const CollectionWithCount(
      collection: ComicCollection(id: 1, name: '喜欢'),
      comicCount: 3,
    ),
    const CollectionWithCount(
      collection: ComicCollection(id: 2, name: '热血'),
      comicCount: 2,
    ),
  ];

  Future<void> pumpHost(WidgetTester tester, ValueSetter<String?> onResult) {
    return tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () async {
                    onResult(
                      await showFavoriteCategoryDialog(
                        context,
                        collections: collections,
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('默认分类「喜欢」排首位且不重复，点选直接返回', (tester) async {
    String? result;
    await pumpHost(tester, (value) => result = value);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 已有「喜欢」被过滤，只保留默认项；其他分类展示计数
    expect(find.text('喜欢'), findsOneWidget);
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('热血'), findsOneWidget);

    await tester.tap(find.text('喜欢'));
    await tester.pumpAndSettle();
    expect(result, '喜欢');
  });

  testWidgets('点已有分类返回该分类名', (tester) async {
    String? result;
    await pumpHost(tester, (value) => result = value);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('热血'));
    await tester.pumpAndSettle();
    expect(result, '热血');
  });

  testWidgets('新建分类：输入名称后返回', (tester) async {
    String? result;
    await pumpHost(tester, (value) => result = value);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('新建分类…'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(UiInput), '悬疑推理');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    expect(result, '悬疑推理');
  });
}

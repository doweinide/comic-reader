import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/shared/widgets/gallery_entry_transition.dart';

void main() {
  testWidgets('同一路由的内容淡入结束后才开启图库，快速切走不启动', (tester) async {
    final selection = ValueNotifier('收藏夹');
    addTearDown(selection.dispose);
    final opened = <String>{};
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<String>(
          valueListenable: selection,
          builder: (context, value, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            transitionBuilder: GalleryEntryTransition.fadeIn,
            layoutBuilder: (current, _) => SizedBox.expand(child: current),
            child: GalleryEntryTransition(
              key: ValueKey(value),
              builder: (_, ready) {
                if (ready) opened.add(value);
                return Text(ready ? value : '正在打开$value');
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(opened, {'收藏夹'});

    selection.value = '书签';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    expect(find.text('正在打开书签'), findsOneWidget);
    selection.value = '收藏夹';
    await tester.pumpAndSettle();
    expect(opened, {'收藏夹'});

    selection.value = '书签';
    await tester.pumpAndSettle();
    expect(opened, {'收藏夹', '书签'});
  });
}

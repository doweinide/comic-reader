import 'package:flutter/widgets.dart';
import 'package:flutter_starter/shared/widgets/image_region_decoder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Allow native codec callbacks and this test's fake clock to advance together.
Future<void> drainImageRegionDecodes(WidgetTester tester) async {
  // A slow archive read can still feed the decode queue after it goes idle.
  final elapsed = Stopwatch()..start();
  do {
    await tester.pump();
    if (!hasPendingImageRegionWork) {
      // The last codec can finish in microtasks at the end of pump.
      await tester.pump();
      if (!hasPendingImageRegionWork) return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  } while (elapsed.elapsed < const Duration(seconds: 5));
  fail('图片选区读取或解码未完成');
}

Future<void> unmountImagePreviews(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await drainImageRegionDecodes(tester);
}

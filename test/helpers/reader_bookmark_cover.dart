import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final readerBookmarkPagePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
);

Future<void> confirmReaderBookmarkCover(WidgetTester tester) async {
  final viewport = find.byKey(const ValueKey('image-region-picker-viewport'));
  for (var attempt = 0; attempt < 30; attempt++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (viewport.evaluate().isNotEmpty) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(viewport, findsOneWidget);
  await tester.pumpAndSettle();
  final confirm = find.text('保存书签');
  await tester.ensureVisible(confirm);
  await tester.tap(confirm);
  await tester.pumpAndSettle();
}

/// Opens the same cover-source menu used by both the reader and library.
Future<void> selectBookmarkCoverSource(
  WidgetTester tester,
  String source,
) async {
  final menu = find.byKey(const ValueKey('image-region-source-menu'));
  await tester.ensureVisible(menu);
  await tester.tap(menu);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  final option = find.byKey(ValueKey('image-region-source-$source'));
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pump();
  // A source read may still be pending after the menu has closed.
  await tester.pump(const Duration(milliseconds: 250));
}

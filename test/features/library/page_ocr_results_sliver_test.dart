import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/presentation/providers/bookmark_thumb_bytes.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_ocr_provider.dart';
import 'package:flutter_starter/features/library/presentation/widgets/page_ocr_results_sliver.dart';
import 'package:flutter_starter/shared/providers/thumbnail_scale_provider.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/forui_test_app.dart';
import '../../helpers/image_region_decodes.dart';
import '../../helpers/reader_bookmark_cover.dart';

void main() {
  testWidgets('默认台词列表复用设置倍率重排实际漫画页缩略图', (tester) async {
    const scaleKey = LibraryStorageKeys.searchBookThumbnailScale;
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setDouble(scaleKey, 1.25);
    const hit = PageOcrHit(
      comicId: 1,
      chapterId: 2,
      page: 3,
      comicTitle: '漫画',
      chapterTitle: '第一章',
      snippet: '这里是台词',
      revision: '1',
      path: '/comic.cbz',
    );
    final reads = <(String, int, String?)>[];
    PageOcrHit? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageProvider.overrideWithValue(storage),
          pageOcrSearchProvider.overrideWith((_, _) => Stream.value([hit])),
          bookmarkThumbBytesProvider.overrideWith((_, request) async {
            reads.add(request);
            return readerBookmarkPagePng;
          }),
        ],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                PageOcrResultsSliver(
                  query: '台词',
                  thumbnailScaleKey: scaleKey,
                  onOpenDialogue: (hit, _) => opened = hit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await drainImageRegionDecodes(tester);

    final preview = find.byType(ImageRegionPreview);
    expect(tester.getSize(preview), const Size.square(50));
    expect(
      find.descendant(of: preview, matching: find.byType(RawImage)),
      findsOneWidget,
    );
    final container = ProviderScope.containerOf(tester.element(preview));
    final scale = container.read(thumbnailScaleProvider(scaleKey).notifier);
    scale.preview(2);
    await tester.pumpAndSettle();
    expect(tester.getSize(preview), const Size.square(80));

    scale.preview(.5);
    await tester.pumpAndSettle();
    expect(tester.getSize(preview), const Size.square(20));
    expect(reads, [(hit.path, hit.page, hit.revision)]);

    final thumbnail = tester.getCenter(preview);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: thumbnail);
    await tester.pump();
    final delay = container.read(hoverDelayProvider);
    await tester.pump(Duration(milliseconds: delay - 1));
    expect(preview, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(preview, findsNWidgets(2));
    await mouse.removePointer();
    await tester.pump();
    expect(preview, findsOneWidget);

    await tester.tap(preview);
    await tester.pumpAndSettle(const Duration(milliseconds: 150));
    expect(opened, hit);
    await unmountImagePreviews(tester);
    expect(tester.takeException(), isNull);
  });
}

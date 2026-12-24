import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/features/library/presentation/widgets/comic_cover.dart';
import 'package:flutter_starter/features/library/presentation/widgets/missing_source_notice.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  late AppDatabase db;
  late Directory directory;
  late File source;
  late int id;
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    directory = await Directory.systemTemp.createTemp('missing_source_notice_');
    source = await File('${directory.path}/book.cbz').writeAsBytes([1, 2]);
    id = await db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'missing',
            sortKey: 'missing',
            sourcePath: source.path,
          ),
        );
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });
  testWidgets(
    'missing source is visible and explicit index removal requires confirmation and preserves files',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          missingComicSourcesProvider.overrideWith((ref) => Stream.value({id})),
          missingChapterSourcesProvider.overrideWith(
            (ref) => Stream.value(<int>{}),
          ),
          comicThumbnailProvider.overrideWith((ref, key) async => null),
        ],
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Column(
                children: [
                  SizedBox(
                    width: 120,
                    height: 160,
                    child: ComicCover(comicId: id),
                  ),
                  MissingSourceNotice(comicId: id, chapters: const []),
                ],
              ),
            ),
          ),
          GoRoute(
            path: '/library',
            builder: (_, _) => const Scaffold(body: Text('library')),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: withForuiTheme,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('来源缺失'), findsOneWidget);
      expect(find.text('漫画来源缺失，已保留阅读记录'), findsOneWidget);
      await tester.tap(find.text('移除本书索引'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await db.comicDao.getById(id), isNotNull);
      await tester.tap(find.text('移除本书索引'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除索引'));
      await tester.pumpAndSettle();
      expect(await db.comicDao.getById(id), isNull);
      expect(source.existsSync(), isTrue);
      expect(find.text('library'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      router.dispose();
      container.dispose();
    },
  );
}

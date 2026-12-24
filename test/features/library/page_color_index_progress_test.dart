import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/domain/entities/page_color_index.dart';
import 'package:flutter_starter/features/library/presentation/pages/page_search_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_search_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/page_color_index_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/forui_test_app.dart';

const _finished = PageColorCoverage(
  totalPages: 8756,
  indexedPages: 8756,
  eligiblePages: 8756,
  failedPages: 0,
);
const _newArchive = PageColorCoverage(
  totalPages: 8756,
  indexedPages: 8756,
  eligiblePages: 8756,
  failedPages: 0,
  pendingChapters: 1,
);
const _failedPage = PageColorCoverage(
  totalPages: 8757,
  indexedPages: 8756,
  eligiblePages: 8757,
  failedPages: 1,
);

void main() {
  test('任务状态随真实公开覆盖区分完成、暂停、失败、检查与等待', () {
    const paused = PageColorIndexState();
    const enabled = PageColorIndexState(enabled: true);
    const running = PageColorIndexState(enabled: true, running: true);
    for (final task in [paused, enabled, running]) {
      expect(task.phaseFor(_finished), PageColorIndexPhase.complete);
    }
    expect(paused.phaseFor(_newArchive), PageColorIndexPhase.paused);
    expect(enabled.phaseFor(_newArchive), PageColorIndexPhase.waiting);
    expect(
      const PageColorIndexState(enabled: true, failed: 2).phaseFor(_newArchive),
      PageColorIndexPhase.waiting,
    );
    expect(running.phaseFor(_newArchive), PageColorIndexPhase.running);
    expect(enabled.phaseFor(_failedPage), PageColorIndexPhase.failed);
    expect(
      const PageColorIndexState(
        enabled: true,
        failedSources: 1,
      ).phaseFor(_newArchive),
      PageColorIndexPhase.failed,
    );
    expect(
      const PageColorIndexState(
        enabled: true,
        suspended: true,
      ).phaseFor(_newArchive),
      PageColorIndexPhase.suspended,
    );
    expect(enabled.phaseFor(null), PageColorIndexPhase.checking);
  });

  testWidgets('重开已完成索引不显示暂停按钮，加入未知页数的章节后可继续，失败可重试', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setBool(LibraryStorageKeys.pageColorIndexEnabled, false);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final coverage = StateProvider<PageColorCoverage>((_) => _finished);
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        appDatabaseProvider.overrideWithValue(db),
        pageColorCoverageProvider.overrideWith(
          (ref) async => ref.watch(coverage),
        ),
        pageColorCatalogEventsProvider.overrideWith(
          (_) => const Stream.empty(),
        ),
        pageColorIndexEventsProvider.overrideWith((_) => const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: const PageSearchPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('page-search-index-menu')));
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('page-color-index-action'));
    expect(find.text('已索引 8756 / 8756 页'), findsOneWidget);
    expect(find.text('索引已完成'), findsOneWidget);
    expect(action, findsNothing);

    container.read(coverage.notifier).state = _newArchive;
    await tester.pumpAndSettle();
    expect(find.text('索引已暂停'), findsOneWidget);
    expect(find.text('继续索引'), findsOneWidget);
    container.read(coverage.notifier).state = _failedPage;
    await tester.pumpAndSettle();
    expect(find.text('索引未完成'), findsOneWidget);
    expect(find.text('重试未完成项'), findsOneWidget);
    expect(action, findsNothing);
    container.read(coverage.notifier).state = _finished;
    await tester.pumpAndSettle();
    expect(find.text('索引已完成'), findsOneWidget);
    expect(find.text('重试未完成项'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

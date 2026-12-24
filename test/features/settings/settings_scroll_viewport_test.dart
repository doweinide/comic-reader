import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/app.dart';
import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/library/presentation/pages/ai_organization_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_watch_providers.dart';
import 'package:flutter_starter/features/reader/presentation/pages/reading_settings_page.dart';
import 'package:flutter_starter/features/settings/domain/automatic_backup.dart';
import 'package:flutter_starter/features/settings/domain/storage_usage.dart';
import 'package:flutter_starter/features/settings/presentation/pages/settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/shortcut_settings_page.dart';
import 'package:flutter_starter/features/settings/presentation/pages/storage_usage_page.dart';
import 'package:flutter_starter/features/settings/presentation/providers/backup_providers.dart';
import 'package:flutter_starter/features/settings/presentation/providers/storage_usage_provider.dart';
import 'package:flutter_starter/features/settings/presentation/widgets/automatic_backup_panel.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';

void main() {
  testWidgets('设置页面的滚动视口占满内容区，内容保留响应式边距', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    var storageReads = 0;
    final container = ProviderContainer(
      overrides: [
        syncSchedulerAutoStartProvider.overrideWith((ref) async {}),
        syncServiceAutoStartProvider.overrideWith((ref) async => false),
        libraryAutoRescanProvider.overrideWithValue(false),
        automaticBackupAutoStartProvider.overrideWith((ref) async {}),
        automaticBackupStateProvider.overrideWith(
          (ref) => Stream.value(const AutomaticBackupState()),
        ),
        storageUsageProvider.overrideWith((ref) async {
          storageReads++;
          return StorageUsage(
            bytesByCategory: {
              StorageCategory.localComics: storageReads * 1024 * 1024,
              StorageCategory.bookmarks: 128,
            },
            incompleteCategories: {StorageCategory.cache},
          );
        }),
        localStorageProvider.overrideWithValue(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const App()),
    );
    await tester.pumpAndSettle();
    for (final width in [390.0, 1100.0]) {
      tester.view.physicalSize = Size(width, 700);
      for (final (route, pageType, scrollType, label) in [
        (AppRoutes.settings, SettingsPage, ListView, '外观'),
        (AppRoutes.readingSettings, ReadingSettingsPage, ListView, '页面与方向'),
        (AppRoutes.shortcuts, ShortcutSettingsPage, ListView, '恢复默认快捷键'),
        (AppRoutes.backups, BackupSettingsPage, ListView, '自动备份'),
        (AppRoutes.storageUsage, StorageUsagePage, ListView, '已统计总量'),
        (AppRoutes.aiOrganization, AiOrganizationPage, ListView, 'API 地址'),
      ]) {
        final router = container.read(goRouterProvider);
        final settingsEntry = switch (route) {
          AppRoutes.storageUsage => '存储使用情况',
          AppRoutes.backups => '备份与恢复',
          AppRoutes.shortcuts => '快捷键',
          AppRoutes.aiOrganization => 'AI 整理',
          _ => null,
        };
        if (settingsEntry != null) {
          router.go(AppRoutes.settings);
          await tester.pumpAndSettle();
          final settings = find.byType(SettingsPage);
          final entry = find.descendant(
            of: settings,
            matching: find.text(settingsEntry),
          );
          await tester.scrollUntilVisible(
            entry,
            120,
            scrollable: find
                .descendant(of: settings, matching: find.byType(Scrollable))
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(entry);
        } else {
          router.go(route);
        }
        await tester.pumpAndSettle();
        final page = find.byType(pageType);
        final scaffold = tester.widget<Scaffold>(
          find.descendant(of: page, matching: find.byType(Scaffold)),
        );
        final background = width <= appCompactNavigationWidth
            ? Theme.of(tester.element(page)).colorScheme.surface
            : Colors.transparent;
        expect(scaffold.backgroundColor, background, reason: route);
        expect(
          (scaffold.appBar! as AppBar).backgroundColor,
          background,
          reason: route,
        );
        if (width == 390) {
          expect(
            find.byKey(const ValueKey('mobile-tabs')),
            findsNothing,
            reason: route,
          );
          final title = find.descendant(
            of: page,
            matching: find.byType(AppBar),
          );
          final titleText = tester.widget<AppBar>(title).title as Text;
          expect(
            tester
                .getCenter(
                  find.descendant(
                    of: title,
                    matching: find.text(titleText.data!),
                  ),
                )
                .dx,
            closeTo(width / 2, 1),
            reason: route,
          );
        }
        final body = find.descendant(
          of: page,
          matching: find.byType(AppPageBody),
        );
        final scroll = find
            .descendant(of: body, matching: find.byType(scrollType))
            .first;
        final bodyRect = tester.getRect(body);
        final scrollRect = tester.getRect(scroll);
        expect(scrollRect.left, bodyRect.left, reason: '$route $width');
        expect(scrollRect.right, bodyRect.right, reason: '$route $width');
        final textRect = tester.getRect(
          find.descendant(of: scroll, matching: find.text(label)).first,
        );
        expect(
          textRect.left,
          greaterThan(scrollRect.left + 8),
          reason: '$route $width',
        );
        expect(
          textRect.right,
          lessThanOrEqualTo(scrollRect.right - 8),
          reason: '$route $width',
        );
        expect(tester.takeException(), isNull, reason: '$route $width');
        if (route == AppRoutes.settings) {
          await tester.tap(
            find.descendant(of: page, matching: find.text('外观')),
          );
          await tester.pumpAndSettle();
          final appearance = find.byType(AppearanceSettingsPage);
          expect(appearance, findsOneWidget);
          final mode = width == 390 ? '深色' : '浅色';
          await tester.tap(
            find.descendant(of: appearance, matching: find.text(mode)),
          );
          await tester.pumpAndSettle();
          expect(
            Theme.of(tester.element(appearance)).brightness,
            width == 390 ? Brightness.dark : Brightness.light,
          );
          router.pop();
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: page, matching: find.text(mode)),
            findsOneWidget,
          );
        }
        if (route == AppRoutes.settings && width == 390) {
          expect(
            find.descendant(of: page, matching: find.text('我的设备')),
            findsNothing,
          );
          for (final (entry, title) in [('漫画来源', '漫画目录管理'), ('同步中心', '同步中心')]) {
            final link = find.descendant(of: page, matching: find.text(entry));
            await tester.ensureVisible(link);
            await tester.tap(link);
            await tester.pumpAndSettle();
            expect(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.text(title),
              ),
              findsOneWidget,
            );
            expect(find.byKey(const ValueKey('mobile-tabs')), findsNothing);
            final backLabel = MaterialLocalizations.of(
              tester.element(find.byType(AppBar)),
            ).backButtonTooltip;
            await tester.tap(find.byTooltip(backLabel));
            await tester.pumpAndSettle();
            expect(page, findsOneWidget);
          }
        }
        if (route == AppRoutes.storageUsage) {
          expect(find.text('本地漫画'), findsOneWidget);
          expect(find.text('书签与快照'), findsOneWidget);
          expect(find.text('128 B'), findsOneWidget);
          expect(find.text('<0.1%'), findsOneWidget);
          expect(find.text('>99.9%'), findsOneWidget);
          expect(find.text('未能统计'), findsOneWidget);
          final readsBeforeRefresh = storageReads;
          await tester.tap(find.byTooltip('重新统计'));
          await tester.pumpAndSettle();
          expect(storageReads, readsBeforeRefresh + 1);
          expect(find.text('$storageReads.0 MiB'), findsWidgets);
          final backLabel = MaterialLocalizations.of(
            tester.element(page),
          ).backButtonTooltip;
          await tester.tap(
            width <= appCompactNavigationWidth
                ? find.descendant(of: page, matching: find.byTooltip(backLabel))
                : find.descendant(
                    of: find.byKey(const ValueKey('desktop-toolbar')),
                    matching: find.byTooltip('返回'),
                  ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(SettingsPage), findsOneWidget);
        }
      }
      final router = container.read(goRouterProvider);
      router.go(AppRoutes.library);
      await tester.pumpAndSettle();
      final shelfEntry = find.byKey(const ValueKey('shelf-ai-organization'));
      await tester.tap(shelfEntry);
      await tester.pumpAndSettle();
      expect(find.byType(AiOrganizationPage), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(shelfEntry, findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pumpAndSettle(const Duration(milliseconds: 50));
  });
}

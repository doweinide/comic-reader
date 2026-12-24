import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/storage/storage_providers.dart';
import '../../features/files/presentation/providers/file_system_providers.dart';
import '../../features/library/data/local/bookmark_local_store.dart';
import '../../features/library/data/repositories/bookmark_repository_impl.dart';
import '../../features/library/data/repositories/comic_repository_impl.dart';
import '../../features/library/presentation/providers/library_providers.dart';
import '../../features/online/data/online_reader_engine.dart';
import '../../features/online/domain/online_source.dart';
import '../../features/online/presentation/online_providers.dart';
import '../../features/reader/data/services/reader_engine_impl.dart';
import '../../features/reader/presentation/pages/reader_page.dart';
import '../../features/reader/presentation/providers/reader_cache_providers.dart';
import '../../features/reader/presentation/providers/reader_page_providers.dart';
import '../../platform/platform_file_bridge.dart';
import '../../shared/widgets/app_ui.dart';

/// A separate root, not a child ProviderScope: transitive unscoped providers
/// (progress, thumbnails, annotations) must resolve the online database too.
final onlineReaderScopeProvider = Provider.autoDispose
    .family<ProviderContainer, ({OnlineSite site, bool offline})>((ref, mode) {
      final library = ref.watch(onlineLibraryProvider);
      final db = library.database;
      final openOffline = ref.watch(offlineChaptersProvider).open;
      final engine = mode.offline
          ? OnlineReaderEngine.offline(
              mode.site,
              verifyPages: library.verifyPages,
              offlinePages: openOffline,
            )
          : OnlineReaderEngine(
              ref.watch(onlineSourceFactoryProvider)(mode.site),
              verifyPages: library.verifyPages,
              offlinePages: openOffline,
            );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          localStorageProvider.overrideWithValue(
            ref.watch(localStorageProvider),
          ),
          managedStorageBaseDirProvider.overrideWithValue(
            ref.watch(managedStorageBaseDirProvider),
          ),
          platformFileBridgeProvider.overrideWithValue(
            ref.watch(platformFileBridgeProvider),
          ),
          libraryLocalDataSourceProvider.overrideWithValue(library),
          comicRepositoryProvider.overrideWithValue(
            ComicRepositoryImpl(library),
          ),
          bookmarkRepositoryProvider.overrideWithValue(
            BookmarkRepositoryImpl(BookmarkLocalStore(db)),
          ),
          readerEngineProvider.overrideWithValue(engine),
          readerConfigLocalProvider.overrideWithValue(
            ReaderConfigLocalDataSource(
              db,
              globalDefaults: ref.watch(readerConfigLocalProvider),
            ),
          ),
          readerPageCacheProvider.overrideWithValue(
            ref.watch(readerPageCacheProvider),
          ),
        ],
      );
      ref.onDispose(() {
        container.dispose();
        engine.dispose();
      });
      return container;
    });

class OnlineReader extends ConsumerWidget {
  const OnlineReader({
    super.key,
    required this.site,
    required this.comicId,
    this.chapterId,
    required this.offline,
  });
  final OnlineSite site;
  final bool offline;
  final int comicId;
  final int? chapterId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!offline) {
      final catalog = ref.watch(onlineCatalogProvider);
      if (catalog.isLoading) {
        return const Scaffold(body: Center(child: UiLoading()));
      }
      if (catalog.valueOrNull?.find(site)?.enabled != true) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('漫画源不可用，请检查漫画源管理或从「已下载」打开')),
        );
      }
    }
    return UncontrolledProviderScope(
      container: ref.watch(
        onlineReaderScopeProvider((site: site, offline: offline)),
      ),
      child: ReaderPage(
        comicId: comicId,
        initialChapterId: chapterId,
        allowLoadingExit: true,
      ),
    );
  }
}

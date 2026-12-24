import 'dart:io';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../sync/domain/sync_keys.dart';
import '../../../sync/metadata/data/privacy_placement_store.dart';
import '../../../sync/presentation/providers/sync_selection_provider.dart';
import '../../../sync/presentation/providers/sync_providers.dart'
    show
        metadataSyncServiceProvider,
        repairReceivedArchiveProvider,
        syncEventStoreProvider,
        syncEventSinkProvider,
        syncIncomingDirProvider;
import '../../data/services/alternate_comic_sources.dart';
import '../../data/services/comic_title_tags.dart';
import '../../data/services/imported_archive_source_removal.dart';
import '../../data/services/managed_library_location.dart';
import '../../data/services/comic_hash_service.dart';
import '../../data/services/library_index_identity_store.dart';
import '../../domain/contracts/library_index_identity.dart';
import '../../data/datasources/library_local_data_source.dart';
import '../../data/services/thumbnail_service_impl.dart';
import '../../data/repositories/chapter_repository_impl.dart';
import '../../data/local/bookmark_local_store.dart';
import '../../data/repositories/bookmark_repository_impl.dart';
import '../../data/repositories/collection_repository_impl.dart';
import '../../data/repositories/comic_repository_impl.dart';
import '../../data/repositories/library_root_repository_impl.dart';
import '../../data/repositories/reading_progress_repository_impl.dart';
import '../../data/repositories/tag_repository_impl.dart';
import '../../application/services/library_directory_service.dart';
import '../../domain/contracts/thumbnail_service.dart';
import '../../domain/entities/comic_list_item.dart';
import '../../domain/directory_move.dart';
import '../../domain/repositories/chapter_repository.dart';
import '../../domain/repositories/bookmark_repository.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/repositories/collection_repository.dart';
import '../../domain/repositories/comic_repository.dart';
import '../../domain/repositories/library_root_repository.dart';
import '../../domain/repositories/reading_progress_repository.dart';
import '../../domain/repositories/tag_repository.dart';
import '../../application/usecases/move_directory.dart';
import '../../application/usecases/scan_library.dart';
import '../../application/usecases/open_comic_file.dart';
import 'managed_library_provider.dart';

// ============================================================
// DataSource
// ============================================================

final comicTitleTagsProvider = StreamProvider<void>(
  (ref) => ComicTitleTags(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEventSinkProvider),
  ).watch(),
);

/// Library 本地数据源（Phase 9：注入同步事件接收器，写入产生 SyncEvent）
final libraryLocalDataSourceProvider = Provider<LibraryLocalDataSource>((ref) {
  return LibraryLocalDataSource(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEventSinkProvider),
    (path, chapter) => ref
        .read(metadataSyncServiceProvider)
        .restoreProgress(SyncKeys.comicSyncKey(path), chapterSortKey: chapter),
  );
});

// ============================================================
// Repository（接口 + 实现）
// ============================================================

final alternateSourceReboundProvider = Provider<AlternateSourceRebound>((ref) {
  return (fromPath, toPath, chapters) async {
    final from = SyncKeys.comicSyncKey(fromPath),
        to = SyncKeys.comicSyncKey(toPath);
    if (from == to &&
        chapters.entries.every((entry) => entry.key == entry.value)) {
      return;
    }
    final books = await ref.read(appDatabaseProvider).comicDao.getAll();
    final destination = books.where(
      (book) => SyncKeys.comicSyncKey(book.sourcePath) == to,
    );
    if ((from != to &&
            books.any(
              (book) => SyncKeys.comicSyncKey(book.sourcePath) == from,
            )) ||
        destination.length != 1 ||
        destination.single.isPrivate) {
      return;
    }
    await ref
        .read(syncEventStoreProvider)
        .rebindComicEvents(from, to, chapters);
    await ref.read(metadataSyncServiceProvider).restoreProgress(to);
  };
});

final libraryRootRepositoryProvider = Provider<LibraryRootRepository>((ref) {
  return LibraryRootRepositoryImpl(
    ref.watch(libraryLocalDataSourceProvider),
    files: ref.watch(fileSystemServiceProvider),
    onRebound: ref.watch(alternateSourceReboundProvider),
    syncIncomingRoot: ref.watch(syncIncomingDirProvider).path,
  );
});

final comicRepositoryProvider = Provider<ComicRepository>((ref) {
  return ComicRepositoryImpl(
    ref.watch(libraryLocalDataSourceProvider),
    syncIncomingRoot: ref.watch(syncIncomingDirProvider).path,
  );
});

final chapterRepositoryProvider = Provider<ChapterRepository>((ref) {
  return ChapterRepositoryImpl(ref.watch(libraryLocalDataSourceProvider));
});

final bookmarkRepositoryProvider = Provider<BookmarkRepository>((ref) {
  return BookmarkRepositoryImpl(
    BookmarkLocalStore(ref.watch(appDatabaseProvider)),
    ref.watch(syncEventSinkProvider),
  );
});

final comicBookmarksProvider = StreamProvider.autoDispose
    .family<List<Bookmark>, int>((ref, comicId) {
      return ref.watch(bookmarkRepositoryProvider).watchByComic(comicId);
    });

final comicBookmarkCountProvider = StreamProvider.autoDispose.family<int, int>(
  (ref, comicId) =>
      ref.watch(bookmarkRepositoryProvider).watchCountByComic(comicId),
);

final readingProgressRepositoryProvider = Provider<ReadingProgressRepository>((
  ref,
) {
  return ReadingProgressRepositoryImpl(
    ref.watch(libraryLocalDataSourceProvider),
  );
});

final tagRepositoryProvider = Provider<TagRepository>((ref) {
  return TagRepositoryImpl(ref.watch(libraryLocalDataSourceProvider));
});

final collectionRepositoryProvider = Provider<CollectionRepository>((ref) {
  return CollectionRepositoryImpl(ref.watch(libraryLocalDataSourceProvider));
});

// ============================================================
// Scanner
// ============================================================

/// 漫画库扫描器
final libraryScannerProvider = Provider<LibraryScanner>((ref) {
  final managedBase = ref.watch(managedStorageBaseDirProvider).path;
  return LibraryScanner(
    fileSystem: ref.watch(fileSystemServiceProvider),
    comicRepository: ref.watch(comicRepositoryProvider),
    chapterRepository: ref.watch(chapterRepositoryProvider),
    libraryRootRepository: ref.watch(libraryRootRepositoryProvider),
    identity: ref.watch(libraryIndexIdentityProvider),
    syncIncomingPath: ref.watch(syncIncomingDirProvider).path,
    importsPath: '$managedBase/imports',
    privacyPath: '$managedBase/${LibraryDirectoryNames.privacyFolderName}',
    migratedPath: ref.watch(managedLibraryPathProvider) == null
        ? null
        : '$managedBase/$managedLibraryMigratedContentDirectoryName',
    repairIndexedCopies: ref.watch(repairReceivedArchiveProvider),
  );
});

final openComicFileProvider = Provider<OpenComicFile>((ref) {
  final libraryDirectory = ref.watch(managedStorageBaseDirProvider);
  final removeOriginal = ImportedArchiveSourceRemoval(
    database: ref.watch(appDatabaseProvider),
    libraryDirectory: libraryDirectory,
    builtInDirectory: ref.watch(builtInLibraryStorageDirProvider),
    isCustomLibrary: ref.watch(managedLibraryPathProvider) != null,
  );
  return OpenComicFile(
    imports: ref.watch(archiveImportServiceProvider),
    comics: ref.watch(comicRepositoryProvider),
    chapters: ref.watch(chapterRepositoryProvider),
    identity: ref.watch(libraryIndexIdentityProvider),
    isManagedPath: (path) => managedPathContains(path, libraryDirectory.path),
    onSourceRebound: ref.watch(alternateSourceReboundProvider),
    removeOriginal: removeOriginal.call,
    runOperation: ref.watch(managedLibraryOperationsProvider).run,
  );
});

// ============================================================
// Phase 6：缩略图 / Hash 后台服务
// ============================================================

/// 封面缩略图服务
///
/// 注入平台文件系统（Android SAF 路径需经原生通道读取封面）。
final thumbnailServiceProvider = Provider<ThumbnailService>((ref) {
  final root =
      ref.watch(managedLibraryPathProvider) ??
      ref.watch(builtInLibraryStorageDirProvider).path;
  return ThumbnailServiceImpl(
    fileSystem: ref.watch(fileSystemServiceProvider),
    directory: Directory('$root/thumbnails'),
  );
});

/// 文件 Hash 服务
final comicHashServiceProvider = Provider<ComicHashService>((ref) {
  return ComicHashService(
    ref.watch(appDatabaseProvider),
    fileSystem: ref.watch(fileSystemServiceProvider),
  );
});

final libraryIndexIdentityProvider = Provider<LibraryIndexIdentity>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return LibraryIndexIdentityStore(
    db,
    ref.watch(comicHashServiceProvider),
    // Import and scan register the chapter before its content digest is ready.
    onFingerprintIndexed: (chapter, fingerprint) async {
      final events = ref.read(syncEventStoreProvider);
      if (ref.read(syncSelectionProvider).collections) {
        await PrivacyPlacementStore(
          db,
          events,
        ).restoreIndexedBook(chapter.comicId);
      }
      const filePrefix = 'sha256-file:';
      if (!fingerprint.startsWith(filePrefix) ||
          !await events.hasPendingArchiveEvents(
            fingerprint.substring(filePrefix.length),
          )) {
        return;
      }
      final book = await db.comicDao.getById(chapter.comicId);
      if (book == null || book.isPrivate) return;
      await ref
          .read(metadataSyncServiceProvider)
          .restoreProgress(
            SyncKeys.comicSyncKey(book.sourcePath),
            chapterSortKey: chapter.sortKey,
          );
    },
  );
});

final missingComicSourcesProvider = StreamProvider<Set<int>>(
  (ref) => ref.watch(libraryIndexIdentityProvider).watchMissingComics(),
);
final missingChapterSourcesProvider = StreamProvider<Set<int>>(
  (ref) => ref.watch(libraryIndexIdentityProvider).watchMissingChapters(),
);

/// 按漫画共享异步文件查询，扫描或接收更新后重新读取文件版本。
final comicThumbnailProvider = FutureProvider.autoDispose
    .family<ComicThumbnail?, int>(
      (ref, comicId) =>
          statThumbnail(ref.watch(thumbnailServiceProvider), comicId),
    );

// ============================================================
// 目录内容（文件页目录内容页 / 隐私文件夹）
// ============================================================

final publicComicCountsByRootProvider =
    StreamProvider.autoDispose<Map<int, int>>(
      (ref) => ref
          .watch(comicRepositoryProvider)
          .watchPublicCountsByRoot()
          .distinct(mapEquals),
    );

final comicsByRootProvider = StreamProvider.autoDispose
    .family<List<ComicListItem>, int>(
      (ref, rootId) =>
          ref.watch(comicRepositoryProvider).watchPublicComicsByRoot(rootId),
    );

/// 隐私目录页仅在会话已解锁时订阅。
final privacyComicsProvider = StreamProvider.autoDispose<List<ComicListItem>>(
  (ref) => ref.watch(comicRepositoryProvider).watchPrivateComics(),
);

// ============================================================
// 目录转移（总集 / 隐私）
// ============================================================

/// 漫画目录转移服务（总集文件夹 / 隐私文件夹）
final libraryDirectoryServiceProvider = Provider<LibraryDirectoryService>((
  ref,
) {
  return LibraryDirectoryService(
    ref.watch(appDatabaseProvider),
    onPrivacyChanged: ref.watch(syncEventSinkProvider).recordPrivacyPlacement,
  );
});

/// 目录转移 UseCase
final moveDirectoryUseCaseProvider = Provider<MoveDirectory>((ref) {
  return MoveDirectory(ref.watch(libraryDirectoryServiceProvider));
});

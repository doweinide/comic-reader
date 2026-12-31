import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../sync/presentation/providers/sync_providers.dart'
    show queueImportedThumbnails;
import '../../data/services/managed_comic_import.dart';
import 'library_providers.dart';
import 'managed_library_provider.dart';

final managedComicImportProvider = Provider<ManagedComicImport>((ref) {
  final operations = ref.watch(managedLibraryOperationsProvider);
  return ManagedComicImport(
    database: ref.watch(appDatabaseProvider),
    local: ref.watch(libraryLocalDataSourceProvider),
    identity: ref.watch(libraryIndexIdentityProvider),
    libraryDirectory: ref.watch(managedStorageBaseDirProvider),
    builtInDirectory: ref.watch(builtInLibraryStorageDirProvider),
    runOperation: operations.run,
    onBooksImported: (ids) => queueImportedThumbnails(ref, ids),
    isSessionActive: () => operations.isActive,
    openBuiltInDatabase: ref.watch(managedLibraryPathProvider) != null
        ? AppDatabase.new
        : null,
  );
});

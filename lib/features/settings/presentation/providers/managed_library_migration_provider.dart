import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_providers.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../library/presentation/providers/managed_library_provider.dart';
import '../../../library/presentation/providers/library_shelf_order.dart';
import '../../data/managed_library_migration.dart';

final managedLibraryMigrationProvider = Provider<ManagedLibraryMigration>((
  ref,
) {
  final devicePreferences = ref.watch(localStorageProvider);
  final libraryPreferences = ref.watch(libraryLocalStorageProvider);
  return ManagedLibraryMigration(
    database: ref.watch(appDatabaseProvider),
    fileSystem: ref.watch(fileSystemServiceProvider),
    builtInStorage: ref.watch(builtInLibraryStorageDirProvider),
    currentStorage: ref.watch(managedStorageBaseDirProvider),
    openBuiltInDatabase: ref.watch(managedLibraryPathProvider) != null
        ? AppDatabase.new
        : null,
    readShelfOrders: (fromBuiltIn) => readStoredLibraryShelfOrders(
      fromBuiltIn ? devicePreferences : libraryPreferences,
    ),
  );
});

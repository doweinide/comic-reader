import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../platform/app_storage_locations.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../library/presentation/providers/scan_controller.dart';
import '../../data/storage_usage_service.dart';
import '../../domain/storage_usage.dart';

final storageUsageProvider = FutureProvider.autoDispose<StorageUsage>((
  ref,
) async {
  final database = ref.watch(appDatabaseProvider);
  final fileSystem = ref.watch(fileSystemServiceProvider);
  final appSupport = ref.watch(managedStorageBaseDirProvider);
  final restoreScopedAccess = ref.watch(restoreScopedAccessProvider.future);
  var cancelled = false;
  ref.onDispose(() => cancelled = true);

  final locations = await getAppStorageLocations(appSupport);
  await restoreScopedAccess;
  return readStorageUsage(
    database: database,
    fileSystem: fileSystem,
    appSupport: appSupport,
    locations: locations,
    isCancelled: () => cancelled,
  );
});

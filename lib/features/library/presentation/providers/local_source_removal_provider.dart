import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../files/presentation/providers/privacy_providers.dart';
import '../../../sync/presentation/providers/sync_providers.dart'
    show syncIncomingDirProvider;
import '../../data/services/local_source_removal.dart';

import 'library_providers.dart' show alternateSourceReboundProvider;

final localSourceRemovalProvider = Provider<LocalSourceRemoval>((ref) {
  return LocalSourceRemoval(
    ref.watch(appDatabaseProvider),
    ref.watch(fileSystemServiceProvider),
    managedDirectory: ref.watch(managedStorageBaseDirProvider).path,
    incomingDirectory: ref.watch(syncIncomingDirProvider).path,
    onRebound: ref.watch(alternateSourceReboundProvider),
    privacyUnlocked: () => ref.read(privacyFolderUnlockedProvider),
  );
});

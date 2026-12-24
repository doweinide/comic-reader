import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../sync/presentation/providers/sync_providers.dart'
    show syncEventSinkProvider;
import '../../data/backup_file_store.dart';
import '../../data/library_backup_service.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../data/automatic_backup_service.dart';
import '../../domain/automatic_backup.dart';

final libraryBackupServiceProvider = Provider<LibraryBackupService>((ref) {
  return LibraryBackupService(
    ref.watch(appDatabaseProvider),
    events: ref.watch(syncEventSinkProvider),
  );
});

final backupFileStoreProvider = Provider<BackupFileStore>(
  (ref) => BackupFileStore(),
);

final automaticBackupServiceProvider = Provider<AutomaticBackupService>((ref) {
  final service = AutomaticBackupService(
    ref.watch(appDatabaseProvider),
    ref.watch(libraryBackupServiceProvider),
    Directory('${ref.watch(managedStorageBaseDirProvider).path}/backups'),
  );
  ref.onDispose(service.dispose);
  return service;
});

final automaticBackupStateProvider = StreamProvider<AutomaticBackupState>((
  ref,
) async* {
  final service = ref.watch(automaticBackupServiceProvider);
  await service.start();
  yield service.state;
  yield* service.changes;
});

final automaticBackupAutoStartProvider = FutureProvider<void>((ref) async {
  final service = ref.watch(automaticBackupServiceProvider);
  final observer = _AutomaticBackupLifecycle(service);
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  service.setActive(
    WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
  );
  await service.start();
});

class _AutomaticBackupLifecycle with WidgetsBindingObserver {
  _AutomaticBackupLifecycle(this.service);
  final AutomaticBackupService service;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      service.setActive(state == AppLifecycleState.resumed);
}

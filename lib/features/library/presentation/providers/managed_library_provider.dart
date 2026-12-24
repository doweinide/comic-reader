import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../core/storage/local_storage.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../data/local/keys/library_storage_keys.dart';

bool get supportsManagedLibrarySelection =>
    !kIsWeb &&
    switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => true,
      _ => false,
    };

final managedLibraryPathProvider = Provider<String?>((ref) => null);
final managedLibraryIdProvider = Provider<String?>((ref) => null);
final managedLibraryOpenErrorProvider = Provider<String?>((ref) => null);

String defaultManagedLibraryDisplayName(String? path) => path == null
    ? '漫画阅读器'
    : Uri.file(path).pathSegments.lastWhere(
        (segment) => segment.isNotEmpty,
        orElse: () => '目录',
      );

final managedLibraryNameProvider = FutureProvider<String>((ref) async {
  final settings = ref.watch(appDatabaseProvider).appSettingDao;
  final path = ref.watch(managedLibraryPathProvider);
  final name = await settings.get(LibraryStorageKeys.managedLibraryDisplayName);
  final displayName = name?.trim();
  return displayName == null || displayName.isEmpty
      ? defaultManagedLibraryDisplayName(path)
      : displayName;
});

final renameManagedLibraryProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  final settings = ref.watch(appDatabaseProvider).appSettingDao;
  final operations = ref.watch(managedLibraryOperationsProvider);
  return (name) async {
    final displayName = name.trim();
    if (displayName.isEmpty) throw const FormatException('请输入书库名称');
    await operations.run(() async {
      await settings.set(
        LibraryStorageKeys.managedLibraryDisplayName,
        displayName,
      );
      if (operations.isActive) ref.invalidate(managedLibraryNameProvider);
    });
  };
});

final switchManagedLibraryProvider = Provider<Future<void> Function(String?)>(
  (ref) =>
      (_) async => throw StateError('当前无法切换书库'),
);

final libraryLocalStorageProvider = Provider<LocalStorage>((ref) {
  final storage = ref.watch(localStorageProvider);
  final id = ref.watch(managedLibraryIdProvider);
  return id == null ? storage : storage.scoped('library_$id');
});

final managedLibraryOperationsProvider = Provider<ManagedLibraryOperations>((
  ref,
) {
  final operations = ManagedLibraryOperations();
  ref.onDispose(operations.retire);
  return operations;
});

class ManagedLibraryOperations {
  Future<void> _pending = Future.value();
  int _inProgress = 0;
  bool _switching = false;
  bool _retired = false;

  bool get isActive => !_retired;

  Future<T> run<T>(Future<T> Function() operation) async {
    if (_switching || _retired) throw StateError('书库正在切换，请稍后重试');
    _inProgress++;
    try {
      final queued = _pending.then((_) => operation());
      _pending = queued.then<void>((_) {}, onError: (Object _) {});
      return await queued;
    } finally {
      _inProgress--;
    }
  }

  void beginSwitch() {
    if (_switching || _retired) throw StateError('书库正在切换');
    if (_inProgress > 0) throw StateError('请等待当前书库操作完成');
    _switching = true;
  }

  void endSwitch() => _switching = false;
  void retire() => _retired = true;
}

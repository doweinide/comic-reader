import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/logger.dart';
import '../../data/services/file_system_service_impl.dart';
import '../../data/services/saf_file_system_service.dart';
import '../../data/services/archive_import_service_impl.dart';
import '../../domain/contracts/archive_import_service.dart';
import '../../domain/contracts/file_system_service.dart';

/// 应用管理目录基址（总集文件夹 / 隐私文件夹存放于此）
///
/// 需在 bootstrap 中通过 override 注入已解析的应用支持目录；
/// 未注入时回退系统临时目录（仅测试环境应出现）。
final managedStorageBaseDirProvider = Provider<Directory>((ref) {
  AppLogger.w(
    'managedStorageBaseDirProvider 未在 bootstrap 中 override，'
    '回退系统临时目录（仅测试环境应出现）',
  );
  return Directory.systemTemp.createTempSync('comic_managed_fallback');
});

final builtInLibraryStorageDirProvider = Provider<Directory>(
  (ref) => ref.watch(managedStorageBaseDirProvider),
);

/// 文件系统服务（Phase 7 按平台注入）
///
/// - Android：SAF（content:// 文档 Uri，其余路径回落 dart:io）
/// - 其他端：dart:io 直读
///
/// 独立成文件供 library / sync 等 feature 共享注入，
/// 避免 feature provider 之间互相 import 形成环。
final fileSystemServiceProvider = Provider<FileSystemService>((ref) {
  if (defaultTargetPlatform == TargetPlatform.android && !kIsWeb) {
    return SafFileSystemService(const FileSystemServiceImpl());
  }
  return const FileSystemServiceImpl();
});

final archiveImportServiceProvider = Provider<ArchiveImportService>((ref) {
  return ArchiveImportServiceImpl(
    fileSystem: ref.watch(fileSystemServiceProvider),
    storageDirectory: Directory(
      '${ref.watch(managedStorageBaseDirProvider).path}/imports',
    ),
  );
});

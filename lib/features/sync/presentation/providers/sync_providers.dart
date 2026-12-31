import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_providers.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../../core/utils/logger.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../library/domain/entities/comic.dart';
import '../../../library/presentation/providers/managed_library_provider.dart';
import '../../../library/presentation/providers/page_color_index_provider.dart'
    show pageColorLocalWritesProvider;
import '../../../library/presentation/providers/page_color_store_provider.dart';
import '../../../library/presentation/providers/page_ocr_provider.dart'
    show pageOcrLocalWritesProvider, pageOcrStoreProvider;
import '../../../library/presentation/providers/library_providers.dart'
    show
        chapterRepositoryProvider,
        bookmarkRepositoryProvider,
        comicRepositoryProvider,
        comicThumbnailProvider,
        libraryIndexIdentityProvider,
        thumbnailServiceProvider;
import '../../connectivity/data/device_connectivity_service_impl.dart';
import '../../connectivity/domain/device_connectivity.dart';
import '../../data/device_local_data_source.dart';
import '../../data/local/keys/sync_storage_keys.dart';
import '../../data/sync_activity_store.dart';
import '../../data/sync_file_progress_store.dart';
import '../../application/library_merge_service.dart';
import '../../data/sync_round_coordinator.dart';
import '../../domain/sync_exception.dart';
import '../../domain/entities/sync_activity.dart';
import '../../domain/entities/device.dart';
import '../../domain/entities/sync_selection.dart';
import '../../metadata/data/manifest_builder.dart';
import '../../metadata/data/sync_event_local_data_source.dart';
import '../../pairing/data/pairing_client_impl.dart';
import '../../pairing/domain/pairing.dart';
import '../../scheduler/data/sync_scheduler_impl.dart';
import '../../scheduler/domain/sync_scheduler.dart';
import '../../transfer/data/transfer_task_local_data_source.dart';
import '../../identity/data/device_identity_store.dart';
import '../../identity/data/resilient_token_store.dart';
import '../../data/device_repository_impl.dart';
import '../../metadata/data/metadata_sync_service_impl.dart';
import '../../metadata/data/sync_client.dart';
import '../../metadata/data/sync_event_sink_impl.dart';
import '../../metadata/data/sync_routes.dart';
import '../../transfer/data/file_sync_service_impl.dart';
import '../../transfer/data/incoming_archive_page_counts.dart';
import '../../transfer/data/transfer_service_impl.dart';
import '../../transfer/domain/file_sync_service.dart';
import '../../metadata/domain/sync_event_sink.dart';
import '../../metadata/domain/sync_service.dart';
import '../../identity/domain/token_store.dart';
import '../../domain/entities/sync_task.dart';
import '../../domain/repositories/device_repository.dart';
import '../models/sync_views.dart';
import 'sync_selection_provider.dart';
import 'peer_transfer_provider.dart';

export 'sync_selection_provider.dart';
export 'peer_transfer_provider.dart';

// ============================================================
// 基础设施 Provider（Phase 9 / 10）
// ============================================================

/// 配对令牌存储（SecureStorage + SharedPreferences 双写，抗 Keychain -25244）
final syncTokenStoreProvider = Provider<SyncTokenStore>((ref) {
  return ResilientSyncTokenStore(
    ref.watch(secureStorageProvider),
    ref.watch(libraryLocalStorageProvider),
    secureKeyPrefix: SyncStorageKeys.libraryPrefix(
      ref.watch(managedLibraryIdProvider),
    ),
  );
});

/// 本机身份存储（自 device_providers 移入：同步基础设施层）
final deviceIdentityStoreProvider = Provider<DeviceIdentityStore>((ref) {
  return DeviceIdentityStore(ref.watch(libraryLocalStorageProvider));
});

/// 设备仓库（自 device_providers 移入：同步基础设施层）
final deviceRepositoryProvider = Provider<DeviceRepository>((ref) {
  return DeviceRepositoryImpl(
    DeviceLocalDataSource(ref.watch(appDatabaseProvider)),
  );
});

/// 同步事件日志（Outbox / Inbox / 游标 / 冲突）
final syncEventStoreProvider = Provider<SyncEventLocalDataSource>((ref) {
  return SyncEventLocalDataSource(ref.watch(appDatabaseProvider));
});

/// 元数据变更事件接收器（Library 数据层写入后调用）
final syncEventSinkProvider = Provider<SyncEventSink>((ref) {
  return SyncEventSinkImpl(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEventStoreProvider),
    ref.watch(deviceIdentityStoreProvider),
  );
});

/// 同步 HTTP 客户端（对端访问）
final syncClientProvider = Provider<SyncClient>((ref) => SyncClient());

/// 配对客户端（ping / confirm）
final pairingClientProvider = Provider<PairingClient>((ref) {
  return PairingClientImpl();
});

/// 设备连通性服务（P0：Discovery 与 Connectivity 分离）
///
/// 在线 = 主动探测成功；mDNS 地址只是 candidate。
final deviceConnectivityProvider = Provider<DeviceConnectivity>((ref) {
  final identityStore = ref.watch(deviceIdentityStoreProvider);
  final service = DeviceConnectivityServiceImpl(
    pingClient: ref.watch(pairingClientProvider),
    syncClient: ref.watch(syncClientProvider),
    tokenStore: ref.watch(syncTokenStoreProvider),
    selfDeviceId: () async => (await identityStore.load()).deviceId,
  );
  ref.onDispose(service.dispose);
  return service;
});

/// 本次会话的实际同步执行记录。
final syncActivityStoreProvider = Provider<SyncActivityStore>((ref) {
  final store = SyncActivityStore();
  ref.onDispose(store.dispose);
  return store;
});

final syncActivitiesProvider = StreamProvider<List<SyncActivity>>((ref) {
  return ref.watch(syncActivityStoreProvider).watch();
});

/// 流首帧未到时使用已有记录，避免同步界面短暂清空。
final syncActivityRowsProvider = Provider.autoDispose<List<SyncActivity>>((
  ref,
) {
  final store = ref.watch(syncActivityStoreProvider);
  return store.currentRows(
    ref.watch(syncActivitiesProvider).valueOrNull ?? store.activities,
  );
});

final syncRoundCoordinatorProvider = Provider<SyncRoundCoordinator>((ref) {
  final connectivity = ref.watch(deviceConnectivityProvider);
  final devices = ref.watch(deviceRepositoryProvider);
  final tokens = ref.watch(syncTokenStoreProvider);
  final identity = ref.watch(deviceIdentityStoreProvider);
  final client = ref.watch(syncClientProvider);
  final coordinator = SyncRoundCoordinator(
    ref.watch(syncActivityStoreProvider),
    ref.watch(transferTaskStoreProvider).rotateHistory,
    (peer, notice) async {
      final device = await devices.getDevice(peer);
      if (device == null || device.pairStatus == PairStatus.blocked) {
        throw SyncHttpException('设备未配对');
      }
      final resolving = connectivity.of(peer) == null && device.address != null
          ? connectivity.probe(peer, candidateAddress: device.address)
          : connectivity.resolveAddress(peer);
      final address = await resolving.timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
      final token = await tokens.read(peer);
      if (address == null || token == null) throw SyncHttpException('无法连接配对设备');
      return client.publishRound(
        address: address,
        token: token,
        selfDeviceId: (await identity.load()).deviceId,
        notice: notice,
      );
    },
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// 元数据同步服务与地址确认、执行反馈的组装。
final metadataSyncServiceProvider = Provider<SyncService>((ref) {
  return MetadataSyncServiceImpl(
    ref.watch(appDatabaseProvider),
    ref.watch(syncEventStoreProvider),
    ref.watch(syncTokenStoreProvider),
    ref.watch(deviceRepositoryProvider),
    ref.watch(deviceIdentityStoreProvider),
    ref.watch(syncClientProvider),
    200,
    ref.watch(deviceConnectivityProvider),
    ref.watch(bookmarkRepositoryProvider),
    ref.watch(syncActivityStoreProvider),
    () => ref.read(syncSelectionProvider),
    ref.watch(pageColorIndexStoreProvider),
    ref.watch(fileSystemServiceProvider),
    ref.watch(syncRoundCoordinatorProvider),
    ref.watch(pageOcrStoreProvider),
  );
});

final libraryMergeServiceProvider = Provider<LibraryMergeService>((ref) {
  return LibraryMergeService(
    rounds: ref.watch(syncRoundCoordinatorProvider),
    metadata: ref.watch(metadataSyncServiceProvider),
    files: ref.watch(fileSyncServiceProvider),
    activities: ref.watch(syncActivityStoreProvider),
    selection: () => ref.read(syncSelectionProvider),
  );
});

typedef CancelSynchronization =
    Future<void> Function({String? deviceId, bool interrupted});

final syncCancellationInProgressProvider = StateProvider<bool>((ref) => false);

/// UI cancellation stops both directions and drains, without deleting data.
/// A merge is canceled as a whole; single-device actions are used outside a
/// running merge so one operation cannot schedule that device again afterward.
final cancelSynchronizationProvider = Provider<CancelSynchronization>((ref) {
  var pending = 0;
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return ({String? deviceId, bool interrupted = false}) async {
    pending++;
    ref.read(syncCancellationInProgressProvider.notifier).state = true;
    try {
      final scheduler = ref.read(syncSchedulerProvider);
      final routes = ref.read(syncRoutesProvider);
      final files = ref.read(fileSyncServiceProvider);
      final merge = deviceId == null
          ? ref.read(libraryMergeServiceProvider)
          : null;
      ref.read(syncRoundCoordinatorProvider).cancel(deviceId: deviceId);
      routes.cancelMetadata(deviceId: deviceId);
      await Future.wait([
        routes.cancelFileStreams(deviceId: deviceId),
        scheduler.cancelSync(deviceId: deviceId),
        files.cancelSync(deviceId: deviceId, interrupted: interrupted),
        if (merge != null) merge.cancel(interrupted: interrupted),
      ]);
    } finally {
      pending--;
      if (!disposed) {
        ref.read(syncCancellationInProgressProvider.notifier).state =
            pending > 0;
      }
    }
  };
});

/// 系统网络能力，用于发现网络恢复并接续已创建的任务。
final syncSystemConnectivityProvider = Provider<Connectivity>((ref) {
  return Connectivity();
});

/// Active server file streams observe revocation, independently of the client
/// task scheduler. Restoring permission only permits new requests.
final syncServerNetworkPolicyProvider = Provider<Stream<bool>>((ref) {
  final controller = StreamController<bool>.broadcast(sync: true);
  ref.listen<bool>(
    syncSelectionProvider.select((selection) => selection.comicFiles),
    (_, enabled) => controller.add(enabled),
  );
  ref.onDispose(() {
    // A server/provider being replaced must not leave detached file streams.
    controller.add(false);
    unawaited(controller.close());
  });
  return controller.stream;
});

/// 自动同步调度器（Outbox / 在线 / 网络恢复 / 同步内容变更触发）
///
/// 文件传输进行中时跳过自动元数据同步，避免抢带宽导致假超时。
final syncSchedulerProvider = Provider<SyncScheduler>((ref) {
  final scheduler = SyncSchedulerImpl(
    syncService: ref.watch(metadataSyncServiceProvider),
    deviceRepository: ref.watch(deviceRepositoryProvider),
    connectivity: ref.watch(deviceConnectivityProvider),
    systemConnectivity: ref.watch(syncSystemConnectivityProvider),
    resumeTransfers: (peer) async {
      if (!ref.read(syncSelectionProvider).comicFiles) return;
      try {
        await ref.read(fileSyncServiceProvider).resumePeerTransfers(peer);
      } catch (error, stack) {
        AppLogger.w('检查可续传的漫画文件失败', error, stack);
      }
    },
    transferBusy: () => ref.read(syncTransferActiveProvider),
  );
  ref.onDispose(scheduler.dispose);
  return scheduler;
});

/// App 启动时监听事件与网络；网络暂停随设备重连恢复。
final syncSchedulerAutoStartProvider = FutureProvider<void>((ref) async {
  final scheduler = ref.watch(syncSchedulerProvider);
  final sink = ref.watch(syncEventSinkProvider);
  final colorWrites = ref.watch(pageColorLocalWritesProvider);
  final ocrWrites = ref.watch(pageOcrLocalWritesProvider);
  final newEditions = ref.watch(pageOcrStoreProvider).watchNewPublicEditions();
  var disposed = false;
  ref.onDispose(() => disposed = true);

  Future<void> pauseDisabledFiles() async {
    if (disposed || ref.read(syncSelectionProvider).comicFiles) return;
    try {
      await ref.read(fileSyncServiceProvider).pauseAll();
    } catch (error, stack) {
      AppLogger.w('暂停漫画文件同步失败', error, stack);
    }
  }

  ref.listen<SyncSelection>(syncSelectionProvider, (previous, selection) {
    scheduler.notifyOutboxActivity();
    if (previous?.comicFiles == true && !selection.comicFiles) {
      unawaited(pauseDisabledFiles());
    }
  });
  ref.listen<bool>(syncTransferActiveProvider, (_, busy) {
    if (busy) unawaited(pauseDisabledFiles());
  });
  await scheduler.start();
  if (disposed) return;
  final sub = sink.onOutboxActivity.listen((_) {
    scheduler.notifyOutboxActivity();
  });
  ref.onDispose(sub.cancel);
  final colorSub = colorWrites.listen((_) {
    if (ref.read(syncSelectionProvider).pageColorIndex) {
      scheduler.notifyOutboxActivity();
    }
  });
  ref.onDispose(colorSub.cancel);
  void queueOcrExchange() {
    if (ref.read(syncSelectionProvider).pageOcrIndex) {
      scheduler.notifyIndexAvailability();
    }
  }

  final ocrSub = ocrWrites.listen((_) => queueOcrExchange());
  ref.onDispose(ocrSub.cancel);
  final editionsSub = newEditions.listen(
    (_) => queueOcrExchange(),
    onError: (Object error, StackTrace stack) {
      AppLogger.w('监听可同步的漫画章节失败', error, stack);
    },
  );
  ref.onDispose(editionsSub.cancel);
  await pauseDisabledFiles();
});

/// Manifest 构建器（Phase 10）
///
/// 文件访问走平台文件系统服务：Android 端章节路径是 SAF 文档 Uri，
/// dart:io 无法列出 / 读取，不走抽象服务会产出空清单。
final manifestBuilderProvider = Provider<ManifestBuilder>((ref) {
  return ManifestBuilder(
    ref.watch(appDatabaseProvider),
    ref.watch(fileSystemServiceProvider),
  );
});

final syncFileProgressStoreProvider = Provider<SyncFileProgressStore>((ref) {
  final store = SyncFileProgressStore();
  ref.onDispose(store.dispose);
  return store;
});

final syncServerRequestsByPeerProvider =
    StreamProvider.autoDispose<Map<String, int>>((ref) {
      return ref.watch(syncFileProgressStoreProvider).watchRequestCounts();
    });

final syncServerTransferringWithDeviceProvider = Provider.autoDispose
    .family<bool, String>((ref, peer) {
      return ref.watch(
        syncServerRequestsByPeerProvider.select(
          (counts) => counts.valueOrNull?.containsKey(peer) ?? false,
        ),
      );
    });

/// 传输任务持久化
final transferTaskStoreProvider = Provider<TransferTaskLocalDataSource>((ref) {
  return TransferTaskLocalDataSource(
    ref.watch(appDatabaseProvider),
    onTaskChanged: ref.watch(syncFileProgressStoreProvider).recordTask,
  );
});

// ============================================================
// 同步存储目录
// ============================================================

/// 同步存储基础目录（app support）
///
/// 需在 bootstrap 中通过 override 注入已解析的目录；
/// 未注入时回退系统临时目录（测试环境）。
final syncStorageBaseDirProvider = Provider<Directory>((ref) {
  AppLogger.w(
    'syncStorageBaseDirProvider 未在 bootstrap 中 override，'
    '回退系统临时目录（仅测试环境应出现）',
  );
  return Directory.systemTemp.createTempSync('comic_sync_fallback');
});

/// 文件同步接收目录（`<base>/sync_incoming/<comicSyncKey>/...`）
final syncIncomingDirProvider = Provider<Directory>((ref) {
  return Directory(
    '${ref.watch(syncStorageBaseDirProvider).path}/sync_incoming',
  );
});

final repairIncomingArchivePageCountsProvider =
    StreamProvider.autoDispose<void>((ref) {
      var disposed = false;
      ref.onDispose(() => disposed = true);
      return repairIncomingArchivePageCounts(
        ref.watch(appDatabaseProvider),
        ref.watch(syncIncomingDirProvider),
        isDisposed: () => disposed,
      );
    });

// ============================================================
// HTTP 路由（挂载到配对服务）
// ============================================================

/// 同步路由（元数据 / Manifest / 文件下载上传）
///
/// [syncServerTransferCountProvider] 在文件流期间 +1，结束后 -1，
/// 让被拉取设备的 UI 能显示「传输中」。
final syncRoutesProvider = Provider<SyncRoutes>((ref) {
  final activity = ref.watch(syncServerTransferCountProvider.notifier);
  void onActivity(int delta) {
    // Closing the policy stream cancels in-flight bodies asynchronously. Their
    // finally blocks must not read a container that is already being disposed.
    if (!activity.mounted) return;
    final next = activity.state + delta;
    activity.state = next < 0 ? 0 : next;
  }

  final routes = SyncRoutes(
    rounds: ref.watch(syncRoundCoordinatorProvider),
    resumeTransfers: (peer) => ref
        .read(fileSyncServiceProvider)
        .resumePeerTransfers(peer, includePaused: true),
    receiveMissingComic: (deviceId, comicKey, cancellation) => ref
        .read(fileSyncServiceProvider)
        .receiveMissingComic(deviceId, comicKey, cancellation),
    pageColors: ref.watch(pageColorIndexStoreProvider),
    pageOcr: ref.watch(pageOcrStoreProvider),
    selection: () => ref.read(syncSelectionProvider),
    activityStore: ref.watch(syncActivityStoreProvider),
    fileProgress: ref.watch(syncFileProgressStoreProvider),
    db: ref.watch(appDatabaseProvider),
    eventStore: ref.watch(syncEventStoreProvider),
    tokenStore: ref.watch(syncTokenStoreProvider),
    syncService: ref.watch(metadataSyncServiceProvider),
    manifestBuilder: ref.watch(manifestBuilderProvider),
    incomingDir: ref.watch(syncIncomingDirProvider),
    localStorage: ref.watch(localStorageProvider),
    fileSystem: ref.watch(fileSystemServiceProvider),
    onTransferActivity: onActivity,
    networkGate: () async => ref.read(syncSelectionProvider).comicFiles,
    networkPolicyChanges: ref.watch(syncServerNetworkPolicyProvider),
  );
  ref.onDispose(routes.cancelFilePlanning);
  return routes;
});

// ============================================================
// 传输 / 文件同步（Phase 10）
// ============================================================

/// 传输服务（流式 + 断点续传 + Hash 校验 + 限速 + 动态并发）
final transferServiceProvider = Provider<TransferServiceImpl>((ref) {
  return TransferServiceImpl(
    ref.watch(transferTaskStoreProvider),
    ref.watch(syncClientProvider),
    ref.watch(syncTokenStoreProvider),
    ref.watch(deviceRepositoryProvider),
    ref.watch(deviceIdentityStoreProvider),
    connectivity: ref.watch(deviceConnectivityProvider),
    networkGate: () async => ref.read(syncSelectionProvider).comicFiles,
    eventStore: ref.watch(syncEventStoreProvider),
  );
});

/// 本机作为同步服务端时的活跃传输流数量（被对端拉取 / 推送）
///
/// 被拉取的设备也应在 UI 显示「传输中」，而不是空闲。
final syncServerTransferCountProvider = StateProvider<int>((ref) => 0);

final _busyTransferDevicesProvider = StreamProvider<Set<String>>((ref) {
  return ref.watch(transferTaskStoreProvider).watchBusyDeviceIds();
});

/// 本机是否正参与任何同步传输（客户端拉/推 或 服务端被拉/被推）
final syncTransferActiveProvider = Provider<bool>((ref) {
  if (ref.watch(syncServerTransferCountProvider) > 0) return true;
  return ref.watch(
    _busyTransferDevicesProvider.select(
      (devices) => devices.valueOrNull?.isNotEmpty ?? false,
    ),
  );
});

/// 指定对端是否正在与本机传输（客户端任务维度）
final syncTransferWithDeviceProvider = Provider.family<bool, String>((
  ref,
  deviceId,
) {
  return ref.watch(
    _busyTransferDevicesProvider.select(
      (devices) => devices.valueOrNull?.contains(deviceId) ?? false,
    ),
  );
});

/// Reconcile an archive with existing library editions after a legacy task
/// finishes. Bootstrap wires the library and sync stores together.
final repairReceivedArchiveProvider = Provider<Future<void> Function(int)?>(
  (ref) => null,
);

/// 文件同步服务（Manifest 比对 + 策略 + 入库）
///
/// 章节入库后异步生成封面缩略图（局域网同步进来的漫画此前只写库、
/// 不生成缩略图，ZIP 章节又没有 coverPath，书架封面会一直空白）。
final fileSyncServiceProvider = Provider<FileSyncService>((ref) {
  return FileSyncServiceImpl(
    ref.watch(appDatabaseProvider),
    ref.watch(syncClientProvider),
    ref.watch(syncTokenStoreProvider),
    ref.watch(deviceRepositoryProvider),
    ref.watch(deviceIdentityStoreProvider),
    ref.watch(transferTaskStoreProvider),
    ref.watch(transferServiceProvider),
    ref.watch(manifestBuilderProvider),
    ref.watch(syncIncomingDirProvider),
    connectivity: ref.watch(deviceConnectivityProvider),
    fileSystem: ref.watch(fileSystemServiceProvider),
    chapterIdentity: ref.watch(libraryIndexIdentityProvider),
    onChapterRegistered: (comicId, comicKey, chapterKey, isFirstChapter) async {
      await ref
          .read(metadataSyncServiceProvider)
          .restoreProgress(comicKey, chapterSortKey: chapterKey);
      if (isFirstChapter) {
        await ref.read(repairReceivedArchiveProvider)?.call(comicId);
      }
      if (isFirstChapter) unawaited(_generateThumbnailAfterSync(ref, comicId));
    },
    networkGate: () async => ref.read(syncSelectionProvider).comicFiles,
  );
});

/// 同步入库后的封面缩略图生成（首章触发；已存在则跳过）
Future<void> _generateThumbnailAfterSync(Ref ref, int comicId) async {
  try {
    final comic =
        (await ref.read(comicRepositoryProvider).getComic(comicId)).dataOrNull;
    if (comic == null) return;
    final thumbnailService = ref.read(thumbnailServiceProvider);
    if (await thumbnailService.exists(comicId)) return;
    final chapters =
        (await ref.read(chapterRepositoryProvider).getChapters(comicId))
            .dataOrNull ??
        const [];
    final first = chapters.isNotEmpty ? chapters.first : null;
    // ZIP / CBZ：first.chapterPath 即压缩包；文件夹章节用 coverPath / 首页
    final ok = await thumbnailService.generate(comic, first);
    if (ok) {
      ref.invalidate(comicThumbnailProvider(comicId));
    }
  } catch (e, s) {
    AppLogger.w('同步后缩略图生成失败（comicId=$comicId）', e, s);
  }
}

// Retry state belongs to the same catalog and cache as the first pass. Store
// only IDs so a moved or removed source is looked up again before retrying.
final _shelfCoverRepairProvider = Provider(
  (ref) => (
    comics: ref.watch(comicRepositoryProvider),
    chapters: ref.watch(chapterRepositoryProvider),
    thumbnails: ref.watch(thumbnailServiceProvider),
    queue: _CoverQueue(),
  ),
);

class _CoverQueue {
  // null until a complete catalog pass succeeds. An empty set means up to date.
  Set<int>? pending;
}

void queueImportedThumbnails(Ref ref, Set<int> ids) {
  if (ids.isEmpty || !ref.exists(_shelfCoverRepairProvider)) return;
  final queue = ref.read(_shelfCoverRepairProvider).queue;
  queue.pending?.addAll(ids);
  ref.invalidate(ensureMissingThumbnailsProvider);
}

/// 首次打开书架补查全部封面，后续只处理新导入和未完成项。
final ensureMissingThumbnailsProvider = FutureProvider.autoDispose<void>((
  ref,
) async {
  final keepAlive = ref.keepAlive();
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final repair = ref.watch(_shelfCoverRepairProvider);
  try {
    final Iterable<(int, Comic?)> candidates;
    final pending = repair.queue.pending;
    if (pending == null) {
      final result = await repair.comics.getComics();
      if (disposed) return;
      final comics = result.dataOrNull;
      if (comics == null) {
        AppLogger.w('无法读取待补齐封面的书库', result.failureOrNull);
        keepAlive.close();
        return;
      }
      candidates = comics.map((comic) => (comic.id, comic));
    } else {
      candidates = pending.map((id) => (id, null)).toList();
    }
    final failed = <int>{};
    for (final (id, original) in candidates) {
      if (disposed) return;
      try {
        if (await repair.thumbnails.exists(id)) continue;
        if (disposed) return;
        var comic = original;
        if (comic == null) {
          final current = await repair.comics.getComic(id);
          if (disposed) return;
          if (current.isFailure) {
            failed.add(id);
            continue;
          }
          comic = current.dataOrNull;
          if (comic == null) continue; // Removed since the first pass.
        }
        final chapters = (await repair.chapters.getChapters(id)).dataOrNull;
        if (disposed) return;
        if (chapters == null ||
            chapters.isEmpty ||
            !await repair.thumbnails.generate(comic, chapters.first)) {
          failed.add(id);
        } else if (!disposed) {
          ref.invalidate(comicThumbnailProvider(id));
        }
      } catch (error, stack) {
        failed.add(id);
        AppLogger.w('书架封面补齐失败（comicId=$id）', error, stack);
      }
    }
    if (disposed) return;
    repair.queue.pending = failed;
    if (failed.isNotEmpty) keepAlive.close();
  } catch (error, stack) {
    if (!disposed) {
      AppLogger.w('无法读取待补齐封面的书库', error, stack);
      keepAlive.close();
    }
  }
});

// ============================================================
// UI 数据源（SyncPage）
// ============================================================

/// 同步游标（每设备最近同步时间 / 错误）响应式流
final syncCursorsProvider = StreamProvider<List<SyncCursorRowView>>((
  ref,
) async* {
  final store = ref.watch(syncEventStoreProvider);
  final devices = await ref.watch(deviceRepositoryProvider).getDevices();
  final deviceNames = {for (final d in devices) d.deviceId: d.name};
  yield* store.watchCursors().map(
    (rows) => [
      for (final row in rows)
        SyncCursorRowView(
          deviceId: row.deviceId,
          deviceName: deviceNames[row.deviceId] ?? row.deviceId,
          lastSyncAt: row.lastSyncAt,
          lastError: row.lastError,
        ),
    ],
  );
});

/// 传输任务列表只在同步中心需要展示详情时保留。
final transferTasksProvider =
    StreamProvider.autoDispose<List<TransferTaskView>>((ref) {
      final store = ref.watch(transferTaskStoreProvider);
      final changes = StreamController<List<TransferTaskView>>();
      List<TransferTaskView>? local;
      var peers = ref.read(peerTransferSnapshotsProvider);
      final history = ref.watch(syncActivityStoreProvider);
      void emit() {
        if (local != null && !changes.isClosed) {
          final rounds = history.displayedRounds;
          bool visible(TransferTaskView task) =>
              rounds.isEmpty ||
              rounds.containsKey(task.deviceId) ||
              task.isUnfinished;
          changes.add([
            ...local!.where(visible),
            for (final peer in peers.values) ...peer.tasks.where(visible),
          ]);
        }
      }

      ref.listen(peerTransferSnapshotsProvider, (_, next) {
        peers = next;
        emit();
      });
      StreamSubscription<List<SyncTask>>? subscription;
      changes.onListen = () {
        subscription = store.watchVisible().listen((tasks) {
          local = tasks.map(_toView).toList();
          emit();
        }, onError: changes.addError);
      };
      ref.onDispose(() {
        unawaited(subscription?.cancel());
        unawaited(changes.close());
      });
      return changes.stream;
    });

/// 冲突日志行（响应式；同一实体只保留最新一条，成功应用后自动清除）
final syncConflictRowsProvider = StreamProvider<List<SyncConflictRow>>((ref) {
  return ref.watch(syncEventStoreProvider).watchConflicts();
});

/// 未解决冲突数量（详情查看弹窗展示）
///
/// 过滤 `skipped`：对端有进度/收藏但本地还没拉到该漫画时会记 skipped，
/// 那是「待同步」而不是数据冲突，不应顶着「冲突 N」吓用户。
final syncConflictsProvider = StreamProvider<int>((ref) {
  final store = ref.watch(syncEventStoreProvider);
  return store.watchConflicts().map(
    (rows) => rows.where((r) => r.resolution != 'skipped').length,
  );
});

TransferTaskView _toView(SyncTask task) {
  return TransferTaskView(
    id: task.id,
    deviceId: task.deviceId,
    sending: task.direction == TransferDirection.upload,
    attempts: task.attempts,
    updatedAt: task.updatedAt,
    comicTitle: task.comicTitle,
    chapterTitle: task.chapterTitle,
    fileName: task.fileName,
    state: task.state.name,
    progress: task.progress,
    transferredBytes: task.transferredBytes,
    totalBytes: task.totalBytes,
    error: task.error,
  );
}

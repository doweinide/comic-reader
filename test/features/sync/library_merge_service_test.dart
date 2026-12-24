import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/features/sync/application/library_merge_service.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_selection.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/metadata/domain/sync_service.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';

const _first = Device(
  deviceId: 'first',
  name: '第一台设备',
  platform: DevicePlatform.macOS,
);
const _second = Device(
  deviceId: 'second',
  name: '第二台设备',
  platform: DevicePlatform.android,
);

class _Metadata implements SyncService {
  final List<List<String>> calls = [];
  Future<List<String>> Function()? onMerge;
  int cancellations = 0;
  final entered = Completer<void>();

  @override
  Future<void> cancelSync({String? deviceId}) async {
    cancellations++;
  }

  @override
  Future<List<String>> mergeWithDevices(List<String> deviceIds) async {
    calls.add(deviceIds);
    if (!entered.isCompleted) entered.complete();
    return onMerge == null ? [] : onMerge!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Files implements FileSyncService {
  final calls = <String>[];
  Future<int> Function(Device)? onPlan;
  Future<(int, int)> Function()? onRun;
  final planned = StreamController<String>.broadcast();

  @override
  Future<void> cancelSync({String? deviceId, bool interrupted = false}) async {
    calls.add('cancel');
  }

  @override
  Future<int> planSync({
    required Device peer,
    required FileSyncStrategy strategy,
    String? comicSyncKey,
    String? chapterSortKey,
    int recentLimit = 20,
    String? privacyPassword,
  }) async {
    expect(strategy, FileSyncStrategy.allComics);
    calls.add('plan:${peer.deviceId}');
    planned.add(peer.deviceId);
    return onPlan == null ? 0 : onPlan!(peer);
  }

  @override
  Future<int> resumePeerTransfers(
    String deviceId, {
    bool includePaused = false,
    bool notifyPeer = false,
  }) async => 0;

  @override
  Future<(int, int)> runPending() async {
    calls.add('run');
    return onRun == null ? (1, 0) : onRun!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Metadata metadata;
  late _Files files;
  late SyncActivityStore activities;
  late LibraryMergeService service;

  setUp(() {
    metadata = _Metadata();
    files = _Files();
    activities = SyncActivityStore();
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
    );
  });

  tearDown(() async {
    await files.planned.close();
    await activities.dispose();
  });

  SyncActivity mergeActivity() => activities.activities.singleWhere(
    (activity) => activity.kind == SyncActivityKind.merge,
  );

  test('文件比对后取消阅读数据交换，迟到结果不启动新任务', () async {
    final gate = Completer<List<String>>();
    metadata.onMerge = () => gate.future;
    final result = service.merge([_first, _second]);
    final canceled = expectLater(
      result,
      throwsA(isA<SyncCancelledException>()),
    );

    await metadata.entered.future;
    await service.cancel();
    await canceled;
    expect(metadata.cancellations, 1);
    expect(files.calls, ['plan:first', 'plan:second', 'cancel']);
    expect(mergeActivity().phase, SyncActivityPhase.canceled);
    expect(mergeActivity().isActive, isFalse);

    gate.complete([]);
    await Future<void>.delayed(Duration.zero);
    expect(files.calls, ['plan:first', 'plan:second', 'cancel']);
    expect(mergeActivity().phase, SyncActivityPhase.canceled);

    metadata.onMerge = null;
    await service.merge([_first]);
    expect(files.calls, ['plan:first', 'plan:second', 'cancel', 'plan:first']);
  });

  test('取消文件规划停止后续设备，迟到计划不启动传输', () async {
    final gate = Completer<int>();
    files.onPlan = (_) => gate.future;
    final planned = files.planned.stream.first;
    final result = service.merge([_first, _second]);
    final canceled = expectLater(
      result,
      throwsA(isA<SyncCancelledException>()),
    );
    await planned;

    await service.cancel();
    await canceled;
    expect(files.calls, ['plan:first', 'cancel']);
    expect(
      activities.activities.every((activity) => !activity.isActive),
      isTrue,
    );
    expect(
      activities.activities.every(
        (activity) => activity.phase == SyncActivityPhase.canceled,
      ),
      isTrue,
    );
    gate.complete(4);
    await Future<void>.delayed(Duration.zero);
    expect(files.calls, ['plan:first', 'cancel']);
    expect(mergeActivity().phase, SyncActivityPhase.canceled);
  });

  test('同步复用当前轮次，第一台的文件不等待后续设备的文件规划', () async {
    final metadataGate = Completer<List<String>>();
    final secondPlan = Completer<int>();
    final downloads = Completer<(int, int)>();
    metadata.onMerge = () => metadataGate.future;
    files.onPlan = (peer) async =>
        peer.deviceId == _first.deviceId ? 2 : secondPlan.future;
    files.onRun = () => downloads.future;
    final result = service.merge([_first, _second]);
    final duplicate = service.merge([_first]);
    expect(identical(result, duplicate), isTrue);
    expect(mergeActivity().phase, SyncActivityPhase.planningFiles);
    expect(metadata.calls, isEmpty);
    final reachedSecond = files.planned.stream.firstWhere(
      (id) => id == _second.deviceId,
    );
    await reachedSecond;
    expect(metadata.calls, isEmpty);
    expect(files.calls, ['plan:first', 'run', 'plan:second']);
    expect(mergeActivity().phase, SyncActivityPhase.planningFiles);
    expect(mergeActivity().deviceName, _second.name);
    expect(mergeActivity().fileCount, 2);
    expect(
      activities.activities.where((activity) => activity.isActive),
      hasLength(2),
    );

    secondPlan.complete(1);
    await metadata.entered.future;
    expect(metadata.calls.single, ['first', 'second']);
    expect(mergeActivity().phase, SyncActivityPhase.pulling);
    metadataGate.complete([]);
    final merged = await result;
    expect(merged.createdTasks, 3);
    expect(merged.failedDevices, isEmpty);
    expect(mergeActivity().phase, SyncActivityPhase.completed);
    expect(mergeActivity().fileCount, 3);
    expect(mergeActivity().detail, contains('后台传输'));
    expect(files.calls, ['plan:first', 'run', 'plan:second', 'run']);
    expect(
      activities.activities.every((activity) => !activity.isActive),
      isTrue,
    );
    downloads.complete((3, 0));
    await Future<void>.delayed(Duration.zero);
  });

  test('新的配对等待其他设备的同步，也不会重复目标相同的活动轮次', () async {
    final gate = Completer<List<String>>();
    metadata.onMerge = () => gate.future;
    final current = service.merge([_first]);
    var lookedUp = 0;
    await service.syncNewPairing(_first.deviceId, () async {
      lookedUp++;
      return _first;
    });
    final next = service.syncNewPairing(_second.deviceId, () async {
      lookedUp++;
      return _second;
    });
    await metadata.entered.future;
    expect(lookedUp, 0);
    expect(metadata.calls, [
      ['first'],
    ]);

    gate.complete([]);
    await current;
    await next;
    expect(lookedUp, 1);
    expect(metadata.calls, [
      ['first'],
      ['second'],
    ]);
    expect(files.calls, ['plan:first', 'plan:second']);
  });

  test('元数据交换失败结束本轮同步，之后可重试', () async {
    metadata.onMerge = () async => throw StateError('设备离线');
    await expectLater(service.merge([_first]), throwsA(isA<StateError>()));
    expect(mergeActivity().phase, SyncActivityPhase.failed);
    expect(mergeActivity().error, contains('设备离线'));
    expect(files.calls, ['plan:first']);
    expect(
      activities.activities.every((activity) => !activity.isActive),
      isTrue,
    );

    metadata.onMerge = () async => [];
    final retried = await service.merge([_first]);
    expect(retried.failedDevices, isEmpty);
    expect(metadata.calls, hasLength(2));
    expect(
      activities.activities.where(
        (activity) => activity.kind == SyncActivityKind.merge,
      ),
      hasLength(2),
    );
  });

  test('阅读数据失败保留各设备已规划的文件任务', () async {
    metadata.onMerge = () async => [_first.deviceId];
    files.onPlan = (_) async => 2;

    final result = await service.merge([_first, _second]);

    expect(result.createdTasks, 4);
    expect(result.failedDevices, [_first.name]);
    expect(files.calls, ['plan:first', 'run', 'plan:second', 'run']);
    expect(mergeActivity().phase, SyncActivityPhase.failed);
    expect(mergeActivity().fileCount, 4);
    expect(mergeActivity().error, contains(_first.name));
    expect(
      activities.activities.every((activity) => !activity.isActive),
      isTrue,
    );
  });

  test('单设备文件规划失败不阻断其他设备，也不遗留合并中状态', () async {
    files.onPlan = (peer) async {
      if (peer.deviceId == _first.deviceId) throw StateError('清单读取失败');
      return 3;
    };

    final result = await service.merge([_first, _second]);

    expect(result.createdTasks, 3);
    expect(result.failedDevices, [_first.name]);
    expect(files.calls, ['plan:first', 'plan:second', 'run']);
    expect(metadata.calls.single, ['second']);
    final plans = activities.activities.where(
      (activity) => activity.kind == SyncActivityKind.filePlanning,
    );
    expect(plans, hasLength(2));
    expect(
      plans.where((activity) => activity.phase == SyncActivityPhase.failed),
      hasLength(1),
    );
    expect(
      activities.activities.every((activity) => !activity.isActive),
      isTrue,
    );
  });

  test('部分规划失败保留两端已创建的任务数、重试设备和其他设备结果', () async {
    files.onPlan = (peer) async {
      if (peer == _first) throw PartialFilePlanException('同名来源', 409, 2);
      return 3;
    };
    final result = await service.merge([_first, _second]);
    expect(result.createdTasks, 5);
    expect(result.failedDevices, [_first.name]);
    expect(mergeActivity().fileCount, 5);
    final partial = activities.activities.singleWhere(
      (activity) =>
          activity.kind == SyncActivityKind.filePlanning &&
          activity.deviceId == _first.deviceId,
    );
    expect(partial.fileCount, 2);
    expect(partial.error, contains('同名来源'));
  });

  test('没有新增文件时仍完成阅读数据合并，后台启动失败不会泄漏异步异常', () async {
    await service.merge([_first]);
    expect(files.calls, ['plan:first']);
    expect(mergeActivity().detail, '所选阅读数据已同步，漫画文件无需更新');
    expect(mergeActivity().phase, SyncActivityPhase.completed);

    activities.clearCompleted();
    files.calls.clear();
    files.onPlan = (_) async => 1;
    files.onRun = () async => throw StateError('文件执行暂不可用');
    final result = await service.merge([_first]);
    await Future<void>.delayed(Duration.zero);

    expect(result.createdTasks, 1);
    expect(files.calls, ['plan:first', 'run']);
    expect(mergeActivity().phase, SyncActivityPhase.completed);
    expect(
      activities.activities.every((activity) => !activity.isActive),
      isTrue,
    );
  });

  test('仅同步书签时直接交换元数据，跳过漫画文件规划和传输', () async {
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => const SyncSelection(
        readerSettings: false,
        readingProgress: false,
        favorites: false,
        tags: false,
        collections: false,
        pageColorIndex: false,
        pageOcrIndex: false,
        comicFiles: false,
      ),
    );
    final gate = Completer<List<String>>();
    metadata.onMerge = () => gate.future;
    final result = service.merge([_first]);
    expect(metadata.calls.single, ['first']);
    expect(mergeActivity().phase, SyncActivityPhase.pulling);
    expect(mergeActivity().detail, '同步所选阅读数据');
    gate.complete([]);
    expect((await result).createdTasks, 0);
    expect(files.calls, isEmpty);
    expect(activities.activities, hasLength(1));
    expect(mergeActivity().detail, '所选阅读数据已同步');
    expect(mergeActivity().phase, SyncActivityPhase.completed);
  });

  test('仅同步漫画文件时跳过元数据并执行文件任务', () async {
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => const SyncSelection(
        readerSettings: false,
        readingProgress: false,
        favorites: false,
        bookmarks: false,
        tags: false,
        collections: false,
        pageColorIndex: false,
        pageOcrIndex: false,
      ),
    );
    files.onPlan = (_) async => 2;
    final result = await service.merge([_first]);
    expect(metadata.calls, isEmpty);
    expect(files.calls, ['plan:first', 'run']);
    expect(result.createdTasks, 2);
    expect(result.failedDevices, isEmpty);
    expect(mergeActivity().detail, '新建 2 个文件任务，后台传输');
    expect(mergeActivity().phase, SyncActivityPhase.completed);
  });

  test('全部取消选择不创建活动、不调用元数据或文件服务', () async {
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => const SyncSelection(
        readerSettings: false,
        readingProgress: false,
        favorites: false,
        bookmarks: false,
        tags: false,
        collections: false,
        pageColorIndex: false,
        pageOcrIndex: false,
        comicFiles: false,
      ),
    );
    final result = await service.merge([_first]);
    expect(result.createdTasks, 0);
    expect(result.failedDevices, isEmpty);
    expect(metadata.calls, isEmpty);
    expect(files.calls, isEmpty);
    expect(activities.activities, isEmpty);
  });

  test('运行中新增选项不扩展本轮范围，下一次合并读取新选择', () async {
    var selection = const SyncSelection(comicFiles: false);
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => selection,
    );
    final gate = Completer<List<String>>();
    metadata.onMerge = () => gate.future;
    final result = service.merge([_first]);
    selection = const SyncSelection(
      readerSettings: false,
      readingProgress: false,
      favorites: false,
      bookmarks: false,
      tags: false,
      collections: false,
      pageColorIndex: false,
      pageOcrIndex: false,
    );
    gate.complete([]);
    await result;
    expect(files.calls, isEmpty);
    expect(metadata.calls, hasLength(1));
    expect(mergeActivity().detail, '所选阅读数据已同步');

    await service.merge([_first]);
    expect(metadata.calls, hasLength(1));
    expect(files.calls, ['plan:first']);
    expect(activities.activities.first.detail, '漫画文件无需更新');
  });

  test('第一个设备接续期间关闭文件选项，仍交换两端阅读数据', () async {
    var selection = const SyncSelection();
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => selection,
    );
    final gate = Completer<List<String>>();
    metadata.onMerge = () => gate.future;
    final result = service.merge([_first, _second]);
    selection = selection.copyWith(comicFiles: false);
    gate.complete([]);

    final merged = await result;
    expect(merged.createdTasks, 0);
    expect(merged.fileSyncStopped, isTrue);
    expect(files.calls, isEmpty);
    expect(metadata.calls.single, ['first', 'second']);
    expect(mergeActivity().detail, '所选阅读数据同步已结束，漫画文件同步已停止');
    expect(mergeActivity().phase, SyncActivityPhase.completed);
  });

  test('文件规划中取消选项，保留新建任务但不启动或规划下一台', () async {
    var selection = const SyncSelection();
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => selection,
    );
    final plan = Completer<int>();
    files.onPlan = (_) => plan.future;
    final entered = files.planned.stream.first;
    final result = service.merge([_first, _second]);
    await entered;
    selection = selection.copyWith(comicFiles: false);
    plan.complete(2);

    final merged = await result;
    expect(merged.createdTasks, 2);
    expect(merged.fileSyncStopped, isTrue);
    expect(files.calls, ['plan:first']);
    expect(mergeActivity().detail, contains('保留已创建的 2 个文件任务'));
    final planning = activities.activities.singleWhere(
      (activity) => activity.kind == SyncActivityKind.filePlanning,
    );
    expect(planning.detail, '已创建 2 个文件任务，等待恢复漫画文件同步');
    expect(activities.activities.any((activity) => activity.isActive), isFalse);
  });

  test('首台已启动后取消漫画文件，不开始下一台的规划', () async {
    var selection = const SyncSelection();
    service = LibraryMergeService(
      metadata: metadata,
      files: files,
      activities: activities,
      selection: () => selection,
    );
    files.onPlan = (_) async => 1;
    files.onRun = () async {
      selection = selection.copyWith(comicFiles: false);
      return (1, 0);
    };

    final result = await service.merge([_first, _second]);
    expect(result.fileSyncStopped, isTrue);
    expect(result.createdTasks, 1);
    expect(files.calls, ['plan:first', 'run']);
    expect(mergeActivity().detail, contains('漫画文件同步已停止'));
  });
}

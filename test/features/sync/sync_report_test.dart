import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/sync_diagnostic_error.dart';
import 'package:flutter_starter/features/sync/presentation/models/sync_views.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_report_provider.dart';

class _Devices extends DevicesController {
  @override
  DevicesState build() => const DevicesState(
    self: Device(
      deviceId: 'phone',
      name: '手机',
      platform: DevicePlatform.android,
    ),
    paired: [
      Device(deviceId: 'mac', name: '桌面端', platform: DevicePlatform.macOS),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('复制当前设备的阶段、失败原因和对端任务，不带书名、凭据和路径', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    final container = ProviderContainer(
      overrides: [
        localStorageProvider.overrideWithValue(storage),
        devicesControllerProvider.overrideWith(_Devices.new),
        peerTransferSnapshotsProvider.overrideWith((ref) => {}),
        transferTasksProvider.overrideWith(
          (ref) => Stream.value([
            const TransferTaskView(
              id: 'mirror/123',
              ownerTaskId: '123',
              deviceId: 'mac',
              sending: true,
              isRemote: true,
              comicTitle: 'private-title',
              chapterTitle: 'private-chapter',
              fileName: 'private-file.zip',
              state: 'failed',
              progress: 0.5,
              transferredBytes: 4,
              totalBytes: 8,
              attempts: 2,
              error:
                  'FileSystemException: No space left on device, errno = 28, path = /secret',
            ),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);
    final store = container.read(syncActivityStoreProvider);
    store.beginRound('unrelated-peer', 'older-round');
    final older = store.start(
      kind: SyncActivityKind.metadata,
      deviceId: 'unrelated-peer',
      roundId: 'older-round',
    );
    store.fail(older, '旧轮失败');
    store.beginRound('mac', 'shared-round');
    final activity = store.start(
      roundId: 'shared-round',
      kind: SyncActivityKind.filePlanning,
      phase: SyncActivityPhase.planningFiles,
      deviceId: 'mac',
    );
    final dialogue = store.start(
      roundId: 'shared-round',
      kind: SyncActivityKind.metadata,
      deviceId: 'mac',
    );
    store.recordOcrPages(dialogue, 6, sent: true);
    store.recordOcrPages(dialogue, 4, sent: false);
    store.complete(dialogue);
    store.fail(activity, '请求对端接收漫画 超时，请检查对端状态后重试 HTTP 504 Bearer password');
    final subscription = container.listen(transferTasksProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(transferTasksProvider.future);

    String? clipboard;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      expect(call.method, 'Clipboard.setData');
      clipboard = call.arguments['text'] as String;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await container.read(syncReportProvider).copy();
    final report = jsonDecode(clipboard!) as Map;
    expect(report['localDevice']['platform'], 'android');
    expect((report['peers'] as List).single['roundId'], 'shared-round');
    final activities = report['activities'] as List;
    final ocr = activities.singleWhere((step) => step['stage'] == 'metadata');
    expect(ocr['sentEvents'], 6);
    expect(ocr['receivedEvents'], 4);
    expect(ocr['eventTypes'], {'page_ocr_index': 10});
    final step = activities.singleWhere(
      (step) => step['stage'] == 'filePlanning',
    );
    expect(step['roundId'], 'shared-round');
    expect(step['failedDuring'], 'planningFiles');
    expect(step['error'], '请求对端接收漫画 · 超时 · HTTP 504');
    final task = (report['files'] as List).single;
    expect(task['taskId'], '123');
    expect(task['direction'], 'send');
    expect(task['stateSource'], 'peer');
    expect(task['attempts'], 2);
    expect(task['transferredBytes'], 4);
    expect(task['error'], '存储空间不足 · errno = 28');
    expect(clipboard, isNot(contains('unrelated-peer')));
    expect(clipboard, isNot(contains('private-')));
    expect(clipboard, isNot(contains('password')));
    expect(clipboard, isNot(contains('/secret')));
  });

  test('系统保存对话框接收 UTF-8 JSON 并区分保存与取消', () async {
    const channel = MethodChannel('miguelruivo.flutter.plugins.filepicker');
    final snapshot = {
      'capturedAt': '2026-11-24T06:09:00.000Z',
      'device': '桌面端',
    };
    final actions = SyncReportActions(() => snapshot);
    String? result;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'save');
      final args = call.arguments as Map;
      expect(args['fileName'], 'comic-sync-2026-11-24T06-09-00.000Z.json');
      expect(jsonDecode(utf8.decode(args['bytes'] as Uint8List)), snapshot);
      return result;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await actions.export(), isFalse);
    result = 'content://selected-document';
    expect(await actions.export(), isTrue);
  });

  test('诊断原因仅输出可分享的操作与系统错误码', () {
    expect(syncDiagnosticError('「private.zip」对应多个同名漫画来源'), '多个同名漫画来源');
    expect(syncDiagnosticError('token=secret\ncontent://private'), '未分类错误');
    final cause = syncDiagnosticError(
      'FileSystemException: No space left, errno = 28',
    );
    expect(syncDiagnosticError(cause), cause);
  });
}

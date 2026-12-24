import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/data/sync_file_progress_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_progress_provider.dart';

void main() {
  test(
    'empty automatic and incoming polls stay silent, manual work starts immediately',
    () {
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      SyncProgressSnapshot? progress() =>
          currentSyncProgress(store.activities, null, null);
      final poll = store.start(kind: SyncActivityKind.metadata);
      final incoming = store.startMetadataRequest(
        deviceId: 'peer',
        phase: SyncActivityPhase.pushing,
        detail: '请求',
      );
      expect(progress(), isNull);
      store.complete(poll, discardIfEmpty: true);
      store.finishMetadataRequest(incoming);
      expect(progress(), isNull);
      final manual = store.start(
        kind: SyncActivityKind.metadata,
        userInitiated: true,
      );
      expect(progress()!.phase, 'running');
      expect(progress()!.userInitiated, isTrue);
      store.complete(manual, discardIfEmpty: true);
      expect(progress()!.phase, 'completed');
      final server = store.startMetadataRequest(
        deviceId: 'peer',
        phase: SyncActivityPhase.applying,
        detail: '应用数据',
      );
      store.recordColorPages(server, 23, sent: false);
      expect(progress()!.receivedCount, 23);
      expect(progress()!.userInitiated, isFalse);
      expect(progress()!.deviceId, 'peer');
      store.finishMetadataRequest(server);
      expect(progress()!.phase, 'completed');
      expect(progress()!.receivedCount, 23);
    },
  );

  test(
    'parallel transfers keep a common byte total through verification and chapter registration',
    () async {
      final store = SyncFileProgressStore(settleDelay: Duration.zero);
      addTearDown(store.dispose);
      final send = store.openRequest(
        fileKey: 'sample',
        device: 'peer',
        sending: true,
        offset: 10,
        total: 100,
      );
      send(50, SyncTaskState.running);
      final file = SyncTask(
        id: 'file',
        deviceId: 'peer',
        type: SyncTaskType.fileTransfer,
        comicSyncKey: 'private comic',
        remoteRef: 'private ref',
        fileName: 'private page',
        targetPath: '/private',
        totalBytes: 80,
        transferredBytes: 30,
        state: SyncTaskState.running,
      );
      store.recordTask(file);
      expect(store.latest!.title, '正在收发漫画文件');
      expect(store.latest!.transferredBytes, 80);
      expect(store.latest!.totalBytes, 180);
      expect(store.latest!.toString(), isNot(contains('private')));
      send(100, SyncTaskState.completed);
      store.recordTask(
        file.copyWith(state: SyncTaskState.verifying, transferredBytes: 80),
      );
      expect(store.latest!.title, '正在校验漫画文件');
      expect(store.latest!.transferredBytes, 180);
      store.recordTask(
        file.copyWith(state: SyncTaskState.completed, transferredBytes: 80),
      );
      store.recordTask(
        file.copyWith(state: SyncTaskState.merging, transferredBytes: 80),
      );
      expect(store.latest!.title, '正在将漫画加入书架');
      final finished = store.changes.firstWhere((p) => p.phase == 'completed');
      store.recordTask(
        file.copyWith(state: SyncTaskState.completed, transferredBytes: 80),
      );
      expect((await finished).totalBytes, 180);
    },
  );

  test(
    'a resumed HTTP stream ignores late callbacks and reports the verified file offset',
    () async {
      final store = SyncFileProgressStore(settleDelay: Duration.zero);
      addTearDown(store.dispose);
      final previous = store.openRequest(
        fileKey: 'image',
        device: 'peer',
        sending: true,
        offset: 0,
        total: 100,
      );
      previous(55, SyncTaskState.running);
      final resumed = store.openRequest(
        fileKey: 'image',
        device: 'peer',
        sending: true,
        offset: 40,
        total: 100,
      );
      previous(55, SyncTaskState.canceled);
      expect(store.latest!.transferredBytes, 40);
      expect(store.latest!.phase, 'running');
      expect(await store.watchRequestCounts().first, {'peer': 1});
      final failed = store.changes.firstWhere((p) => p.phase == 'failed');
      resumed(62, SyncTaskState.failed);
      expect(await store.watchRequestCounts().first, isEmpty);
      expect((await failed).transferredBytes, 62);
      expect(store.latest!.totalBytes, 100);
    },
  );
}

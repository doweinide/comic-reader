import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';

import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/data/sync_round_coordinator.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_round.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/protocol/sync_round_protocol.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';

import 'metadata_sync_e2e_test.dart' show createNode;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'explicit round rotates both peers, retries a lost start ACK and reports only the shared reason',
    () async {
      SharedPreferences.setMockInitialValues({});
      final node = await createNode('phone', withServer: false);
      addTearDown(node.close);
      final desk = SyncActivityStore();
      final phone = SyncActivityStore();
      addTearDown(desk.dispose);
      addTearDown(phone.dispose);
      final rotations = <String>[];
      final passive = SyncRoundCoordinator(phone, (peer) async {
        rotations.add('phone/$peer');
      }, (_, _) async => false);
      addTearDown(passive.dispose);
      await node.tokenStore.write('desk', 'paired');
      final router = Router();
      SyncRoutes(
        db: node.db,
        eventStore: node.eventStore,
        tokenStore: node.tokenStore,
        syncService: node.syncService,
        manifestBuilder: ManifestBuilder(node.db),
        incomingDir: Directory.systemTemp,
        localStorage: LocalStorage(await SharedPreferences.getInstance()),
        rounds: passive,
        activityStore: phone,
      ).mount(router);
      final requests = <Uri>[];
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            requests.add(options.uri);
            final response = await router.call(
              shelf.Request(
                options.method,
                options.uri,
                headers: options.headers.map(
                  (key, value) => MapEntry(key, value.toString()),
                ),
              ),
            );
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: response.statusCode,
                headers: Headers.fromMap(
                  response.headers.map((k, v) => MapEntry(k, [v])),
                ),
                data: await response.read().expand((chunk) => chunk).toList(),
              ),
            );
          },
        ),
      );
      addTearDown(() => dio.close(force: true));
      final client = SyncClient(dio: dio);
      var loseAck = true;
      final initiator = SyncRoundCoordinator(
        desk,
        (peer) async {
          rotations.add('desk/$peer');
        },
        (peer, state) async {
          final ok = await client.publishRound(
            address: 'phone',
            token: 'paired',
            selfDeviceId: 'desk',
            notice: state,
          );
          if (loseAck) {
            loseAck = false;
            throw TimeoutException('lost ACK');
          }
          return ok;
        },
      );
      addTearDown(initiator.dispose);
      desk.fail(
        desk.start(kind: SyncActivityKind.metadata, deviceId: 'phone'),
        '旧错误',
      );
      phone.fail(
        phone.start(kind: SyncActivityKind.metadata, deviceId: 'desk'),
        '旧错误',
      );
      final other = phone.start(
        kind: SyncActivityKind.metadata,
        deviceId: 'another',
      );
      await initiator.run(['phone'], SyncRoundPhase.metadata, (run) async {
        expect(desk.activities, isEmpty);
        final round = desk.roundByDevice['phone']!;
        expect(phone.roundByDevice['desk'], round);
        expect(phone.activities.first.phase, SyncActivityPhase.pulling);
        expect(phone.activities.first.userInitiated, isFalse);
        run.set('phone', SyncRoundPhase.files);
        run.set(
          'phone',
          SyncRoundPhase.filesFailed,
          files: 4,
          error: SyncHttpException('请求对端接收漫画 /secret/Private.cbz 超时', 504),
        );
      });
      expect(rotations, ['desk/phone', 'phone/desk']);
      expect(
        requests.where((uri) => uri.queryParameters['sequence'] == '0'),
        hasLength(2),
      );
      expect(requests.toString(), isNot(contains('Private')));
      final failed = phone.activities.first;
      expect(failed.phase, SyncActivityPhase.failed);
      expect(failed.failedDuring, SyncActivityPhase.planningFiles);
      expect(failed.fileCount, 4);
      expect(failed.error, contains('请求对端接收漫画'));
      expect(failed.error, contains('超时'));
      expect(failed.error, contains('504'));
      final oldId = desk.roundByDevice['phone']!;
      await node.db
          .into(node.db.comics)
          .insert(
            ComicsCompanion.insert(
              title: 'Demo',
              sortKey: 'demo',
              sourcePath: '/demo',
            ),
          );
      await initiator.run(['phone'], SyncRoundPhase.metadata, (run) async {
        final copied = await client.fetchProgress(
          address: 'phone',
          token: 'paired',
          selfDeviceId: 'desk',
        );
        final activity = desk.start(
          kind: SyncActivityKind.metadata,
          deviceId: 'phone',
        );
        desk.recordEvents(activity, copied, sent: false);
        desk.complete(activity);
      });
      Iterable<SyncActivity> currentMetadata(SyncActivityStore store) => store
          .currentRows(store.activities)
          .where(
            (row) =>
                row.roundId != null && row.kind == SyncActivityKind.metadata,
          );
      expect(currentMetadata(desk).single.pulledCount, 1);
      expect(currentMetadata(phone).single.pushedCount, 1);
      final current = desk.roundByDevice['phone']!;
      // Delayed pages from the last round and independent background polls both
      // finish normally, without contributing to this round's report.
      for (final extra in [
        {SyncRoundNotice.header: oldId, 'x-sync-session': current},
        {'x-sync-session': current},
      ]) {
        final result = await router.call(
          shelf.Request(
            'GET',
            Uri.parse('http://phone/sync/progress'),
            headers: {
              'authorization': 'Bearer paired',
              'x-device-id': 'desk',
              'x-sync-protocol': '1',
              ...extra,
            },
          ),
        );
        expect(result.statusCode, 200);
        await result.read().drain<void>();
      }
      expect(currentMetadata(phone).single.pushedCount, 1);
      expect(
        phone.activities.where((a) => a.phase == SyncActivityPhase.failed),
        isEmpty,
      );
      expect(phone.activities.map((a) => a.id), contains(other));
      expect(phone.roundByDevice['desk'], isNot(oldId));
      await client.publishRound(
        address: 'phone',
        token: 'paired',
        selfDeviceId: 'desk',
        notice: SyncRoundNotice(oldId, 0, SyncRoundPhase.files),
      );
      expect(rotations, hasLength(4));
      expect(phone.activities.first.phase, SyncActivityPhase.completed);
      await expectLater(
        client.publishRound(
          address: 'phone',
          token: 'invalid',
          selfDeviceId: 'desk',
          notice: SyncRoundNotice(oldId, 0, SyncRoundPhase.metadata),
        ),
        throwsA(isA<SyncHttpException>()),
      );
      expect(rotations, hasLength(4));
    },
  );

  test(
    'the center retains a parallel operation while active and drops its old failure when finished',
    () {
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      store.beginRound('tablet', 'first');
      final tablet = store.start(
        kind: SyncActivityKind.merge,
        deviceId: 'tablet',
        roundId: 'first',
      );
      store.beginRound('mac', 'second');
      store.beginRound('phone', 'second');
      final mac = store.start(
        kind: SyncActivityKind.metadata,
        deviceId: 'mac',
        roundId: 'second',
      );
      store.complete(mac);
      expect(
        store.currentRows(store.activities).map((row) => row.id),
        unorderedEquals([tablet, mac]),
      );
      store.fail(tablet, '上轮失败');
      expect(store.currentRows(store.activities).map((row) => row.id), [mac]);
      expect(store.displayedRounds.keys, unorderedEquals(['mac', 'phone']));
      expect(store.roundByDevice['tablet'], 'first');
    },
  );

  test(
    'a dropped sender expires and a newer terminal snapshot can settle it',
    () async {
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      final rounds = SyncRoundCoordinator(
        store,
        (_) async {},
        (_, _) async => true,
        lease: const Duration(milliseconds: 12),
      );
      addTearDown(rounds.dispose);
      const id = '33658598-8f2b-42e1-a447-fdab6b3600ad';
      await rounds.receive(
        'desk',
        const SyncRoundNotice(id, 0, SyncRoundPhase.files),
      );
      await Future<void>.delayed(const Duration(milliseconds: 45));
      expect(store.activities.single.phase, SyncActivityPhase.failed);
      expect(store.activities.single.error, contains('中断'));
      await rounds.receive(
        'desk',
        const SyncRoundNotice(id, 2, SyncRoundPhase.completed, files: 1),
      );
      await rounds.receive(
        'desk',
        const SyncRoundNotice(id, 1, SyncRoundPhase.files),
      );
      expect(store.activities.single.phase, SyncActivityPhase.completed);
      expect(store.activities.single.error, isNull);
    },
  );

  test(
    'cancel before the start acknowledgment also cancels the pending manual action',
    () async {
      final entered = Completer<void>();
      final ack = Completer<void>();
      final states = <SyncRoundPhase>[];
      final store = SyncActivityStore();
      addTearDown(store.dispose);
      final rounds = SyncRoundCoordinator(store, (_) async {}, (
        _,
        notice,
      ) async {
        states.add(notice.phase);
        if (notice.sequence == 0) {
          entered.complete();
          await ack.future;
        }
        return true;
      });
      addTearDown(rounds.dispose);
      var ran = false;
      final pending = rounds.run(['phone'], SyncRoundPhase.files, (_) async {
        ran = true;
      });
      await entered.future;
      rounds.cancel(deviceId: 'phone');
      ack.complete();
      await expectLater(pending, throwsA(isA<SyncCancelledException>()));
      expect(ran, isFalse);
      expect(states, [SyncRoundPhase.files, SyncRoundPhase.canceled]);
    },
  );

  test(
    'new round hides old terminal tasks without deleting chapter inputs or retry checkpoints',
    () async {
      SharedPreferences.setMockInitialValues({});
      final node = await createNode('desk', withServer: false);
      addTearDown(node.close);
      final tasks = TransferTaskLocalDataSource(node.db);
      SyncTask file(String id, SyncTaskState state, [String peer = 'phone']) =>
          SyncTask(
            id: id,
            deviceId: peer,
            type: SyncTaskType.fileTransfer,
            comicSyncKey: 'comic',
            chapterSortKey: '1',
            fileName: id,
            remoteRef: id,
            targetPath: '/test/$id',
            transferredBytes: 7,
            totalBytes: 10,
            state: state,
          );
      for (final state in SyncTaskState.values) {
        await tasks.insert(file(state.name, state));
      }
      await tasks.insert(file('other', SyncTaskState.completed, 'another'));
      final emitted = Completer<void>();
      final watching = tasks.watchVisible().listen((rows) {
        if (!emitted.isCompleted && rows.length == 6) emitted.complete();
      });
      addTearDown(watching.cancel);
      await tasks.watchVisible().first;
      await tasks.rotateHistory('phone');
      await emitted.future.timeout(const Duration(seconds: 2));
      final result = await TransferTaskLocalDataSource(
        node.db,
      ).watchVisible().first;
      expect(result.map((row) => row.id).toSet(), {
        'running',
        'merging',
        'pending',
        'paused',
        'verifying',
        'other',
      });
      expect((await tasks.byComic('comic')).length, 9);
      final retry = (await tasks.getById('failed'))!;
      expect(retry.transferredBytes, 7);
      await tasks.update(retry.copyWith(state: SyncTaskState.pending));
      await tasks.update(retry.copyWith(state: SyncTaskState.failed));
      expect(
        (await tasks.watchVisible().first).map((row) => row.id),
        contains('failed'),
      );
    },
  );
}

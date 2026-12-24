import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf_router/shelf_router.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/data/local/private_transfer_registry.dart';
import 'package:flutter_starter/features/sync/data/sync_activity_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_task.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/protocol/transfer_status_protocol.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';

import 'metadata_sync_e2e_test.dart' show SyncNode, createNode;
import 'sync_page_repro_test.dart' show SeededDevicesController;
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';

class _Online implements DeviceConnectivity {
  @override
  Set<String> get onlineIds => {'phone'};
  @override
  DeviceReachability? of(String id) => DeviceReachability(
    deviceId: id,
    status: Reachability.reachable,
    confirmedAddress: 'phone:4321',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TemporarilyUnreachable extends _Online {
  var attempts = 0;

  @override
  Set<String> get onlineIds => {};

  @override
  DeviceReachability of(String id) => DeviceReachability(
    deviceId: id,
    status: Reachability.unreachable,
    confirmedAddress: 'phone:4321',
  );

  @override
  Future<String?> resolveAddress(String deviceId) async =>
      ++attempts == 1 ? null : 'phone:4321';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SyncNode phone;
  late SyncActivityStore activity;
  late TransferTaskLocalDataSource store;
  late SyncClient client;
  late Router router;
  late List<Uri> requests;
  late List<String> payloads;
  void Function()? afterPage;
  const peer = 'mac';
  Future<List<PeerTransferEntry>?> fetch({
    String token = 'pair',
    String? round,
  }) => client.fetchTransferStatus(
    address: 'phone:4321',
    token: token,
    selfDeviceId: peer,
    roundId: round,
  );

  SyncTask task(
    String id, {
    String comic = 'book',
    String device = peer,
    SyncTaskState state = SyncTaskState.pending,
    int bytes = 0,
    int sourceChapter = 1,
    String? error,
  }) => SyncTask(
    id: id,
    deviceId: device,
    state: state,
    type: SyncTaskType.fileTransfer,
    comicSyncKey: comic,
    comicTitle: 'title-$comic',
    chapterTitle: 'chapter-$comic',
    remoteRef: ManifestBuilder.encodeFileRef(
      sourceChapter,
      'forbidden-$comic.cbz',
    ),
    fileName: '$comic.cbz',
    targetPath: '/forbidden/storage/destination',
    totalBytes: 32,
    transferredBytes: bytes,
    error: error,
    attempts: 2,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    phone = await createNode('phone', withServer: false);
    store = TransferTaskLocalDataSource(phone.db);
    activity = SyncActivityStore();
    router = Router();
    await phone.tokenStore.write(peer, 'pair');
    SyncRoutes(
      db: phone.db,
      syncService: phone.syncService,
      eventStore: phone.eventStore,
      manifestBuilder: ManifestBuilder(phone.db),
      tokenStore: phone.tokenStore,
      localStorage: LocalStorage(await SharedPreferences.getInstance()),
      incomingDir: Directory.systemTemp,
      activityStore: activity,
    ).mount(router);
    requests = [];
    payloads = [];
    afterPage = null;
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          requests.add(options.uri);
          final response = await router.call(
            shelf.Request(
              options.method,
              options.uri,
              headers: options.headers.map((k, v) => MapEntry(k, '$v')),
            ),
          );
          final text = await response.readAsString();
          payloads.add(text);
          afterPage?.call();
          handler.resolve(
            Response<ResponseBody>(
              requestOptions: options,
              statusCode: response.statusCode,
              data: ResponseBody.fromString(text, response.statusCode),
            ),
          );
        },
      ),
    );
    client = SyncClient(dio: dio);
    addTearDown(() => dio.close(force: true));
  });

  tearDown(() async {
    activity.dispose();
    await phone.close();
  });

  test(
    'paged peer status checks pairing and never emits paths or private names',
    () async {
      for (var i = 0; i <= PeerTransferEntry.pageSize; i++) {
        await store.insert(task('t-${i.toString().padLeft(3, '0')}'));
      }
      await store.insert(
        task(
          'private-one',
          comic: 'secret-before-arrival',
          error: 'FileSystemException: /forbidden/secret, errno = 2',
        ),
      );
      await PrivateTransferRegistry(
        phone.db,
      ).markPrivate('another-source', 'secret-before-arrival');
      await phone.db
          .into(phone.db.comics)
          .insert(
            ComicsCompanion.insert(
              sourcePath: '/outside/secret-now',
              title: 'private',
              sortKey: 'private',
              isPrivate: const Value(true),
            ),
          );
      await store.insert(task('private-two', comic: 'secret-now'));
      await store.insert(
        task('third-party', device: 'unrelated', comic: 'unrelated-only'),
      );
      await expectLater(fetch(token: 'bad'), throwsA(isA<SyncHttpException>()));
      final result = (await fetch())!;
      expect(result.length, PeerTransferEntry.pageSize + 3);
      expect(requests.last.queryParameters['after'], isNotNull);
      expect(
        result.firstWhere((entry) => entry.id == 'private-one').error,
        contains('errno = 2'),
      );
      expect(result.where((entry) => entry.sourceChapterId == null).length, 2);
      expect(
        payloads.join(),
        isNot(
          matches(
            RegExp(
              'forbidden|secret-|title-book|chapter-book|book.cbz|third-party|unrelated-only',
            ),
          ),
        ),
      );
      expect(activity.activities, isEmpty);
    },
  );

  for (final serving in [false, true]) {
    test(
      serving
          ? 'an active sender retries an unreachable receiver without reopening'
          : 'reopening a sender without local tasks or round history finds the paused receiver',
      () async {
        final mac = await createNode(peer, withServer: false);
        addTearDown(mac.close);
        final history = SyncActivityStore();
        addTearDown(history.dispose);
        const device = Device(
          deviceId: 'phone',
          name: 'Phone',
          platform: DevicePlatform.android,
          pairStatus: PairStatus.paired,
          address: 'phone:4321',
        );
        await mac.deviceRepository.upsertDevice(device);
        await mac.tokenStore.write('phone', 'pair');
        activity.beginRound(peer, 'previous');
        final taskState = serving
            ? SyncTaskState.running
            : SyncTaskState.paused;
        await store.insert(
          task('only-on-receiver', state: taskState, bytes: 12),
        );
        final container = ProviderContainer(
          overrides: [
            devicesControllerProvider.overrideWith(
              () => SeededDevicesController([
                device,
              ], reachable: serving ? const {} : null),
            ),
            transferTaskStoreProvider.overrideWithValue(
              TransferTaskLocalDataSource(mac.db),
            ),
            deviceConnectivityProvider.overrideWithValue(
              serving ? _TemporarilyUnreachable() : _Online(),
            ),
            deviceRepositoryProvider.overrideWithValue(mac.deviceRepository),
            syncTokenStoreProvider.overrideWithValue(mac.tokenStore),
            deviceIdentityStoreProvider.overrideWithValue(mac.identity),
            syncClientProvider.overrideWithValue(client),
            syncActivityStoreProvider.overrideWithValue(history),
          ],
        );
        addTearDown(container.dispose);
        final list = container.listen(transferTasksProvider, (_, _) {});
        addTearDown(list.close);
        if (serving) {
          final finish = container
              .read(syncFileProgressStoreProvider)
              .openRequest(
                fileKey: 'only-on-receiver',
                device: device.deviceId,
                sending: true,
                offset: 12,
                total: 32,
              );
          addTearDown(() => finish(32, SyncTaskState.completed));
        }
        for (
          var i = 0;
          i < 200 && list.read().valueOrNull?.isNotEmpty != true;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(list.read().requireValue, hasLength(1));
        final row = list.read().requireValue.single;
        expect(row.isRemote, isTrue);
        expect(row.ownerTaskId, 'only-on-receiver');
        expect(row.state, taskState.name);
        expect(row.transferredBytes, 12);
        expect(history.roundByDevice, isEmpty);
        expect(
          requests,
          everyElement(
            predicate<Uri>((uri) => uri.path == PeerTransferEntry.path),
          ),
        );
      },
    );
  }

  test(
    'both peers see the same ID, opposite directions, real progress and the next round',
    () async {
      final mac = await createNode(peer, withServer: false);
      addTearDown(mac.close);
      const device = Device(
        deviceId: 'phone',
        name: 'Phone',
        address: 'phone:4321',
        platform: DevicePlatform.android,
        pairStatus: PairStatus.paired,
      );
      await mac.deviceRepository.upsertDevice(device);
      await mac.tokenStore.write('phone', 'pair');
      final macActivity = SyncActivityStore()..beginRound('phone', 'one');
      addTearDown(macActivity.dispose);
      activity.beginRound(peer, 'one');
      final queue = TransferTaskLocalDataSource(mac.db);
      await queue.insert(
        task('previous-failure', device: 'other', state: SyncTaskState.failed),
      );
      await queue.insert(task('opposite', device: 'phone'));
      final bookId = await mac.db
          .into(mac.db.comics)
          .insert(
            ComicsCompanion.insert(
              sourcePath: '/original/alternative-name',
              sortKey: 'local',
              title: 'My book',
            ),
          );
      final chapter = await mac.db
          .into(mac.db.chapters)
          .insert(
            ChaptersCompanion.insert(
              comicId: bookId,
              path: '/original/Volume-2.cbz',
              sortKey: '1',
              title: 'Volume',
            ),
          );
      final queued = task('shared-task', sourceChapter: chapter);
      await store.insert(queued);
      final container = ProviderContainer(
        overrides: [
          devicesControllerProvider.overrideWith(
            () => SeededDevicesController([device]),
          ),
          transferTaskStoreProvider.overrideWithValue(queue),
          deviceConnectivityProvider.overrideWithValue(_Online()),
          deviceRepositoryProvider.overrideWithValue(mac.deviceRepository),
          syncTokenStoreProvider.overrideWithValue(mac.tokenStore),
          deviceIdentityStoreProvider.overrideWithValue(mac.identity),
          syncClientProvider.overrideWithValue(client),
          syncActivityStoreProvider.overrideWithValue(macActivity),
        ],
      );
      addTearDown(container.dispose);
      final list = container.listen(transferTasksProvider, (_, _) {});
      Future<void> waitFor(bool Function() check) async {
        for (var i = 0; i < 150; i++) {
          if (check()) return;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail('Timed out waiting for transfer snapshot');
      }

      await waitFor(() => list.read().valueOrNull?.length == 2);
      final mirror = list.read().requireValue.singleWhere(
        (row) => row.isRemote,
      );
      expect((mirror.fileName, mirror.comicTitle), ('Volume-2.cbz', 'My book'));
      expect(
        (mirror.ownerTaskId, mirror.sending, mirror.state),
        ('shared-task', true, 'pending'),
      );
      expect(
        list.read().requireValue.singleWhere((row) => !row.isRemote).sending,
        isFalse,
      );
      expect((await queue.getAll()).length, 2);
      final statuses = <String?>[];
      final snapshots = container.listen(
        peerTransferSnapshotsProvider,
        (_, next) => statuses.add(next[device.deviceId]?.status),
      );
      addTearDown(snapshots.close);
      final requestCount = requests.length;
      final finish = container
          .read(syncFileProgressStoreProvider)
          .openRequest(
            fileKey: 'shared-task',
            device: device.deviceId,
            sending: true,
            offset: 0,
            total: 32,
          );
      await waitFor(
        () => requests.length > requestCount && statuses.isNotEmpty,
      );
      finish(32, SyncTaskState.completed);
      expect(statuses, everyElement('live'));
      snapshots.close();

      await store.update(
        queued.copyWith(state: SyncTaskState.verifying, transferredBytes: 32),
      );
      await waitFor(
        () => list.read().requireValue.any(
          (row) => row.state == 'verifying' && row.transferredBytes == 32,
        ),
      );
      await (mac.db.update(mac.db.comics)
            ..where((row) => row.id.equals(bookId)))
          .write(const ComicsCompanion(isPrivate: Value(true)));
      await store.update(
        queued.copyWith(state: SyncTaskState.completed, transferredBytes: 32),
      );
      await waitFor(
        () => list.read().requireValue.any((row) => row.state == 'completed'),
      );
      final privateMirror = list.read().requireValue.singleWhere(
        (row) => row.isRemote,
      );
      expect(privateMirror.fileName, contains('漫画文件'));
      expect(privateMirror.comicTitle, isEmpty);
      await store.rotateHistory(peer);
      activity.beginRound(peer, 'two');
      macActivity.beginRound('phone', 'two');
      await expectLater(
        fetch(round: 'one'),
        throwsA(
          isA<SyncHttpException>().having((e) => e.statusCode, 'status', 409),
        ),
      );
      await waitFor(
        () =>
            list.read().valueOrNull?.length == 1 &&
            container.read(peerTransferSnapshotsProvider)['phone']?.status ==
                'live',
      );
      expect(await store.getById('shared-task'), isNotNull);
      list.close();
    },
  );

  test(
    'a new round during pagination invalidates the entire older snapshot',
    () async {
      for (var i = 0; i <= PeerTransferEntry.pageSize; i++) {
        await store.insert(task('page-${i.toString().padLeft(3, '0')}'));
      }
      activity.beginRound(peer, 'old');
      afterPage = () {
        afterPage = null;
        activity.beginRound(peer, 'new');
      };
      await expectLater(
        fetch(),
        throwsA(
          isA<SyncHttpException>().having(
            (e) => e.statusCode,
            'stale round',
            409,
          ),
        ),
      );
      expect(requests.last.queryParameters['round'], 'old');
      expect(
        (await fetch(round: 'new'))?.length,
        PeerTransferEntry.pageSize + 1,
      );
    },
  );

  test(
    'older endpoint is reported as unavailable without creating local work',
    () async {
      router = Router();
      expect(await fetch(), isNull);
      expect(await store.getAll(), isEmpty);
    },
  );
}

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/sync/connectivity/domain/device_connectivity.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event_page.dart';
import 'package:flutter_starter/features/sync/domain/sync_failure.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';

import 'metadata_sync_e2e_test.dart'
    show FixedIdentityStore, MemoryTokenStore, createNode;

class _Connectivity implements DeviceConnectivity {
  _Connectivity({this.state});
  DeviceReachability? state;
  int resolves = 0;
  final List<String?> candidates = [];

  @override
  DeviceReachability? of(String deviceId) => state;

  @override
  Future<String?> resolveAddress(String deviceId) async {
    resolves++;
    return null;
  }

  @override
  Future<String?> probe(String deviceId, {String? candidateAddress}) async {
    candidates.add(candidateAddress);
    return candidateAddress;
  }

  @override
  void confirmReachable(String deviceId, String address) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client extends SyncClient {
  final entered = StreamController<int>.broadcast();
  final gates = [Completer<void>(), Completer<void>()];
  int pulls = 0;
  bool failFirst = false;

  @override
  Future<SyncEventPage> pullEventPage({
    required String address,
    required String token,
    required String selfDeviceId,
    String? cursor,
    int limit = 200,
  }) async {
    final index = pulls++;
    entered.add(index);
    await gates[index].future;
    if (index == 0 && failFirst) {
      throw DioException(
        requestOptions: RequestOptions(path: address),
        type: DioExceptionType.unknown,
        error: const HttpException('Connection closed before full header'),
      );
    }
    return const SyncEventPage(events: [], nextCursor: 'done', hasMore: false);
  }
}

void main() {
  test(
    'manual and automatic sync serialize each peer, including after failure',
    () async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final store = SyncEventLocalDataSource(db);
      final tokens = MemoryTokenStore();
      final devices = DeviceRepositoryImpl(DeviceLocalDataSource(db));
      final prefs = LocalStorage(await SharedPreferences.getInstance());
      final identity = FixedIdentityStore(
        prefs,
        const DeviceIdentity(
          deviceId: 'self',
          name: 'self',
          platform: DevicePlatform.linux,
        ),
      );
      final client = _Client()..failFirst = true;
      addTearDown(client.entered.close);
      final service = MetadataSyncServiceImpl(
        db,
        store,
        tokens,
        devices,
        identity,
        client,
      );
      addTearDown(service.dispose);
      await tokens.write('peer', 'token');
      await devices.upsertDevice(
        const Device(
          deviceId: 'peer',
          name: 'Peer',
          platform: DevicePlatform.macOS,
          address: 'peer:8080',
          pairStatus: PairStatus.paired,
        ),
      );

      final firstEntered = client.entered.stream.first;
      final first = service.syncWithDevice('peer');
      final failed = expectLater(
        first,
        throwsA(
          isA<SyncFailure>().having(
            (error) => error.kind,
            'kind',
            SyncFailureKind.connection,
          ),
        ),
      );
      await firstEntered;
      final second = service.syncWithDevice('peer', fullSync: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        client.pulls,
        1,
        reason: 'second request must not reset an active cursor',
      );
      final secondEntered = client.entered.stream.first;
      client.gates[0].complete();
      await failed;
      await secondEntered;
      client.gates[1].complete();
      await second;
      expect(client.pulls, 2);
      expect((await store.cursorOf('peer'))?.lastError, isNull);
    },
  );

  test('unknown transport errors describe the cause instead of unknown', () {
    for (final error in [
      const SocketException('Connection refused'),
      const HttpException('Connection closed before full header'),
      const FormatException('Unexpected token'),
    ]) {
      final message = friendlySyncNetworkError(
        DioException(
          requestOptions: RequestOptions(path: '/sync/events'),
          type: DioExceptionType.unknown,
          error: error,
        ),
      );
      expect(message, isNot(contains('unknown')));
      expect(message, isNot(contains('网络错误')));
    }
  });

  test(
    'failed verification never falls back to a stored peer address',
    () async {
      SharedPreferences.setMockInitialValues({});
      final node = await createNode('self', withServer: false);
      addTearDown(node.close);
      await node.tokenStore.write('peer', 'token');
      await node.deviceRepository.upsertDevice(
        const Device(
          deviceId: 'peer',
          name: 'Peer',
          platform: DevicePlatform.macOS,
          address: 'old-peer:8080',
          pairStatus: PairStatus.paired,
        ),
      );
      final connectivity = _Connectivity(
        state: const DeviceReachability(
          deviceId: 'peer',
          status: Reachability.unreachable,
          candidateAddress: 'old-peer:8080',
          failure: '设备身份不匹配',
        ),
      );
      final client = _Client();
      addTearDown(client.entered.close);
      final service = MetadataSyncServiceImpl(
        node.db,
        node.eventStore,
        node.tokenStore,
        node.deviceRepository,
        node.identity,
        client,
        200,
        connectivity,
      );
      addTearDown(service.dispose);
      await expectLater(
        service.syncWithDevice('peer'),
        throwsA(isA<SyncFailure>()),
      );
      expect(connectivity.resolves, 1);
      expect(connectivity.candidates, isEmpty);
      expect(client.pulls, 0);
    },
  );

  test(
    'a stored address with no connectivity state is verified before use',
    () async {
      SharedPreferences.setMockInitialValues({});
      final node = await createNode('self', withServer: false);
      addTearDown(node.close);
      await node.tokenStore.write('peer', 'token');
      await node.deviceRepository.upsertDevice(
        const Device(
          deviceId: 'peer',
          name: 'Peer',
          platform: DevicePlatform.macOS,
          address: 'peer:8080',
          pairStatus: PairStatus.paired,
        ),
      );
      final connectivity = _Connectivity();
      final client = _Client()..gates[0].complete();
      addTearDown(client.entered.close);
      final service = MetadataSyncServiceImpl(
        node.db,
        node.eventStore,
        node.tokenStore,
        node.deviceRepository,
        node.identity,
        client,
        200,
        connectivity,
      );
      addTearDown(service.dispose);
      await service.syncWithDevice('peer');
      expect(connectivity.resolves, 0);
      expect(connectivity.candidates, ['peer:8080']);
      expect(client.pulls, 1);
    },
  );
}

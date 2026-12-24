import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/files/presentation/providers/privacy_providers.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_event.dart';
import 'package:flutter_starter/features/sync/domain/sync_exception.dart';

/// 隐私同步 + 冲突回归测试：
/// 1. 隐私密码存储与校验
/// 2. 冲突按实体去重、成功应用后自动清除（数量不再只增不减）
/// 3. 同步路由隐私门禁：默认列表排除隐私漫画；隐私范围 / 清单需密码
void main() {
  group('隐私密码存储', () {
    test('设置后校验：正确通过、错误拒绝', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PrivacyPasswordStore(
        LocalStorage(await SharedPreferences.getInstance()),
      );

      expect(store.hasPassword, isFalse);
      await store.setPassword('my-secret');
      expect(store.hasPassword, isTrue);
      expect(store.verify('my-secret'), isTrue);
      expect(store.verify('wrong'), isFalse);
    });
  });

  group('冲突去重与自动解决', () {
    late AppDatabase db;
    late SyncEventLocalDataSource eventStore;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      eventStore = SyncEventLocalDataSource(db);
    });

    tearDown(() async => db.close());

    test('同一实体重复记录冲突只保留最新一条', () async {
      await eventStore.logConflict(
        entityType: 'reading_progress',
        entityId: 'comic-1',
        resolution: 'local_wins',
        detail: '远端进度较旧',
      );
      await eventStore.logConflict(
        entityType: 'reading_progress',
        entityId: 'comic-1',
        resolution: 'skipped',
        detail: '本地无此章节',
      );

      final rows = await eventStore.conflicts();
      expect(rows.length, 1);
      expect(rows.first.resolution, 'skipped');
    });

    test('冲突解决后记录被清除（数量回落）', () async {
      await eventStore.logConflict(
        entityType: 'favorite',
        entityId: 'comic-2',
        resolution: 'local_wins',
      );
      expect((await eventStore.conflicts()).length, 1);

      await eventStore.resolveConflict('favorite', 'comic-2');
      expect((await eventStore.conflicts()).length, 0);
    });

    test('远端事件成功应用后自动清除该实体冲突（跨设备一致）', () async {
      final prefs = await SharedPreferences.getInstance();
      final identity = FixedIdentityStore(LocalStorage(prefs));
      final tokenStore = MemoryTokenStore();
      final deviceRepo = DeviceRepositoryImpl(DeviceLocalDataSource(db));
      final service = MetadataSyncServiceImpl(
        db,
        eventStore,
        tokenStore,
        deviceRepo,
        identity,
        SyncClient(),
      );

      await eventStore.logConflict(
        entityType: 'favorite',
        entityId: 'comic-3',
        resolution: 'skipped',
        detail: '本地无此漫画',
      );

      // 补上漫画后，远端收藏事件可成功应用 → 冲突自动清除
      final comicId = await db.into(db.comics).insert(ComicsCompanion.insert(
            title: 'Comic 3',
            sortKey: 'comic 3',
            sourcePath: '/tmp/comic-3',
          ));
      final applied = await service.applyRemoteEvent(SyncEvent(
        eventId: 'evt-fav-3',
        deviceId: 'peer',
        entityType: 'favorite',
        entityId: 'comic-3',
        operation: SyncOperation.update,
        timestamp: DateTime.now(),
        payload: {'favorite': true},
      ));
      expect(applied, isTrue);
      expect((await eventStore.conflicts()), isEmpty);
      expect(comicId, greaterThan(0));
    });
  });

  group('同步路由隐私门禁（E2E）', () {
    late AppDatabase serverDb;
    late PairingServerImpl server;
    late SyncClient client;
    late Directory tempDir;
    late String peerAddress;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = LocalStorage(prefs);
      // 服务端设置隐私密码
      await PrivacyPasswordStore(storage).setPassword('pass-123');

      tempDir = await Directory.systemTemp.createTemp('privacy_sync_test');
      serverDb = AppDatabase.forTesting(NativeDatabase.memory());

      // 一本普通漫画 + 一本隐私漫画
      final normalDir = Directory('${tempDir.path}/normal')..createSync();
      File('${normalDir.path}/1.jpg').writeAsBytesSync(List.filled(16, 1));
      await serverDb.into(serverDb.comics).insert(ComicsCompanion.insert(
            title: '普通漫画',
            sortKey: 'n',
            sourcePath: normalDir.path,
          ));
      final privateDir = Directory('${tempDir.path}/private')..createSync();
      File('${privateDir.path}/1.jpg').writeAsBytesSync(List.filled(16, 1));
      await serverDb.into(serverDb.comics).insert(ComicsCompanion.insert(
            title: '隐私漫画',
            sortKey: 'p',
            sourcePath: privateDir.path,
            isPrivate: const Value(true),
          ));

      final tokenStore = MemoryTokenStore()..write('peer', 'token-1');
      final identity = FixedIdentityStore(storage);
      final deviceRepo = DeviceRepositoryImpl(DeviceLocalDataSource(serverDb));
      final eventStore = SyncEventLocalDataSource(serverDb);
      final syncService = MetadataSyncServiceImpl(
        serverDb,
        eventStore,
        tokenStore,
        deviceRepo,
        identity,
        SyncClient(),
      );
      final routes = SyncRoutes(
        db: serverDb,
        eventStore: eventStore,
        tokenStore: tokenStore,
        syncService: syncService,
        manifestBuilder: ManifestBuilder(serverDb),
        incomingDir: Directory('${tempDir.path}/incoming'),
        localStorage: storage,
      );
      server = PairingServerImpl(mounts: [routes.mount]);
      await server.start();
      peerAddress = '127.0.0.1:${server.port}';
      client = SyncClient();
    });

    tearDown(() async {
      await server.stop();
      await serverDb.close();
      await tempDir.delete(recursive: true);
    });

    Future<List> fetchLibrary(
            {bool includePrivate = false, String? password}) =>
        client.fetchLibrary(
          address: peerAddress,
          token: 'token-1',
          selfDeviceId: 'peer',
          includePrivate: includePrivate,
          privacyPassword: password,
        );

    test('默认列表排除隐私漫画', () async {
      final comics = await fetchLibrary();
      expect(comics.map((c) => c.title), ['普通漫画']);
    });

    test('隐私范围：无密码 / 错误密码被拒绝', () async {
      await expectLater(
        fetchLibrary(includePrivate: true),
        throwsA(isA<SyncHttpException>()),
      );
      await expectLater(
        fetchLibrary(includePrivate: true, password: 'wrong'),
        throwsA(isA<SyncHttpException>()),
      );
    });

    test('隐私范围：正确密码返回完整列表（含隐私标记）', () async {
      final comics = await fetchLibrary(
        includePrivate: true,
        password: 'pass-123',
      );
      expect(comics.length, 2);
      final private =
          comics.where((c) => c.title == '隐私漫画').single;
      expect(private.private, isTrue);
    });

    test('隐私漫画清单：无密码被拒，正确密码返回', () async {
      await expectLater(
        client.fetchManifest(
          address: peerAddress,
          token: 'token-1',
          selfDeviceId: 'peer',
          comicSyncKey: 'private',
        ),
        throwsA(isA<SyncHttpException>()),
      );
      final manifest = await client.fetchManifest(
        address: peerAddress,
        token: 'token-1',
        selfDeviceId: 'peer',
        comicSyncKey: 'private',
        privacyPassword: 'pass-123',
      );
      expect(manifest.title, '隐私漫画');
    });
  });
}

/// 内存令牌存储（测试用）
class MemoryTokenStore implements SyncTokenStore {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String deviceId) async => _map[deviceId];

  @override
  Future<void> write(String deviceId, String token) async =>
      _map[deviceId] = token;

  @override
  Future<void> delete(String deviceId) async => _map.remove(deviceId);

  @override
  Future<List<String>> listDeviceIds() async => _map.keys.toList();
}

/// 固定身份的 IdentityStore（测试隔离本机 deviceId）
class FixedIdentityStore extends DeviceIdentityStore {
  FixedIdentityStore(super.storage);

  @override
  Future<DeviceIdentity> load() async => const DeviceIdentity(
        deviceId: 'self',
        name: 'self',
        platform: DevicePlatform.linux,
      );
}

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/sync/data/device_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/manifest_builder.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_task_local_data_source.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/pairing/data/pairing_server_impl.dart';
import 'package:flutter_starter/features/sync/data/device_repository_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/metadata_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_client.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_routes.dart';
import 'package:flutter_starter/features/sync/transfer/data/file_sync_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/data/transfer_service_impl.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';
import 'package:flutter_starter/features/sync/identity/domain/token_store.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/sync_keys.dart';

/// SAF（Android 文档 Uri）路径回归测试
///
/// 场景：Android 端漫画 sourcePath / 章节 path 均为 content:// Uri。
/// 修复前 ManifestBuilder 用 dart:io Directory 列目录，对 SAF Uri
/// exists() 恒为 false → Manifest 文件列表为空 → 对端 diff 误判
/// "已是最新，无需下载"。本测试用 Fake SAF 文件系统端到端复现。
void main() {
  late AppDatabase serverDb;
  late AppDatabase clientDb;
  late PairingServerImpl server;
  late FileSyncServiceImpl fileSync;
  late Directory tempDir;
  late Directory incomingDir;
  late FakeSafFileSystem safFs;

  const comicUri =
      'content://com.android.externalstorage.documents/tree/primary%3AComics%2FNaruto/document/primary%3AComics%2FNaruto';
  const chapterUri = '$comicUri%2F001';

  final mtime = DateTime.utc(2025, 1, 1);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorage(await SharedPreferences.getInstance());
    tempDir = await Directory.systemTemp.createTemp('saf_sync_test');
    incomingDir = Directory('${tempDir.path}/incoming');

    // ---- Fake SAF 文件系统（Android 原生通道替身）----
    safFs = FakeSafFileSystem();
    for (final (i, size) in const [(1, 10 * 1024), (2, 20 * 1024)]) {
      final name = '00$i.jpg';
      final fileUri = '$chapterUri%2F$name';
      final local = File('${tempDir.path}/saf_src_$name')
        ..writeAsBytesSync(List.filled(size, i));
      safFs.files[fileUri] = FakeSafFile(
        entry: FileEntry(
          name: name,
          path: fileUri,
          type: FileEntryType.image,
          size: size,
          modifiedAt: mtime,
        ),
        localPath: local.path,
      );
    }

    // ---- 服务端（Android 视角：漫画路径为 SAF Uri）----
    serverDb = AppDatabase.forTesting(NativeDatabase.memory());
    final comicId = await serverDb
        .into(serverDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Naruto',
            sortKey: 'naruto',
            sourcePath: comicUri,
          ),
        );
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '001',
            path: chapterUri,
            sortKey: '001',
            pageCount: const Value(2),
            fileSize: Value(30 * 1024),
          ),
        );

    // ---- 客户端（桌面视角）----
    clientDb = AppDatabase.forTesting(NativeDatabase.memory());
    final tokenStore = MemoryTokenStore();
    await tokenStore.write('server-device', 'token-123');
    await tokenStore.write('client-device', 'token-123');
    final deviceRepository = DeviceRepositoryImpl(
      DeviceLocalDataSource(clientDb),
    );
    final identityStore = FixedIdentityStore(storage);

    final serverManifestBuilder = ManifestBuilder(serverDb, safFs);
    final routes = SyncRoutes(
      db: serverDb,
      eventStore: SyncEventLocalDataSource(serverDb),
      tokenStore: tokenStore,
      syncService: MetadataSyncServiceImpl(
        clientDb,
        SyncEventLocalDataSource(clientDb),
        tokenStore,
        deviceRepository,
        identityStore,
        SyncClient(),
      ),
      manifestBuilder: serverManifestBuilder,
      incomingDir: incomingDir,
      localStorage: storage,
      fileSystem: safFs,
    );
    server = PairingServerImpl(mounts: [routes.mount]);
    await server.start();

    await deviceRepository.upsertDevice(
      Device(
        deviceId: 'server-device',
        name: 'android',
        platform: DevicePlatform.android,
        address: '127.0.0.1:${server.port}',
        pairStatus: PairStatus.paired,
      ),
    );

    final taskStore = TransferTaskLocalDataSource(clientDb);
    final transfer = TransferServiceImpl(
      taskStore,
      SyncClient(),
      tokenStore,
      deviceRepository,
      identityStore,
      ioBufferSize: 16 * 1024,
    );
    fileSync = FileSyncServiceImpl(
      clientDb,
      SyncClient(),
      tokenStore,
      deviceRepository,
      identityStore,
      taskStore,
      transfer,
      ManifestBuilder(clientDb),
      incomingDir,
    );
  });

  tearDown(() async {
    await server.stop();
    await serverDb.close();
    await clientDb.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  Device peer() => Device(
    deviceId: 'server-device',
    name: 'android',
    platform: DevicePlatform.android,
    address: '127.0.0.1:${server.port}',
    pairStatus: PairStatus.paired,
  );

  test('SyncKeys：SAF Uri 解码后与桌面路径产出一致 syncKey（跨设备去重）', () {
    expect(SyncKeys.comicSyncKey(comicUri), 'naruto');
    expect(SyncKeys.comicSyncKey('/Users/x/Comics/Naruto'), 'naruto');
    // 非法 % 序列不被破坏
    expect(SyncKeys.comicSyncKey('/data/100% done'), '100% done');
  });

  test('SAF 漫画 Manifest 包含完整文件列表（修复前为空）', () async {
    final manifest = await ManifestBuilder(
      serverDb,
      safFs,
    ).manifestBySyncKey('naruto');
    expect(manifest, isNotNull);
    expect(manifest!.chapters, hasLength(1));
    expect(manifest.chapters.first.files, hasLength(2));
    expect(manifest.chapters.first.files.first.name, '001.jpg');
    expect(manifest.chapters.first.files.first.ref, isNotNull);
  });

  test('一键合并：从 SAF 对端拉取全部漫画并入库（修复前误判已是最新）', () async {
    final library = await fileSync.fetchRemoteLibrary(peer());
    expect(library, hasLength(1));
    expect(library.first.syncKey, 'naruto');
    expect(library.first.chapterCount, 1);

    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.allComics,
    );
    expect(created, 2, reason: 'SAF 对端 2 张图全部待下载');

    final (succeeded, failed) = await fileSync.runPending();
    expect(succeeded, 2);
    expect(failed, 0);

    // 漫画入库 + 文件落盘
    final comics = await clientDb.comicDao.getAll();
    expect(comics, hasLength(1));
    expect(comics.first.sourcePath, '${incomingDir.path}/naruto');
    expect(
      File('${incomingDir.path}/naruto/001/001.jpg').lengthSync(),
      10 * 1024,
    );
    expect(
      File('${incomingDir.path}/naruto/001/002.jpg').lengthSync(),
      20 * 1024,
    );
  });

  test('合并去重：桌面同名、同大小且修改时间一致的图片不重复下载', () async {
    // 客户端本地已有 Naruto（桌面路径索引，syncKey 同为 naruto）
    final localDir = Directory('${tempDir.path}/local/Naruto/001')
      ..createSync(recursive: true);
    File(
      '${localDir.path}/001.jpg',
    ).writeAsBytesSync(List.filled(10 * 1024, 1));
    File(
      '${localDir.path}/002.jpg',
    ).writeAsBytesSync(List.filled(20 * 1024, 2));
    for (final file in localDir.listSync().whereType<File>()) {
      file.setLastModifiedSync(mtime);
    }
    final localComicId = await clientDb
        .into(clientDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Naruto',
            sortKey: 'naruto',
            sourcePath: '${tempDir.path}/local/Naruto',
          ),
        );
    await clientDb
        .into(clientDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: localComicId,
            title: '001',
            path: localDir.path,
            sortKey: '001',
            pageCount: const Value(2),
            fileSize: Value(30 * 1024),
          ),
        );

    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.allComics,
    );
    expect(created, 0);
    File(
      '${localDir.path}/001.jpg',
    ).setLastModifiedSync(mtime.add(const Duration(seconds: 2)));
    final diff = await fileSync.diffWithRemote(peer(), 'naruto');
    expect(diff.toDownload.single.$2.name, '001.jpg');
  });

  // 用户实测失败场景：特殊字符文件名的 ZIP 压缩包章节。
  // 修复前 Manifest 的 ref 编码 SAF Uri 末段（URL 编码串），
  // resolveFileRef 用显示名比对恒不相等 → 下载必 404「文件不存在」。
  test('压缩包章节：特殊字符文件名的 ZIP 可下载（修复前 404）', () async {
    const zipName =
        '[mogg] 種付けプログラム + とらのあな限定リーフレット + メロンブックス限定小冊子 [篆儀通文書坊漢化].zip';
    const comicBase =
        'content://com.android.externalstorage.documents/tree/primary%3AComics/document/primary%3AComics%2F';
    final zipUri = '$comicBase${Uri.encodeComponent(zipName)}';
    final zipLocal = File('${tempDir.path}/saf_src.zip')
      ..writeAsBytesSync(List.filled(15 * 1024, 9));
    safFs.files[zipUri] = FakeSafFile(
      entry: FileEntry(
        name: zipName,
        path: zipUri,
        type: FileEntryType.archive,
        size: 15 * 1024,
        modifiedAt: DateTime.now(),
      ),
      localPath: zipLocal.path,
    );

    final comicId = await serverDb
        .into(serverDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: 'Mogg',
            sortKey: 'mogg',
            sourcePath: '${comicBase}Mogg',
          ),
        );
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: zipName,
            path: zipUri,
            sortKey: zipName.toLowerCase(),
            pageCount: const Value(0),
            fileSize: Value(15 * 1024),
          ),
        );

    final created = await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: 'mogg',
    );
    expect(created, 1, reason: 'ZIP 单文件待下载');

    final (succeeded, failed) = await fileSync.runPending();
    expect(succeeded, 1);
    expect(failed, 0);

    final target = File('${incomingDir.path}/mogg/$zipName');
    expect(target.existsSync(), isTrue);
    expect(target.lengthSync(), 15 * 1024);

    // 入库漫画标题：远端标题缺失时从文件名推断并去 zip 扩展名
    final comics = await clientDb.comicDao.getAll();
    expect(comics, hasLength(1));
    expect(comics.first.title, isNotEmpty);
    expect(comics.first.title.toLowerCase().endsWith('.zip'), isFalse);
  });

  test('标题缺失时从 ZIP 文件名推断（去扩展名）', () async {
    // 根级 ZIP 单文件漫画：sourcePath 即 zip Uri，syncKey 以 .zip 结尾
    const zipName = '我的漫画.zip';
    const comicBase =
        'content://com.android.externalstorage.documents/tree/primary%3AComics/document/primary%3AComics%2F';
    final zipUri = '$comicBase${Uri.encodeComponent(zipName)}';
    final zipLocal = File('${tempDir.path}/title_src.zip')
      ..writeAsBytesSync(List.filled(1024, 1));
    safFs.files[zipUri] = FakeSafFile(
      entry: FileEntry(
        name: zipName,
        path: zipUri,
        type: FileEntryType.archive,
        size: 1024,
        modifiedAt: DateTime.now(),
      ),
      localPath: zipLocal.path,
    );

    // 服务端漫画标题为空（远端索引缺失场景）
    final comicId = await serverDb
        .into(serverDb.comics)
        .insert(
          ComicsCompanion.insert(
            title: '',
            sortKey: '我的漫画.zip',
            sourcePath: zipUri,
          ),
        );
    await serverDb
        .into(serverDb.chapters)
        .insert(
          ChaptersCompanion.insert(
            comicId: comicId,
            title: '',
            path: zipUri,
            sortKey: zipName.toLowerCase(),
            pageCount: const Value(0),
            fileSize: Value(1024),
          ),
        );

    await fileSync.planSync(
      peer: peer(),
      strategy: FileSyncStrategy.wholeComic,
      comicSyncKey: '我的漫画.zip',
    );
    final (succeeded, failed) = await fileSync.runPending();
    expect(succeeded, 1);
    expect(failed, 0);

    final comics = await clientDb.comicDao.getAll();
    expect(comics, hasLength(1));
    // syncKey "我的漫画.zip" → 推断标题去扩展名 "我的漫画"
    expect(comics.first.title, '我的漫画');
    final chapters = await clientDb.chapterDao.getByComic(comics.first.id);
    expect(chapters.first.title, '我的漫画');
  });

  test('一键清除全部任务：任务记录 + .part + 同步缓存目录清理', () async {
    await fileSync.planSync(peer: peer(), strategy: FileSyncStrategy.allComics);
    // 模拟一个中断的分片残留 + 已落盘的漫画缓存目录
    final part = File('${incomingDir.path}/naruto/001/001.jpg.part')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(512, 1));
    final cachedComicDir = Directory('${incomingDir.path}/naruto')
      ..createSync(recursive: true);
    final cachedFile = File('${cachedComicDir.path}/001/001.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(256, 2));

    await fileSync.clearAllTasks();
    expect(await clientDb.transferTaskDao.getAll(), isEmpty);
    expect(part.existsSync(), isFalse);
    expect(cachedComicDir.existsSync(), isFalse);
    expect(cachedFile.existsSync(), isFalse);
  });
}

class FakeSafFile {
  FakeSafFile({required this.entry, required this.localPath});

  final FileEntry entry;
  final String localPath;
}

/// SAF 文档 Uri 文件系统替身
///
/// - stat / listDirectory：按 Uri 返回文档条目（name 为真实显示名）
/// - cacheFile：返回预置的本地真实文件（模拟原生缓存落地）
class FakeSafFileSystem implements FileSystemService {
  final Map<String, FakeSafFile> files = {};

  @override
  bool get supportsWatching => false;

  @override
  Future<bool> exists(String path) async => await _statMap(path) != null;

  Future<bool> _isDirectory(String path) {
    final prefix = '$path%2F';
    return Future.value(files.keys.any((k) => k.startsWith(prefix)));
  }

  @override
  Future<bool> isDirectory(String path) => _isDirectory(path);

  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async {
    final prefix = '$path%2F';
    final entries = [
      for (final f in files.values)
        if (f.entry.path.startsWith(prefix)) f.entry,
    ];
    if (entries.isEmpty && !files.containsKey(path)) {
      throw Exception('目录不存在: $path');
    }
    entries.sort((a, b) => a.name.compareTo(b.name));
    return entries;
  }

  @override
  Future<FileEntry?> stat(String path) async => _statMap(path);

  Future<FileEntry?> _statMap(String path) async {
    // 目录 Uri 无条目但可列出 → 返回目录条目
    if (!files.containsKey(path) && await _isDirectory(path)) {
      final name = Uri.decodeComponent(path.split('/').last);
      return FileEntry(name: name, path: path, type: FileEntryType.directory);
    }
    return files[path]?.entry;
  }

  @override
  Stream<FileChange> watch(String path) => throw UnsupportedError('SAF 不支持监听');

  @override
  Future<String?> pickDirectory() async => null;

  @override
  Future<Uint8List> readFile(String path) async =>
      File(cacheSync(path)).readAsBytes();

  @override
  Future<String> cacheFile(String path) async => cacheSync(path);

  String cacheSync(String path) {
    final f = files[path];
    if (f == null) throw StateError('文件不存在: $path');
    return f.localPath;
  }
}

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

class FixedIdentityStore extends DeviceIdentityStore {
  FixedIdentityStore(super.storage);

  @override
  Future<DeviceIdentity> load() async => DeviceIdentity(
    deviceId: 'client-device',
    name: 'client',
    platform: DevicePlatform.linux,
  );
}

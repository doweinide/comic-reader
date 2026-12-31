import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/error/failures.dart';
import 'package:flutter_starter/core/result/result.dart';
import 'package:flutter_starter/features/files/application/system_file_import_queue.dart';
import 'package:flutter_starter/features/files/data/services/archive_import_service_impl.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/application/usecases/open_comic_file.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/chapter_repository_impl.dart';
import 'package:flutter_starter/features/library/data/repositories/comic_repository_impl.dart';
import 'package:flutter_starter/features/library/data/services/comic_hash_service.dart';
import 'package:flutter_starter/features/library/data/services/library_index_identity_store.dart';
import 'package:flutter_starter/platform/platform_file_bridge.dart';

class _Bridge implements PlatformFileBridge {
  final changes = StreamController<void>.broadcast();
  final pending = <PlatformOpenFile>[];
  final completed = <String>[];
  Future<void> Function(String id)? onComplete;
  @override
  Stream<void> get filesChanged => changes.stream;
  @override
  Future<List<PlatformOpenFile>> takePendingFiles() async => pending.toList();
  @override
  Future<void> complete(String id) async {
    await onComplete?.call(id);
    completed.add(id);
    pending.removeWhere((file) => file.id == id);
  }

  @override
  Future<bool> openSourceFolder(String path) async => false;
  @override
  Future<bool> shareFile(String path, {required String mimeType}) async => true;
  @override
  Future<void> dispose() => changes.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('comic_reader/test_files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('macOS 文件夹选择经原生面板返回目录或取消', () async {
    const filesChannel = MethodChannel('comic_reader/files');
    const files = FileSystemServiceImpl();
    String? selected = '/books/新书库';
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(filesChannel, (call) async {
      calls.add(call);
      return selected;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(filesChannel, null));

    expect(await files.pickDirectory(), selected);
    selected = null;
    expect(await files.pickDirectory(), isNull);
    expect(calls.map((call) => call.method), [
      'pickDirectory',
      'pickDirectory',
    ]);
    expect(calls.first.arguments, {'title': '选择漫画目录'});
  }, skip: !Platform.isMacOS);

  test('macOS 切换书库的选择器从当前书库的磁盘父目录打开', () async {
    const filesChannel = MethodChannel('comic_reader/files');
    const files = FileSystemServiceImpl();
    final calls = <MethodCall>[];
    const parent = '/books/备份 %20';
    messenger.setMockMethodCallHandler(filesChannel, (call) async {
      calls.add(call);
      return '$parent/其他书库';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(filesChannel, null));

    expect(
      await files.pickDirectoryBeside('$parent/漫画书库-2026-11-26'),
      '$parent/其他书库',
    );
    expect(calls.single.method, 'pickDirectory');
    expect(calls.single.arguments, {
      'title': '选择漫画目录',
      'initialDirectory': parent,
    });
  }, skip: !Platform.isMacOS);

  test('macOS 导入文件夹返回原生面板选中的全部目录', () async {
    const filesChannel = MethodChannel('comic_reader/files');
    const files = FileSystemServiceImpl();
    final calls = <MethodCall>[];
    const selected = ['/books/第一部', '/books/第二部'];
    var response = selected;
    messenger.setMockMethodCallHandler(filesChannel, (call) async {
      calls.add(call);
      return response;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(filesChannel, null));

    expect(await files.pickImportDirectories(), selected);
    response = [];
    expect(await files.pickImportDirectories(), isEmpty);
    expect(calls.map((call) => call.method), [
      'pickImportDirectories',
      'pickImportDirectories',
    ]);
    expect(calls.first.arguments, {'title': '选择漫画文件夹'});
  }, skip: !Platform.isMacOS);

  test('macOS 旧 Runner 缺少改名方法时仍能安全改名', () async {
    const filesChannel = MethodChannel('comic_reader/files');
    final methods = <String>[];
    messenger.setMockMethodCallHandler(filesChannel, (call) async {
      methods.add(call.method);
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(filesChannel, null));

    final parent = await Directory.systemTemp.createTemp('rename-old-runner-');
    addTearDown(() => parent.delete(recursive: true));
    final source = await Directory('${parent.path}/旧书库').create();
    await File('${source.path}/contents').writeAsString('keep');
    final occupied = await Directory('${parent.path}/同名目录').create();
    final link = await Link('${parent.path}/书库链接').create(source.path);
    final target = Directory('${parent.path}/新书库');

    await expectLater(
      renameManagedDirectory(source: source.path, destination: occupied.path),
      throwsA(isA<PathExistsException>()),
    );
    expect(await occupied.list().toList(), isEmpty);
    expect(await File('${source.path}/contents').readAsString(), 'keep');

    await expectLater(
      renameManagedDirectory(source: link.path, destination: target.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(await link.target(), source.path);
    expect(await target.exists(), isFalse);

    await renameManagedDirectory(source: source.path, destination: target.path);
    expect(await source.exists(), isFalse);
    expect(await File('${target.path}/contents').readAsString(), 'keep');
    expect(methods, List.filled(3, 'renameManagedDirectory'));
  }, skip: !Platform.isMacOS);

  test('macOS 原生改名拒绝权限或报错时不尝试兼容改名', () async {
    const filesChannel = MethodChannel('comic_reader/files');
    var nativeError = PlatformException(code: 'rename_failed', details: 13);
    messenger.setMockMethodCallHandler(filesChannel, (_) async {
      throw nativeError;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(filesChannel, null));

    final parent = await Directory.systemTemp.createTemp(
      'rename-native-failure-',
    );
    addTearDown(() => parent.delete(recursive: true));
    final source = await Directory('${parent.path}/source').create();
    final target = Directory('${parent.path}/target');
    Future<void> rename() =>
        renameManagedDirectory(source: source.path, destination: target.path);

    await expectLater(rename(), throwsA(isA<PathAccessException>()));
    nativeError = PlatformException(code: 'rename_failed');
    await expectLater(rename(), throwsA(isA<FileSystemException>()));
    expect(await source.exists(), isTrue);
    expect(await target.exists(), isFalse);
  }, skip: !Platform.isMacOS);

  test('冷启动和热打开共用原生队列，确认后才释放临时访问', () async {
    final pending = <Map<String, String>>[
      {'id': 'one', 'path': '/staged/book.cbz'},
    ];
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'takePendingFiles') return pending.toList();
      if (call.method == 'complete') {
        pending.removeWhere(
          (file) => file['id'] == (call.arguments as Map)['id'],
        );
      }
      if (call.method == 'shareFile') return true;
      return null;
    });
    final bridge = MethodChannelPlatformFileBridge(channel: channel);
    final initial = await bridge.takePendingFiles();
    expect(initial.single.path, '/staged/book.cbz');
    expect((await bridge.takePendingFiles()).length, 1);
    final changed = bridge.filesChanged.first;
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('filesChanged'),
      ),
      (_) {},
    );
    await changed;
    await bridge.complete('one');
    expect(await bridge.takePendingFiles(), isEmpty);
    expect(
      await bridge.shareFile('/owned/page.png', mimeType: 'image/png'),
      isTrue,
    );
    final share =
        calls.firstWhere((call) => call.method == 'shareFile').arguments as Map;
    expect(share, {'path': '/owned/page.png', 'mimeType': 'image/png'});
    await bridge.dispose();
  });

  test('Windows启动参数只接受本机漫画文件，缺少原生分享时明确返回false', () async {
    final bridge = MethodChannelPlatformFileBridge(
      channel: channel,
      launchArguments: [
        '--profile',
        '/books/a.CBZ',
        'file:///books/b%20two.zip',
        '/books/c.PDF',
        '/books/no.txt',
      ],
    );
    final initial = await bridge.takePendingFiles();
    expect(initial.map((item) => item.path), [
      '/books/a.CBZ',
      '/books/b two.zip',
      '/books/c.PDF',
    ]);
    await bridge.complete(initial.first.id);
    await bridge.complete(initial.last.id);
    expect((await bridge.takePendingFiles()).single.path, '/books/b two.zip');
    expect(
      await bridge.shareFile('/owned/page.png', mimeType: 'image/png'),
      isFalse,
    );
    await bridge.dispose();
  });

  test('导入期间收到热打开时串行处理，重复通知不重复导入', () async {
    final bridge = _Bridge()
      ..pending.add(const PlatformOpenFile(id: 'a', path: '/a.cbz'));
    final gate = Completer<void>();
    final entered = Completer<void>();
    final paths = <String>[];
    var concurrent = 0;
    var maxConcurrent = 0;
    final queue = SystemFileImportQueue(
      bridge: bridge,
      open: (file) async {
        final path = file.path;
        concurrent++;
        maxConcurrent = concurrent > maxConcurrent ? concurrent : maxConcurrent;
        paths.add(path);
        if (path == '/a.cbz') {
          entered.complete();
          await gate.future;
        }
        concurrent--;
        return Result.success(path == '/a.cbz' ? 1 : 2);
      },
    );
    final events = <SystemFileImportResult>[];
    final subscription = queue.results.listen(events.add);
    final first = queue.drain();
    await entered.future;
    bridge.pending.add(const PlatformOpenFile(id: 'b', path: '/b.zip'));
    await queue.drain();
    await queue.drain();
    expect(bridge.completed, isEmpty);
    gate.complete();
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(paths, ['/a.cbz', '/b.zip']);
    expect(maxConcurrent, 1);
    expect(bridge.completed, ['a', 'b']);
    expect(events.expand((event) => event.comicIds), [1, 2]);
    await subscription.cancel();
    await queue.dispose();
    await bridge.dispose();
  });

  test('部分失败保留其他文件成功结果，失败和原生错误均可见', () async {
    final bridge = _Bridge()
      ..pending.addAll([
        const PlatformOpenFile(id: 'bad', path: '/bad.cbz'),
        const PlatformOpenFile(id: 'grant', path: '', error: '授权失效'),
        const PlatformOpenFile(id: 'good', path: '/good.cbz'),
      ]);
    final queue = SystemFileImportQueue(
      bridge: bridge,
      open: (file) async => file.path.contains('bad')
          ? Result.failure(const UnknownFailure(message: '损坏的压缩包'))
          : Result.success(3),
    );
    final result = queue.results.first;
    await queue.drain();
    final event = await result;
    expect(event.comicIds, [3]);
    expect(event.errors, ['损坏的压缩包', '授权失效']);
    expect(bridge.completed, ['bad', 'grant', 'good']);
    await queue.dispose();
    await bridge.dispose();
  });

  test('真实系统暂存包导入后才确认删除，持久副本可继续读取', () async {
    final temp = await Directory.systemTemp.createTemp('system_file_import_');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      final stage = await Directory(
        '${temp.path}/incoming-open/request',
      ).create(recursive: true);
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
      );
      final zip = Archive()..addFile(ArchiveFile('1.png', png.length, png));
      final source = await File(
        '${stage.path}/系统打开.cbz',
      ).writeAsBytes(ZipEncoder().encode(zip));
      final local = LibraryLocalDataSource(db);
      final comics = ComicRepositoryImpl(local);
      final chapters = ChapterRepositoryImpl(local);
      final identity = LibraryIndexIdentityStore(db, ComicHashService(db));
      final open = OpenComicFile(
        imports: ArchiveImportServiceImpl(
          fileSystem: const FileSystemServiceImpl(),
          storageDirectory: Directory('${temp.path}/imports'),
        ),
        comics: comics,
        chapters: chapters,
        identity: identity,
      );
      final bridge = _Bridge()
        ..pending.add(PlatformOpenFile(id: 'one', path: source.path));
      bridge.onComplete = (_) async {
        final stored = (await comics.getComics()).dataOrNull!.single;
        expect(await File(stored.sourcePath).exists(), isTrue);
        await stage.delete(recursive: true);
      };
      final queue = SystemFileImportQueue(
        bridge: bridge,
        open: (file) async {
          final path = file.path;
          final result = await open(path, originalPath: file.originalPath);
          return result.isSuccess
              ? Result.success(result.dataOrNull!.id)
              : Result.failure(result.failureOrNull!);
        },
      );
      final result = queue.results.first;
      await queue.drain();
      expect((await result).comicIds.length, 1);
      expect(await stage.exists(), isFalse);
      final stored = (await comics.getComics()).dataOrNull!.single;
      expect(
        await File(stored.sourcePath).readAsBytes(),
        ZipEncoder().encode(zip),
      );
      final chapter = (await chapters.getChapters(
        stored.id,
      )).dataOrNull!.single;
      final expectedRevision =
          'sha256-file:${sha256.convert(await File(stored.sourcePath).readAsBytes())}';
      expect(await identity.savedFingerprint(chapter), expectedRevision);
      expect(
        await identity.watchSourceRevision(chapter.path).first,
        expectedRevision,
      );
      await queue.dispose();
      await bridge.dispose();
    } finally {
      await db.close();
      await temp.delete(recursive: true);
    }
  });

  test('系统打开不解锁私有书，保留原来源识别和摘要去重隐私状态', () async {
    final temp = await Directory.systemTemp.createTemp('private_system_open_');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    try {
      final zip = Archive()..addFile(ArchiveFile('1.png', 3, [1, 2, 3]));
      final external = await File(
        '${temp.path}/external.cbz',
      ).writeAsBytes(ZipEncoder().encode(zip));
      final local = LibraryLocalDataSource(db);
      final comics = ComicRepositoryImpl(local);
      final open = OpenComicFile(
        imports: ArchiveImportServiceImpl(
          fileSystem: const FileSystemServiceImpl(),
          storageDirectory: Directory('${temp.path}/imports'),
        ),
        comics: comics,
        chapters: ChapterRepositoryImpl(local),
      );
      final first = (await open(external.path)).dataOrNull!;
      await (db.update(db.comics)..where((t) => t.id.equals(first.id))).write(
        const ComicsCompanion(isPrivate: Value(true)),
      );
      // A path to the managed private file and an external copy with its digest
      // both keep the existing book hidden and never navigate to a reader.
      expect((await open(first.sourcePath)).isFailure, isTrue);
      expect((await open(external.path)).isFailure, isTrue);
      final staged = await external.copy('${temp.path}/staged.cbz');
      final privateRoot = '${temp.path}/private';
      await (db.update(db.comics)..where((t) => t.id.equals(first.id))).write(
        ComicsCompanion(sourcePath: Value(privateRoot)),
      );
      expect(
        (await open(
          staged.path,
          originalPath: '$privateRoot/book.cbz',
        )).isFailure,
        isTrue,
      );
      expect(
        (await open(
          staged.path,
          originalPath: '${temp.path}/else/../private/book.cbz',
        )).isFailure,
        isTrue,
      );
      // ACTION_VIEW may give a plain document URI while the indexed root used
      // a persisted tree URI; compare their actual document identities.
      await (db.update(db.comics)..where((t) => t.id.equals(first.id))).write(
        const ComicsCompanion(
          sourcePath: Value(
            'content://provider/tree/primary%3AComics/document/primary%3AComics%2Fsecret',
          ),
        ),
      );
      expect(
        (await open(
          staged.path,
          originalPath:
              'content://provider/document/primary%3AComics%2Fsecret%2Fbook.cbz',
        )).isFailure,
        isTrue,
      );
      final stored = (await comics.getComics()).dataOrNull!;
      expect(stored.length, 1);
      expect(stored.single.isPrivate, isTrue);
      expect(await external.exists(), isTrue);
      expect(await staged.exists(), isTrue);
    } finally {
      await db.close();
      await temp.delete(recursive: true);
    }
  });

  test('排队期间释放订阅仍确认当前副本，不处理尚未开始的请求', () async {
    final bridge = _Bridge()
      ..pending.addAll([
        const PlatformOpenFile(id: 'first', path: '/one.cbz'),
        const PlatformOpenFile(id: 'second', path: '/two.cbz'),
      ]);
    final gate = Completer<int>();
    final entered = Completer<void>();
    final paths = <String>[];
    final queue = SystemFileImportQueue(
      bridge: bridge,
      open: (file) async {
        paths.add(file.path);
        entered.complete();
        return Result.success(await gate.future);
      },
    );
    final running = queue.drain();
    await entered.future;
    await queue.dispose();
    gate.complete(1);
    await running;
    expect(paths, ['/one.cbz']);
    expect(bridge.completed, ['first']);
    expect(bridge.pending.single.id, 'second');
    queue
        .start(); // A deferred start after disposal must not leak a subscription.
    await bridge.dispose();
  });
}

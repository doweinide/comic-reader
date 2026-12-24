import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_starter/bootstrap.dart';
import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/database/database_providers.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/data/local/keys/library_storage_keys.dart';
import 'package:flutter_starter/features/library/data/services/managed_library_location.dart';
import 'package:flutter_starter/features/library/presentation/providers/managed_library_provider.dart';
import 'package:flutter_starter/platform/platform_file_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const files = MethodChannel('comic_reader/files');
  const bookmarks = MethodChannel('comic_reader/scoped_bookmark');
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory sandbox;
  late Directory builtIn;
  late Directory source;
  late LocalStorage storage;
  late String id;
  late int comicId;

  const previousName = '测试';
  const mediaPath = 'imports/book.cbz';

  AppDatabase databaseAt(Directory directory) => AppDatabase.forTesting(
    NativeDatabase(File('${directory.path}/$managedLibraryDatabaseName')),
  );

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    sandbox = Directory(
      await Directory.systemTemp
          .createTempSync('library-rename-session-')
          .resolveSymbolicLinks(),
    );
    builtIn = await Directory('${sandbox.path}/内置').create();
    source = await Directory('${sandbox.path}/旧目录').create();
    final media = File('${source.path}/$mediaPath');
    await media.parent.create();
    await media.writeAsString('comic fixture');
    final database = databaseAt(source);
    try {
      id = await initializeManagedLibrary(database, source);
      await database.appSettingDao.set(
        LibraryStorageKeys.managedLibraryDisplayName,
        previousName,
      );
      comicId = await database
          .into(database.comics)
          .insert(
            ComicsCompanion.insert(
              title: '书',
              sortKey: '书',
              sourcePath: media.path,
            ),
          );
    } finally {
      await database.close();
    }
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorage(await SharedPreferences.getInstance());
    await storage.setString(managedLibraryActivePathKey, source.path);
    messenger.setMockMethodCallHandler(bookmarks, (_) async => true);
    messenger.setMockMethodCallHandler(pathProvider, (_) async => sandbox.path);
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(files, null);
    messenger.setMockMethodCallHandler(bookmarks, null);
    messenger.setMockMethodCallHandler(pathProvider, null);
    await sandbox.delete(recursive: true);
  });

  LibrarySessions createSessions() {
    final sessions = LibrarySessions(
      storage,
      builtIn,
      MethodChannelPlatformFileBridge(),
    );
    addTearDown(() async {
      final database = sessions.current?.read(appDatabaseProvider);
      sessions.dispose();
      // Drift's close future is shared with the provider's disposal callback.
      await database?.close();
    });
    return sessions;
  }

  test('授权父目录后同步改名、重开书库并迁移漫画路径', () async {
    final calls = <MethodCall>[];
    var authorized = false;
    messenger.setMockMethodCallHandler(files, (call) async {
      calls.add(call);
      final args = call.arguments as Map;
      if (call.method == 'pickDirectory') {
        expect(args['initialDirectory'], sandbox.path);
        authorized = true;
        return sandbox.path;
      }
      expect(call.method, 'renameManagedDirectory');
      if (!authorized) throw PlatformException(code: 'RENAME', details: 1);
      await Directory(
        args['source'] as String,
      ).rename(args['destination'] as String);
      return null;
    });
    final sessions = createSessions();
    await sessions.start();
    final before = sessions.current!;
    expect(await before.read(managedLibraryNameProvider.future), previousName);
    await before.read(renameManagedLibraryProvider)(previousName);

    final renamedPath = '${sandbox.path}/$previousName';
    expect(calls.map((call) => call.method).toList(), [
      'renameManagedDirectory',
      'pickDirectory',
      'renameManagedDirectory',
    ]);
    expect(await source.exists(), isFalse);
    expect(
      await File('$renamedPath/$mediaPath').readAsString(),
      'comic fixture',
    );
    expect(storage.getString(managedLibraryActivePathKey), renamedPath);
    expect(storage.getString(managedLibraryPendingRenameKey), isNull);
    final after = sessions.current!;
    expect(identical(before, after), isFalse);
    expect(after.read(managedLibraryIdProvider), id);
    expect(after.read(managedLibraryPathProvider), renamedPath);
    expect(await after.read(managedLibraryNameProvider.future), previousName);
    final book = await after
        .read(appDatabaseProvider)
        .comicDao
        .getById(comicId);
    expect(book?.sourcePath, '$renamedPath/$mediaPath');
  }, skip: !Platform.isMacOS);

  test('新位置授权保存失败会恢复原目录并重新打开原书库', () async {
    final renamedPath = '${sandbox.path}/新名字';
    final moves = <String>[];
    messenger.setMockMethodCallHandler(bookmarks, (call) async {
      final args = call.arguments as Map;
      return call.method != 'saveBookmark' || args['path'] != renamedPath;
    });
    messenger.setMockMethodCallHandler(files, (call) async {
      final args = call.arguments as Map;
      final destination = args['destination'] as String;
      moves.add(destination);
      await Directory(args['source'] as String).rename(destination);
      return null;
    });
    final sessions = createSessions();
    await sessions.start();
    await expectLater(
      sessions.current!.read(renameManagedLibraryProvider)('新名字'),
      throwsStateError,
    );
    expect(moves, [renamedPath, source.path]);
    expect(await File('${source.path}/$mediaPath').exists(), isTrue);
    expect(await Directory(renamedPath).exists(), isFalse);
    expect(storage.getString(managedLibraryActivePathKey), source.path);
    expect(storage.getString(managedLibraryPendingRenameKey), isNull);
    expect(sessions.current!.read(managedLibraryIdProvider), id);
    expect(
      await sessions.current!.read(managedLibraryNameProvider.future),
      previousName,
    );
  }, skip: !Platform.isMacOS);

  test('旧 macOS 包缺少改名接口时仍能请求父目录授权', () async {
    final parent = await Directory('${sandbox.path}/书库目录').create();
    source = await source.rename('${parent.path}/旧目录');
    await storage.setString(managedLibraryActivePathKey, source.path);
    final calls = <String>[];
    Future<void> setParentMode(String mode) async {
      final result = await Process.run('/bin/chmod', [mode, parent.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    messenger.setMockMethodCallHandler(files, (call) async {
      calls.add(call.method);
      if (call.method == 'pickDirectory') {
        expect((call.arguments as Map)['initialDirectory'], parent.path);
        await setParentMode('700');
        return parent.path;
      }
      expect(call.method, 'renameManagedDirectory');
      throw MissingPluginException();
    });

    final sessions = createSessions();
    await sessions.start();
    final original = sessions.current!;
    await setParentMode('500');
    try {
      await original.read(renameManagedLibraryProvider)(previousName);
    } finally {
      await setParentMode('700');
    }

    final path = '${parent.path}/$previousName';
    expect(calls, [
      'renameManagedDirectory',
      'pickDirectory',
      'renameManagedDirectory',
    ]);
    expect(await source.exists(), isFalse);
    expect(await File('$path/$mediaPath').readAsString(), 'comic fixture');
    expect(storage.getString(managedLibraryActivePathKey), path);
    expect(storage.getString(managedLibraryPendingRenameKey), isNull);
    expect(sessions.current!.read(managedLibraryIdProvider), id);
    final book = await sessions.current!
        .read(appDatabaseProvider)
        .comicDao
        .getById(comicId);
    expect(book?.sourcePath, '$path/$mediaPath');
  }, skip: !Platform.isMacOS);

  test('同名文件夹在改名之前被拒绝，两个目录都保留', () async {
    final occupied = await Directory('${sandbox.path}/已有书库').create();
    final originalFile = File('${occupied.path}/keep.txt');
    await originalFile.writeAsString('existing fixture');
    final sessions = createSessions();
    await sessions.start();
    final before = sessions.current!;

    await expectLater(
      before.read(renameManagedLibraryProvider)('已有书库'),
      throwsFormatException,
    );
    expect(sessions.current, same(before));
    expect(await File('${source.path}/$mediaPath').exists(), isTrue);
    expect(await originalFile.readAsString(), 'existing fixture');
    expect(storage.getString(managedLibraryActivePathKey), source.path);
    expect(storage.getString(managedLibraryPendingRenameKey), isNull);
  }, skip: !Platform.isMacOS);

  test('中断后从磁盘新位置重开同一个书库', () async {
    final rename = ManagedLibraryRename(
      sourcePath: source.path,
      name: '恢复后的书库',
      libraryId: id,
      previousName: previousName,
    );
    await storage.setString(managedLibraryPendingRenameKey, rename.toJson());
    await source.rename(rename.destinationPath);
    // A different library has since taken the old path.
    await source.create();
    final unrelated = databaseAt(source);
    final unrelatedId = await initializeManagedLibrary(unrelated, source);
    await unrelated.close();
    final sessions = createSessions();
    await sessions.start();

    expect(sessions.current!.read(managedLibraryIdProvider), id);
    expect(
      sessions.current!.read(managedLibraryPathProvider),
      rename.destinationPath,
    );
    expect(
      storage.getString(managedLibraryActivePathKey),
      rename.destinationPath,
    );
    expect(storage.getString(managedLibraryPendingRenameKey), isNull);
    final unaffected = databaseAt(source);
    try {
      expect(await initializeManagedLibrary(unaffected, source), unrelatedId);
    } finally {
      await unaffected.close();
    }
  }, skip: !Platform.isMacOS);
}

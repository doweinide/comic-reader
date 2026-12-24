import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/files/domain/contracts/file_system_service.dart';
import 'package:flutter_starter/features/files/domain/entities/file_entry.dart';
import 'package:flutter_starter/features/files/presentation/pages/file_browser_dialog.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';

import '../../helpers/forui_test_app.dart';

const _root = 'content://docs/tree/primary%3AComics';
const _folder =
    'content://docs/tree/primary%3AComics/document/primary%3AComics%2FSeries';
const _archive =
    'content://docs/tree/primary%3AComics/document/primary%3AComics%2FSeries%2Fsample.cbz';
const _private =
    'content://docs/tree/primary%3AComics/document/primary%3AComics%2FSecret%2FPrivate';

class _BrowserFs implements FileSystemService {
  final calls = <String>[];
  bool fail = false;
  int reads = 0;
  Completer<List<FileEntry>>? delayedFolder;
  @override
  Future<List<FileEntry>> listDirectory(
    String path, {
    bool includeMetadata = true,
  }) async {
    calls.add(path);
    if (fail) throw StateError('授权暂不可用');
    if (path == _folder) {
      return delayedFolder?.future ??
          [
            const FileEntry(
              name: 'sample.cbz',
              path: _archive,
              type: FileEntryType.archive,
              size: 1024,
            ),
          ];
    }
    return const [
      FileEntry(
        name: '第10话',
        path: '$_folder-10',
        type: FileEntryType.directory,
      ),
      FileEntry(name: 'Series', path: _folder, type: FileEntryType.directory),
      FileEntry(name: '第2话', path: '$_folder-2', type: FileEntryType.directory),
      FileEntry(
        name: 'Secret',
        path:
            'content://docs/tree/primary%3AComics/document/primary%3AComics%2FSecret',
        type: FileEntryType.directory,
      ),
      FileEntry(
        name: '.hidden.cbz',
        path: 'hidden',
        type: FileEntryType.archive,
      ),
      FileEntry(name: 'readme.txt', path: 'readme', type: FileEntryType.file),
    ];
  }

  @override
  Future<Uint8List> readFile(String path) async {
    reads++;
    throw StateError('浏览不应读取内容');
  }

  @override
  Future<String> cacheFile(String path) async => throw StateError('浏览不应缓存内容');
  @override
  Future<bool> exists(String path) async => true;
  @override
  Future<bool> isDirectory(String path) async => true;
  @override
  Future<String?> pickDirectory() async => null;
  @override
  Future<FileEntry?> stat(String path) async => null;
  @override
  bool get supportsWatching => false;
  @override
  Stream<FileChange> watch(String path) => const Stream.empty();
}

void main() {
  late _BrowserFs fs;
  String? selected;
  var closed = false;
  setUp(() {
    fs = _BrowserFs();
    selected = null;
    closed = false;
  });

  Future<void> showBrowser(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fileSystemServiceProvider.overrideWithValue(fs)],
        child: MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => UiButton(
                child: const Text('浏览'),
                onPressed: () async {
                  selected = await showUiDialog<String>(
                    context: context,
                    builder: (_) => const FileBrowserDialog(
                      rootPath: _root,
                      title: '漫画',
                      hiddenPaths: {_private},
                    ),
                  );
                  closed = true;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('浏览'));
    await tester.pumpAndSettle();
  }

  testWidgets('SAF逐层浏览使用原始entry URI，按自然顺序排列并隐藏隐私子树', (tester) async {
    await showBrowser(tester);
    expect(find.text('Secret'), findsNothing);
    expect(find.text('.hidden.cbz'), findsNothing);
    expect(
      tester.getTopLeft(find.text('第2话')).dy,
      lessThan(tester.getTopLeft(find.text('第10话')).dy),
    );
    expect(
      tester
          .widget<UiIconButton>(find.byKey(const ValueKey('file-browser-back')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Series'));
    await tester.pumpAndSettle();
    expect(fs.calls.last, _folder);
    await tester.tap(find.text('sample.cbz'));
    await tester.pumpAndSettle();
    expect(selected, _archive);
    expect(closed, isTrue);
    expect(fs.reads, 0);
  });

  testWidgets('返回授权根目录后关闭，不产生选择或读文件副作用', (tester) async {
    await showBrowser(tester);
    await tester.tap(find.text('Series'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('file-browser-back')));
    await tester.pumpAndSettle();
    expect(fs.calls.last, _root);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(selected, isNull);
    expect(fs.reads, 0);
  });

  testWidgets('失权后可重试；未完成的旧目录响应不能覆盖返回后的目录', (tester) async {
    fs.fail = true;
    await showBrowser(tester);
    expect(find.text('目录不可用，请重试或重新授权'), findsOneWidget);
    fs.fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    fs.delayedFolder = Completer<List<FileEntry>>();
    await tester.tap(find.text('Series'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('file-browser-back')));
    await tester.pumpAndSettle();
    fs.delayedFolder!.complete(const [
      FileEntry(name: 'late.cbz', path: 'late', type: FileEntryType.archive),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Series'), findsOneWidget);
    expect(find.text('late.cbz'), findsNothing);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
  });
}

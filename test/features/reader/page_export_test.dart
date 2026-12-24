import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/files/data/services/file_system_service_impl.dart';
import 'package:flutter_starter/features/library/domain/entities/chapter.dart';
import 'package:flutter_starter/features/library/domain/entities/comic.dart';
import 'package:flutter_starter/features/library/domain/entities/reading_progress.dart';
import 'package:flutter_starter/features/reader/presentation/bars/reader_top_bar.dart';
import 'package:flutter_starter/features/reader/data/services/page_exporter_impl.dart';
import 'package:flutter_starter/features/reader/data/services/reader_engine_impl.dart';
import 'package:flutter_starter/features/reader/domain/contracts/comic_source.dart';
import 'package:flutter_starter/features/reader/domain/contracts/page_exporter.dart';
import 'package:flutter_starter/features/reader/presentation/providers/page_export_providers.dart';
import 'package:flutter_starter/features/reader/presentation/providers/reader_controller.dart';
import 'package:flutter_starter/features/reader/presentation/widgets/reader_page_actions.dart';
import 'package:flutter_starter/platform/platform_file_bridge.dart';

import '../../helpers/forui_test_app.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAACCAYAAAB/qH1jAAAAFklEQVR4nGO4I6fxH4RF3J6BMQO6AAAgKRGBsmw4EQAAAABJRU5ErkJggg==',
);

class _ActionController extends ReaderController {
  @override
  ReaderSession build() => ReaderSession(
    comic: const Comic(id: 1, title: '第一本', sortKey: '1', sourcePath: '/first'),
    chapters: const [
      Chapter(id: 1, comicId: 1, title: '章节', path: '/first', sortKey: '0'),
    ],
    chapterIndex: 0,
    pages: const [
      PageEntry(index: 0, name: '1.png'),
      PageEntry(index: 1, name: '2.png'),
    ],
    spreads: const [
      [0, 1],
    ],
    spreadIndexByPage: const [0, 0],
    pageIndex: 0,
  );
  void changeBook() => state = state.copyWith(
    comic: const Comic(
      id: 2,
      title: '第二本',
      sortKey: '2',
      sourcePath: '/second',
    ),
    chapters: const [
      Chapter(id: 2, comicId: 2, title: '新章节', path: '/second', sortKey: '0'),
    ],
    pageIndex: 0,
  );
  void showReturn() => state = state.copyWith(
    navigationOrigin: const ReadingProgress(comicId: 1, chapterId: 1),
  );
}

class _Exports implements PageExporter {
  final saves = <PageExportRequest>[];
  final shares = <PageExportRequest>[];
  Completer<SharedPageFile>? pending;
  bool fail = false;
  @override
  Future<bool> save(PageExportRequest request) async {
    saves.add(request);
    if (fail) throw const FileSystemException('拒绝写入');
    return true;
  }

  @override
  Future<SharedPageFile> prepareShare(PageExportRequest request) async {
    shares.add(request);
    return pending?.future ??
        Future.value(const SharedPageFile('/staged/first-p2.png', 'image/png'));
  }
}

class _ShareBridge implements PlatformFileBridge {
  final shared = <(String, String)>[];
  bool supported = true;
  @override
  Future<bool> openSourceFolder(String path) async => false;
  @override
  Future<bool> shareFile(String path, {required String mimeType}) async {
    shared.add((path, mimeType));
    return supported;
  }

  @override
  Stream<void> get filesChanged => const Stream.empty();
  @override
  Future<void> complete(String id) async {}
  @override
  Future<void> dispose() async {}
  @override
  Future<List<PlatformOpenFile>> takePendingFiles() async => [];
}

void main() {
  late Directory temp;
  late Directory shares;
  late String chapterPath;
  late PageExporterImpl exporter;
  late List<(String, String, Uint8List)> saved;
  late bool cancel;
  late DateTime now;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('reader_page_export_');
    shares = Directory('${temp.path}/shares');
    final chapter = await Directory('${temp.path}/chapter').create();
    chapterPath = chapter.path;
    await File('$chapterPath/1.png').writeAsBytes(_png);
    await File('$chapterPath/2.jpg').writeAsBytes(_png);
    saved = [];
    cancel = false;
    now = DateTime.now();
    exporter = PageExporterImpl(
      engine: ReaderEngineImpl(const FileSystemServiceImpl()),
      shareDirectory: shares,
      clock: () => now,
      saveDialog: ({required name, required extension, required bytes}) async {
        saved.add((name, extension, bytes));
        return cancel ? null : '${temp.path}/$name';
      },
    );
  });
  tearDown(() async => temp.delete(recursive: true));

  PageExportRequest request({
    String? path,
    int page = 1,
    String title = '漫画',
  }) => PageExportRequest(
    chapterPath: path ?? chapterPath,
    pageIndex: page,
    title: title,
  );

  test('导出物理页原始字节，扩展名由内容决定，安全命名不改变源图', () async {
    expect(await exporter.save(request(title: '../书名/章节:一')), isTrue);
    expect(saved.single.$1, '_书名_章节_一-p0002.png');
    expect(saved.single.$2, 'png');
    expect(saved.single.$3, orderedEquals(_png));
    expect(await File('$chapterPath/2.jpg').readAsBytes(), orderedEquals(_png));
    expect(await shares.exists(), isFalse);
  });

  test('ZIP页面按阅读顺序读取，只导出目标图', () async {
    final archive = Archive()
      ..addFile(ArchiveFile('nested/2.jpg', _png.length, _png))
      ..addFile(ArchiveFile('1.png', _png.length, _png));
    final file = await File(
      '${temp.path}/book.cbz',
    ).writeAsBytes(ZipEncoder().encode(archive));
    expect(await exporter.save(request(path: file.path)), isTrue);
    expect(saved.single.$3, orderedEquals(_png));
    expect(saved.single.$1, '漫画-p0002.png');
  });

  test('取消选择保存位置返回false，不产生分享暂存', () async {
    cancel = true;
    expect(await exporter.save(request()), isFalse);
    expect(await shares.exists(), isFalse);
  });

  test('损坏图片/越界位置明确失败，不调用保存器或写入暂存', () async {
    await File('$chapterPath/1.png').writeAsBytes([1, 2, 3]);
    await expectLater(exporter.save(request(page: 0)), throwsFormatException);
    await expectLater(
      exporter.prepareShare(request(page: 99)),
      throwsFormatException,
    );
    expect(saved, isEmpty);
    expect(await shares.exists(), isFalse);
  });

  test('分享暂存彼此独立，只清过期自有目录，不碰其他文件', () async {
    await shares.create();
    final expired = await Directory('${shares.path}/page-old').create();
    await File('${expired.path}/old.png').writeAsBytes(_png);
    final other = await File('${shares.path}/keep.txt').writeAsString('保留');
    now = now.add(const Duration(days: 2));
    final a = await exporter.prepareShare(request());
    now = DateTime.now();
    final b = await exporter.prepareShare(request());
    expect(a.path, isNot(b.path));
    expect(a.mimeType, 'image/png');
    expect(await File(a.path).readAsBytes(), orderedEquals(_png));
    expect(await File(b.path).exists(), isTrue);
    expect(await expired.exists(), isFalse);
    expect(await other.readAsString(), '保留');
  });

  Future<(ProviderContainer, _ActionController, _Exports, _ShareBridge)>
  showActions(WidgetTester tester) async {
    final exports = _Exports();
    final bridge = _ShareBridge();
    final controller = _ActionController();
    final container = ProviderContainer(
      overrides: [
        readerControllerProvider.overrideWith(() => controller),
        pageExporterProvider.overrideWithValue(exports),
        platformFileBridgeProvider.overrideWithValue(bridge),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: const Scaffold(body: Center(child: ReaderPageActions())),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('reader-page-actions')));
    await tester.pumpAndSettle();
    return (container, controller, exports, bridge);
  }

  testWidgets('双页分别按物理页导出，不使用分组下标', (tester) async {
    final (_, _, exports, _) = await showActions(tester);
    expect(find.text('第 1 页原图'), findsOneWidget);
    await tester.tap(find.text('第 2 页原图'));
    await tester.pumpAndSettle();
    expect(find.text('导出第 1 页原图'), findsNothing);
    await tester.tap(find.text('导出第 2 页原图'));
    await tester.pumpAndSettle();
    expect(exports.saves.single.pageIndex, 1);
    expect(exports.saves.single.chapterPath, '/first');
  });

  testWidgets('分享异步期间换书仍使用原目标，未支持平台给导出反馈', (tester) async {
    final (_, controller, exports, bridge) = await showActions(tester);
    exports.pending = Completer<SharedPageFile>();
    bridge.supported = false;
    await tester.tap(find.text('第 2 页原图'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享第 2 页原图'));
    await tester.pump();
    controller.changeBook();
    exports.pending!.complete(
      const SharedPageFile('/staged/first-p2.png', 'image/png'),
    );
    await tester.pumpAndSettle();
    expect(exports.shares.single.chapterPath, '/first');
    expect(exports.shares.single.pageIndex, 1);
    expect(bridge.shared.single, ('/staged/first-p2.png', 'image/png'));
    expect(find.text('当前平台未打开分享面板，可选择“导出原图”保存'), findsOneWidget);
  });

  testWidgets('320px顶栏同时容纳返回、总览、导出与书签入口', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _ActionController();
    final container = ProviderContainer(
      overrides: [readerControllerProvider.overrideWith(() => controller)],
    );
    addTearDown(container.dispose);
    container.listen(readerControllerProvider, (_, _) {});
    controller.showReturn();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          builder: withForuiTheme,
          home: Scaffold(body: ReaderTopBar()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReaderPageActions), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

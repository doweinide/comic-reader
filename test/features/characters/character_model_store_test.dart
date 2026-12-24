import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_starter/features/characters/data/character_model_store.dart';
import 'package:flutter_starter/features/characters/domain/character_inference.dart';

void main() {
  late Directory directory;
  late _Adapter adapter;
  late Dio dio;
  late CharacterModelStore store;
  final bytes = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
  late CharacterModelFile model;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('character-model-test-');
    model = CharacterModelFile(
      'test.onnx',
      'https://models.invalid/test.onnx',
      bytes.length,
      sha256.convert(bytes).toString(),
    );
    adapter = _Adapter(() => Stream.value(bytes));
    dio = Dio()..httpClientAdapter = adapter;
    store = CharacterModelStore(directory, dio: dio);
  });
  tearDown(() async {
    dio.close(force: true);
    await directory.delete(recursive: true);
  });

  Future<List<String>> prepare({
    CharacterCancellation? cancellation,
    void Function(int received, int total)? onDownload,
  }) => store.prepare(
    cancellation: cancellation ?? CharacterCancellation(),
    onDownload: onDownload ?? (_, _) {},
    manifest: [model],
  );

  test('仅校验正确的完整下载发布为模型，进度与文件大小一致', () async {
    final progress = <(int, int)>[];
    final paths = await prepare(
      onDownload: (received, total) {
        progress.add((received, total));
      },
    );
    expect(paths, [File('${directory.path}/test.onnx').path]);
    expect(await File(paths.single).readAsBytes(), orderedEquals(bytes));
    expect(await File('${paths.single}.part').exists(), isFalse);
    expect(progress.last, (bytes.length, bytes.length));
    expect(adapter.calls, 1);
  });

  test('有效本地缓存重新校验后直接使用，不发起网络请求', () async {
    await File('${directory.path}/test.onnx').writeAsBytes(bytes);
    await prepare();
    expect(adapter.calls, 0);
  });

  test('同大小损坏缓存不能直接载入，下载校验成功后替换', () async {
    await File(
      '${directory.path}/test.onnx',
    ).writeAsBytes(List.filled(bytes.length, 0));
    await prepare();
    expect(adapter.calls, 1);
    expect(
      await File('${directory.path}/test.onnx').readAsBytes(),
      orderedEquals(bytes),
    );
  });

  test('同大小错误内容拒绝发布并清理临时文件', () async {
    adapter.response = () => Stream.value(Uint8List(bytes.length));
    await expectLater(prepare(), throwsFormatException);
    expect(await directory.list().toList(), isEmpty);
  });

  test('短下载和超额下载均不能成为可用模型', () async {
    adapter.response = () => Stream.value(Uint8List.fromList([1]));
    await expectLater(prepare(), throwsFormatException);
    expect(await directory.list().toList(), isEmpty);
    adapter.response = () => Stream.value(Uint8List(bytes.length + 1));
    await expectLater(prepare(), throwsFormatException);
    expect(await directory.list().toList(), isEmpty);
  });

  test('下载途中取消会清理部分文件且不发布最终模型', () async {
    adapter.response = () async* {
      yield Uint8List.fromList([1, 2]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      yield Uint8List.fromList([3, 4, 5, 6]);
    };
    final cancellation = CharacterCancellation();
    await expectLater(
      prepare(
        cancellation: cancellation,
        onDownload: (received, _) {
          if (received > 0) cancellation.cancel();
        },
      ),
      throwsA(anything),
    );
    expect(await directory.list().toList(), isEmpty);
  });

  test('开始前已取消不会发起网络请求或留下临时文件', () async {
    final cancellation = CharacterCancellation()..cancel();
    await expectLater(
      prepare(cancellation: cancellation),
      throwsA(isA<CharacterAnalysisCancelled>()),
    );
    expect(adapter.calls, 0);
    expect(await directory.list().toList(), isEmpty);
  });

  test('网络流中断保留错误并清理所有未校验文件', () async {
    adapter.response = () async* {
      yield Uint8List.fromList([1, 2]);
      throw const SocketException('connection interrupted');
    };
    await expectLater(prepare(), throwsA(anything));
    expect(await directory.list().toList(), isEmpty);
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.response);
  Stream<Uint8List> Function() response;
  int calls = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    return ResponseBody(response(), 200);
  }

  @override
  void close({bool force = false}) {}
}

import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../domain/character_inference.dart';

class CharacterModelFile {
  const CharacterModelFile(this.name, this.url, this.size, this.sha256Hash);
  final String name;
  final String url;
  final int size;
  final String sha256Hash;
}

/// Pinned weights are downloaded only after an explicit analysis action.
/// Partial/unverified weights are never exposed to the native runtime.
class CharacterModelStore {
  CharacterModelStore(this.directory, {Dio? dio}) : _dio = dio ?? Dio();

  final Directory directory;
  final Dio _dio;
  static const modelVersion = 'anime-face-v1.4n_ccip-24_1';
  static const files = [
    CharacterModelFile(
      'face.onnx',
      'https://huggingface.co/deepghs/anime_face_detection/resolve/'
          '5cd298c0307a890c4762d50dcbfd7e62702c7476/face_detect_v1.4_n/model.onnx',
      12102558,
      'fd860b650a4377046842c3cd80d01b0b408bdfbdb4acee5759630f82c6ef04a9',
    ),
    CharacterModelFile(
      'features.onnx',
      'https://huggingface.co/deepghs/ccip_onnx/resolve/'
          '9a06254a84f4f1aedd4224d541e81073dcdf01f6/'
          'ccip-caformer-24-randaug-pruned/model_feat.onnx',
      150248245,
      '4ea118d16496274f4f6e08d3afc768cc592389e8f7f32f8732ce2215c228ac5f',
    ),
    CharacterModelFile(
      'metric.onnx',
      'https://huggingface.co/deepghs/ccip_onnx/resolve/'
          '9a06254a84f4f1aedd4224d541e81073dcdf01f6/'
          'ccip-caformer-24-randaug-pruned/model_metrics.onnx',
      1649,
      '7e4646fdfbe369ad485b227ec47ac4092c98b8deef3af44e19fdbd8ba7bc25c1',
    ),
  ];

  static int get totalBytes => files.fold(0, (sum, file) => sum + file.size);

  Future<List<String>> prepare({
    required CharacterCancellation cancellation,
    required void Function(int received, int total) onDownload,
    List<CharacterModelFile> manifest = files,
  }) async {
    await directory.create(recursive: true);
    final total = manifest.fold(0, (sum, file) => sum + file.size);
    var ready = 0;
    final paths = <String>[];
    for (final entry in manifest) {
      cancellation.check();
      final target = File('${directory.path}/${entry.name}');
      if (!await _verified(target, entry)) {
        cancellation.check();
        await _download(entry, target, cancellation, (received) {
          onDownload(ready + received, total);
        });
      }
      cancellation.check();
      ready += entry.size;
      onDownload(ready, total);
      paths.add(target.path);
    }
    return paths;
  }

  Future<bool> _verified(File file, CharacterModelFile entry) async {
    if (!await file.exists() || await file.length() != entry.size) return false;
    final path = file.path;
    final digest = await Isolate.run(
      () async => (await sha256.bind(File(path).openRead()).first).toString(),
    );
    return digest == entry.sha256Hash;
  }

  Future<void> _download(
    CharacterModelFile entry,
    File target,
    CharacterCancellation cancellation,
    void Function(int received) onProgress,
  ) async {
    final part = File('${target.path}.part');
    final token = CancelToken();
    unawaitedCancellation(cancellation, token);
    IOSink? sink;
    try {
      final response = await _dio.get<ResponseBody>(
        entry.url,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 45),
          sendTimeout: const Duration(seconds: 30),
        ),
      );
      cancellation.check();
      if (response.statusCode != 200 || response.data == null) {
        throw const FormatException('模型下载失败，请检查网络后重试');
      }
      var received = 0;
      var buffered = 0;
      sink = part.openWrite();
      // Handle sink failures immediately, including disk full.
      final done = sink.done;
      Object? writeError;
      done.then<void>(
        (_) {},
        onError: (Object e) {
          writeError = e;
        },
      );
      await for (final chunk in response.data!.stream) {
        cancellation.check();
        if (writeError != null) throw writeError!;
        received += chunk.length;
        if (received > entry.size) {
          throw const FormatException('模型大小异常，请重试');
        }
        sink.add(chunk);
        buffered += chunk.length;
        if (buffered >= 512 * 1024) {
          await sink.flush();
          buffered = 0;
        }
        onProgress(received);
      }
      await sink.flush();
      await sink.close();
      sink = null;
      cancellation.check();
      if (!await _verified(part, entry)) {
        throw const FormatException('模型校验失败，请重新下载');
      }
      cancellation.check();
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
    } finally {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {
          /* preserve original error */
        }
      }
      if (await part.exists()) await part.delete();
    }
  }

  void unawaitedCancellation(
    CharacterCancellation cancellation,
    CancelToken token,
  ) {
    cancellation.whenCancelled.then((_) => token.cancel('用户取消角色分析'));
  }
}

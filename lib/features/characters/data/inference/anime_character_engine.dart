import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime_plus/onnxruntime_plus.dart';

import '../../domain/character_inference.dart';
import 'anime_image_processing.dart';

export 'anime_image_processing.dart' show ccipMatchThreshold, ccipFeatureSize;

/// Analysis-derived head crop, before any reader crop, zoom or rotation.
class AnimeFace {
  const AnimeFace({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.confidence,
    required this.embedding,
    required this.thumbnail,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final double confidence;
  final Float32List embedding;
  final Uint8List thumbnail;
}

/// Owns a persistent worker. Decode, preprocessing and ONNX calls all execute
/// away from Flutter's UI isolate. Call [close] after a scan or cancellation.
class AnimeCharacterEngine {
  AnimeCharacterEngine._(this._responses, this._errors, this._exit);

  final ReceivePort _responses;
  final ReceivePort _errors;
  final ReceivePort _exit;
  final Map<int, Completer<Object?>> _pending = {};
  // Keep at most 12 MiB of representative vectors on each side of the port.
  // Batches outside this window are still scored against the same metric.
  static const _metricBatchSize = 32;
  static const _cachedMetricBatches = 128;
  final Map<int, List<Float32List>> _referenceBatches = {};
  final Completer<SendPort> _ready = Completer();
  final Completer<void> _exited = Completer();
  late final SendPort _commands;
  var _nextId = 0;
  var _closed = false;
  var _workerExited = false;
  Future<void>? _closing;

  static Future<AnimeCharacterEngine> open({
    required String detectorPath,
    required String embeddingPath,
    required String metricPath,
  }) async {
    final engine = AnimeCharacterEngine._(
      ReceivePort(),
      ReceivePort(),
      ReceivePort(),
    );
    engine._responses.listen(engine._receive);
    engine._errors.listen((_) {
      engine._fail(StateError('角色识别进程异常，请重试'));
    });
    engine._exit.listen((_) {
      engine._workerExited = true;
      if (!engine._exited.isCompleted) engine._exited.complete();
      engine._fail(StateError('角色识别进程已结束'));
    });
    try {
      await Isolate.spawn(
        _analysisWorker,
        (engine._responses.sendPort, detectorPath, embeddingPath, metricPath),
        onError: engine._errors.sendPort,
        onExit: engine._exit.sendPort,
        errorsAreFatal: true,
        debugName: 'anime-character-analysis',
      );
      engine._commands = await engine._ready.future;
      return engine;
    } catch (_) {
      engine._closed = true;
      engine._responses.close();
      engine._errors.close();
      engine._exit.close();
      rethrow;
    }
  }

  Future<List<AnimeFace>> detect(Uint8List bytes) async {
    final result = await _request(
      'detect',
      TransferableTypedData.fromList([bytes]),
    );
    return (result as List).cast<AnimeFace>();
  }

  Future<List<double>> distances(
    Float32List query,
    List<Float32List> references, {
    bool reuseImmutableReferences = false,
    CharacterCancellation? cancellation,
  }) async => (await distanceRows(
    [query],
    references,
    reuseImmutableReferences: reuseImmutableReferences,
    cancellation: cancellation,
  )).single;

  /// CCIP computes a square matrix. Share each reference block across the
  /// queries instead of evaluating the same reference pairs for every face.
  Future<List<List<double>>> distanceRows(
    List<Float32List> queries,
    List<Float32List> references, {
    bool reuseImmutableReferences = false,
    CharacterCancellation? cancellation,
  }) async {
    cancellation?.check();
    if (queries.isEmpty) return const [];
    if (queries.length > characterQueryBatchSize) {
      throw ArgumentError.value(queries.length, 'queries');
    }
    for (final query in queries) {
      _validateFeature(query);
    }
    final rows = List.generate(
      queries.length,
      (_) => Float32List(references.length),
    );
    for (var start = 0; start < references.length; start += _metricBatchSize) {
      final end = math.min(start + _metricBatchSize, references.length);
      final slot = start ~/ _metricBatchSize;
      final cacheable = reuseImmutableReferences && slot < _cachedMetricBatches;
      final previous = cacheable ? _referenceBatches[slot] : null;
      List<Float32List>? changed;
      if (previous == null ||
          !_sameReferences(previous, references, start, end)) {
        changed = references.sublist(start, end);
        for (final feature in changed) {
          _validateFeature(feature);
        }
        if (cacheable) _referenceBatches[slot] = changed;
      }
      final batch =
          await _request('distances', (queries, cacheable ? slot : -1, changed))
              as List<Float32List>;
      cancellation?.check();
      for (var i = 0; i < rows.length; i++) {
        rows[i].setRange(start, end, batch[i]);
      }
    }
    return rows;
  }

  static bool _sameReferences(
    List<Float32List> previous,
    List<Float32List> current,
    int start,
    int end,
  ) {
    if (previous.length != end - start) return false;
    for (var i = 0; i < previous.length; i++) {
      if (!identical(previous[i], current[start + i])) return false;
    }
    return true;
  }

  Future<Object?> _request(String command, Object? argument) {
    if (_closed || _workerExited) {
      return Future.error(StateError('角色识别已停止'));
    }
    final id = _nextId++;
    final response = Completer<Object?>();
    _pending[id] = response;
    _commands.send((id, command, argument));
    return response.future;
  }

  void _receive(dynamic message) {
    if (message is SendPort) {
      if (!_ready.isCompleted) _ready.complete(message);
      return;
    }
    if (message case (int id, bool success, Object? value)) {
      if (id == -1) {
        _fail(StateError('角色模型加载失败：$value'));
        return;
      }
      final completer = _pending.remove(id);
      if (success) {
        completer?.complete(value);
      } else {
        completer?.completeError(
          value is CharacterPageException ? value : StateError('角色分析失败：$value'),
        );
      }
    }
  }

  void _fail(Object error) {
    if (!_ready.isCompleted) _ready.completeError(error);
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
  }

  /// Graceful shutdown lets native sessions finish and release their tensors.
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    if (_closed) return;
    final finished = _workerExited
        ? Future<Object?>.value()
        : _request('close', null);
    _closed = true;
    _referenceBatches.clear();
    try {
      await finished;
      await _exited.future;
    } finally {
      _responses.close();
      _errors.close();
      _exit.close();
    }
  }
}

void _validateFeature(Float32List values) {
  if (values.length != ccipFeatureSize || values.any((v) => !v.isFinite)) {
    throw const FormatException('角色特征不完整，请重新分析');
  }
}

void _analysisWorker((SendPort, String, String, String) args) async {
  final (responses, detectorPath, embeddingPath, metricPath) = args;
  final commands = ReceivePort();
  final referenceBatches = <int, List<Float32List>>{};
  _NativeAnimeModels? models;
  try {
    models = _NativeAnimeModels.open(detectorPath, embeddingPath, metricPath);
    responses.send(commands.sendPort);
    await for (final message in commands) {
      final (id, command, argument) = message as (int, String, Object?);
      if (command == 'close') {
        models?.close();
        models = null;
        responses.send((id, true, null));
        break;
      }
      try {
        final Object? result;
        if (command == 'detect') {
          result = models!.detect(
            (argument as TransferableTypedData).materialize().asUint8List(),
          );
        } else if (command == 'distances') {
          final (queries, slot, changed) =
              argument as (List<Float32List>, int, List<Float32List>?);
          if (slot >= 0 && changed != null) referenceBatches[slot] = changed;
          result = models!.distanceRows(
            queries,
            changed ?? referenceBatches[slot]!,
          );
        } else {
          throw const FormatException('未知的角色分析指令');
        }
        responses.send((id, true, result));
      } catch (error) {
        responses.send((
          id,
          false,
          error is CharacterPageException ? error : error.toString(),
        ));
      }
    }
  } catch (error) {
    responses.send((-1, false, error.toString()));
  } finally {
    models?.close();
    commands.close();
  }
}

// ORT's GetTensorMutableData(OrtValue*, void**) returns an opaque OrtStatus*.
typedef _GetTensorData =
    Pointer<Void> Function(Pointer<Void>, Pointer<Pointer<Void>>);

// onnxruntime_plus flattens typed lists into boxed doubles when creating a
// tensor. Keep one CPU tensor per graph and update its storage synchronously.
// The view never outlives its owner or crosses the worker port.
class _InputTensor {
  _InputTensor(List<int> shape)
    : tensor = OrtValueTensor.createTensorWithDataList(
        Float32List(shape.reduce((a, b) => a * b)),
        shape,
      ) {
    final address = calloc<Pointer<Void>>();
    try {
      final getData = OrtEnv.instance.ortApiPtr.ref.GetTensorMutableData
          .cast<NativeFunction<_GetTensorData>>()
          .asFunction<_GetTensorData>();
      OrtStatus.checkOrtStatus(getData(tensor.ptr.cast(), address).cast());
      values = address.value.cast<Float>().asTypedList(
        shape.reduce((a, b) => a * b),
      );
    } catch (_) {
      tensor.release();
      rethrow;
    } finally {
      calloc.free(address);
    }
  }

  final OrtValueTensor tensor;
  late final Float32List values;
}

class _NativeAnimeModels {
  _NativeAnimeModels._(
    this._detectorPath,
    this._embeddingPath,
    this._metricPath,
  );

  final String _detectorPath;
  final String _embeddingPath;
  final String _metricPath;
  final _sessions = <OrtSession>[];
  final _inputs = <(OrtSession, int), _InputTensor>{};

  // Regrouping cached features needs only the paired metric graph.
  late final detector = _openSession(_detectorPath);
  late final embedding = _openSession(_embeddingPath);
  late final metric = _openSession(_metricPath, threads: 1);

  static _NativeAnimeModels open(
    String detector,
    String embedding,
    String metric,
  ) {
    OrtEnv.instance.init();
    return _NativeAnimeModels._(detector, embedding, metric);
  }

  OrtSession _openSession(String path, {int? threads}) {
    final options = OrtSessionOptions();
    try {
      options
        ..setIntraOpNumThreads(
          threads ??
              math.max(
                1,
                math.min(
                  Platform.numberOfProcessors ~/ 2,
                  Platform.isAndroid || Platform.isIOS ? 2 : 4,
                ),
              ),
        )
        ..setInterOpNumThreads(1);
      final file = File(path);
      // Windows ORT paths require UTF-16. Avoid passing a UTF-8 path.
      final session = Platform.isWindows
          ? OrtSession.fromBuffer(file.readAsBytesSync(), options)
          : OrtSession.fromFile(file, options);
      _sessions.add(session);
      return session;
    } finally {
      options.release();
    }
  }

  _InputTensor _input(OrtSession session, List<int> shape) {
    // Only metric batch size varies (up to 48 rows). All possible metric
    // inputs together occupy less than 3.5 MiB, including partial batches.
    return _inputs.putIfAbsent((
      session,
      shape.first,
    ), () => _InputTensor(shape));
  }

  Object? _run(OrtSession session, _InputTensor input) {
    final options = OrtRunOptions();
    List<OrtValue?>? outputs;
    try {
      outputs = session.run(options, {session.inputNames.single: input.tensor});
      if (outputs.length != 1 || outputs.single == null) {
        throw const FormatException('角色模型没有返回有效结果');
      }
      // The package materializes values into Dart lists before native release.
      return outputs.single!.value;
    } finally {
      for (final output in outputs ?? <OrtValue?>[]) {
        output?.release();
      }
      options.release();
    }
  }

  List<AnimeFace> detect(Uint8List bytes) {
    final page = decodeAnalysisImage(bytes);
    final boxes = <AnimeFaceBox>[];
    for (final tile in animeAnalysisTiles(page.width, page.height)) {
      final input = _input(detector, [
        1,
        3,
        animeDetectorSize,
        animeDetectorSize,
      ]);
      animeImageTensor(page, ccip: false, tile: tile, target: input.values);
      final output = _run(detector, input);
      for (final box in decodeAnimeFaceBoxes(
        output,
        width: tile.width,
        height: tile.height,
      )) {
        boxes.add(
          AnimeFaceBox(
            box.left + tile.x,
            box.top + tile.y,
            box.right + tile.x,
            box.bottom + tile.y,
            box.score,
          ),
        );
      }
    }
    final faces = suppressAnimeFaceBoxes(boxes);
    if (faces.length > 128) {
      throw const CharacterPageException('单页人脸过多，请使用分段图片分析');
    }
    final results = <AnimeFace>[];
    for (final face in faces) {
      final head = expandedAnimeHead(face, page.width, page.height);
      final crop = cropAnimeHead(page, head);
      final input = _input(embedding, [1, 3, ccipInputSize, ccipInputSize]);
      animeImageTensor(crop, ccip: true, target: input.values);
      final feature = decodeCcipEmbedding(_run(embedding, input));
      final thumbnail = img.copyResize(
        crop,
        width: crop.width >= crop.height ? math.min(192, crop.width) : null,
        height: crop.height > crop.width ? math.min(192, crop.height) : null,
        interpolation: img.Interpolation.average,
      );
      results.add(
        AnimeFace(
          left: head.left / page.width,
          top: head.top / page.height,
          width: head.width / page.width,
          height: head.height / page.height,
          confidence: face.score,
          embedding: feature,
          thumbnail: Uint8List.fromList(img.encodeJpg(thumbnail, quality: 88)),
        ),
      );
    }
    return results;
  }

  List<Float32List> distanceRows(
    List<Float32List> queries,
    List<Float32List> references,
  ) {
    final count = queries.length + references.length;
    final input = _input(metric, [count, ccipFeatureSize]);
    var offset = 0;
    for (final vector in queries.followedBy(references)) {
      input.values.setAll(offset, vector);
      offset += ccipFeatureSize;
    }
    return decodeCcipDistanceRows(
      _run(metric, input),
      queries.length,
      references.length,
    );
  }

  void close() {
    for (final input in _inputs.values) {
      input.tensor.release();
    }
    _inputs.clear();
    for (final session in _sessions.reversed) {
      session.release();
    }
    OrtEnv.instance.release();
  }
}

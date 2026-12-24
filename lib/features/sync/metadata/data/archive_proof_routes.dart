part of 'sync_routes.dart';

class _FileReadProof {
  _FileReadProof(this.resource);

  final String resource;
  final cancellation = SyncCancellationScope();
  final done = Completer<void>();
  Timer? expiry;
  Object? value;
  SyncHttpException? failure;

  void dispose() {
    expiry?.cancel();
    cancellation.cancel();
  }

  Future<void> run(Future<Object> Function(SyncCancellationScope) read) async {
    try {
      value = await read(cancellation);
    } on SyncHttpException catch (error) {
      failure = error;
    } on SyncCancelledException {
      failure = SyncHttpException('同步已取消', 409);
    } catch (error, stack) {
      AppLogger.w('读取同步文件信息失败', error, stack);
      failure = SyncHttpException('读取同步文件信息失败', 500);
    } finally {
      done.complete();
    }
  }
}

typedef _FileProofResult<T> = ({T? value, shelf.Response? response});

extension _ArchiveProofRoutes on SyncRoutes {
  /// Keep expensive byte verification and large directory enumeration outside
  /// HTTP deadlines. The result is scoped to the paired peer and resource.
  Future<_FileProofResult<T>> _readFileProof<T extends Object>(
    shelf.Request request,
    String resource,
    Future<T> Function(SyncCancellationScope scope) read,
  ) async {
    final query = request.url.queryParameters;
    final operation = query['operation'];
    final negotiated = request.headers[SyncProtocol.archiveProofHeader] == '1';
    _FileProofResult<T> respond(shelf.Response response) =>
        (value: null, response: response);
    if (negotiated &&
        (operation == null ||
            !_ReverseReceiveRoutes._operationId.hasMatch(operation))) {
      return respond(SyncRoutes._json(400, {'error': '文件核对标识无效'}));
    }
    final peer = request.headers['x-device-id']!;
    final id = (peer, operation ?? '');
    var proof = negotiated ? _proofReads[id] : null;
    if (proof != null && proof.resource != resource) {
      return respond(SyncRoutes._json(409, {'error': '文件核对标识已用于其他内容'}));
    }
    final poll = query['poll'] == '1';
    if (proof == null) {
      if (negotiated && poll) {
        return respond(SyncRoutes._json(410, {'error': '对端文件核对记录已失效，请重试'}));
      }
      if (negotiated && _proofReads.length >= 64) {
        return respond(SyncRoutes._json(429, {'error': '对端正在核对其他文件，请稍后重试'}));
      }
      proof = _FileReadProof(resource);
      if (negotiated) _proofReads[id] = proof;
      unawaited(proof.run(read));
    }
    if (negotiated && !proof.done.isCompleted) {
      // Fast reads still complete in one round trip. One brief wait never
      // covers the full hash and does not change the client's normal budget.
      await Future.any([
        proof.done.future,
        Future<void>.delayed(const Duration(milliseconds: 15)),
      ]);
      if (proof.cancellation.isCancelled) return respond(_cancelledResponse());
      if (!proof.done.isCompleted) {
        final active = proof;
        active.expiry?.cancel();
        active.expiry = Timer(const Duration(minutes: 2), () {
          if (identical(_proofReads[id], active)) _proofReads.remove(id);
          active.dispose();
        });
        return respond(
          SyncRoutes._json(
            202,
            {'state': 'planning', 'operation': operation},
          ).change(headers: {SyncProtocol.versionHeader: SyncProtocol.version}),
        );
      }
    }
    await proof.done.future;
    if (negotiated && identical(_proofReads[id], proof)) _proofReads.remove(id);
    proof.expiry?.cancel();
    if (proof.cancellation.isCancelled) return respond(_cancelledResponse());
    final failure = proof.failure;
    if (failure != null) {
      return respond(
        SyncRoutes._json(failure.statusCode, {'error': failure.message}),
      );
    }
    return (value: proof.value as T, response: null);
  }
}

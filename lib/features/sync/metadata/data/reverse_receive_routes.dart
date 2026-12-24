part of 'sync_routes.dart';

typedef _ReceiveResult = ({int status, Map<String, dynamic> body});

class _ReverseReceivePlan {
  _ReverseReceivePlan(this.comic);

  final String comic;
  final cancellation = SyncCancellationScope();
  final finished = Completer<void>();
  _ReceiveResult? result;
  Timer? lease;

  // A disconnected initiator cannot leave unobserved planning active forever.
  // Completed tasks remain in the receiver's existing durable transfer queue.
  void renew() {
    lease?.cancel();
    if (result == null) lease = Timer(const Duration(minutes: 2), cancel);
  }

  void finish(_ReceiveResult outcome) {
    lease?.cancel();
    if (result != null) return;
    result = outcome;
    finished.complete();
  }

  void cancel() {
    if (result != null) return;
    cancellation.cancel();
    finish((status: 409, body: {'error': '同步已取消', 'code': 'sync_cancelled'}));
  }
}

extension _ReverseReceiveRoutes on SyncRoutes {
  static final _operationId = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );

  Future<shelf.Response> _handleReceiveComic(shelf.Request request) async {
    if (receiveMissingComic == null ||
        request.headers[SyncProtocol.versionHeader] != SyncProtocol.version) {
      return SyncRoutes._json(426, {'error': SyncProtocol.versionMismatch});
    }
    final params = request.url.queryParameters;
    final key = SyncRoutes._sanitizeSegment(params['comic'] ?? '');
    if (key == null) return SyncRoutes._json(400, {'error': '漫画标识无效'});
    final peer = request.headers['x-device-id']!;
    final operation = params['operation'];
    final polling = params['poll'] == '1';
    final cancelling = params['cancel'] == '1';
    if (operation == null) {
      if (polling || cancelling) {
        return SyncRoutes._json(400, {'error': '请求缺少规划标识'});
      }
      // A previous client expects the final task count in its only request.
      final outcome = await _receiveResult(peer, key, SyncCancellationScope());
      return _receiveResponse(outcome);
    }
    if (!_operationId.hasMatch(operation)) {
      return SyncRoutes._json(400, {'error': '规划标识无效'});
    }
    final id = (peer, operation);
    var plan = _receivePlans[id];
    if (plan != null && plan.comic != key) {
      return SyncRoutes._json(409, {'error': '规划标识已用于其他漫画'});
    }
    if (plan == null) {
      if (polling || cancelling) {
        return SyncRoutes._json(410, {'error': '对端已无本次文件规划记录，请重新同步'});
      }
      // Bound receipts without evicting a plan whose result is still pending.
      if (_receivePlans.length >= 128) {
        final oldest = _receivePlans.entries
            .where((e) => e.value.result != null)
            .firstOrNull;
        if (oldest == null) {
          return SyncRoutes._json(429, {'error': '接收端正在规划其他漫画，请稍后重试'});
        }
        _receivePlans.remove(oldest.key);
      }
      // A retry may start with a new request ID after the first response was
      // lost. Attach it to the active plan for this peer and book.
      plan = _receivePlans.entries
          .where(
            (e) =>
                e.key.$1 == peer &&
                e.value.comic == key &&
                e.value.result == null,
          )
          .firstOrNull
          ?.value;
      if (plan == null) {
        plan = _ReverseReceivePlan(key);
        _receivePlans[id] = plan;
        unawaited(
          _receiveResult(peer, key, plan.cancellation).then(plan.finish),
        );
      } else {
        _receivePlans[id] = plan;
      }
    }
    if (cancelling) plan.cancel();
    plan.renew();
    if (!polling && plan.result == null) {
      // Most missing-book plans only enumerate a manifest and insert a task.
      // A small initial window avoids a separate polling round for each book.
      await Future.any([
        plan.finished.future,
        Future<void>.delayed(const Duration(milliseconds: 40)),
      ]);
    }
    return _receiveResponse(
      plan.result ??
          (status: 202, body: {'state': 'planning', 'operation': operation}),
    );
  }

  Future<_ReceiveResult> _receiveResult(
    String peer,
    String key,
    SyncCancellationScope scope,
  ) async {
    try {
      final reason = await _fileNetworkDenial();
      if (reason != null) return (status: 503, body: {'error': reason});
      scope.throwIfCancelled();
      final created = await receiveMissingComic!(peer, key, scope);
      scope.throwIfCancelled();
      return (status: 200, body: {'created': created});
    } on SyncCancelledException {
      return (status: 409, body: {'error': '同步已取消', 'code': 'sync_cancelled'});
    } on SyncHttpException catch (error) {
      // A 404 on this route is reserved for a peer that predates reverse merge.
      final status = switch (error.statusCode) {
        0 => 503,
        404 => 409,
        final code => code,
      };
      return (status: status, body: {'error': error.message});
    } catch (error, stack) {
      AppLogger.w('规划对端漫画文件失败', error, stack);
      return (status: 500, body: {'error': '接收端无法规划漫画文件，请检查设备连接后重试'});
    }
  }

  shelf.Response _receiveResponse(_ReceiveResult result) => SyncRoutes._json(
    result.status,
    result.body,
  ).change(headers: {SyncProtocol.versionHeader: SyncProtocol.version});
}

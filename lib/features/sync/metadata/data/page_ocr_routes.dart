part of 'sync_routes.dart';

extension _PageOcrRoutes on SyncRoutes {
  Future<shelf.Response> _exchangeOcr(
    shelf.Request request,
    String? activity,
  ) async {
    final store = pageOcr;
    bool enabled() {
      (request.context[SyncRoutes._metadataDeadlineKey] as _MetadataDeadline?)
          ?.check();
      return request.headers[PageOcrProtocol.header] == '1' &&
          (selection?.call() ?? SyncSelection.all).pageOcrIndex;
    }

    shelf.Response disabled() => SyncRoutes._json(200, {'enabled': false});
    if (store == null || !enabled()) return disabled();
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in request.read()) {
      if (bytes.length + chunk.length > PageOcrProtocol.maxBytes) {
        return SyncRoutes._json(413, {'error': '台词索引请求过大'});
      }
      bytes.add(chunk);
    }
    if (!enabled()) return disabled();
    try {
      final body = SyncProtocol.decodeJson(utf8.decode(bytes.takeBytes()));
      final Map<String, dynamic> result;
      switch (body['op']) {
        case 'catalog':
          final editions = await store.listOcrEditions(
            afterRevision: PageOcrProtocol.catalogCursor(body['after']),
            limit: PageOcrProtocol.catalogBatch,
          );
          result = {
            'maxAlgorithm': PageOcrEdition.currentAlgorithm,
            'editions': editions.map(PageOcrProtocol.edition).toList(),
          };
        case 'stamps':
          final edition = PageOcrProtocol.readEdition(body['edition']);
          final after = body['after'];
          if (after is! int || after < -1 || after >= edition.pageCount) {
            throw const FormatException('台词页清单游标无效');
          }
          final stamps = await store.listOcrStamps(
            edition,
            afterPage: after,
            limit: PageOcrProtocol.pageBatch,
          );
          result = {'stamps': stamps.map(PageOcrProtocol.stamp).toList()};
        case 'download':
          final edition = PageOcrProtocol.readEdition(body['edition']);
          final pages = PageOcrProtocol.readPages(body['pages'], edition);
          final maxAlgorithm = body['maxAlgorithm'];
          if (maxAlgorithm is! int || maxAlgorithm < 1) {
            throw const FormatException('台词识别版本无效');
          }
          final data = await store.exportOcrPages(edition, pages);
          final batch = PageOcrProtocol.pack(
            pages,
            data,
            maxAlgorithm: maxAlgorithm,
          );
          result = {'records': batch.rows, 'through': batch.through};
          if (!enabled()) return disabled();
          if (activity != null) {
            activityStore?.recordOcrPages(
              activity,
              batch.rows.length,
              sent: true,
            );
          }
        case 'upload':
          final edition = PageOcrProtocol.readEdition(body['edition']);
          final records = PageOcrProtocol.readRecords(body['records'], edition);
          final count = await store.importOcrPages(
            edition,
            records,
            canApply: enabled,
          );
          result = {'applied': count};
          if (activity != null) {
            activityStore?.recordOcrPages(activity, count, sent: false);
          }
        default:
          throw const FormatException('未知台词索引操作');
      }
      return enabled() ? SyncRoutes._json(200, result) : disabled();
    } on FormatException {
      // JSON decoder diagnostics can contain source text. Never echo the body
      // into the remote activity log.
      return SyncRoutes._json(400, {'error': '台词索引请求格式无效'});
    }
  }
}

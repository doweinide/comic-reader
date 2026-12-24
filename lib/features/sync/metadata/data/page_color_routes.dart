part of 'sync_routes.dart';

extension _PageColorRoutes on SyncRoutes {
  Future<shelf.Response> _exchangeColors(
    shelf.Request request,
    String? activity,
  ) async {
    final store = pageColors;
    bool enabled() {
      (request.context[SyncRoutes._metadataDeadlineKey] as _MetadataDeadline?)
          ?.check();
      return store != null &&
          request.headers[PageColorProtocol.header] == '1' &&
          (selection?.call() ?? SyncSelection.all).pageColorIndex;
    }

    shelf.Response disabled() => SyncRoutes._json(200, {'enabled': false});
    if (!enabled() || store == null) return disabled();
    final bytes = BytesBuilder(copy: false);
    await for (final part in request.read()) {
      if (bytes.length + part.length > PageColorProtocol.maxBytes) {
        return SyncRoutes._json(413, {'error': '颜色索引请求过大'});
      }
      bytes.add(part);
    }
    if (!enabled()) return disabled();
    try {
      final body = SyncProtocol.decodeJson(utf8.decode(bytes.takeBytes()));
      final Map<String, dynamic> result;
      switch (body['op']) {
        case 'catalog':
          final after = body['after'];
          if (after != null &&
              (after is! String ||
                  !PageColorEdition(revision: after, pageCount: 1).supported)) {
            throw const FormatException('索引清单游标无效');
          }
          final editions = await store.listColorEditions(
            afterRevision: after as String?,
            limit: PageColorProtocol.catalogBatch,
          );
          result = {
            'editions': editions.map(PageColorProtocol.edition).toList(),
          };
        case 'missing':
          final editions = PageColorProtocol.readEditions(body['editions']);
          final after = body['afterPage'] ?? -1;
          if (after is! int ||
              after < -1 ||
              (after >= 0 &&
                  (editions.length != 1 ||
                      after >= editions.single.pageCount))) {
            throw const FormatException('索引页码游标无效');
          }
          final needed = <String, List<int>>{};
          for (final edition in editions.where((entry) => entry.supported)) {
            if (!enabled()) return disabled();
            final pages = await store.missingColorPages(
              edition,
              afterPage: after,
            );
            if (pages.isNotEmpty) needed[edition.revision] = pages;
          }
          result = {'needed': needed};
        case 'download':
          final edition = PageColorProtocol.readEdition(body['edition']);
          final pages = PageColorProtocol.readPages(body['pages'], edition);
          final data = await store.exportColorPages(edition, pages);
          result = {
            'palettes': data == null ? null : PageColorProtocol.palettes(data),
          };
          if (!enabled()) return disabled();
          if (activity != null && data != null) {
            activityStore?.recordColorPages(activity, data.length, sent: true);
          }
        case 'upload':
          final edition = PageColorProtocol.readEdition(body['edition']);
          final palettes = PageColorProtocol.readPalettes(
            body['palettes'],
            edition,
          );
          final imported = await store.importColorPages(
            edition,
            palettes,
            canApply: enabled,
          );
          if (activity != null) {
            activityStore?.recordColorPages(activity, imported, sent: false);
          }
          result = {'applied': imported};
        default:
          throw const FormatException('未知颜色索引请求');
      }
      return enabled() ? SyncRoutes._json(200, result) : disabled();
    } on FormatException catch (error) {
      return SyncRoutes._json(400, {'error': error.message});
    }
  }
}

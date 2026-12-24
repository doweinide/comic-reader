import 'dart:async';

import '../../../library/domain/contracts/page_color_exchange.dart';
import '../../protocol/page_color_protocol.dart';

typedef ColorRequest =
    Future<Map<String, dynamic>?> Function(Map<String, Object?> message);

/// A device advertises complete editions. The receiving side chooses only the
/// public physical pages it still needs. No persisted peer cursor is required.
Future<void> syncPageColors(
  PageColorExchange store,
  ColorRequest request, {
  required void Function() check,
  required void Function(int pages, {required bool sent}) record,
}) async {
  Future<bool> pull(PageColorEdition edition) async {
    var cursor = -1;
    while (true) {
      check();
      final pages = await store.missingColorPages(edition, afterPage: cursor);
      if (pages.isEmpty) break;
      final reply = await request({
        'op': 'download',
        'edition': PageColorProtocol.edition(edition),
        'pages': pages,
      });
      if (reply == null) return false;
      if (!reply.containsKey('palettes')) {
        throw const FormatException('索引响应缺少色板');
      }
      if (reply['palettes'] == null) break;
      final palettes = PageColorProtocol.readPalettes(
        reply['palettes'],
        edition,
      );
      if (palettes.length != pages.length ||
          !pages.every(palettes.containsKey)) {
        throw const FormatException('返回的索引页与请求不符');
      }
      check();
      final imported = await store.importColorPages(
        edition,
        palettes,
        canApply: () {
          check();
          return true;
        },
      );
      record(imported, sent: false);
      if (pages.length < PageColorProtocol.pageBatch) break;
      cursor = pages.last;
    }
    return true;
  }

  Future<Map<String, List<int>>?> needs(
    List<PageColorEdition> editions, {
    int afterPage = -1,
  }) async {
    final reply = await request({
      'op': 'missing',
      'editions': editions.map(PageColorProtocol.edition).toList(),
      'afterPage': afterPage,
    });
    if (reply == null) return null;
    final raw = reply['needed'];
    if (raw is! Map || raw.length > editions.length) {
      throw const FormatException('索引请求列表无效');
    }
    final lookup = {for (final edition in editions) edition.revision: edition};
    final result = <String, List<int>>{};
    for (final row in raw.entries) {
      final edition = lookup[row.key];
      if (edition == null) throw const FormatException('对端请求了未提供的文件版本');
      result[edition.revision] = PageColorProtocol.readPages(
        row.value,
        edition,
        after: afterPage,
      );
    }
    return result;
  }

  Future<bool> offer(List<PageColorEdition> editions) async {
    if (editions.isEmpty) return true;
    final wanted = await needs(editions);
    if (wanted == null) return false;
    for (final edition in editions) {
      var pages = wanted[edition.revision] ?? const <int>[];
      while (pages.isNotEmpty) {
        check();
        final palettes = await store.exportColorPages(edition, pages);
        if (palettes == null) break;
        final ack = await request({
          'op': 'upload',
          'edition': PageColorProtocol.edition(edition),
          'palettes': PageColorProtocol.palettes(palettes),
        });
        if (ack == null) return false;
        final applied = ack['applied'];
        if (applied is! int || applied < 0) {
          throw const FormatException('对端没有确认接收索引');
        }
        record(palettes.length, sent: true);
        if (pages.length < PageColorProtocol.pageBatch) break;
        final next = await needs([edition], afterPage: pages.last);
        if (next == null) return false;
        pages = next[edition.revision] ?? const [];
      }
    }
    return true;
  }

  // Merge the two sorted catalogs with bounded lookahead. A peer that already
  // advertises a complete edition needs neither an offer nor a missing-page RPC.
  Stream<PageColorEdition> localCatalog() async* {
    String? after;
    while (true) {
      check();
      final rows = await store.listColorEditions(
        afterRevision: after,
        limit: PageColorProtocol.catalogBatch,
      );
      yield* Stream.fromIterable(rows);
      if (rows.length < PageColorProtocol.catalogBatch) return;
      after = rows.last.revision;
    }
  }

  final local = StreamIterator(localCatalog());
  final offers = <PageColorEdition>[];
  Future<bool> queueOffer(PageColorEdition edition) async {
    offers.add(edition);
    if (offers.length < PageColorProtocol.catalogBatch) return true;
    final accepted = await offer(offers);
    offers.clear();
    return accepted;
  }

  try {
    String? after;
    var hasLocal = false;
    do {
      final response = await request({'op': 'catalog', 'after': ?after});
      if (response == null) return;
      final editions = PageColorProtocol.readEditions(
        response['editions'],
        after: after,
      );
      if (after == null) hasLocal = await local.moveNext();
      for (final remote in editions) {
        while (hasLocal &&
            local.current.revision.compareTo(remote.revision) < 0) {
          if (!await queueOffer(local.current)) return;
          hasLocal = await local.moveNext();
        }
        if (hasLocal && local.current == remote) {
          hasLocal = await local.moveNext();
        } else if (remote.supported && !await pull(remote)) {
          return;
        }
      }
      if (editions.length < PageColorProtocol.catalogBatch) break;
      after = editions.last.revision;
    } while (true);
    while (hasLocal) {
      if (!await queueOffer(local.current)) return;
      hasLocal = await local.moveNext();
    }
    await offer(offers);
  } finally {
    await local.cancel();
  }
}

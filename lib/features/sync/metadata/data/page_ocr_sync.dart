import 'dart:async';
import 'dart:math' as math;

import '../../../library/domain/contracts/page_ocr_exchange.dart';
import '../../protocol/page_ocr_protocol.dart';

/// Exchange results only for editions both paired devices currently possess.
/// The page stamps are the resume checkpoint. No separate network cursor can
/// get ahead of the text and FTS transaction on either device.
Future<void> syncPageOcr(
  PageOcrExchange store,
  Future<Map<String, dynamic>?> Function(Map<String, Object?> message)
  request, {
  required void Function() check,
  required void Function(int pages, {required bool sent}) record,
}) async {
  Future<Map<String, dynamic>> send(Map<String, Object?> message) async {
    check();
    final reply = await request(message);
    check();
    if (reply == null) throw const _PeerOcrDisabled();
    return reply;
  }

  Future<void> transfer(
    PageOcrEdition e,
    List<int> pages,
    int maxAlgorithm, {
    required bool push,
  }) async {
    while (pages.isNotEmpty) {
      check();
      final int through;
      final int applied;
      if (push) {
        final data = await store.exportOcrPages(e, pages);
        final batch = PageOcrProtocol.pack(
          pages,
          data,
          maxAlgorithm: maxAlgorithm,
        );
        through = batch.through;
        if (batch.rows.isEmpty) return;
        final reply = await send({
          'op': 'upload',
          'edition': PageOcrProtocol.edition(e),
          'records': batch.rows,
        });
        final count = reply['applied'];
        if (count is! int || count < 0 || count > batch.rows.length) {
          throw const FormatException('台词接收确认无效');
        }
        applied = count;
      } else {
        final reply = await send({
          'op': 'download',
          'edition': PageOcrProtocol.edition(e),
          'pages': pages,
          'maxAlgorithm': maxAlgorithm,
        });
        final end = reply['through'];
        if (end is! int || !pages.contains(end)) {
          throw const FormatException('台词下载游标无效');
        }
        through = end;
        final records = PageOcrProtocol.readRecords(reply['records'], e);
        if (records.keys.any((p) => p > through || !pages.contains(p))) {
          throw const FormatException('返回的台词页与请求不符');
        }
        applied = await store.importOcrPages(
          e,
          records,
          canApply: () {
            check();
            return true;
          },
        );
      }
      record(applied, sent: push);
      pages = pages.where((p) => p > through).toList();
    }
  }

  Future<void> exchangeEdition(
    PageOcrEdition e,
    int compatibleAlgorithm,
  ) async {
    var after = -1;
    const limit = PageOcrProtocol.pageBatch;
    while (after < e.pageCount - 1) {
      final reply = await send({
        'op': 'stamps',
        'edition': PageOcrProtocol.edition(e),
        'after': after,
      });
      final remote = PageOcrProtocol.readStamps(reply['stamps'], e, after);
      final local = await store.listOcrStamps(
        e,
        afterPage: after,
        limit: limit,
      );
      // Both lists cover every known stamp up through the shorter full batch.
      // Sparse or partially processed chapters jump straight over missing pages.
      final end = math.min(
        local.length == limit ? local.last.page : e.pageCount - 1,
        remote.length == limit ? remote.last.page : e.pageCount - 1,
      );
      final theirs = {
        for (final s in remote)
          if (s.page <= end) s.page: s,
      };
      final ours = {
        for (final s in local)
          if (s.page <= end) s.page: s,
      };
      final upload = <int>[], download = <int>[];
      for (final s in ours.values) {
        final r = theirs[s.page];
        if (s.algorithm <= compatibleAlgorithm &&
            (r == null || s.compareQuality(r) > 0)) {
          upload.add(s.page);
        }
      }
      for (final s in theirs.values) {
        final l = ours[s.page];
        if (s.algorithm <= compatibleAlgorithm &&
            (l == null || s.compareQuality(l) > 0)) {
          download.add(s.page);
        }
      }
      await transfer(e, download, compatibleAlgorithm, push: false);
      await transfer(e, upload, compatibleAlgorithm, push: true);
      after = end;
    }
  }

  Stream<PageOcrEdition> localCatalog() async* {
    String? after;
    while (true) {
      check();
      final page = await store.listOcrEditions(
        afterRevision: after,
        limit: PageOcrProtocol.catalogBatch,
      );
      yield* Stream.fromIterable(page);
      if (page.length < PageOcrProtocol.catalogBatch) return;
      after = page.last.revision;
    }
  }

  final local = StreamIterator(localCatalog());
  try {
    if (!await local.moveNext()) return;
    String? after;
    while (true) {
      final reply = await send({'op': 'catalog', 'after': ?after});
      final remote = PageOcrProtocol.readCatalog(reply['editions'], after);
      final maxAlgorithm = reply['maxAlgorithm'];
      if (maxAlgorithm is! int || maxAlgorithm < 1) {
        throw const FormatException('台词识别版本无效');
      }
      for (final e in remote) {
        while (local.current.revision.compareTo(e.revision) < 0) {
          if (!await local.moveNext()) return;
        }
        final own = local.current;
        if (own.revision != e.revision) continue;
        // An unprocessed receiver may only know the digest, not the measured
        // page count. Two contradictory measured counts must never be combined.
        if (own.pageCount == 0 ||
            e.pageCount == 0 ||
            own.pageCount == e.pageCount) {
          final count = math.max(own.pageCount, e.pageCount);
          final alreadyMatched =
              own.pageCount == e.pageCount &&
              own.digest != null &&
              own.digest == e.digest;
          if (count > 0 && !alreadyMatched) {
            await exchangeEdition(
              PageOcrEdition(revision: e.revision, pageCount: count),
              math.min(maxAlgorithm, PageOcrEdition.currentAlgorithm),
            );
          }
        }
        if (!await local.moveNext()) return;
      }
      if (remote.length < PageOcrProtocol.catalogBatch) return;
      after = remote.last.revision;
    }
  } on _PeerOcrDisabled {
    // Older peers and peers with this content switched off still sync metadata.
    return;
  } finally {
    await local.cancel();
  }
}

class _PeerOcrDisabled implements Exception {
  const _PeerOcrDisabled();
}

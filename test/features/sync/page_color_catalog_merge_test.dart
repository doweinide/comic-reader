import 'package:flutter_starter/features/library/domain/contracts/page_color_exchange.dart';
import 'package:flutter_starter/features/library/domain/entities/bookmark_image_palette.dart';
import 'package:flutter_starter/features/sync/metadata/data/page_color_sync.dart';
import 'package:flutter_starter/features/sync/protocol/page_color_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

class _CompleteCatalog implements PageColorExchange {
  _CompleteCatalog(this.editions);
  final List<PageColorEdition> editions;

  @override
  Future<List<PageColorEdition>> listColorEditions({
    String? afterRevision,
    int limit = 64,
  }) async => editions
      .where(
        (e) => afterRevision == null || e.revision.compareTo(afterRevision) > 0,
      )
      .take(limit)
      .toList();

  // Equal complete editions should never perform page-level work.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected call to ${invocation.memberName}');
}

class _PartialCatalog extends _CompleteCatalog {
  _PartialCatalog(super.editions);

  @override
  Future<List<int>> missingColorPages(
    PageColorEdition edition, {
    required int afterPage,
    int limit = 128,
  }) async => afterPage < 0 && !editions.contains(edition) ? [0] : [];

  @override
  Future<Map<int, BookmarkImagePalette>?> exportColorPages(
    PageColorEdition edition,
    List<int> pages,
  ) async => editions.contains(edition) ? {0: BookmarkImagePalette([])} : null;

  @override
  Future<int> importColorPages(
    PageColorEdition edition,
    Map<int, BookmarkImagePalette> pages, {
    bool Function()? canApply,
  }) async {
    expect(pages.keys, [0]);
    if (editions.contains(edition) || canApply?.call() == false) return 0;
    editions.add(edition);
    editions.sort((a, b) => a.revision.compareTo(b.revision));
    return 1;
  }
}

PageColorEdition _edition(int page) => PageColorEdition(
  revision: 'sha256-file:${page.toRadixString(16).padLeft(64, '0')}',
  pageCount: 50,
);

void main() {
  test('双方均已完成的多批章节只交换有序清单', () async {
    const batch = PageColorProtocol.catalogBatch;
    final catalog = _CompleteCatalog([
      for (var i = 0; i < 2 * batch + 1; i++) _edition(i),
    ]);
    final cursors = <String?>[];
    await syncPageColors(
      catalog,
      (message) async {
        expect(message['op'], 'catalog');
        final cursor = message['after'] as String?;
        cursors.add(cursor);
        final page = await catalog.listColorEditions(
          afterRevision: cursor,
          limit: batch,
        );
        return {'editions': page.map(PageColorProtocol.edition).toList()};
      },
      check: () {},
      record: (_, {required sent}) => fail('完整版本不应传输页面'),
    );
    expect(cursors, [
      null,
      catalog.editions[batch - 1].revision,
      catalog.editions[2 * batch - 1].revision,
    ]);
  });
  test('清单分页交界的不同版本在同一轮双向补齐', () async {
    const size = PageColorProtocol.catalogBatch;
    final all = [for (var i = 0; i < 2 * size + 10; i++) _edition(i)];
    final local = _PartialCatalog([
      for (var i = 0; i < all.length; i++)
        if (i != size && i != 2 * size) all[i],
    ]);
    final remote = _PartialCatalog([
      for (var i = 0; i < all.length; i++)
        if (i != size - 1 && i != 2 * size + 1) all[i],
    ]);
    final pulled = <PageColorEdition>[], pushed = <PageColorEdition>[];
    await syncPageColors(
      local,
      (message) async {
        switch (message['op']) {
          case 'catalog':
            final rows = await remote.listColorEditions(
              afterRevision: message['after'] as String?,
              limit: size,
            );
            return {'editions': rows.map(PageColorProtocol.edition).toList()};
          case 'missing':
            final needed = <String, List<int>>{};
            for (final e in PageColorProtocol.readEditions(
              message['editions'],
            )) {
              final missing = await remote.missingColorPages(
                e,
                afterPage: message['afterPage'] as int,
              );
              if (missing.isNotEmpty) needed[e.revision] = missing;
            }
            return {'needed': needed};
          case 'download':
            final e = PageColorProtocol.readEdition(message['edition']);
            pulled.add(e);
            final data = await remote.exportColorPages(
              e,
              PageColorProtocol.readPages(message['pages'], e),
            );
            return {'palettes': PageColorProtocol.palettes(data!)};
          case 'upload':
            final e = PageColorProtocol.readEdition(message['edition']);
            pushed.add(e);
            return {
              'applied': await remote.importColorPages(
                e,
                PageColorProtocol.readPalettes(message['palettes'], e),
              ),
            };
          default:
            throw StateError('Unexpected operation');
        }
      },
      check: () {},
      record: (_, {required sent}) {},
    );
    expect(pulled, [all[size], all[2 * size]]);
    expect(pushed, [all[size - 1], all[2 * size + 1]]);
    expect(local.editions, all);
    expect(remote.editions, all);
  });
}

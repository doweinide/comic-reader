import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/page_color_index.dart';
import 'page_color_store_provider.dart';

const pageSearchPageSize = 48;

typedef PageSearchRequest = ({({int rgb, double accuracy}) color, int offset});

final _searchGateProvider = Provider((_) => _SearchGate());

// Disposed requests leave the queue before doing I/O. A broad match already
// running in SQLite cannot be interrupted safely by a subsequent filter edit.
class _SearchGate {
  Future<void> _tail = Future.value();

  Future<List<PageColorHit>> run(Future<List<PageColorHit>> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

final pageSearchHitsProvider = FutureProvider.autoDispose
    .family<List<PageColorHit>, PageSearchRequest>((ref, request) {
      final gate = ref.watch(_searchGateProvider);
      final color = request.color;
      final store = ref.watch(pageColorIndexStoreProvider);
      var cancelled = false;
      ref.onCancel(() => cancelled = true);
      ref.onResume(() => cancelled = false);
      ref.onDispose(() => cancelled = true);
      return gate.run(() async {
        if (cancelled) return const [];
        return store.search(
          color.rgb,
          accuracy: color.accuracy,
          offset: request.offset,
          limit: pageSearchPageSize + 1,
        );
      });
    });

final pageColorHitCurrentProvider =
    Provider<Future<bool> Function(PageColorHit)>(
      (ref) => ref.watch(pageColorIndexStoreProvider).isHitCurrent,
    );
final pageColorCoverageProvider = FutureProvider.autoDispose<PageColorCoverage>(
  (ref) => ref.watch(pageColorIndexStoreProvider).coverage(),
);

Stream<int> _numbered(Stream<void> changes) {
  var revision = 0;
  return changes.map((_) => ++revision);
}

final pageColorCatalogEventsProvider = StreamProvider.autoDispose<int>(
  (ref) => _numbered(ref.watch(pageColorIndexStoreProvider).watchCatalog()),
);
final pageColorIndexEventsProvider = StreamProvider.autoDispose<int>(
  (ref) => _numbered(ref.watch(pageColorIndexStoreProvider).watchChanges()),
);

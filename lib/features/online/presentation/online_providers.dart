import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/error/failures.dart';
import '../../../core/storage/storage_providers.dart';
import '../data/komga_source.dart';
import '../data/kavita_source.dart';
import '../data/webdav_source.dart';
import '../data/remote_library.dart';
import '../../files/presentation/providers/file_system_providers.dart';
import '../domain/online_source.dart';
import '../data/commons_source.dart';
import '../data/configured_source.dart';
import '../data/source_catalog.dart';
import '../data/mangadex_source.dart';
import '../data/online_library.dart';
import '../data/online_http.dart';
import '../data/qbittorrent.dart';
import '../data/online_shelf.dart';
import '../data/offline_chapters.dart';

final onlineLibraryProvider = Provider<OnlineLibrary>((ref) {
  final base = ref.watch(managedStorageBaseDirProvider);
  final db = OnlineDatabase(base);
  ref.onDispose(db.close);
  return OnlineLibrary(db);
});

final btClientProvider = Provider<QBittorrent Function(String)>((ref) {
  final db = ref.watch(onlineLibraryProvider).database;
  return (address) => QBittorrent(address, db);
});

final onlineHistoryProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(onlineLibraryProvider).history(),
);

final onlineShelfProvider = Provider(
  (ref) => OnlineShelf(ref.watch(onlineLibraryProvider).database),
);
final onlineAutoCheckProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(onlineShelfProvider).autoCheckEnabled(),
);
final onlineFollowsProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(onlineShelfProvider).list(),
);
final offlineChaptersProvider = Provider(
  (ref) => OfflineChapters(
    ref.watch(onlineLibraryProvider),
    ref.watch(managedStorageBaseDirProvider),
  ),
);
final offlineListProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(offlineChaptersProvider).list(),
);

final onlineCatalogProvider =
    AsyncNotifierProvider<OnlineCatalog, SourceCatalog>(OnlineCatalog.new);

class OnlineCatalog extends AsyncNotifier<SourceCatalog> {
  bool _saving = false;

  @override
  Future<SourceCatalog> build() =>
      SourceCatalog.load(ref.watch(onlineLibraryProvider).database);

  Future<void> save(
    SourceCatalog current,
    SourceCatalog next, {
    String? credential,
  }) async {
    if (_saving || !identical(state.valueOrNull, current)) {
      throw const CacheException(message: '配置已发生变化，请重试');
    }
    _saving = true;
    try {
      final db = ref.read(onlineLibraryProvider).database;
      final storage = ref.read(secureStorageProvider);
      List<RemoteLibrary> changed(SourceCatalog a, SourceCatalog b) => [
        for (final entry in a.entries)
          if (entry.remote case final remote?)
            if (b.find(entry.site)?.remote?.slot != remote.slot) remote,
      ];
      final added = changed(next, current);
      if (added.isNotEmpty) {
        if (added.length != 1 || credential == null) {
          throw const CacheException(message: '请重新连接书库');
        }
        await added.single.saveCredential(storage, credential);
      }
      try {
        await next.save(db);
      } catch (_) {
        if (added.isNotEmpty) await added.single.forget(storage);
        rethrow;
      }
      if (identical(state.valueOrNull, current)) state = AsyncData(next);
      for (final old in changed(current, next)) {
        await old.forget(storage);
      }
    } finally {
      _saving = false;
    }
  }
}

typedef RemoteClient =
    OnlineHttp Function(RemoteLibrary library, {String? credential});

final remoteClientProvider = Provider<RemoteClient>((ref) {
  final storage = ref.watch(secureStorageProvider);
  return (library, {credential}) => OnlineHttp.remote(
    library,
    () async => credential == null
        ? library.readHeaders(storage)
        : library.headers(credential),
  );
});

OnlineSource remoteSource(RemoteLibrary library, OnlineHttp http) =>
    switch (library.kind) {
      RemoteKind.komga => KomgaSource(library, http),
      RemoteKind.kavita => KavitaSource(library, http),
      RemoteKind.webdav => WebDavSource(library, http),
    };

final onlineSourceFactoryProvider = Provider<OnlineSource Function(OnlineSite)>(
  (ref) => (site) {
    final catalog = ref.read(onlineCatalogProvider).asData?.value;
    if (catalog == null) throw const CacheException(message: '漫画源配置尚未就绪');
    final entry = catalog.requireActive(site);
    if (site == OnlineSite.mangaDex) return MangaDexSource(OnlineHttp());
    if (site == OnlineSite.commons) return CommonsSource(OnlineHttp());
    if (entry.remote case final library?) {
      return remoteSource(library, ref.read(remoteClientProvider)(library));
    }
    return ConfiguredSource(entry, OnlineHttp.restricted(entry.imageHosts));
  },
);

final onlineCoverProvider = FutureProvider.autoDispose
    .family<Uint8List, OnlineBook>((ref, book) {
      final entry = ref
          .read(onlineCatalogProvider)
          .requireValue
          .requireActive(book.site);
      final http = entry.remote != null
          ? ref.read(remoteClientProvider)(entry.remote!)
          : entry.endpoint == null
          ? OnlineHttp()
          : OnlineHttp.restricted(entry.imageHosts);
      ref.onDispose(http.close);
      return http.image(book.cover!);
    });

final onlineChaptersProvider = FutureProvider.autoDispose
    .family<List<OnlineChapter>, OnlineBook>((ref, book) {
      final source = ref.watch(onlineSourceFactoryProvider)(book.site);
      ref.onDispose(source.close);
      return source.chapters(book.id);
    });

final onlinePositionProvider = FutureProvider.autoDispose
    .family<OnlinePosition?, OnlineBook>(
      (ref, book) => ref.watch(onlineLibraryProvider).position(book),
    );

typedef OnlineQuery = ({OnlineSite site, String keyword, int session});
typedef SearchBatch = ({
  List<OnlineBook> books,
  int? next,
  Failure? failure,
  bool busy,
  bool paused,
});

final onlineSearchProvider = StateNotifierProvider.autoDispose
    .family<OnlineSearch, SearchBatch, OnlineQuery>((ref, query) {
      final source = ref.watch(onlineSourceFactoryProvider)(query.site);
      ref.onDispose(source.close);
      return OnlineSearch(source, query.keyword);
    });

class OnlineSearch extends StateNotifier<SearchBatch> {
  OnlineSearch(this._source, this._keyword)
    : super((
        books: const [],
        next: 0,
        failure: null,
        busy: false,
        paused: false,
      )) {
    more();
  }
  final OnlineSource _source;
  final String _keyword;

  Future<void> more() async {
    final current = state;
    final offset = current.next;
    if (current.busy || offset == null) return;
    state = (
      books: current.books,
      next: offset,
      failure: null,
      busy: true,
      paused: false,
    );
    try {
      final result = await _source.search(_keyword, offset);
      if (!mounted) return;
      final books = {
        for (final book in [...current.books, ...result.books]) book.id: book,
      };
      final next = result.next;
      state = (
        books: List.unmodifiable(books.values),
        next: next != null && next > offset ? next : null,
        failure: null,
        busy: false,
        // A filtered batch or duplicate results must not keep fetching.
        paused: books.length == current.books.length,
      );
    } catch (error) {
      if (!mounted) return;
      state = (
        books: current.books,
        next: offset,
        busy: false,
        paused: false,
        failure: error is AppException
            ? error.toFailure()
            : const UnknownFailure(message: '无法解析搜索结果'),
      );
    }
  }
}

typedef OnlineTransfer = ({
  String path,
  String title,
  int done,
  int total,
  bool active,
  bool paused,
  String? error,
});

/// Owned by the current library, so closing a details page doesn't cancel a
/// download. A library switch closes the client and prevents publication.
final onlineDownloadProvider =
    StateNotifierProvider<OnlineDownload, OnlineTransfer?>((ref) {
      final download = OnlineDownload(
        ref.watch(offlineChaptersProvider),
        ref.watch(onlineSourceFactoryProvider),
        () => ref.invalidate(offlineListProvider),
      );
      ref.listen(onlineCatalogProvider, (previous, next) {
        final site = download._book?.site;
        if (site != null &&
            (next.valueOrNull?.find(site)?.enabled != true ||
                previous?.valueOrNull?.find(site)?.remote?.slot !=
                    next.valueOrNull?.find(site)?.remote?.slot)) {
          download.stopForSourceChange();
        }
      });
      return download;
    });

enum _StopReason { pause, cancel, sourceChanged }

class OnlineDownload extends StateNotifier<OnlineTransfer?> {
  OnlineDownload(this._store, this._source, this._refresh) : super(null);
  final OfflineChapters _store;
  final OnlineSource Function(OnlineSite) _source;
  final void Function() _refresh;
  OnlineSource? _client;

  OnlineBook? _book;
  List<(int, OnlineChapter)> _batch = const [];
  int _current = 0;
  _StopReason? _stop;

  Future<void> start(OnlineBook book, OnlineChapter chapter, int index) =>
      startBatch(book, [(index, chapter)]);

  Future<void> startBatch(
    OnlineBook book,
    List<(int, OnlineChapter)> chapters,
  ) async {
    if (state?.active == true || chapters.isEmpty) return;
    _book = book;
    _batch = List.unmodifiable(chapters);
    _current = 0;
    await _run();
  }

  Future<void> resume() async {
    if (state?.paused == true) await _run();
  }

  Future<void> _run() async {
    final book = _book!;
    _stop = null;
    while (_current < _batch.length) {
      final (order, chapter) = _batch[_current];
      final path = onlineChapterPath(book, chapter);
      final title = [
        if (_batch.length > 1) '${_current + 1}/${_batch.length}',
        book.title,
        chapter.title,
      ].join(' · ');
      int done = 0, total = chapter.pages;
      void report({bool active = true, bool paused = false, String? error}) {
        state = (
          path: path,
          title: title,
          done: done,
          total: total,
          active: active,
          paused: paused,
          error: error,
        );
      }

      String? error;
      try {
        final client = _client = _source(book.site);
        bool cancelled() => !mounted || _client != client;
        report();
        await _store.download(
          book,
          chapter,
          order,
          client,
          cancelled: cancelled,
          paused: () => _stop != _StopReason.cancel,
          progress: (n, count) {
            if (cancelled()) return;
            done = n;
            total = count;
            report();
          },
        );
        _current++;
      } catch (e) {
        error = e is AppException
            ? e.toFailure().displayMessage
            : '下载失败，请检查网络与可用空间';
      } finally {
        if (mounted) _refresh();
      }
      if (!mounted) return;
      final paused = _stop == _StopReason.pause;
      _client?.close();
      _client = null;
      if (_stop != null && !paused) {
        _clear();
        return;
      }
      if (_current == _batch.length) {
        _book = null;
        _batch = const [];
        report(active: false);
        return;
      }
      if (paused || error != null) {
        report(active: false, paused: true, error: paused ? null : error);
        return;
      }
    }
  }

  void _clear() {
    _book = null;
    _batch = const [];
    state = null;
  }

  void pause() {
    if (_client == null) return;
    _stop = _StopReason.pause;
    _client?.close();
    _client = null;
  }

  void stopForSourceChange() {
    _stop = _StopReason.sourceChanged;
    _client?.close();
    _client = null;
    if (state?.active != true) _clear();
  }

  void dismiss() {
    if (state?.active == true) {
      _stop = _StopReason.cancel;
      _client?.close();
      _client = null;
    } else {
      _clear();
    }
  }

  @override
  void dispose() {
    _client?.close();
    _client = null;
    super.dispose();
  }
}

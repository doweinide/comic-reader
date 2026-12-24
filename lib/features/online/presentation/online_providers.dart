import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/error/failures.dart';
import '../../../core/storage/storage_providers.dart';
import '../data/komga_source.dart';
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
        final site = download._client?.site;
        if (site != null &&
            (next.valueOrNull?.find(site)?.enabled != true ||
                previous?.valueOrNull?.find(site)?.remote?.slot !=
                    next.valueOrNull?.find(site)?.remote?.slot)) {
          download.dismiss();
        }
      });
      return download;
    });

class OnlineDownload extends StateNotifier<OnlineTransfer?> {
  OnlineDownload(this._store, this._source, this._refresh) : super(null);
  final OfflineChapters _store;
  final OnlineSource Function(OnlineSite) _source;
  final void Function() _refresh;
  OnlineSource? _client;

  Future<void> start(OnlineBook book, OnlineChapter chapter, int index) async {
    if (state?.active == true) return;
    final path = onlineChapterPath(book, chapter);
    final title = '${book.title} · ${chapter.title}';
    late final OnlineSource client;
    try {
      client = _client = _source(book.site);
    } on AppException catch (e) {
      state = (
        path: path,
        title: title,
        done: 0,
        total: chapter.pages,
        active: false,
        error: e.toFailure().displayMessage,
      );
      return;
    }
    bool cancelled() => !mounted || _client != client;
    void progress(int done, int total) {
      if (!cancelled()) {
        state = (
          path: path,
          title: title,
          done: done,
          total: total,
          active: true,
          error: null,
        );
      }
    }

    progress(0, chapter.pages);
    String? error;
    try {
      await _store.download(
        book,
        chapter,
        index,
        client,
        cancelled: cancelled,
        progress: progress,
      );
    } catch (e) {
      error = e is AppException
          ? e.toFailure().displayMessage
          : '下载失败，请检查网络与可用空间';
    } finally {
      if (mounted) {
        if (!cancelled()) {
          client.close();
          _client = null;
          state = (
            path: path,
            title: title,
            done: state!.done,
            total: state!.total,
            active: false,
            error: error,
          );
        } else {
          state = null;
        }
        _refresh();
      }
    }
  }

  void dismiss() {
    if (state?.active == true) {
      _client?.close();
      _client = null;
    } else {
      state = null;
    }
  }

  @override
  void dispose() {
    _client?.close();
    _client = null;
    super.dispose();
  }
}

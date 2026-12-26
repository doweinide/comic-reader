part of 'qbittorrent.dart';

/// Search results are untrusted. Never open a plugin URL or automatically
/// submit a result to the downloader. Only a validated magnet can be previewed.
class BtSearchHit {
  const BtSearchHit._(
    this.name,
    this.magnet,
    this.engine,
    this.size,
    this.seeds,
  );
  final String name, magnet, engine;
  final int? size, seeds;

  static BtSearchHit? tryParse(Object? value) {
    if (value is! Map) return null;
    final name = value['fileName'];
    final url = value['fileUrl'];
    final engine = value['engineName'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > 1024 ||
        url is! String ||
        url.length > 16384) {
      return null;
    }
    int? number(Object? n) => n is int && n >= 0 ? n : null;
    try {
      return BtSearchHit._(
        name.trim(),
        _magnet(url),
        engine is String && engine.length <= 128 ? engine.trim() : '',
        number(value['fileSize']),
        number(value['nbSeeders']),
      );
    } on ParseException {
      return null;
    }
  }
}

Stream<List<BtSearchHit>> _searchIndex(
  QBittorrent client,
  String keyword,
  CancelToken token,
) async* {
  final pattern = keyword.trim();
  if (pattern.isEmpty ||
      pattern.length > 200 ||
      pattern.toLowerCase().startsWith('magnet:')) {
    throw const ParseException(message: '请输入 1 至 200 个字符的漫画名称');
  }
  if (token.isCancelled) return;
  final Object? descriptor;
  try {
    descriptor = jsonDecode(
      await client._text(
        'search/start',
        data: {'pattern': pattern, 'plugins': 'enabled', 'category': 'all'},
        token: token,
      ),
    );
  } on ServerException catch (e) {
    if (e.code == 409 || e.code == 404) {
      throw const ServerException(message: '下载器无法搜索，请检查 WebUI 的搜索功能和已启用插件');
    }
    rethrow;
  }
  final id = descriptor is Map ? descriptor['id'] : null;
  if (id is! int || id < 0 || id > 0x7fffffff) throw invalidBtData;
  final job = {'id': id.toString()};
  final hits = <String, BtSearchHit>{};
  final clock = Stopwatch()..start();
  var running = true;
  var offset = 0;
  try {
    while (!token.isCancelled && !client._cancel.isCancelled) {
      if (clock.elapsed.inSeconds >= 30) {
        if (hits.isEmpty) {
          throw const TimeoutException(message: '搜索超时，请检查下载器的搜索插件');
        }
        return;
      }
      final page = jsonDecode(
        await client._text(
          'search/results',
          query: {...job, 'offset': '$offset', 'limit': '50'},
          token: token,
        ),
      );
      if (page is! Map ||
          !const {'Running', 'Stopped'}.contains(page['status'])) {
        throw invalidBtData;
      }
      running = page['status'] == 'Running';
      final rows = page['results'], total = page['total'];
      if (rows is! List ||
          rows.length > 50 ||
          total is! int ||
          total < offset + rows.length) {
        throw invalidBtData;
      }
      final before = hits.length;
      for (final row in rows) {
        final hit = BtSearchHit.tryParse(row);
        if (hit == null) continue;
        final key = Uri.parse(
          hit.magnet,
        ).queryParametersAll['xt']!.firstWhere(_topic.hasMatch).toLowerCase();
        hits.putIfAbsent(key, () => hit);
        if (hits.length >= 100) break;
      }
      offset += rows.length;
      if (hits.length > before) yield List.unmodifiable(hits.values);
      if (hits.length >= 100 || offset >= 500) break;
      if (rows.isNotEmpty && offset < total) continue;
      if (!running) break;
      await Future.any<void>([
        Future<void>.delayed(const Duration(milliseconds: 750)),
        token.whenCancel,
      ]);
    }
  } finally {
    // Never list or stop another WebUI search. Cleanup is best effort if the
    // session expired or the page was closed while a request was in flight.
    for (final action in [if (running) 'stop', 'delete']) {
      if (client._cancel.isCancelled) break;
      try {
        await client._text('search/$action', data: job);
      } on Exception {
        // Search cleanup must not discard usable results or mask an error.
      }
    }
  }
}

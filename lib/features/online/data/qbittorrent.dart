import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../../core/error/exceptions.dart';
import 'bt_catalog.dart';
import 'local/keys/online_keys.dart';
import 'online_library.dart';
import 'remote_library.dart';

part 'bt_search.dart';

const maxTorrentBytes = 8 * 1024 * 1024;

bool _supports(String version, int minor, int patch) {
  final parts = version.split('.').map(int.tryParse).toList();
  if (parts.length != 3 || parts.contains(null) || parts.first != 2) {
    return false;
  }
  return parts[1]! > minor || parts[1] == minor && parts[2]! >= patch;
}

final _topic = RegExp(
  r'^urn:bt(ih:([a-f0-9]{40}|[a-z2-7]{32})|mh:1220[a-f0-9]{64})$',
  caseSensitive: false,
);

String _magnet(String input) {
  final value = input.trim();
  final uri = Uri.tryParse(value);
  if (value.length <= 16384 &&
      !RegExp(r'[\x00-\x20]|%0[ad]', caseSensitive: false).hasMatch(value) &&
      value.toLowerCase().startsWith('magnet:?') &&
      uri != null &&
      !uri.hasFragment) {
    try {
      if (uri.queryParametersAll['xt']?.any(_topic.hasMatch) == true) {
        return value;
      }
    } on FormatException {
      // Use the same user-facing message for malformed URL encodings.
    }
  }
  throw const ParseException(message: '请粘贴一条包含有效 BT 哈希的磁力链接');
}

class BtSpaceShortage implements Exception {
  const BtSpaceShortage(
    this.requiredBytes,
    this.freeBytes, {
    this.added = false,
  });
  final int requiredBytes, freeBytes;
  final bool added;
}

/// A WebUI session belongs to a single user-entered endpoint and library.
/// Never reuse the site's HTTP client, forward redirects, or log API bodies.
class QBittorrent {
  QBittorrent(String address, this._db, {Dio? client})
    : base = remoteAddress(address),
      _dio =
          client ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              sendTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 20),
            ),
          );

  final Uri base;
  final OnlineDatabase _db;
  final Dio _dio;
  final _cancel = CancelToken();
  String _cookie = '';
  String _tag = '';
  String _version = '';
  String get version => _version;
  bool get direct => _supports(_version, 16, 0);

  void close() {
    _cancel.cancel();
    _dio.close(force: true);
    _cookie = '';
    _tag = '';
  }

  Future<Response<ResponseBody>> _request(
    String path, {
    Object? data,
    Map<String, String>? query,
    CancelToken? token,
  }) async {
    if (_cancel.isCancelled ||
        (_tag.isEmpty &&
            !const {'auth/login', 'app/webapiVersion'}.contains(path))) {
      throw const UnauthorizedException(message: '请重新连接下载器');
    }
    try {
      final response = await _dio.requestUri<ResponseBody>(
        base.resolve('api/v2/$path').replace(queryParameters: query),
        data: data,
        cancelToken: token ?? _cancel,
        options: Options(
          method: data == null ? 'GET' : 'POST',
          contentType: data is Map ? Headers.formUrlEncodedContentType : null,
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            'Referer': base.toString(),
            'Origin': base.origin,
            if (_cookie.isNotEmpty) 'Cookie': _cookie,
          },
        ),
      );
      final status = response.statusCode;
      if (status == 200 ||
          status == 202 && path == 'torrents/fetchMetadata' ||
          status == 204 &&
              const {
                'auth/login',
                'search/stop',
                'search/delete',
                'torrents/start',
                'torrents/stop',
                'torrents/delete',
                'torrents/filePrio',
              }.contains(path)) {
        return response;
      }
      await response.data?.stream.listen(null).cancel();
      if (status == 401 || status == 403) {
        throw const UnauthorizedException(message: '登录失败或会话已过期，请重新连接');
      }
      throw ServerException(
        code: status,
        message: status != null && status >= 300 && status < 400
            ? '下载器要求跳转，请直接填写最终 WebUI 地址'
            : '下载器请求失败（HTTP $status），请检查 WebUI 地址和任务状态',
      );
    } on DioException {
      throw const NetworkException(message: '无法连接下载器，请检查网络和 WebUI 地址');
    }
  }

  Future<String> _text(
    String path, {
    Object? data,
    Map<String, String>? query,
    CancelToken? token,
  }) async {
    final response = await _request(
      path,
      data: data,
      query: query,
      token: token,
    );
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream) {
      if (bytes.length + chunk.length > maxTorrentBytes) throw invalidBtData;
      bytes.add(chunk);
    }
    if (path == 'auth/login') {
      final cookies = response.headers[HttpHeaders.setCookieHeader] ?? [];
      _cookie = cookies.map((line) => line.split(';').first).join('; ');
    }
    return utf8.decode(bytes.takeBytes()).trim();
  }

  Future<void> connect(String username, String password) async {
    if (username.trim().isEmpty || password.isEmpty) {
      throw const ParseException(message: '请填写 WebUI 用户名和密码');
    }
    final answer = await _text(
      'auth/login',
      data: {'username': username.trim(), 'password': password},
    );
    // Login may return 204 with only a Set-Cookie header.
    if ((answer.isNotEmpty && answer != 'Ok.') || _cookie.isEmpty) {
      throw const UnauthorizedException(message: '未取得 WebUI 会话，请核对用户名和密码');
    }
    final version = await _text('app/webapiVersion');
    if (!_supports(version, 11, 9)) {
      throw const ServerException(
        message: '按卷选择需要 qBittorrent Web API 2.11.9 或更高的 2.x 版本',
      );
    }
    _version = version;
    _tag = await _db.transaction(() async {
      final dao = _db.appSettingDao;
      final key = OnlineKeys.btTag(
        sha256.convert(utf8.encode(base.toString())).toString(),
      );
      final saved = await dao.get(key);
      if (saved != null &&
          RegExp(r'^ComicReader-[a-f0-9]{24}$').hasMatch(saved)) {
        return saved;
      }
      final rng = Random.secure();
      final tag =
          'ComicReader-${List.generate(12, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      await dao.set(key, tag);
      return tag;
    });
  }

  Stream<List<BtSearchHit>> search(String keyword, CancelToken token) =>
      _searchIndex(this, keyword, token);

  Future<BtCatalog> torrent(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxTorrentBytes) {
      throw const ParseException(message: '种子为空或超过 8 MB');
    }
    final form = FormData.fromMap({
      'torrents': MultipartFile.fromBytes(bytes, filename: 'comic.torrent'),
    });
    return BtCatalog.metadata(
      jsonDecode(await _text('torrents/parseMetadata', data: form)),
    );
  }

  Future<BtCatalog> magnet(String input, CancelToken token) async {
    final source = _magnet(input);
    final watch = Stopwatch()..start();
    while (watch.elapsed.inSeconds < 90 &&
        !token.isCancelled &&
        !_cancel.isCancelled) {
      final result = jsonDecode(
        await _text(
          'torrents/fetchMetadata',
          data: {'source': source},
          token: token,
        ),
      );
      if (result is! Map) throw invalidBtData;
      if (result['info'] != null) return BtCatalog.metadata(result);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw const TimeoutException(message: '暂未获取到文件列表，请检查节点或换用种子文件');
  }

  Future<List> _info(Map<String, String> query) async {
    final rows = jsonDecode(await _text('torrents/info', query: query));
    if (rows is! List) throw invalidBtData;
    return rows;
  }

  bool _owned(Object? row) =>
      row is Map &&
      row['tags'] is String &&
      (row['tags'] as String).split(',').map((s) => s.trim()).contains(_tag) &&
      _tag.isNotEmpty;

  Future<List<BtTask>> tasks() async => [
    for (final row in await _info({
      'tag': _tag,
      'sort': 'added_on',
      'reverse': 'true',
    }))
      if (_owned(row)) BtTask.parse(row),
  ];

  Future<BtTask?> _find(String id) async {
    final rows = await _info({'hashes': id});
    if (rows.isEmpty) return null;
    if (rows.length == 1 && _owned(rows.single)) {
      final task = BtTask.parse(rows.single);
      if (task.id == id) return task;
    }
    throw const ServerException(message: '下载器已存在其他任务，无法接管');
  }

  Future<BtTask> current(BtTask task) async =>
      await _find(task.id) ??
      (throw const ServerException(message: '任务已被移除，请刷新'));

  Future<BtCatalog> files(BtTask task) async => BtCatalog.live(
    task,
    jsonDecode(await _text('torrents/files', query: {'hash': task.id})),
  );

  /// Web API 2.15.2+ can check one path without exposing unrelated torrents
  /// or the download manager's complete preferences to this client.
  Future<int?> freeBytes(BtTask? task) async {
    if (!_supports(_version, 15, 2)) return null;
    try {
      final path = task == null
          ? await _text('app/defaultSavePath')
          : task.storagePath;
      if (path == null ||
          path.isEmpty ||
          path.length > 4096 ||
          RegExp(r'[\x00-\x1f]').hasMatch(path)) {
        return null;
      }
      final raw = await _text('app/getFreeSpaceAtPath', query: {'path': path});
      final bytes = int.tryParse(raw, radix: 10);
      return bytes != null && bytes >= 0 ? bytes : null;
    } on ServerException catch (e) {
      if (e.code == 404 || e.code == 405) return null;
      rethrow;
    }
  }

  Future<void> _checkSpace(
    int requiredBytes, {
    BtTask? task,
    bool added = false,
  }) async {
    if (requiredBytes == 0) return;
    final free = await freeBytes(task);
    if (free != null && free < requiredBytes) {
      throw BtSpaceShortage(requiredBytes, free, added: added);
    }
  }

  Future<void> add(BtCatalog catalog, Set<int> selected) async {
    final priorities = catalog.priorities(selected);
    if (catalog.task case final task?) {
      await _addVolumes(task, catalog, priorities);
      return;
    }
    await _checkSpace(
      catalog.remainingBytes(extraFiles: catalog.fileIndexes(selected)),
    );
    if (await _find(catalog.id) != null) {
      throw const ServerException(message: '这本漫画已在下载列表中');
    }
    // Submit only the cached descriptor. Uploading bytes again bypasses
    // filePriorities. Keep the task stopped until the server confirms them.
    final reply = await _text(
      'torrents/add',
      data: FormData.fromMap({
        'urls': catalog.source,
        'filePriorities': priorities,
        'stopped': 'true',
        'stopCondition': 'None',
        'tags': _tag,
      }),
    );
    if (reply != 'Ok.') {
      final result = jsonDecode(reply);
      final ids = result is Map ? result['added_torrent_ids'] : null;
      if (ids is! List ||
          ids.length != 1 ||
          ids.single != catalog.id ||
          result['success_count'] != 1 ||
          result['failure_count'] != 0) {
        throw const ServerException(message: '添加失败，请重新解析种子并选卷');
      }
    }
    final expected = catalog.signature(priorities);
    await _db.appSettingDao.set(
      OnlineKeys.btSelection(_tag, catalog.id),
      expected,
    );
    for (var i = 0; i < 12; i++) {
      final task = await _find(catalog.id);
      if (task != null && task.stopped) {
        await _resume(task, expected, added: true);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    throw const ServerException(message: '任务尚未进入暂停状态，请刷新列表后核对并恢复');
  }

  // Only enable new files in our own unchanged task. Never clear previous
  // priorities, reset progress, or change the task's paused/running state.
  Future<void> _addVolumes(
    BtTask task,
    BtCatalog snapshot,
    String priorities,
  ) async {
    final key = OnlineKeys.btSelection(_tag, task.id);
    final expected = await _db.appSettingDao.get(key);
    final latest = await current(task);
    final currentFiles = await files(latest);
    if (snapshot.signature() != expected ||
        currentFiles.signature() != expected) {
      throw const ServerException(message: '任务选卷已变化，请刷新并核对下载器');
    }
    final flags = priorities.split(',');
    final additions = <int>[];
    for (final file in currentFiles.files) {
      if (file.selected) {
        flags[file.index] = '1';
      } else if (flags[file.index] == '1') {
        additions.add(file.index);
      }
    }
    if (additions.isEmpty) throw const ParseException(message: '请选择新的卷');
    await _checkSpace(
      currentFiles.remainingBytes(extraFiles: additions.toSet()),
      task: latest,
    );
    await _text(
      'torrents/filePrio',
      data: {'hash': task.id, 'id': additions.join('|'), 'priority': '1'},
    );
    final next = currentFiles.signature(flags.join(','));
    for (var i = 0; i < 6; i++) {
      if ((await files(task)).signature() == next) {
        await _db.appSettingDao.set(key, next);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw const ServerException(message: '尚未确认新选卷，请在下载器中核对');
  }

  Future<void> _resume(
    BtTask task,
    String? expected, {
    bool added = false,
  }) async {
    final catalog = await files(task);
    if (!task.stopped || expected == null || catalog.signature() != expected) {
      throw const ServerException(message: '下载器的文件选择与确认时不一致，已阻止启动。请在下载器中核对');
    }
    await _checkSpace(catalog.remainingBytes(), task: task, added: added);
    await _text('torrents/start', data: {'hashes': task.id});
  }

  Future<void> setStopped(BtTask task, bool stop) async {
    final latest = await current(task);
    if (latest.stopped == stop) return;
    if (stop) {
      await _text('torrents/stop', data: {'hashes': task.id});
    } else {
      await _resume(
        latest,
        await _db.appSettingDao.get(OnlineKeys.btSelection(_tag, task.id)),
      );
    }
  }

  Future<void> remove(BtTask task) async {
    await current(task);
    await _text(
      'torrents/delete',
      data: {'hashes': task.id, 'deleteFiles': 'false'},
    );
    await _db.appSettingDao.remove(OnlineKeys.btSelection(_tag, task.id));
  }

  Future<Stream<Uint8List>> download(
    BtTask task,
    BtFile file,
    CancelToken token,
  ) async {
    if (!direct || !file.selected || file.progress != 1) throw invalidBtData;
    final result = await _request(
      'torrents/downloadFile',
      query: {'hash': task.id, 'file': file.index.toString()},
      token: token,
    );
    final length = result.headers.value(HttpHeaders.contentLengthHeader);
    if (length != null && int.tryParse(length) != file.size) {
      await result.data!.stream.listen(null).cancel();
      throw const ServerException(message: '文件大小与种子不一致');
    }
    return result.data!.stream;
  }
}

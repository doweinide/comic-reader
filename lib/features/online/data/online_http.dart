import 'dart:async' show Timer;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import '../../../core/error/exceptions.dart';
import '../../../shared/utils/image_header_size.dart';
import 'remote_library.dart';

typedef Json = Map<String, dynamic>;

/// Private client per search, catalog or reader. No cookies, sync headers,
/// application base URL, redirects or shared credentials.
class OnlineHttp {
  OnlineHttp([Dio? client]) : _dio = client ?? Dio(), _hosts = null;

  OnlineHttp.restricted(Set<String> hosts, {Dio? client})
    : _hosts = Set.unmodifiable(hosts),
      _dio =
          client ??
          (Dio()
            ..httpClientAdapter = IOHttpClientAdapter(
              createHttpClient: () => HttpClient()
                ..connectionTimeout = const Duration(seconds: 12)
                ..findProxy = ((_) => 'DIRECT')
                ..connectionFactory = (uri, _, _) async {
                  // Connect to the checked address, without a second DNS lookup.
                  // A custom connection factory owns TLS. The lookup result
                  // retains the hostname for SNI and certificate validation.
                  final addresses = await InternetAddress.lookup(uri.host);
                  final address = addresses.where(isPublicAddress).firstOrNull;
                  if (address == null) throw const SocketException('地址不可用');
                  return SecureSocket.startConnect(address, uri.port);
                },
            ));

  OnlineHttp.remote(
    RemoteLibrary library,
    Future<Map<String, String>> Function() credentials, {
    Dio? client,
  }) : _hosts = const {},
       _dio = client ?? Dio() {
    _library = library;
    _credentials = credentials;
  }
  RemoteLibrary? _library;
  Future<Map<String, String>> Function()? _credentials;
  Future<Map<String, String>>? _login;

  static const _builtInHosts = {
    'api.mangadex.org',
    'uploads.mangadex.org',
    'commons.wikimedia.org',
    'upload.wikimedia.org',
    'thumb.wikimedia.org',
  };
  final Set<String>? _hosts;

  bool _allows(String host) =>
      _hosts?.contains(host) ??
      (_builtInHosts.contains(host) || host.endsWith('.mangadex.network'));

  static bool isPublicAddress(InternetAddress address) {
    final b = address.rawAddress;
    if (b.length == 16) {
      return b[0] & 0xe0 == 0x20 &&
          !(b[0] == 0x20 && b[1] == 0x02) &&
          !(b[0] == 0x20 && b[1] == 1 && b[2] == 0x0d && b[3] == 0xb8);
    }
    return !(b[0] == 0 ||
        b[0] == 10 ||
        b[0] == 127 ||
        b[0] >= 224 ||
        b[0] == 100 && b[1] >= 64 && b[1] < 128 ||
        b[0] == 169 && b[1] == 254 ||
        b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
        b[0] == 192 && (b[1] == 168 || b[1] == 0 || b[1] == 88 && b[2] == 99) ||
        b[0] == 198 &&
            (b[1] == 18 || b[1] == 19 || b[1] == 51 && b[2] == 100) ||
        b[0] == 203 && b[1] == 0 && b[2] == 113);
  }

  final Dio _dio;
  final _active = <CancelToken>{};
  bool _closed = false;

  void close() {
    _closed = true;
    for (final token in _active) {
      token.cancel();
    }
    _login = null;
    _dio.close(force: true);
  }

  Future<Json> json(
    Uri uri, {
    Duration? timeout,
    int limit = 6 << 20,
    Json? post,
  }) async {
    final data = await _jsonValue(uri, limit, timeout: timeout, post: post);
    if (data is Json) {
      if (data['error'] == null && data['result'] != 'error') return data;
      // The API can return an error envelope with HTTP 200. Don't expose
      // arbitrary server text, search terms, or challenge pages.
      final error = data['error'];
      final code = error is Json ? error['code'] : null;
      throw ServerException(
        message: switch (code) {
          'ratelimited' => '请求频繁，请稍后重试',
          'maxlag' || 'readonly' => '来源繁忙，请稍后重试',
          'search-text-too-long' || 'srsearch-text-too-long' => '搜索词过长，请缩短后重试',
          _ => '来源暂时无法处理请求，请稍后重试',
        },
      );
    }
    throw const ParseException(message: '来源返回了不支持的数据格式');
  }

  Future<List<Json>> jsonList(Uri uri, {Json? post}) async {
    final data = await _jsonValue(uri, 6 << 20, post: post);
    if (data is! List || data.any((item) => item is! Json)) {
      throw const ParseException(message: '书库未返回有效列表，请核对服务地址和版本');
    }
    return data.cast<Json>();
  }

  Future<Object?> _jsonValue(
    Uri uri,
    int limit, {
    Duration? timeout,
    Json? post,
  }) async {
    final bytes = await _request(
      uri,
      limit,
      json: true,
      timeout: timeout,
      method: post == null ? 'GET' : 'POST',
      data: post,
    );
    try {
      final text = utf8.decode(bytes).trimLeft();
      if (text.startsWith('<')) {
        throw const ParseException(message: '来源返回了网页，请检查网络或稍后重试');
      }
      return jsonDecode(text);
    } on FormatException {
      throw const ParseException(message: '来源响应不完整或格式无效，请重试');
    }
  }

  Future<Uint8List> propfind(Uri uri) => _request(
    uri,
    6 << 20,
    method: 'PROPFIND',
    headers: const {
      'Depth': '1',
      'Content-Type': 'application/xml; charset=utf-8',
    },
    data:
        '<propfind xmlns="DAV:"><prop><resourcetype/><getetag/><getcontentlength/><getlastmodified/></prop></propfind>',
  );

  Future<Uint8List> range(
    Uri uri,
    int start,
    int end,
    int length,
    String? etag,
  ) {
    if (start < 0 || end < start || end >= length || end - start >= 34 << 20) {
      throw const ParseException(message: '压缩包分段位置无效');
    }
    return _request(
      uri,
      end - start + 1,
      headers: {
        'Range': 'bytes=$start-$end',
        'Accept-Encoding': 'identity',
        'If-Match': ?etag,
      },
      expectedRange: 'bytes $start-$end/$length',
    );
  }

  Future<Uint8List> image(Uri uri, {String? etag}) async {
    final bytes = await _request(
      uri,
      32 << 20,
      headers: {'If-Match': ?etag, if (_library != null) 'Accept': 'image/*'},
    );
    return checkedImage(bytes);
  }

  static Uint8List checkedImage(Uint8List bytes) {
    final size = readImageHeaderSize(bytes);
    if (size == null ||
        size.width > 100000 ||
        size.height > 100000 ||
        size.width * size.height > 100000000) {
      throw const ParseException(message: '图片无效或尺寸过大');
    }
    return bytes;
  }

  Future<Uint8List> _request(
    Uri uri,
    int limit, {
    bool json = false,
    Duration? timeout,
    String method = 'GET',
    Object? data,
    Map<String, String> headers = const {},
    String? expectedRange,
  }) async {
    final library = _library;
    if (library != null
        ? !library.allows(uri)
        : uri.scheme != 'https' ||
              uri.userInfo.isNotEmpty ||
              uri.port != 443 ||
              !_allows(uri.host)) {
      throw const ServerException(message: '来源返回了不支持的地址');
    }
    if (_closed) throw const NetworkException(message: '已停止加载');
    final auth = library == null
        ? const <String, String>{}
        : await (_login ??= _credentials!());
    if (_closed) throw const NetworkException(message: '已停止加载');
    final token = CancelToken();
    _active.add(token);
    final timer = Timer(timeout ?? const Duration(seconds: 25), token.cancel);
    try {
      final response = await _dio.requestUri<ResponseBody>(
        uri,
        data: data,
        cancelToken: token,
        options: Options(
          method: method,
          headers: {
            ...headers,
            ...auth,
            if (json) 'Accept': 'application/json',
            'User-Agent': 'ComicReader/1.0 (Flutter; online comics)',
          },
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 12),
          followRedirects: false,
        ),
      );
      if (expectedRange != null &&
          (response.statusCode != 206 ||
              response.headers.value('content-range') != expectedRange)) {
        token.cancel();
        throw const ServerException(
          message: '服务器未正确返回文件分段，请检查 WebDAV 的 Range 支持',
        );
      }
      final body = response.data!;
      final out = BytesBuilder(copy: false);
      await for (final chunk in body.stream) {
        if (out.length + chunk.length > limit) {
          throw const ParseException(message: '来源返回的内容过大');
        }
        out.add(chunk);
      }
      if (expectedRange != null && out.length != limit) {
        throw const ParseException(message: '压缩包分段不完整');
      }
      return out.takeBytes();
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (library != null) {
        if (status == 401 || status == 403) {
          throw const ServerException(message: '书库拒绝访问，请检查凭据和阅读权限');
        }
        if (status == 412) {
          throw const ServerException(message: '远程文件已更换，请刷新目录');
        }
        if (status != null && status >= 300 && status < 400) {
          throw const ServerException(message: '书库返回重定向，请填写最终服务地址');
        }
      }
      if (status != null) {
        throw ServerException(
          code: status,
          message: status == 429 ? '请求频繁，请稍后重试' : '来源暂不可用（HTTP $status）',
        );
      }
      throw const NetworkException(message: '无法连接来源，请检查网络后重试');
    } on AppException {
      rethrow;
    } catch (_) {
      throw const NetworkException(message: '传输中断，请重试');
    } finally {
      timer.cancel();
      _active.remove(token);
    }
  }
}

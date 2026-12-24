import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_starter/features/online/data/online_http.dart';

class OnlineTestServer implements HttpClientAdapter {
  OnlineTestServer(this.reply);
  final List<Uri> requests = [];
  final Object Function(Uri uri) reply;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    final value = reply(options.uri);
    if (value is Uint8List) return ResponseBody.fromBytes(value, 200);
    if (value is int) return ResponseBody.fromString('error', value);
    return ResponseBody.fromString(jsonEncode(value), 200);
  }

  @override
  void close({bool force = false}) {}
  OnlineHttp get http => OnlineHttp(Dio()..httpClientAdapter = this);
  OnlineHttp restricted(Set<String> hosts) =>
      OnlineHttp.restricted(hosts, client: Dio()..httpClientAdapter = this);
}

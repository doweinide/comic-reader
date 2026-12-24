import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../domain/pairing.dart';
import '../../domain/entities/device.dart';
import 'pairing_protocol.dart';

/// [PairingClient] dio 实现（Phase 8）
class PairingClientImpl implements PairingClient {
  PairingClientImpl({Dio? dio, Duration? pingTimeout})
    : _pingTimeout = pingTimeout ?? const Duration(seconds: 8),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 3),
              receiveTimeout: const Duration(seconds: 5),
              // 局域网设备用自签服务，关闭重定向跟随与全局拦截干扰
              followRedirects: false,
              validateStatus: (_) => true, // 状态码语义自己解析
            ),
          );

  final Dio _dio;
  final Duration _pingTimeout;

  @override
  Future<Device> ping(String address) async {
    final cancel = CancelToken();
    final response = await _dio
        .get<List<int>>(
          'http://$address/ping',
          cancelToken: cancel,
          options: Options(responseType: ResponseType.bytes),
        )
        .timeout(
          _pingTimeout,
          onTimeout: () {
            cancel.cancel('设备探测超时');
            throw TimeoutException('设备探测超时', _pingTimeout);
          },
        );
    if (response.statusCode != 200) {
      throw PairingRejectedException('设备响应异常（${response.statusCode}）');
    }
    final body = _decode(response.data);
    return PairingProtocol.deviceFromJson(body);
  }

  @override
  Future<PairingCredential> confirmPairing({
    required String address,
    required String code,
    required Device initiator,
  }) async {
    final response = await _dio.post<List<int>>(
      'http://$address/pair/confirm',
      data: jsonEncode({
        'code': code,
        'device': PairingProtocol.deviceToJson(
          initiator,
          includePairingFingerprint: true,
        ),
      }),
      options: Options(
        headers: {'content-type': 'application/json'},
        responseType: ResponseType.bytes,
      ),
    );

    final body = _decode(response.data);
    if (response.statusCode == 200) {
      final pairedAtSec = body['pairedAt'];
      return PairingCredential(
        token: body['token'] as String,
        pairedAt: pairedAtSec is int
            ? DateTime.fromMillisecondsSinceEpoch(pairedAtSec * 1000)
            : DateTime.now(),
        peerDeviceId: body['deviceId'] as String?,
        peerPairingFingerprint: PairingProtocol.pairingFingerprintOf(
          body['pairingFingerprint'],
        ),
      );
    }

    throw PairingRejectedException(
      body['error'] as String? ?? '配对失败（${response.statusCode}）',
    );
  }

  static Map<String, dynamic> _decode(List<int>? bytes) {
    if (bytes == null || bytes.isEmpty) return {};
    final decoded = jsonDecode(utf8.decode(bytes));
    return decoded is Map<String, dynamic> ? decoded : {};
  }
}

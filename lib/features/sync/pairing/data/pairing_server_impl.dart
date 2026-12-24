import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../../../../core/utils/logger.dart';
import '../domain/pairing.dart';
import '../../domain/entities/device.dart';
import 'pairing_protocol.dart';
import '../../domain/sync_constants.dart';

/// [PairingServer] shelf 实现（Phase 8）
///
/// 本地 HTTP 服务（端口动态分配，经 mDNS 广播）：
/// - GET  /ping：设备信息（连接测试）
/// - POST /pair/confirm：6 位验证码校验 → 签发 token
/// - Phase 9/10：通过 [mounts] 在同一端口挂载同步路由
///   （/sync/*、/file/*，见 SyncRoutes）
///
/// 安全：验证码 5 分钟有效、最多 5 次尝试、成功即失效；
/// 仅在「配对模式」开启时接受配对请求。
class PairingServerImpl implements PairingServer {
  PairingServerImpl({Iterable<void Function(Router router)> mounts = const []})
    : _mounts = List.of(mounts);

  final List<void Function(Router router)> _mounts;

  HttpServer? _server;

  /// 本机身份（ping 响应用；start 前设置）
  Device? self;

  String? _code;
  DateTime? _codeExpiresAt;
  int _attempts = 0;

  Future<void> Function(Device initiator, PairingCredential credential)?
  _onPeerPairedSetter;

  @override
  set onPeerPaired(
    Future<void> Function(Device initiator, PairingCredential credential)
    callback,
  ) {
    _onPeerPairedSetter = callback;
  }

  @override
  int get port => _server?.port ?? 0;

  /// 本机局域网地址（ip:port，展示 / QR 用；start() 时解析缓存）
  String? get localAddress => _cachedLocalAddress;
  String? _cachedLocalAddress;

  /// 解析本机首个非回环 IPv4 地址，拼出 ip:port
  static Future<String?> _resolveLocalAddress(int port) async {
    try {
      final interfaces = await NetworkInterface.list();
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            return '${addr.address}:$port';
          }
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<void> start() async {
    if (_server != null) return;
    final router = Router()
      ..get('/ping', _handlePing)
      ..post('/pair/confirm', _handleConfirm);
    // Phase 9/10：同一端口挂载同步路由（元数据 / 文件）
    for (final mount in _mounts) {
      mount(router);
    }

    final handler = const shelf.Pipeline()
        .addMiddleware(shelf.logRequests())
        .addHandler(router.call);

    final server = await shelf_io.serve(
      handler,
      InternetAddress.anyIPv4,
      0, // 端口动态分配
    );
    _server = server;
    _cachedLocalAddress = await _resolveLocalAddress(server.port);
    AppLogger.i('配对服务已启动 @ :${server.port}');
  }

  @override
  Future<void> stop() async {
    exitPairingMode();
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  // ---------------- 配对模式 ----------------

  @override
  String enterPairingMode() {
    final rng = Random.secure();
    _code = List.generate(6, (_) => rng.nextInt(10)).join();
    _codeExpiresAt = DateTime.now().add(SyncConstants.pairingCodeTtl);
    _attempts = 0;
    AppLogger.i('进入配对模式，验证码已生成');
    return _code!;
  }

  @override
  void exitPairingMode() {
    _code = null;
    _codeExpiresAt = null;
    _attempts = 0;
  }

  @override
  bool get isPairingModeActive {
    final expiresAt = _codeExpiresAt;
    if (_code == null || expiresAt == null) return false;
    if (DateTime.now().isAfter(expiresAt)) {
      exitPairingMode();
      return false;
    }
    return true;
  }

  /// 当前验证码（未开启配对模式时为 null；UI 展示用）
  String? get currentCode => isPairingModeActive ? _code : null;

  // ---------------- HTTP handlers ----------------

  FutureOr<shelf.Response> _handlePing(shelf.Request request) {
    final identity = self;
    if (identity == null) {
      return _json(503, PairingProtocol.error('服务未就绪'));
    }
    return _json(200, PairingProtocol.deviceToJson(identity));
  }

  FutureOr<shelf.Response> _handleConfirm(shelf.Request request) async {
    // 1. 解析请求体
    Map<String, dynamic> body;
    try {
      final raw = await request.readAsString();
      final decoded = raw.isEmpty ? <String, dynamic>{} : jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      body = decoded;
    } catch (_) {
      return _json(400, PairingProtocol.error('请求格式错误'));
    }

    final code = body['code'] as String?;
    final deviceJson = body['device'];
    if (code == null || deviceJson is! Map<String, dynamic>) {
      return _json(400, PairingProtocol.error('缺少验证码或设备信息'));
    }

    // 2. 配对模式校验
    if (!isPairingModeActive) {
      return _json(403, PairingProtocol.error('对方未开启配对模式'));
    }

    // 3. 尝试次数限制（防暴力猜测）
    if (_attempts >= SyncConstants.pairingMaxAttempts) {
      exitPairingMode();
      return _json(429, PairingProtocol.error('尝试次数过多，请对方重新生成验证码'));
    }

    // 4. 验证码校验
    if (code.trim() != _code) {
      _attempts++;
      if (_attempts >= SyncConstants.pairingMaxAttempts) {
        // 连续错误达上限：锁定并作废当前验证码
        exitPairingMode();
        return _json(429, PairingProtocol.error('尝试次数过多，请对方重新生成验证码'));
      }
      final remaining = SyncConstants.pairingMaxAttempts - _attempts;
      return _json(403, PairingProtocol.error('验证码错误（剩余 $remaining 次机会）'));
    }

    // 5. 签发 token，业务层落库（token + 设备行）成功后才返回
    //    落库失败必须让发起方配对失败，否则会出现单边信任。
    final initiator = PairingProtocol.deviceFromJson(deviceJson);
    final credential = PairingCredential(
      token: _generateToken(),
      pairedAt: DateTime.now(),
    );
    // 验证码一次性使用：无论落库成败，本次码都作废
    exitPairingMode();

    final persist = _onPeerPairedSetter;
    if (persist != null) {
      try {
        await persist(initiator, credential);
      } catch (e, s) {
        AppLogger.e('配对接收方落库失败，拒绝本次配对', e, s);
        return _json(500, PairingProtocol.error('对方保存配对信息失败，请重试'));
      }
    }

    return _json(200, {
      'token': credential.token,
      'pairedAt': credential.pairedAt.millisecondsSinceEpoch ~/ 1000,
      // 回传服务端真实 deviceId：发起方以此为 token 键，避免 mDNS 名不一致
      'deviceId': self?.deviceId,
      if (self?.platform == DevicePlatform.android)
        'pairingFingerprint': ?self?.pairingFingerprint,
    });
  }

  // ---------------- 工具 ----------------

  static shelf.Response _json(int status, Map<String, dynamic> body) =>
      shelf.Response(
        status,
        body: jsonEncode(body),
        headers: {'content-type': 'application/json'},
      );

  /// 256-bit 随机 token（hex）
  static String _generateToken() {
    final rng = Random.secure();
    return List.generate(
      32,
      (_) => rng.nextInt(256),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../../../core/error/exceptions.dart';
import '../../../core/storage/secure_storage.dart';
import '../domain/online_source.dart';
import 'local/keys/online_keys.dart';

enum RemoteKind {
  komga('Komga'),
  kavita('Kavita'),
  webdav('WebDAV');

  const RemoteKind(this.label);
  final String label;
}

bool _lan(String host) {
  final address = InternetAddress.tryParse(host);
  if (address == null) return false;
  if (address.isLoopback) return true;
  final b = address.rawAddress;
  if (b.length != 4) return (b[0] & 0xfe) == 0xfc;
  return b[0] == 10 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
      b[0] == 192 && b[1] == 168;
}

bool validRemoteSegment(String segment) =>
    segment.isNotEmpty &&
    segment != '.' &&
    segment != '..' &&
    !RegExp(
      r'[/\\\x00-\x1f\x7f]|%(?:2e|2f|5c|25)',
      caseSensitive: false,
    ).hasMatch(segment);

Uri remoteAddress(String raw) {
  const invalid = ParseException(message: '请填写书库完整地址，不含账号、查询参数或片段。公网需使用 HTTPS');
  if (raw.length > 1024 || RegExp(r'[\x00-\x1f]').hasMatch(raw)) throw invalid;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      raw.contains('\\') ||
      !(uri.scheme == 'https' || uri.scheme == 'http' && _lan(uri.host))) {
    throw invalid;
  }
  final List<String> parts;
  try {
    parts = uri.pathSegments.toList();
  } on FormatException {
    throw invalid;
  }
  if (parts.isNotEmpty && parts.last.isEmpty) parts.removeLast();
  if (parts.any((e) => !validRemoteSegment(e))) throw invalid;
  final result = parts.isEmpty
      ? uri.replace(path: '/')
      : uri.replace(pathSegments: [...parts, '']);
  if (result.toString().length > 1024) throw invalid;
  return result;
}

/// A manual installation has a stable site ID and a replaceable, opaque
/// reference to a credential. Neither passwords nor usernames go in SQLite.
class RemoteLibrary {
  RemoteLibrary._(this.kind, this.base, this.site, this.slot, this.account);
  final RemoteKind kind;
  final Uri base;
  final OnlineSite site;
  final String slot;
  final String account;

  factory RemoteLibrary.create({
    required RemoteKind kind,
    required String name,
    required String address,
    String username = '',
  }) {
    final rng = Random.secure();
    final slot = List.generate(
      16,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final account = kind == RemoteKind.webdav
        ? sha256.convert(utf8.encode(username.trim())).toString()
        : '';
    return RemoteLibrary.restore({
      'kind': kind.name,
      'name': name,
      'address': address,
      'slot': slot,
      'account': account,
    });
  }

  factory RemoteLibrary.restore(Map<String, dynamic> value) {
    final kind = RemoteKind.values.byName(value['kind'] as String);
    final name = (value['name'] as String).trim();
    final slot = value['slot'] as String;
    final account = value['account'] as String;
    final base = remoteAddress(value['address'] as String);
    if (name.isEmpty ||
        name.length > 48 ||
        RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(name) ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(slot) ||
        (kind != RemoteKind.webdav
            ? account.isNotEmpty
            : !RegExp(r'^[0-9a-f]{64}$').hasMatch(account))) {
      throw const ParseException(message: '请检查书库名称和配置');
    }
    final id = sha256
        .convert(utf8.encode('remote|${kind.name}|$base|$account'))
        .toString()
        .substring(0, 40);
    final site = OnlineSite.fromKey(
      'ext-$id',
      name: name,
      description: '${kind.label} · ${base.authority}',
    );
    return RemoteLibrary._(kind, base, site, slot, account);
  }

  Map<String, String> toJson() => {
    'kind': kind.name,
    'name': site.name,
    'address': base.toString(),
    'slot': slot,
    'account': account,
  };

  List<String> get segments =>
      base.pathSegments.where((s) => s.isNotEmpty).toList();

  bool allows(Uri uri) =>
      uri.scheme == base.scheme &&
      uri.host == base.host &&
      uri.port == base.port &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      uri.path.startsWith(base.path) &&
      uri.pathSegments
          .skip(segments.length)
          .where((p) => p.isNotEmpty)
          .every(validRemoteSegment);

  String get _key => OnlineKeys.remoteCredential(site.key, slot);
  Map<String, String> headers(String value) => kind != RemoteKind.webdav
      ? {'X-API-Key': value}
      : {'Authorization': 'Basic $value'};

  String credential(String username, String secret) {
    if (secret.trim().isEmpty ||
        secret.length > 4096 ||
        secret.contains(RegExp(r'[\r\n]'))) {
      throw const ParseException(message: '请填写有效的密钥或密码');
    }
    if (kind != RemoteKind.webdav) return secret.trim();
    if (username.trim().isEmpty ||
        username.contains(RegExp(r'[:\r\n]')) ||
        sha256.convert(utf8.encode(username.trim())).toString() != account) {
      throw const ParseException(message: '请检查 WebDAV 用户名');
    }
    return base64Encode(utf8.encode('${username.trim()}:$secret'));
  }

  Future<Map<String, String>> readHeaders(SecureStorage storage) async {
    String? credential;
    try {
      credential = await storage.read(_key);
    } catch (_) {
      throw const CacheException(message: '无法读取系统安全存储，请检查设备权限');
    }
    if (credential == null || credential.isEmpty) {
      throw const CacheException(message: '书库凭据缺失，请在漫画源管理中重新连接');
    }
    return headers(credential);
  }

  Future<void> saveCredential(SecureStorage storage, String credential) async {
    try {
      await storage.write(_key, credential);
    } catch (_) {
      throw const CacheException(message: '无法写入系统安全存储，未更改书库配置');
    }
  }

  Future<void> forget(SecureStorage storage) async {
    try {
      await storage.delete(_key);
    } catch (_) {
      throw const CacheException(message: '旧凭据未能从系统安全存储删除，请检查设备权限');
    }
  }
}

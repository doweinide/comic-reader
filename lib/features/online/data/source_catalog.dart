import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/error/exceptions.dart';
import '../domain/online_source.dart';
import 'local/keys/online_keys.dart';
import 'online_http.dart';
import 'online_library.dart';
import 'remote_library.dart';

const _maxBytes = 128 * 1024;
const _invalid = ParseException(message: '请使用版本 1 的漫画源 JSON 配置');
final _hostname = RegExp(
  r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
);

bool _validHost(String host) =>
    host.length <= 253 &&
    _hostname.hasMatch(host) &&
    !const {
      'local',
      'internal',
      'localhost',
      'lan',
      'home',
      'arpa',
    }.contains(host.split('.').last);

Uri sourceAddress(Object? value) {
  final uri =
      value is String &&
          value.length <= 1024 &&
          !RegExp(r'[\s\\\x00-\x1f]').hasMatch(value)
      ? Uri.tryParse(value)
      : null;
  if (uri == null ||
      uri.toString().length > 1024 ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      !_validHost(uri.host) ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const ParseException(message: '请使用公开 HTTPS 域名，地址不能含账号、查询参数或片段');
  }
  return uri;
}

class SourceEntry {
  const SourceEntry._(
    this.site, {
    this.endpoint,
    this.remote,
    this.isStatic = false,
    this.imageHosts = const {},
    this.subscription,
    this.enabled = true,
  });

  final OnlineSite site;
  final Uri? endpoint;
  final RemoteLibrary? remote;
  final bool isStatic;
  final Set<String> imageHosts;
  final Uri? subscription;
  final bool enabled;

  SourceEntry withEnabled(bool value) => SourceEntry._(
    site,
    endpoint: endpoint,
    remote: remote,
    isStatic: isStatic,
    imageHosts: imageHosts,
    subscription: subscription,
    enabled: value,
  );

  factory SourceEntry.library(RemoteLibrary remote) =>
      SourceEntry._(remote.site, endpoint: remote.base, remote: remote);

  factory SourceEntry.parse(Object? raw, Uri? subscription) {
    if (raw is! Json ||
        raw.keys.any(
          (k) => !const {
            'name',
            'baseUrl',
            'catalogUrl',
            'imageHosts',
          }.contains(k),
        ) ||
        raw.containsKey('baseUrl') == raw.containsKey('catalogUrl')) {
      throw _invalid;
    }
    final name = raw['name'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > 48 ||
        RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(name)) {
      throw const ParseException(message: '请填写有效的漫画源名称，最多 48 个字符');
    }
    final isStatic = raw.containsKey('catalogUrl');
    var url = sourceAddress(raw[isStatic ? 'catalogUrl' : 'baseUrl']);
    if (!isStatic && !url.path.endsWith('/')) url = sourceAddress('$url/');
    final extra = raw['imageHosts'] ?? const [];
    if (extra is! List || extra.length > 8) throw _invalid;
    final hosts = {url.host};
    for (final h in extra) {
      if (h is! String || !_validHost(h.toLowerCase())) {
        throw const ParseException(message: '图片域名须填写完整域名，不含通配符、协议或路径');
      }
      hosts.add(h.toLowerCase());
    }
    final identity = sha256
        .convert(utf8.encode('$isStatic|$url'))
        .toString()
        .substring(0, 40);
    final site = OnlineSite.fromKey(
      'ext-$identity',
      name: name.trim(),
      description: url.host,
    );
    return SourceEntry._(
      site,
      endpoint: url,
      isStatic: isStatic,
      imageHosts: Set.unmodifiable(hosts),
      subscription: subscription,
      enabled: false,
    );
  }

  Map<String, Object> toJson() => {
    'enabled': enabled,
    if (remote != null)
      'remote': remote!.toJson()
    else if (endpoint == null)
      'builtin': site.key
    else
      'config': {
        'name': site.name,
        (isStatic ? 'catalogUrl' : 'baseUrl'): endpoint.toString(),
        'imageHosts': imageHosts.where((h) => h != endpoint!.host).toList(),
      },
    if (subscription != null) 'subscription': subscription.toString(),
  };
}

/// Only the local catalog owns enablement and order. A subscription may
/// replace its own entries, never built-ins or a different publisher's rows.
class SourceCatalog {
  SourceCatalog._(Iterable<SourceEntry> rows)
    : entries = List.unmodifiable(rows) {
    if (entries.length > 32) {
      throw const ParseException(message: '最多保留 32 个漫画源');
    }
    final sites = <OnlineSite>{};
    final names = <String>{};
    for (final row in entries) {
      if (!sites.add(row.site) || !names.add(row.site.name.toLowerCase())) {
        throw const ParseException(message: '漫画源地址或名称重复，请核对已安装的来源');
      }
    }
    if (!sites.containsAll(OnlineSite.builtins)) throw _invalid;
  }

  final List<SourceEntry> entries;
  List<OnlineSite> get active => [
    for (final row in entries)
      if (row.enabled) row.site,
  ];
  Set<Uri> get subscriptions => {for (final row in entries) ?row.subscription};
  SourceEntry? find(OnlineSite site) =>
      entries.where((r) => r.site == site).firstOrNull;

  SourceEntry requireActive(OnlineSite site) {
    final row = find(site);
    if (row == null || !row.enabled) {
      throw const ServerException(message: '漫画源已停用或移除，请在漫画源管理中重新启用');
    }
    return row;
  }

  static Future<SourceCatalog> load(OnlineDatabase db) async {
    final saved = await db.appSettingDao.get(OnlineKeys.sources);
    if (saved == null) {
      return SourceCatalog._(OnlineSite.builtins.map(SourceEntry._));
    }
    final rows = jsonDecode(saved) as List;
    return SourceCatalog._(
      rows.map((row) {
        final entry = row['remote'] != null
            ? SourceEntry.library(RemoteLibrary.restore(row['remote'] as Json))
            : row['builtin'] != null
            ? SourceEntry._(
                OnlineSite.builtins.firstWhere((s) => s.key == row['builtin']),
              )
            : SourceEntry.parse(
                row['config'],
                row['subscription'] == null
                    ? null
                    : sourceAddress(row['subscription']),
              );
        return entry.withEnabled(row['enabled'] as bool);
      }),
    );
  }

  Future<void> save(OnlineDatabase db) =>
      db.appSettingDao.set(OnlineKeys.sources, jsonEncode(entries));

  SourceCatalog connect(RemoteLibrary library) {
    final entry = SourceEntry.library(library);
    return SourceCatalog._([
      for (final existing in entries)
        if (existing.site == entry.site) entry else existing,
      if (find(entry.site) == null) entry,
    ]);
  }

  SourceCatalog toggle(OnlineSite site, bool enabled) => SourceCatalog._(
    entries.map((row) => row.site == site ? row.withEnabled(enabled) : row),
  );

  SourceCatalog move(int index, int to) {
    final rows = entries.toList();
    final row = rows.removeAt(index);
    rows.insert(to, row);
    return SourceCatalog._(rows);
  }

  SourceCatalog remove(SourceEntry entry) => SourceCatalog._(
    entries.where(
      (row) => entry.subscription != null
          ? row.subscription != entry.subscription
          : row.site != entry.site,
    ),
  );

  SourceCatalog paste(String text) {
    if (text.length > _maxBytes || utf8.encode(text).length > _maxBytes) {
      throw const ParseException(message: '漫画源配置不能超过 128 KB');
    }
    try {
      return merge(jsonDecode(text));
    } on FormatException {
      throw _invalid;
    }
  }

  Future<SourceCatalog> subscribe(Uri uri, OnlineHttp http) async =>
      merge(await http.json(uri, limit: _maxBytes), subscription: uri);

  SourceCatalog merge(Object? document, {Uri? subscription}) {
    if (subscription != null) sourceAddress(subscription.toString());
    if (document is! Json ||
        document['version'] != 1 ||
        document.keys.any((k) => k != 'version' && k != 'sources')) {
      throw _invalid;
    }
    final rows = document['sources'];
    if (rows is! List || rows.isEmpty || rows.length > 30) throw _invalid;
    final updates = <OnlineSite, SourceEntry>{};
    for (final item in rows) {
      final entry = SourceEntry.parse(item, subscription);
      if (updates.containsKey(entry.site)) throw _invalid;
      updates[entry.site] = entry;
    }
    final result = <SourceEntry>[];
    for (final old in entries) {
      if (old.remote != null ||
          old.subscription != subscription ||
          old.endpoint == null) {
        result.add(old);
        continue;
      }
      final entry = updates.remove(old.site);
      if (entry != null) {
        // New image hosts require an explicit opt-in, even on refresh.
        result.add(
          entry.withEnabled(
            old.enabled && old.imageHosts.containsAll(entry.imageHosts),
          ),
        );
      } else if (subscription == null) {
        result.add(old);
      }
    }
    return SourceCatalog._([...result, ...updates.values]);
  }
}

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../../../core/database/app_database.dart';

/// Records the classification of private incoming content across restarts.
///
/// This contains no password or authorization. A completed or resumed transfer
/// must still be registered as private when its source is currently unavailable.
class PrivateTransferRegistry {
  const PrivateTransferRegistry(this._db);

  final AppDatabase _db;

  static String _digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  static String _comicPrefix(String comicSyncKey) =>
      'sync_private_source_v1_${_digest(comicSyncKey)}_';

  Future<void> markPrivate(String deviceId, String comicSyncKey) => _db
      .appSettingDao
      .set('${_comicPrefix(comicSyncKey)}${_digest(deviceId)}', 'true');

  /// An explicit release supersedes a previous authorized private transfer.
  Future<void> forget(String comicSyncKey) async {
    final prefix = _comicPrefix(comicSyncKey);
    await (_db.delete(
      _db.appSettings,
    )..where((row) => row.key.isBetweenValues(prefix, '$prefix\u007f'))).go();
  }

  Future<bool> isPrivateOnDevice(String deviceId, String comicSyncKey) async =>
      await _db.appSettingDao.get(
        '${_comicPrefix(comicSyncKey)}${_digest(deviceId)}',
      ) ==
      'true';

  /// Batch filter for a status page, including books whose transfer is still
  /// in progress and therefore has no comic row yet.
  Future<Set<String>> privateAmong(Iterable<String> comicKeys) async {
    final byPrefix = {
      for (final key in comicKeys.toSet()) _comicPrefix(key): key,
    };
    if (byPrefix.isEmpty) return {};
    final settings = _db.appSettings;
    final ranges = byPrefix.keys.map(
      (prefix) => settings.key.isBetweenValues(prefix, '$prefix\u007f'),
    );
    final query = _db.selectOnly(settings)
      ..addColumns([settings.key])
      ..where(Expression.or(ranges) & settings.value.equals('true'));
    final hidden = <String>{};
    for (final row in await query.get()) {
      final key = row.read(settings.key)!;
      final comic = byPrefix[key.substring(0, key.lastIndexOf('_') + 1)];
      if (comic != null) hidden.add(comic);
    }
    return hidden;
  }

  /// A private source always wins when different peers share a comic key.
  /// Reconnecting to a public source never silently reveals existing content.
  Future<bool> isPrivate(String comicSyncKey) async {
    final rows = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.like('${_comicPrefix(comicSyncKey)}%'))).get();
    return rows.any((row) => row.value == 'true');
  }
}

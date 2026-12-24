import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../domain/automatic_backup.dart';
import '../domain/library_backup.dart';
import 'library_backup_service.dart';

/// Local metadata snapshots. Scheduling runs only while the app is active;
/// system background execution and external directory grants are not assumed.
class AutomaticBackupService {
  AutomaticBackupService(
    this._db,
    this._metadata,
    this._directory, {
    this.debounce = const Duration(seconds: 3),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  static const optionsKey = 'automatic_backup_options_v1';
  static const statusKey = 'automatic_backup_status_v1';
  static final _ownedName = RegExp(r'^metadata-\d+-[a-f0-9]{16}\.json$');
  final AppDatabase _db;
  final LibraryBackupService _metadata;
  final Directory _directory;
  final Duration debounce;
  final DateTime Function() _clock;
  final _changes = StreamController<AutomaticBackupState>.broadcast();
  StreamSubscription<Object?>? _databaseSub;
  StreamSubscription<Object?>? _settingsSub;
  Timer? _debounceTimer;
  Timer? _intervalTimer;
  Future<void> _tail = Future.value();
  Future<void>? _starting;
  Future<void>? _closing;
  AutomaticBackupState _state = const AutomaticBackupState();
  bool _disposed = false;
  bool _active = true;
  bool _dirty = true;
  String? _lastDigest;
  AutomaticBackupState get state => _state;
  Stream<AutomaticBackupState> get changes => _changes.stream;

  Future<void> start() {
    if (_disposed) return Future.value();
    return _starting ??= _start();
  }

  Future<void> _start() async {
    AutomaticBackupOptions options = const AutomaticBackupOptions();
    try {
      final raw = await _db.appSettingDao.get(optionsKey);
      if (raw != null) {
        options = AutomaticBackupOptions.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {
      /* Corrupt scheduling settings never enable background writes. */
    }
    if (_disposed) return;
    DateTime? lastSuccess;
    String? error;
    try {
      final raw = await _db.appSettingDao.get(statusKey);
      if (raw != null) {
        final status = jsonDecode(raw) as Map<String, dynamic>;
        lastSuccess = DateTime.tryParse(status['lastSuccess'] as String? ?? '');
        error = status['error'] as String?;
      }
    } catch (_) {}
    if (_disposed) return;
    _publish(
      AutomaticBackupState(
        options: options,
        lastSuccess: lastSuccess,
        error: error,
      ),
    );
    await _refreshEntries();
    if (_disposed) return;
    if (options.enabled) _listenForChanges();
    _restartTimer();
    if (options.enabled) _schedule();
  }

  void _listenForChanges() {
    if (_databaseSub != null || _disposed) return;
    _databaseSub = _db
        .tableUpdates(
          TableUpdateQuery.onAllTables([
            _db.comics,
            _db.chapters,
            _db.readingProgresses,
            _db.comicFavoritePages,
            _db.tags,
            _db.comicTags,
            _db.collections,
            _db.collectionComics,
          ]),
        )
        .listen((_) => notifyChanged(), onError: _onObservationError);
    // Compare only backup-relevant preferences so status/retention writes do not
    // cause an endless backup loop through the shared settings table.
    final query = _db.select(_db.appSettings)
      ..where(
        (t) =>
            t.key.equals('reader_config') |
            t.key.like('reader_config_comic_%') |
            t.key.like('reader_pairing_v1_%') |
            t.key.like('library_bookmark_v1_%'),
      );
    _settingsSub = query
        .watch()
        .map((rows) {
          final values = {
            for (final row in rows)
              row.key: sha256.convert(utf8.encode(row.value)).toString(),
          };
          final keys = values.keys.toList()..sort();
          return jsonEncode({for (final key in keys) key: values[key]});
        })
        .distinct()
        .listen((_) => notifyChanged(), onError: _onObservationError);
  }

  void _onObservationError(Object error, StackTrace stack) {
    if (_disposed) return;
    _publish(
      AutomaticBackupState(
        options: _state.options,
        entries: _state.entries,
        lastSuccess: _state.lastSuccess,
        error: '监听备份变更失败：$error',
        busy: _state.busy,
      ),
    );
  }

  Future<void> _stopListening() async {
    final database = _databaseSub;
    final settings = _settingsSub;
    _databaseSub = null;
    _settingsSub = null;
    // Mark both listeners canceled before awaiting either cleanup. The owning
    // database may itself start closing during provider disposal.
    final databaseCancellation = database?.cancel();
    final settingsCancellation = settings?.cancel();
    await Future.wait<void>([?databaseCancellation, ?settingsCancellation]);
  }

  void _publish(AutomaticBackupState value) {
    if (_disposed) return;
    _state = value;
    _changes.add(value);
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _tail.then((_) {
      if (_disposed) throw StateError('备份服务已关闭');
      return action();
    });
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> configure(AutomaticBackupOptions options) async {
    await start();
    if (_disposed) return;
    return _enqueue(() async {
      final checked = AutomaticBackupOptions.fromJson(options.toJson());
      await _db.appSettingDao.set(optionsKey, jsonEncode(checked.toJson()));
      if (_disposed) return;
      _publish(
        AutomaticBackupState(
          options: checked,
          entries: _state.entries,
          lastSuccess: _state.lastSuccess,
          error: _state.error,
        ),
      );
      if (checked.enabled) {
        _listenForChanges();
      } else {
        await _stopListening();
        if (_disposed) return;
      }
      _restartTimer();
      await _prune();
      if (_disposed) return;
      if (checked.enabled) {
        _dirty = true;
        _schedule();
      }
    });
  }

  void setActive(bool active) {
    if (_disposed) return;
    _active = active;
    _restartTimer();
    if (active && _dirty) _schedule();
  }

  void notifyChanged() {
    if (_disposed) return;
    _dirty = true;
    _schedule();
  }

  void _restartTimer() {
    _intervalTimer?.cancel();
    _intervalTimer = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    if (_disposed || !_active || !_state.options.enabled) return;
    _intervalTimer = Timer.periodic(
      Duration(minutes: _state.options.intervalMinutes),
      (_) {
        _dirty = true;
        _schedule();
      },
    );
  }

  void _schedule() {
    _debounceTimer?.cancel();
    if (_disposed || !_active || !_state.options.enabled) return;
    _debounceTimer = Timer(debounce, () {
      _debounceTimer = null;
      unawaited(
        _enqueue(() async {
          if (!_active || !_state.options.enabled || !_dirty) return;
          try {
            await _create(force: false);
          } catch (_) {
            /* State retains failure for the settings UI. */
          }
        }),
      );
    });
  }

  Future<AutomaticBackupEntry?> createNow() async {
    await start();
    if (_disposed) return null;
    return _enqueue(() => _create(force: true));
  }

  LibraryBackup _visibleSnapshot(LibraryBackup backup) {
    if (_state.options.includePrivate) return backup;
    final public = backup.comics.where((c) => c['private'] != true).toList();
    final tags = {
      for (final comic in public) ...(comic['tags'] as List).cast<String>(),
    };
    final collections = {
      for (final comic in public)
        ...(comic['collections'] as List).cast<String>(),
    };
    return LibraryBackup.parse(
      jsonEncode({
        ...backup.data,
        'comics': public,
        'tags': tags.toList(),
        'collections': collections.toList(),
      }),
    );
  }

  String _digest(LibraryBackup backup) => sha256
      .convert(utf8.encode(jsonEncode({...backup.data}..remove('createdAt'))))
      .toString();

  Future<AutomaticBackupEntry?> _create({required bool force}) async {
    _publish(
      AutomaticBackupState(
        options: _state.options,
        entries: _state.entries,
        lastSuccess: _state.lastSuccess,
        error: _state.error,
        busy: true,
      ),
    );
    try {
      _dirty = false;
      final snapshot = _visibleSnapshot(
        await (_state.options.includePrivate
            ? _metadata.export()
            : _metadata.exportPublic()),
      );
      if (_disposed) return null;
      final digest = _digest(snapshot);
      if (_lastDigest == null && _state.entries.isNotEmpty) {
        try {
          _lastDigest = _digest(await read(_state.entries.first));
        } catch (_) {}
      }
      if (_disposed) return null;
      if (!force && digest == _lastDigest) return null;
      final encoded = snapshot.encode();
      final bytes = utf8.encode(encoded);
      if (bytes.length > LibraryBackup.maxBytes) {
        throw const FormatException('备份超过 32 MiB 限制');
      }
      await _directory.create(recursive: true);
      if (_disposed) return null;
      final now = _clock().toUtc();
      final name =
          'metadata-${now.microsecondsSinceEpoch}-${digest.substring(0, 16)}.json';
      final temporary = await _directory.createTemp('.pending-');
      try {
        if (_disposed) return null;
        final file = File('${temporary.path}/snapshot.json');
        await file.writeAsBytes(bytes, flush: true);
        if (_disposed) return null;
        await file.rename('${_directory.path}/$name');
      } finally {
        if (await temporary.exists()) await temporary.delete(recursive: true);
      }
      if (_disposed) return null;
      _lastDigest = digest;
      await _db.appSettingDao.set(
        statusKey,
        jsonEncode({'lastSuccess': now.toIso8601String(), 'error': null}),
      );
      if (_disposed) return null;
      _publish(
        AutomaticBackupState(
          options: _state.options,
          entries: _state.entries,
          lastSuccess: now,
          busy: true,
        ),
      );
      await _prune();
      if (_disposed) return null;
      return AutomaticBackupEntry(
        name: name,
        createdAt: now,
        bytes: bytes.length,
      );
    } catch (error) {
      _dirty = true;
      if (_disposed) rethrow;
      await _db.appSettingDao.set(
        statusKey,
        jsonEncode({
          'lastSuccess': _state.lastSuccess?.toUtc().toIso8601String(),
          'error': '$error',
        }),
      );
      _publish(
        AutomaticBackupState(
          options: _state.options,
          entries: _state.entries,
          lastSuccess: _state.lastSuccess,
          error: '$error',
        ),
      );
      rethrow;
    } finally {
      _publish(
        AutomaticBackupState(
          options: _state.options,
          entries: _state.entries,
          lastSuccess: _state.lastSuccess,
          error: _state.error,
        ),
      );
    }
  }

  Future<List<AutomaticBackupEntry>> _entries() async {
    if (_disposed) return [];
    if (!await _directory.exists()) return [];
    if (_disposed) return [];
    final entries = <AutomaticBackupEntry>[];
    await for (final entity in _directory.list(followLinks: false)) {
      if (_disposed) return [];
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!_ownedName.hasMatch(name)) continue;
      final timestamp = int.tryParse(name.split('-')[1]);
      if (timestamp == null) continue;
      final stat = await entity.stat();
      if (_disposed) return [];
      entries.add(
        AutomaticBackupEntry(
          name: name,
          createdAt: DateTime.fromMicrosecondsSinceEpoch(
            timestamp,
            isUtc: true,
          ),
          bytes: stat.size,
        ),
      );
    }
    entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  Future<void> _refreshEntries() async {
    final entries = await _entries();
    if (_disposed) return;
    _publish(
      AutomaticBackupState(
        options: _state.options,
        entries: entries,
        lastSuccess: _state.lastSuccess,
        error: _state.error,
        busy: _state.busy,
      ),
    );
  }

  Future<void> _prune() async {
    final entries = await _entries();
    if (_disposed) return;
    var count = 0;
    var bytes = 0;
    for (final entry in entries) {
      if (_disposed) return;
      if (count >= _state.options.maxCount ||
          bytes + entry.bytes > _state.options.maxMiB * 1024 * 1024) {
        await File('${_directory.path}/${entry.name}').delete();
      } else {
        count++;
        bytes += entry.bytes;
      }
    }
    await _refreshEntries();
  }

  File _file(AutomaticBackupEntry entry) {
    if (!_ownedName.hasMatch(entry.name)) {
      throw const FormatException('无效的本地备份文件');
    }
    return File('${_directory.path}/${entry.name}');
  }

  Future<LibraryBackup> read(AutomaticBackupEntry entry) async {
    if (_disposed) throw StateError('备份服务已关闭');
    final file = _file(entry);
    if ((await file.stat()).size > LibraryBackup.maxBytes) {
      throw const FormatException('备份超过 32 MiB 限制');
    }
    if (_disposed) throw StateError('备份服务已关闭');
    final value = await file.readAsString();
    if (_disposed) throw StateError('备份服务已关闭');
    return LibraryBackup.parse(value);
  }

  Future<void> delete(AutomaticBackupEntry entry) => _enqueue(() async {
    await _file(entry).delete();
    if (_disposed) return;
    _lastDigest = null;
    await _refreshEntries();
  });

  Future<void> dispose() => _closing ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    _debounceTimer?.cancel();
    _intervalTimer?.cancel();
    await _stopListening();
    await _tail;
    await _changes.close();
  }
}

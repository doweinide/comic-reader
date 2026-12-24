import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../files/domain/utils/comic_file_rules.dart';
import '../../../../core/database/app_database.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../sync/metadata/domain/sync_event_sink.dart';
import '../../domain/contracts/comic_source.dart';
import '../../domain/contracts/reader_engine.dart';
import '../../domain/entities/reader_config.dart';
import '../../domain/entities/reader_keyboard.dart';
import '../datasources/archive_comic_source.dart';
import '../datasources/folder_comic_source.dart';

/// [ReaderEngine] 实现：按章节路径形态分发数据源
///
/// - `.zip` / `.cbz` → [ArchiveComicSource]（Phase 6：随机 entry 读取；
///   Android SAF 路径先经 [FileSystemService.cacheFile] 物化）
/// - 其他（目录）→ [FolderComicSource]
class ReaderEngineImpl implements ReaderEngine {
  ReaderEngineImpl(this._fileSystem);

  final FileSystemService _fileSystem;

  @override
  ComicSource sourceFor(String chapterPath) {
    if (ComicFileRules.isArchivePath(chapterPath)) {
      return ArchiveComicSource(localize: _fileSystem.cacheFile);
    }
    return FolderComicSource(_fileSystem);
  }
}

/// 阅读器配置存储（app_settings KV，JSON 编码）
///
/// 两层结构（任务清单「阅读设置层级」）：
/// - 全局默认：`reader_config`
/// - 漫画级覆盖：`reader_config_comic_{id}`（存在即优先）
class ReaderConfigLocalDataSource {
  ReaderConfigLocalDataSource(this._db, {this.events, this.globalDefaults});

  /// An isolated catalog may share global preferences, never local comic IDs.
  final ReaderConfigLocalDataSource? globalDefaults;

  static const globalKey = 'reader_config';
  static const comicKeyPrefix = 'reader_config_comic_';
  static const pairingKeyPrefix = 'reader_pairing_v1_';

  static String configKey(int? comicId) =>
      comicId == null ? globalKey : '$comicKeyPrefix$comicId';

  static String pairingKey(int comicId, int chapterId) =>
      '$pairingKeyPrefix${comicId}_$chapterId';

  final AppDatabase _db;
  final SyncEventSink? events;
  Future<void> _pairingWrites = Future<void>.value();

  /// 加载配置：[comicId] 非空时优先漫画级覆盖。
  Future<ReaderConfig> load({int? comicId}) async =>
      (await loadSnapshot(comicId: comicId)).config;

  Future<({ReaderConfig config, bool hasComicOverride})> loadSnapshot({
    int? comicId,
  }) async => _effectiveConfig(await _readRawConfig(comicId));

  Stream<({ReaderConfig config, bool hasComicOverride})> watch({
    int? comicId,
  }) => _watchSettings(() => _readRawConfig(comicId))
      .distinct()
      .map(_effectiveConfig)
      .distinct(
        (a, b) =>
            a.hasComicOverride == b.hasComicOverride &&
            jsonEncode(a.config.toJson()) == jsonEncode(b.config.toJson()),
      );

  Future<(String?, String?)> _readRawConfig(int? comicId) async {
    if (globalDefaults case final global?) {
      return (
        comicId == null
            ? null
            : await _db.appSettingDao.get(configKey(comicId)),
        await global._db.appSettingDao.get(globalKey),
      );
    }
    final comicKey = comicId == null ? null : configKey(comicId);
    final rows = await (_db.select(
      _db.appSettings,
    )..where((row) => row.key.isIn([globalKey, ?comicKey]))).get();
    final values = {for (final row in rows) row.key: row.value};
    return (values[comicKey], values[globalKey]);
  }

  static ({ReaderConfig config, bool hasComicOverride}) _effectiveConfig(
    (String?, String?) raw,
  ) {
    final override = decodeConfig(raw.$1);
    return (
      config: override ?? decodeConfig(raw.$2) ?? const ReaderConfig(),
      hasComicOverride: override != null,
    );
  }

  /// 保存配置：[comicId] 为空时写全局，否则写漫画级覆盖
  Future<void> save(
    ReaderConfig config, {
    int? comicId,
    bool emitEvent = true,
  }) => comicId == null && globalDefaults != null
      ? globalDefaults!.save(config, emitEvent: emitEvent)
      : _db.transaction(() async {
          final key = configKey(comicId);
          final value = jsonEncode(config.toJson());
          if (await _db.appSettingDao.get(key) == value) return;
          await _db.appSettingDao.set(key, value);
          if (emitEvent) {
            await events?.recordReaderConfig(comicId: comicId, config: config);
          }
        });

  /// 只写全局键位，在同一事务内保留其他阅读偏好。
  Future<void> saveGlobalKeyboard(ReaderKeyboardMapping keyboard) =>
      _db.transaction(() async {
        final config = await load();
        if (config.keyboard.overrides.isEmpty && keyboard.overrides.isEmpty) {
          return;
        }
        await save(config.copyWith(keyboard: keyboard));
      });

  /// 删除漫画级覆盖（回退全局）
  Future<void> resetComic(int comicId) => _db.transaction(() async {
    if (await _db.appSettingDao.remove(configKey(comicId)) > 0) {
      await events?.recordReaderConfig(comicId: comicId, config: null);
    }
  });

  /// 是否存在漫画级覆盖
  Future<bool> hasComicOverride(int comicId) async =>
      await _db.appSettingDao.get(configKey(comicId)) != null;

  /// 章节手动配对起点独立于阅读配置；读取等待本实例已排入的写操作。
  Future<Set<String>> loadPairingStarts(int comicId, int chapterId) async {
    await _pairingWrites;
    return decodePairingStarts(
      await _db.appSettingDao.get(pairingKey(comicId, chapterId)),
    );
  }

  Stream<Set<String>> watchPairingStarts(int comicId, int chapterId) =>
      _watchSettings(
        () => _db.appSettingDao.get(pairingKey(comicId, chapterId)),
      ).distinct().map(
        (raw) => Set<String>.unmodifiable(decodePairingStarts(raw)),
      );

  // Read after subscribing so a commit racing the initial lookup is observed.
  // Coalesce table updates while a read is in flight, including crop cache writes.
  Stream<T> _watchSettings<T>(Future<T> Function() read) => Stream.multi((out) {
    var dirty = false;
    var reading = false;
    var closed = false;

    Future<void> refresh() async {
      dirty = true;
      if (reading) return;
      reading = true;
      while (dirty && !closed) {
        dirty = false;
        try {
          final value = await read();
          if (!dirty && !closed) out.add(value);
        } catch (error, stack) {
          if (!dirty && !closed) out.addError(error, stack);
        }
      }
      reading = false;
    }

    final subscription = _db
        .tableUpdates(TableUpdateQuery.onTable(_db.appSettings))
        .listen(
          (_) => unawaited(refresh()),
          onError: out.addError,
          onDone: () {
            closed = true;
            out.close();
          },
        );
    final shared = globalDefaults?._db;
    final defaults = shared
        ?.tableUpdates(TableUpdateQuery.onTable(shared.appSettings))
        .listen((_) => unawaited(refresh()), onError: out.addError);
    out.onCancel = () async {
      closed = true;
      await defaults?.cancel();
      await subscription.cancel();
    };
    unawaited(refresh());
  });

  /// 保存完整源文件标识（压缩包 entry 或目录文件名），不使用物理页码。
  Future<Set<String>> setPairingStart(
    int comicId,
    int chapterId,
    String sourceKey,
    bool enabled,
  ) => _enqueuePairingWrite(
    () => _db.transaction(() async {
      final key = pairingKey(comicId, chapterId);
      final starts = decodePairingStarts(await _db.appSettingDao.get(key));
      if (sourceKey.isNotEmpty &&
          (enabled ? starts.add(sourceKey) : starts.remove(sourceKey))) {
        await savePairingStarts(comicId, chapterId, starts);
      }
      return Set<String>.unmodifiable(starts);
    }),
  );

  Future<void> savePairingStarts(
    int comicId,
    int chapterId,
    Set<String> starts, {
    bool emitEvent = true,
  }) => _db.transaction(() async {
    final key = pairingKey(comicId, chapterId);
    if (starts.isEmpty) {
      if (await _db.appSettingDao.remove(key) == 0) return;
    } else {
      final sorted = starts.toList()..sort();
      final value = jsonEncode({'sourceKeys': sorted});
      if (await _db.appSettingDao.get(key) == value) return;
      await _db.appSettingDao.set(key, value);
    }
    if (emitEvent) {
      await events?.recordReaderPairing(
        comicId: comicId,
        chapterId: chapterId,
        sourceKeys: starts,
      );
    }
  });

  Future<void> resetPairingStarts(int comicId, int chapterId) =>
      _enqueuePairingWrite(
        () => savePairingStarts(comicId, chapterId, const {}),
      );

  static Set<String> decodePairingStarts(String? raw) {
    if (raw == null) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      final keys = decoded is Map<String, dynamic>
          ? decoded['sourceKeys']
          : null;
      if (keys is! List) return <String>{};
      return keys.whereType<String>().where((key) => key.isNotEmpty).toSet();
    } on FormatException {
      return <String>{};
    }
  }

  static ReaderConfig? decodeConfig(String? raw) {
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return ReaderConfig.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  /// 读改写串行执行；失败仍交给调用方，队尾恢复后可继续处理后续操作。
  Future<T> _enqueuePairingWrite<T>(Future<T> Function() write) {
    final result = _pairingWrites.then((_) => write());
    _pairingWrites = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }
}

/// 自动裁边缓存（持久化到 app_settings）
///
/// key 粒度：章节路径 + 页码。
/// 命中 null 也会缓存，避免每次重新扫描原图。
class ReaderCropCacheLocalDataSource {
  ReaderCropCacheLocalDataSource(this._db);

  static const String _keyPrefix = 'reader_crop_v1_';

  final AppDatabase _db;

  String _keyOf(String chapterPath, int pageIndex) {
    final encoded = base64Url.encode(utf8.encode(chapterPath));
    return '$_keyPrefix${encoded}_$pageIndex';
  }

  Future<Map<String, dynamic>?> loadRaw(
    String chapterPath,
    int pageIndex,
  ) async {
    final raw = await _db.appSettingDao.get(_keyOf(chapterPath, pageIndex));
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic> ? json : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRect(
    String chapterPath,
    int pageIndex, {
    required double left,
    required double top,
    required double right,
    required double bottom,
  }) => _db.appSettingDao.set(
    _keyOf(chapterPath, pageIndex),
    jsonEncode({'hit': true, 'l': left, 't': top, 'r': right, 'b': bottom}),
  );

  Future<void> saveMiss(String chapterPath, int pageIndex) => _db.appSettingDao
      .set(_keyOf(chapterPath, pageIndex), jsonEncode({'hit': false}));
}

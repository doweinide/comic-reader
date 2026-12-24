// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
mixin _$LibraryRootDaoMixin on DatabaseAccessor<AppDatabase> {
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  LibraryRootDaoManager get managers => LibraryRootDaoManager(this);
}

class LibraryRootDaoManager {
  final _$LibraryRootDaoMixin _db;
  LibraryRootDaoManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
}

mixin _$ComicDaoMixin on DatabaseAccessor<AppDatabase> {
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $ChaptersTable get chapters => attachedDatabase.chapters;
  ComicDaoManager get managers => ComicDaoManager(this);
}

class ComicDaoManager {
  final _$ComicDaoMixin _db;
  ComicDaoManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db.attachedDatabase, _db.chapters);
}

mixin _$ChapterDaoMixin on DatabaseAccessor<AppDatabase> {
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $ChaptersTable get chapters => attachedDatabase.chapters;
  ChapterDaoManager get managers => ChapterDaoManager(this);
}

class ChapterDaoManager {
  final _$ChapterDaoMixin _db;
  ChapterDaoManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db.attachedDatabase, _db.chapters);
}

mixin _$ReadingProgressDaoMixin on DatabaseAccessor<AppDatabase> {
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $ChaptersTable get chapters => attachedDatabase.chapters;
  $ReadingProgressesTable get readingProgresses =>
      attachedDatabase.readingProgresses;
  ReadingProgressDaoManager get managers => ReadingProgressDaoManager(this);
}

class ReadingProgressDaoManager {
  final _$ReadingProgressDaoMixin _db;
  ReadingProgressDaoManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db.attachedDatabase, _db.chapters);
  $$ReadingProgressesTableTableManager get readingProgresses =>
      $$ReadingProgressesTableTableManager(
        _db.attachedDatabase,
        _db.readingProgresses,
      );
}

mixin _$DeviceDaoMixin on DatabaseAccessor<AppDatabase> {
  $DevicesTable get devices => attachedDatabase.devices;
  DeviceDaoManager get managers => DeviceDaoManager(this);
}

class DeviceDaoManager {
  final _$DeviceDaoMixin _db;
  DeviceDaoManager(this._db);
  $$DevicesTableTableManager get devices =>
      $$DevicesTableTableManager(_db.attachedDatabase, _db.devices);
}

mixin _$AppSettingDaoMixin on DatabaseAccessor<AppDatabase> {
  $AppSettingsTable get appSettings => attachedDatabase.appSettings;
  AppSettingDaoManager get managers => AppSettingDaoManager(this);
}

class AppSettingDaoManager {
  final _$AppSettingDaoMixin _db;
  AppSettingDaoManager(this._db);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db.attachedDatabase, _db.appSettings);
}

mixin _$FileReferenceDaoMixin on DatabaseAccessor<AppDatabase> {
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $ChaptersTable get chapters => attachedDatabase.chapters;
  $FileReferencesTable get fileReferences => attachedDatabase.fileReferences;
  FileReferenceDaoManager get managers => FileReferenceDaoManager(this);
}

class FileReferenceDaoManager {
  final _$FileReferenceDaoMixin _db;
  FileReferenceDaoManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db.attachedDatabase, _db.chapters);
  $$FileReferencesTableTableManager get fileReferences =>
      $$FileReferencesTableTableManager(
        _db.attachedDatabase,
        _db.fileReferences,
      );
}

mixin _$TagDaoMixin on DatabaseAccessor<AppDatabase> {
  $TagsTable get tags => attachedDatabase.tags;
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $ComicTagsTable get comicTags => attachedDatabase.comicTags;
  TagDaoManager get managers => TagDaoManager(this);
}

class TagDaoManager {
  final _$TagDaoMixin _db;
  TagDaoManager(this._db);
  $$TagsTableTableManager get tags =>
      $$TagsTableTableManager(_db.attachedDatabase, _db.tags);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$ComicTagsTableTableManager get comicTags =>
      $$ComicTagsTableTableManager(_db.attachedDatabase, _db.comicTags);
}

mixin _$CollectionDaoMixin on DatabaseAccessor<AppDatabase> {
  $CollectionsTable get collections => attachedDatabase.collections;
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $CollectionComicsTable get collectionComics =>
      attachedDatabase.collectionComics;
  CollectionDaoManager get managers => CollectionDaoManager(this);
}

class CollectionDaoManager {
  final _$CollectionDaoMixin _db;
  CollectionDaoManager(this._db);
  $$CollectionsTableTableManager get collections =>
      $$CollectionsTableTableManager(_db.attachedDatabase, _db.collections);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$CollectionComicsTableTableManager get collectionComics =>
      $$CollectionComicsTableTableManager(
        _db.attachedDatabase,
        _db.collectionComics,
      );
}

mixin _$ComicFavoritePageDaoMixin on DatabaseAccessor<AppDatabase> {
  $LibraryRootsTable get libraryRoots => attachedDatabase.libraryRoots;
  $ComicsTable get comics => attachedDatabase.comics;
  $ChaptersTable get chapters => attachedDatabase.chapters;
  $ComicFavoritePagesTable get comicFavoritePages =>
      attachedDatabase.comicFavoritePages;
  ComicFavoritePageDaoManager get managers => ComicFavoritePageDaoManager(this);
}

class ComicFavoritePageDaoManager {
  final _$ComicFavoritePageDaoMixin _db;
  ComicFavoritePageDaoManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db.attachedDatabase, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db.attachedDatabase, _db.comics);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db.attachedDatabase, _db.chapters);
  $$ComicFavoritePagesTableTableManager get comicFavoritePages =>
      $$ComicFavoritePagesTableTableManager(
        _db.attachedDatabase,
        _db.comicFavoritePages,
      );
}

mixin _$SyncEventDaoMixin on DatabaseAccessor<AppDatabase> {
  $SyncEventsTable get syncEvents => attachedDatabase.syncEvents;
  SyncEventDaoManager get managers => SyncEventDaoManager(this);
}

class SyncEventDaoManager {
  final _$SyncEventDaoMixin _db;
  SyncEventDaoManager(this._db);
  $$SyncEventsTableTableManager get syncEvents =>
      $$SyncEventsTableTableManager(_db.attachedDatabase, _db.syncEvents);
}

mixin _$SyncCursorDaoMixin on DatabaseAccessor<AppDatabase> {
  $SyncCursorsTable get syncCursors => attachedDatabase.syncCursors;
  SyncCursorDaoManager get managers => SyncCursorDaoManager(this);
}

class SyncCursorDaoManager {
  final _$SyncCursorDaoMixin _db;
  SyncCursorDaoManager(this._db);
  $$SyncCursorsTableTableManager get syncCursors =>
      $$SyncCursorsTableTableManager(_db.attachedDatabase, _db.syncCursors);
}

mixin _$SyncConflictDaoMixin on DatabaseAccessor<AppDatabase> {
  $SyncConflictsTable get syncConflicts => attachedDatabase.syncConflicts;
  SyncConflictDaoManager get managers => SyncConflictDaoManager(this);
}

class SyncConflictDaoManager {
  final _$SyncConflictDaoMixin _db;
  SyncConflictDaoManager(this._db);
  $$SyncConflictsTableTableManager get syncConflicts =>
      $$SyncConflictsTableTableManager(_db.attachedDatabase, _db.syncConflicts);
}

mixin _$TransferTaskDaoMixin on DatabaseAccessor<AppDatabase> {
  $TransferTasksTable get transferTasks => attachedDatabase.transferTasks;
  TransferTaskDaoManager get managers => TransferTaskDaoManager(this);
}

class TransferTaskDaoManager {
  final _$TransferTaskDaoMixin _db;
  TransferTaskDaoManager(this._db);
  $$TransferTasksTableTableManager get transferTasks =>
      $$TransferTasksTableTableManager(_db.attachedDatabase, _db.transferTasks);
}

class $LibraryRootsTable extends LibraryRoots
    with TableInfo<$LibraryRootsTable, LibraryRootRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LibraryRootsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _enabledMeta = const VerificationMeta(
    'enabled',
  );
  @override
  late final GeneratedColumn<bool> enabled = GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _lastScanAtMeta = const VerificationMeta(
    'lastScanAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastScanAt = GeneratedColumn<DateTime>(
    'last_scan_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    path,
    name,
    enabled,
    createdAt,
    lastScanAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'library_roots';
  @override
  VerificationContext validateIntegrity(
    Insertable<LibraryRootRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('last_scan_at')) {
      context.handle(
        _lastScanAtMeta,
        lastScanAt.isAcceptableOrUnknown(
          data['last_scan_at']!,
          _lastScanAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  LibraryRootRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LibraryRootRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      lastScanAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_scan_at'],
      ),
    );
  }

  @override
  $LibraryRootsTable createAlias(String alias) {
    return $LibraryRootsTable(attachedDatabase, alias);
  }
}

class LibraryRootRow extends DataClass implements Insertable<LibraryRootRow> {
  final int id;
  final String path;
  final String name;
  final bool enabled;
  final DateTime createdAt;
  final DateTime? lastScanAt;
  const LibraryRootRow({
    required this.id,
    required this.path,
    required this.name,
    required this.enabled,
    required this.createdAt,
    this.lastScanAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['path'] = Variable<String>(path);
    map['name'] = Variable<String>(name);
    map['enabled'] = Variable<bool>(enabled);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || lastScanAt != null) {
      map['last_scan_at'] = Variable<DateTime>(lastScanAt);
    }
    return map;
  }

  LibraryRootsCompanion toCompanion(bool nullToAbsent) {
    return LibraryRootsCompanion(
      id: Value(id),
      path: Value(path),
      name: Value(name),
      enabled: Value(enabled),
      createdAt: Value(createdAt),
      lastScanAt: lastScanAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastScanAt),
    );
  }

  factory LibraryRootRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LibraryRootRow(
      id: serializer.fromJson<int>(json['id']),
      path: serializer.fromJson<String>(json['path']),
      name: serializer.fromJson<String>(json['name']),
      enabled: serializer.fromJson<bool>(json['enabled']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      lastScanAt: serializer.fromJson<DateTime?>(json['lastScanAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'path': serializer.toJson<String>(path),
      'name': serializer.toJson<String>(name),
      'enabled': serializer.toJson<bool>(enabled),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'lastScanAt': serializer.toJson<DateTime?>(lastScanAt),
    };
  }

  LibraryRootRow copyWith({
    int? id,
    String? path,
    String? name,
    bool? enabled,
    DateTime? createdAt,
    Value<DateTime?> lastScanAt = const Value.absent(),
  }) => LibraryRootRow(
    id: id ?? this.id,
    path: path ?? this.path,
    name: name ?? this.name,
    enabled: enabled ?? this.enabled,
    createdAt: createdAt ?? this.createdAt,
    lastScanAt: lastScanAt.present ? lastScanAt.value : this.lastScanAt,
  );
  LibraryRootRow copyWithCompanion(LibraryRootsCompanion data) {
    return LibraryRootRow(
      id: data.id.present ? data.id.value : this.id,
      path: data.path.present ? data.path.value : this.path,
      name: data.name.present ? data.name.value : this.name,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      lastScanAt: data.lastScanAt.present
          ? data.lastScanAt.value
          : this.lastScanAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LibraryRootRow(')
          ..write('id: $id, ')
          ..write('path: $path, ')
          ..write('name: $name, ')
          ..write('enabled: $enabled, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastScanAt: $lastScanAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, path, name, enabled, createdAt, lastScanAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LibraryRootRow &&
          other.id == this.id &&
          other.path == this.path &&
          other.name == this.name &&
          other.enabled == this.enabled &&
          other.createdAt == this.createdAt &&
          other.lastScanAt == this.lastScanAt);
}

class LibraryRootsCompanion extends UpdateCompanion<LibraryRootRow> {
  final Value<int> id;
  final Value<String> path;
  final Value<String> name;
  final Value<bool> enabled;
  final Value<DateTime> createdAt;
  final Value<DateTime?> lastScanAt;
  const LibraryRootsCompanion({
    this.id = const Value.absent(),
    this.path = const Value.absent(),
    this.name = const Value.absent(),
    this.enabled = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastScanAt = const Value.absent(),
  });
  LibraryRootsCompanion.insert({
    this.id = const Value.absent(),
    required String path,
    required String name,
    this.enabled = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.lastScanAt = const Value.absent(),
  }) : path = Value(path),
       name = Value(name);
  static Insertable<LibraryRootRow> custom({
    Expression<int>? id,
    Expression<String>? path,
    Expression<String>? name,
    Expression<bool>? enabled,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? lastScanAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (path != null) 'path': path,
      if (name != null) 'name': name,
      if (enabled != null) 'enabled': enabled,
      if (createdAt != null) 'created_at': createdAt,
      if (lastScanAt != null) 'last_scan_at': lastScanAt,
    });
  }

  LibraryRootsCompanion copyWith({
    Value<int>? id,
    Value<String>? path,
    Value<String>? name,
    Value<bool>? enabled,
    Value<DateTime>? createdAt,
    Value<DateTime?>? lastScanAt,
  }) {
    return LibraryRootsCompanion(
      id: id ?? this.id,
      path: path ?? this.path,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
      createdAt: createdAt ?? this.createdAt,
      lastScanAt: lastScanAt ?? this.lastScanAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (enabled.present) {
      map['enabled'] = Variable<bool>(enabled.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (lastScanAt.present) {
      map['last_scan_at'] = Variable<DateTime>(lastScanAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LibraryRootsCompanion(')
          ..write('id: $id, ')
          ..write('path: $path, ')
          ..write('name: $name, ')
          ..write('enabled: $enabled, ')
          ..write('createdAt: $createdAt, ')
          ..write('lastScanAt: $lastScanAt')
          ..write(')'))
        .toString();
  }
}

class $ComicsTable extends Comics with TableInfo<$ComicsTable, ComicRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ComicsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sortKeyMeta = const VerificationMeta(
    'sortKey',
  );
  @override
  late final GeneratedColumn<String> sortKey = GeneratedColumn<String>(
    'sort_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourcePathMeta = const VerificationMeta(
    'sourcePath',
  );
  @override
  late final GeneratedColumn<String> sourcePath = GeneratedColumn<String>(
    'source_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorMeta = const VerificationMeta('author');
  @override
  late final GeneratedColumn<String> author = GeneratedColumn<String>(
    'author',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverPathMeta = const VerificationMeta(
    'coverPath',
  );
  @override
  late final GeneratedColumn<String> coverPath = GeneratedColumn<String>(
    'cover_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _libraryRootIdMeta = const VerificationMeta(
    'libraryRootId',
  );
  @override
  late final GeneratedColumn<int> libraryRootId = GeneratedColumn<int>(
    'library_root_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES library_roots (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _favoriteMeta = const VerificationMeta(
    'favorite',
  );
  @override
  late final GeneratedColumn<bool> favorite = GeneratedColumn<bool>(
    'favorite',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("favorite" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _isPrivateMeta = const VerificationMeta(
    'isPrivate',
  );
  @override
  late final GeneratedColumn<bool> isPrivate = GeneratedColumn<bool>(
    'is_private',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_private" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _lastReadAtMeta = const VerificationMeta(
    'lastReadAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastReadAt = GeneratedColumn<DateTime>(
    'last_read_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    sortKey,
    sourcePath,
    author,
    coverPath,
    libraryRootId,
    favorite,
    isPrivate,
    lastReadAt,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'comics';
  @override
  VerificationContext validateIntegrity(
    Insertable<ComicRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('sort_key')) {
      context.handle(
        _sortKeyMeta,
        sortKey.isAcceptableOrUnknown(data['sort_key']!, _sortKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sortKeyMeta);
    }
    if (data.containsKey('source_path')) {
      context.handle(
        _sourcePathMeta,
        sourcePath.isAcceptableOrUnknown(data['source_path']!, _sourcePathMeta),
      );
    } else if (isInserting) {
      context.missing(_sourcePathMeta);
    }
    if (data.containsKey('author')) {
      context.handle(
        _authorMeta,
        author.isAcceptableOrUnknown(data['author']!, _authorMeta),
      );
    }
    if (data.containsKey('cover_path')) {
      context.handle(
        _coverPathMeta,
        coverPath.isAcceptableOrUnknown(data['cover_path']!, _coverPathMeta),
      );
    }
    if (data.containsKey('library_root_id')) {
      context.handle(
        _libraryRootIdMeta,
        libraryRootId.isAcceptableOrUnknown(
          data['library_root_id']!,
          _libraryRootIdMeta,
        ),
      );
    }
    if (data.containsKey('favorite')) {
      context.handle(
        _favoriteMeta,
        favorite.isAcceptableOrUnknown(data['favorite']!, _favoriteMeta),
      );
    }
    if (data.containsKey('is_private')) {
      context.handle(
        _isPrivateMeta,
        isPrivate.isAcceptableOrUnknown(data['is_private']!, _isPrivateMeta),
      );
    }
    if (data.containsKey('last_read_at')) {
      context.handle(
        _lastReadAtMeta,
        lastReadAt.isAcceptableOrUnknown(
          data['last_read_at']!,
          _lastReadAtMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ComicRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ComicRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      sortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sort_key'],
      )!,
      sourcePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_path'],
      )!,
      author: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author'],
      ),
      coverPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_path'],
      ),
      libraryRootId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}library_root_id'],
      ),
      favorite: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}favorite'],
      )!,
      isPrivate: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_private'],
      )!,
      lastReadAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_read_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ComicsTable createAlias(String alias) {
    return $ComicsTable(attachedDatabase, alias);
  }
}

class ComicRow extends DataClass implements Insertable<ComicRow> {
  final int id;
  final String title;
  final String sortKey;

  /// 物理锚点：漫画文件夹 / 压缩包路径（增量扫描以此匹配既有漫画）
  final String sourcePath;
  final String? author;
  final String? coverPath;

  /// 所属根目录（根目录被删除时置空，漫画保留）
  final int? libraryRootId;
  final bool favorite;

  /// 是否属于隐私文件夹（仅密码验证通过后可见）
  final bool isPrivate;

  /// 最近阅读时间（保存进度时同步更新；null = 未读）
  final DateTime? lastReadAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  const ComicRow({
    required this.id,
    required this.title,
    required this.sortKey,
    required this.sourcePath,
    this.author,
    this.coverPath,
    this.libraryRootId,
    required this.favorite,
    required this.isPrivate,
    this.lastReadAt,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['title'] = Variable<String>(title);
    map['sort_key'] = Variable<String>(sortKey);
    map['source_path'] = Variable<String>(sourcePath);
    if (!nullToAbsent || author != null) {
      map['author'] = Variable<String>(author);
    }
    if (!nullToAbsent || coverPath != null) {
      map['cover_path'] = Variable<String>(coverPath);
    }
    if (!nullToAbsent || libraryRootId != null) {
      map['library_root_id'] = Variable<int>(libraryRootId);
    }
    map['favorite'] = Variable<bool>(favorite);
    map['is_private'] = Variable<bool>(isPrivate);
    if (!nullToAbsent || lastReadAt != null) {
      map['last_read_at'] = Variable<DateTime>(lastReadAt);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  ComicsCompanion toCompanion(bool nullToAbsent) {
    return ComicsCompanion(
      id: Value(id),
      title: Value(title),
      sortKey: Value(sortKey),
      sourcePath: Value(sourcePath),
      author: author == null && nullToAbsent
          ? const Value.absent()
          : Value(author),
      coverPath: coverPath == null && nullToAbsent
          ? const Value.absent()
          : Value(coverPath),
      libraryRootId: libraryRootId == null && nullToAbsent
          ? const Value.absent()
          : Value(libraryRootId),
      favorite: Value(favorite),
      isPrivate: Value(isPrivate),
      lastReadAt: lastReadAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastReadAt),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory ComicRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ComicRow(
      id: serializer.fromJson<int>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      sortKey: serializer.fromJson<String>(json['sortKey']),
      sourcePath: serializer.fromJson<String>(json['sourcePath']),
      author: serializer.fromJson<String?>(json['author']),
      coverPath: serializer.fromJson<String?>(json['coverPath']),
      libraryRootId: serializer.fromJson<int?>(json['libraryRootId']),
      favorite: serializer.fromJson<bool>(json['favorite']),
      isPrivate: serializer.fromJson<bool>(json['isPrivate']),
      lastReadAt: serializer.fromJson<DateTime?>(json['lastReadAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'title': serializer.toJson<String>(title),
      'sortKey': serializer.toJson<String>(sortKey),
      'sourcePath': serializer.toJson<String>(sourcePath),
      'author': serializer.toJson<String?>(author),
      'coverPath': serializer.toJson<String?>(coverPath),
      'libraryRootId': serializer.toJson<int?>(libraryRootId),
      'favorite': serializer.toJson<bool>(favorite),
      'isPrivate': serializer.toJson<bool>(isPrivate),
      'lastReadAt': serializer.toJson<DateTime?>(lastReadAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  ComicRow copyWith({
    int? id,
    String? title,
    String? sortKey,
    String? sourcePath,
    Value<String?> author = const Value.absent(),
    Value<String?> coverPath = const Value.absent(),
    Value<int?> libraryRootId = const Value.absent(),
    bool? favorite,
    bool? isPrivate,
    Value<DateTime?> lastReadAt = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => ComicRow(
    id: id ?? this.id,
    title: title ?? this.title,
    sortKey: sortKey ?? this.sortKey,
    sourcePath: sourcePath ?? this.sourcePath,
    author: author.present ? author.value : this.author,
    coverPath: coverPath.present ? coverPath.value : this.coverPath,
    libraryRootId: libraryRootId.present
        ? libraryRootId.value
        : this.libraryRootId,
    favorite: favorite ?? this.favorite,
    isPrivate: isPrivate ?? this.isPrivate,
    lastReadAt: lastReadAt.present ? lastReadAt.value : this.lastReadAt,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ComicRow copyWithCompanion(ComicsCompanion data) {
    return ComicRow(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      sortKey: data.sortKey.present ? data.sortKey.value : this.sortKey,
      sourcePath: data.sourcePath.present
          ? data.sourcePath.value
          : this.sourcePath,
      author: data.author.present ? data.author.value : this.author,
      coverPath: data.coverPath.present ? data.coverPath.value : this.coverPath,
      libraryRootId: data.libraryRootId.present
          ? data.libraryRootId.value
          : this.libraryRootId,
      favorite: data.favorite.present ? data.favorite.value : this.favorite,
      isPrivate: data.isPrivate.present ? data.isPrivate.value : this.isPrivate,
      lastReadAt: data.lastReadAt.present
          ? data.lastReadAt.value
          : this.lastReadAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ComicRow(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('sortKey: $sortKey, ')
          ..write('sourcePath: $sourcePath, ')
          ..write('author: $author, ')
          ..write('coverPath: $coverPath, ')
          ..write('libraryRootId: $libraryRootId, ')
          ..write('favorite: $favorite, ')
          ..write('isPrivate: $isPrivate, ')
          ..write('lastReadAt: $lastReadAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    sortKey,
    sourcePath,
    author,
    coverPath,
    libraryRootId,
    favorite,
    isPrivate,
    lastReadAt,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicRow &&
          other.id == this.id &&
          other.title == this.title &&
          other.sortKey == this.sortKey &&
          other.sourcePath == this.sourcePath &&
          other.author == this.author &&
          other.coverPath == this.coverPath &&
          other.libraryRootId == this.libraryRootId &&
          other.favorite == this.favorite &&
          other.isPrivate == this.isPrivate &&
          other.lastReadAt == this.lastReadAt &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class ComicsCompanion extends UpdateCompanion<ComicRow> {
  final Value<int> id;
  final Value<String> title;
  final Value<String> sortKey;
  final Value<String> sourcePath;
  final Value<String?> author;
  final Value<String?> coverPath;
  final Value<int?> libraryRootId;
  final Value<bool> favorite;
  final Value<bool> isPrivate;
  final Value<DateTime?> lastReadAt;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  const ComicsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.sortKey = const Value.absent(),
    this.sourcePath = const Value.absent(),
    this.author = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.libraryRootId = const Value.absent(),
    this.favorite = const Value.absent(),
    this.isPrivate = const Value.absent(),
    this.lastReadAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  ComicsCompanion.insert({
    this.id = const Value.absent(),
    required String title,
    required String sortKey,
    required String sourcePath,
    this.author = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.libraryRootId = const Value.absent(),
    this.favorite = const Value.absent(),
    this.isPrivate = const Value.absent(),
    this.lastReadAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
  }) : title = Value(title),
       sortKey = Value(sortKey),
       sourcePath = Value(sourcePath);
  static Insertable<ComicRow> custom({
    Expression<int>? id,
    Expression<String>? title,
    Expression<String>? sortKey,
    Expression<String>? sourcePath,
    Expression<String>? author,
    Expression<String>? coverPath,
    Expression<int>? libraryRootId,
    Expression<bool>? favorite,
    Expression<bool>? isPrivate,
    Expression<DateTime>? lastReadAt,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (sortKey != null) 'sort_key': sortKey,
      if (sourcePath != null) 'source_path': sourcePath,
      if (author != null) 'author': author,
      if (coverPath != null) 'cover_path': coverPath,
      if (libraryRootId != null) 'library_root_id': libraryRootId,
      if (favorite != null) 'favorite': favorite,
      if (isPrivate != null) 'is_private': isPrivate,
      if (lastReadAt != null) 'last_read_at': lastReadAt,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  ComicsCompanion copyWith({
    Value<int>? id,
    Value<String>? title,
    Value<String>? sortKey,
    Value<String>? sourcePath,
    Value<String?>? author,
    Value<String?>? coverPath,
    Value<int?>? libraryRootId,
    Value<bool>? favorite,
    Value<bool>? isPrivate,
    Value<DateTime?>? lastReadAt,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
  }) {
    return ComicsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      sortKey: sortKey ?? this.sortKey,
      sourcePath: sourcePath ?? this.sourcePath,
      author: author ?? this.author,
      coverPath: coverPath ?? this.coverPath,
      libraryRootId: libraryRootId ?? this.libraryRootId,
      favorite: favorite ?? this.favorite,
      isPrivate: isPrivate ?? this.isPrivate,
      lastReadAt: lastReadAt ?? this.lastReadAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (sortKey.present) {
      map['sort_key'] = Variable<String>(sortKey.value);
    }
    if (sourcePath.present) {
      map['source_path'] = Variable<String>(sourcePath.value);
    }
    if (author.present) {
      map['author'] = Variable<String>(author.value);
    }
    if (coverPath.present) {
      map['cover_path'] = Variable<String>(coverPath.value);
    }
    if (libraryRootId.present) {
      map['library_root_id'] = Variable<int>(libraryRootId.value);
    }
    if (favorite.present) {
      map['favorite'] = Variable<bool>(favorite.value);
    }
    if (isPrivate.present) {
      map['is_private'] = Variable<bool>(isPrivate.value);
    }
    if (lastReadAt.present) {
      map['last_read_at'] = Variable<DateTime>(lastReadAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ComicsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('sortKey: $sortKey, ')
          ..write('sourcePath: $sourcePath, ')
          ..write('author: $author, ')
          ..write('coverPath: $coverPath, ')
          ..write('libraryRootId: $libraryRootId, ')
          ..write('favorite: $favorite, ')
          ..write('isPrivate: $isPrivate, ')
          ..write('lastReadAt: $lastReadAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $ChaptersTable extends Chapters
    with TableInfo<$ChaptersTable, ChapterRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChaptersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sortKeyMeta = const VerificationMeta(
    'sortKey',
  );
  @override
  late final GeneratedColumn<String> sortKey = GeneratedColumn<String>(
    'sort_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageCountMeta = const VerificationMeta(
    'pageCount',
  );
  @override
  late final GeneratedColumn<int> pageCount = GeneratedColumn<int>(
    'page_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _fileModifiedAtMeta = const VerificationMeta(
    'fileModifiedAt',
  );
  @override
  late final GeneratedColumn<DateTime> fileModifiedAt =
      GeneratedColumn<DateTime>(
        'file_modified_at',
        aliasedName,
        true,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: false,
      );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    comicId,
    title,
    path,
    sortKey,
    pageCount,
    fileSize,
    fileModifiedAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chapters';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChapterRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('sort_key')) {
      context.handle(
        _sortKeyMeta,
        sortKey.isAcceptableOrUnknown(data['sort_key']!, _sortKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sortKeyMeta);
    }
    if (data.containsKey('page_count')) {
      context.handle(
        _pageCountMeta,
        pageCount.isAcceptableOrUnknown(data['page_count']!, _pageCountMeta),
      );
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    }
    if (data.containsKey('file_modified_at')) {
      context.handle(
        _fileModifiedAtMeta,
        fileModifiedAt.isAcceptableOrUnknown(
          data['file_modified_at']!,
          _fileModifiedAtMeta,
        ),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ChapterRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChapterRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      sortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sort_key'],
      )!,
      pageCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page_count'],
      )!,
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      )!,
      fileModifiedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}file_modified_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ChaptersTable createAlias(String alias) {
    return $ChaptersTable(attachedDatabase, alias);
  }
}

class ChapterRow extends DataClass implements Insertable<ChapterRow> {
  final int id;

  /// 所属漫画（漫画被删除时级联删除章节索引）
  final int comicId;
  final String title;
  final String path;
  final String sortKey;
  final int pageCount;
  final int fileSize;
  final DateTime? fileModifiedAt;
  final DateTime createdAt;
  const ChapterRow({
    required this.id,
    required this.comicId,
    required this.title,
    required this.path,
    required this.sortKey,
    required this.pageCount,
    required this.fileSize,
    this.fileModifiedAt,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['comic_id'] = Variable<int>(comicId);
    map['title'] = Variable<String>(title);
    map['path'] = Variable<String>(path);
    map['sort_key'] = Variable<String>(sortKey);
    map['page_count'] = Variable<int>(pageCount);
    map['file_size'] = Variable<int>(fileSize);
    if (!nullToAbsent || fileModifiedAt != null) {
      map['file_modified_at'] = Variable<DateTime>(fileModifiedAt);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  ChaptersCompanion toCompanion(bool nullToAbsent) {
    return ChaptersCompanion(
      id: Value(id),
      comicId: Value(comicId),
      title: Value(title),
      path: Value(path),
      sortKey: Value(sortKey),
      pageCount: Value(pageCount),
      fileSize: Value(fileSize),
      fileModifiedAt: fileModifiedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(fileModifiedAt),
      createdAt: Value(createdAt),
    );
  }

  factory ChapterRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChapterRow(
      id: serializer.fromJson<int>(json['id']),
      comicId: serializer.fromJson<int>(json['comicId']),
      title: serializer.fromJson<String>(json['title']),
      path: serializer.fromJson<String>(json['path']),
      sortKey: serializer.fromJson<String>(json['sortKey']),
      pageCount: serializer.fromJson<int>(json['pageCount']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      fileModifiedAt: serializer.fromJson<DateTime?>(json['fileModifiedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'comicId': serializer.toJson<int>(comicId),
      'title': serializer.toJson<String>(title),
      'path': serializer.toJson<String>(path),
      'sortKey': serializer.toJson<String>(sortKey),
      'pageCount': serializer.toJson<int>(pageCount),
      'fileSize': serializer.toJson<int>(fileSize),
      'fileModifiedAt': serializer.toJson<DateTime?>(fileModifiedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  ChapterRow copyWith({
    int? id,
    int? comicId,
    String? title,
    String? path,
    String? sortKey,
    int? pageCount,
    int? fileSize,
    Value<DateTime?> fileModifiedAt = const Value.absent(),
    DateTime? createdAt,
  }) => ChapterRow(
    id: id ?? this.id,
    comicId: comicId ?? this.comicId,
    title: title ?? this.title,
    path: path ?? this.path,
    sortKey: sortKey ?? this.sortKey,
    pageCount: pageCount ?? this.pageCount,
    fileSize: fileSize ?? this.fileSize,
    fileModifiedAt: fileModifiedAt.present
        ? fileModifiedAt.value
        : this.fileModifiedAt,
    createdAt: createdAt ?? this.createdAt,
  );
  ChapterRow copyWithCompanion(ChaptersCompanion data) {
    return ChapterRow(
      id: data.id.present ? data.id.value : this.id,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      title: data.title.present ? data.title.value : this.title,
      path: data.path.present ? data.path.value : this.path,
      sortKey: data.sortKey.present ? data.sortKey.value : this.sortKey,
      pageCount: data.pageCount.present ? data.pageCount.value : this.pageCount,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      fileModifiedAt: data.fileModifiedAt.present
          ? data.fileModifiedAt.value
          : this.fileModifiedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChapterRow(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('path: $path, ')
          ..write('sortKey: $sortKey, ')
          ..write('pageCount: $pageCount, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileModifiedAt: $fileModifiedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    comicId,
    title,
    path,
    sortKey,
    pageCount,
    fileSize,
    fileModifiedAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChapterRow &&
          other.id == this.id &&
          other.comicId == this.comicId &&
          other.title == this.title &&
          other.path == this.path &&
          other.sortKey == this.sortKey &&
          other.pageCount == this.pageCount &&
          other.fileSize == this.fileSize &&
          other.fileModifiedAt == this.fileModifiedAt &&
          other.createdAt == this.createdAt);
}

class ChaptersCompanion extends UpdateCompanion<ChapterRow> {
  final Value<int> id;
  final Value<int> comicId;
  final Value<String> title;
  final Value<String> path;
  final Value<String> sortKey;
  final Value<int> pageCount;
  final Value<int> fileSize;
  final Value<DateTime?> fileModifiedAt;
  final Value<DateTime> createdAt;
  const ChaptersCompanion({
    this.id = const Value.absent(),
    this.comicId = const Value.absent(),
    this.title = const Value.absent(),
    this.path = const Value.absent(),
    this.sortKey = const Value.absent(),
    this.pageCount = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.fileModifiedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  ChaptersCompanion.insert({
    this.id = const Value.absent(),
    required int comicId,
    required String title,
    required String path,
    required String sortKey,
    this.pageCount = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.fileModifiedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : comicId = Value(comicId),
       title = Value(title),
       path = Value(path),
       sortKey = Value(sortKey);
  static Insertable<ChapterRow> custom({
    Expression<int>? id,
    Expression<int>? comicId,
    Expression<String>? title,
    Expression<String>? path,
    Expression<String>? sortKey,
    Expression<int>? pageCount,
    Expression<int>? fileSize,
    Expression<DateTime>? fileModifiedAt,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (comicId != null) 'comic_id': comicId,
      if (title != null) 'title': title,
      if (path != null) 'path': path,
      if (sortKey != null) 'sort_key': sortKey,
      if (pageCount != null) 'page_count': pageCount,
      if (fileSize != null) 'file_size': fileSize,
      if (fileModifiedAt != null) 'file_modified_at': fileModifiedAt,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  ChaptersCompanion copyWith({
    Value<int>? id,
    Value<int>? comicId,
    Value<String>? title,
    Value<String>? path,
    Value<String>? sortKey,
    Value<int>? pageCount,
    Value<int>? fileSize,
    Value<DateTime?>? fileModifiedAt,
    Value<DateTime>? createdAt,
  }) {
    return ChaptersCompanion(
      id: id ?? this.id,
      comicId: comicId ?? this.comicId,
      title: title ?? this.title,
      path: path ?? this.path,
      sortKey: sortKey ?? this.sortKey,
      pageCount: pageCount ?? this.pageCount,
      fileSize: fileSize ?? this.fileSize,
      fileModifiedAt: fileModifiedAt ?? this.fileModifiedAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (sortKey.present) {
      map['sort_key'] = Variable<String>(sortKey.value);
    }
    if (pageCount.present) {
      map['page_count'] = Variable<int>(pageCount.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (fileModifiedAt.present) {
      map['file_modified_at'] = Variable<DateTime>(fileModifiedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChaptersCompanion(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('title: $title, ')
          ..write('path: $path, ')
          ..write('sortKey: $sortKey, ')
          ..write('pageCount: $pageCount, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileModifiedAt: $fileModifiedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $ReadingProgressesTable extends ReadingProgresses
    with TableInfo<$ReadingProgressesTable, ReadingProgressRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadingProgressesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'UNIQUE REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chapterIdMeta = const VerificationMeta(
    'chapterId',
  );
  @override
  late final GeneratedColumn<int> chapterId = GeneratedColumn<int>(
    'chapter_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES chapters (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _pagePartMeta = const VerificationMeta(
    'pagePart',
  );
  @override
  late final GeneratedColumn<String> pagePart = GeneratedColumn<String>(
    'page_part',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('full'),
  );
  static const VerificationMeta _scrollOffsetMeta = const VerificationMeta(
    'scrollOffset',
  );
  @override
  late final GeneratedColumn<double> scrollOffset = GeneratedColumn<double>(
    'scroll_offset',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _pageFractionMeta = const VerificationMeta(
    'pageFraction',
  );
  @override
  late final GeneratedColumn<double> pageFraction = GeneratedColumn<double>(
    'page_fraction',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _viewportFractionMeta = const VerificationMeta(
    'viewportFraction',
  );
  @override
  late final GeneratedColumn<double> viewportFraction = GeneratedColumn<double>(
    'viewport_fraction',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    comicId,
    chapterId,
    page,
    pagePart,
    scrollOffset,
    pageFraction,
    viewportFraction,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'reading_progress';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReadingProgressRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('chapter_id')) {
      context.handle(
        _chapterIdMeta,
        chapterId.isAcceptableOrUnknown(data['chapter_id']!, _chapterIdMeta),
      );
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    }
    if (data.containsKey('page_part')) {
      context.handle(
        _pagePartMeta,
        pagePart.isAcceptableOrUnknown(data['page_part']!, _pagePartMeta),
      );
    }
    if (data.containsKey('scroll_offset')) {
      context.handle(
        _scrollOffsetMeta,
        scrollOffset.isAcceptableOrUnknown(
          data['scroll_offset']!,
          _scrollOffsetMeta,
        ),
      );
    }
    if (data.containsKey('page_fraction')) {
      context.handle(
        _pageFractionMeta,
        pageFraction.isAcceptableOrUnknown(
          data['page_fraction']!,
          _pageFractionMeta,
        ),
      );
    }
    if (data.containsKey('viewport_fraction')) {
      context.handle(
        _viewportFractionMeta,
        viewportFraction.isAcceptableOrUnknown(
          data['viewport_fraction']!,
          _viewportFractionMeta,
        ),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ReadingProgressRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReadingProgressRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      chapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_id'],
      ),
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      pagePart: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}page_part'],
      )!,
      scrollOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}scroll_offset'],
      )!,
      pageFraction: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}page_fraction'],
      ),
      viewportFraction: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}viewport_fraction'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ReadingProgressesTable createAlias(String alias) {
    return $ReadingProgressesTable(attachedDatabase, alias);
  }
}

class ReadingProgressRow extends DataClass
    implements Insertable<ReadingProgressRow> {
  final int id;

  /// 每本漫画唯一一条进度
  final int comicId;

  /// 当前章节（章节索引被清理时置空）
  final int? chapterId;
  final int page;
  final String pagePart;
  final double scrollOffset;
  final double? pageFraction;
  final double viewportFraction;
  final DateTime updatedAt;
  const ReadingProgressRow({
    required this.id,
    required this.comicId,
    this.chapterId,
    required this.page,
    required this.pagePart,
    required this.scrollOffset,
    this.pageFraction,
    required this.viewportFraction,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['comic_id'] = Variable<int>(comicId);
    if (!nullToAbsent || chapterId != null) {
      map['chapter_id'] = Variable<int>(chapterId);
    }
    map['page'] = Variable<int>(page);
    map['page_part'] = Variable<String>(pagePart);
    map['scroll_offset'] = Variable<double>(scrollOffset);
    if (!nullToAbsent || pageFraction != null) {
      map['page_fraction'] = Variable<double>(pageFraction);
    }
    map['viewport_fraction'] = Variable<double>(viewportFraction);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  ReadingProgressesCompanion toCompanion(bool nullToAbsent) {
    return ReadingProgressesCompanion(
      id: Value(id),
      comicId: Value(comicId),
      chapterId: chapterId == null && nullToAbsent
          ? const Value.absent()
          : Value(chapterId),
      page: Value(page),
      pagePart: Value(pagePart),
      scrollOffset: Value(scrollOffset),
      pageFraction: pageFraction == null && nullToAbsent
          ? const Value.absent()
          : Value(pageFraction),
      viewportFraction: Value(viewportFraction),
      updatedAt: Value(updatedAt),
    );
  }

  factory ReadingProgressRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReadingProgressRow(
      id: serializer.fromJson<int>(json['id']),
      comicId: serializer.fromJson<int>(json['comicId']),
      chapterId: serializer.fromJson<int?>(json['chapterId']),
      page: serializer.fromJson<int>(json['page']),
      pagePart: serializer.fromJson<String>(json['pagePart']),
      scrollOffset: serializer.fromJson<double>(json['scrollOffset']),
      pageFraction: serializer.fromJson<double?>(json['pageFraction']),
      viewportFraction: serializer.fromJson<double>(json['viewportFraction']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'comicId': serializer.toJson<int>(comicId),
      'chapterId': serializer.toJson<int?>(chapterId),
      'page': serializer.toJson<int>(page),
      'pagePart': serializer.toJson<String>(pagePart),
      'scrollOffset': serializer.toJson<double>(scrollOffset),
      'pageFraction': serializer.toJson<double?>(pageFraction),
      'viewportFraction': serializer.toJson<double>(viewportFraction),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  ReadingProgressRow copyWith({
    int? id,
    int? comicId,
    Value<int?> chapterId = const Value.absent(),
    int? page,
    String? pagePart,
    double? scrollOffset,
    Value<double?> pageFraction = const Value.absent(),
    double? viewportFraction,
    DateTime? updatedAt,
  }) => ReadingProgressRow(
    id: id ?? this.id,
    comicId: comicId ?? this.comicId,
    chapterId: chapterId.present ? chapterId.value : this.chapterId,
    page: page ?? this.page,
    pagePart: pagePart ?? this.pagePart,
    scrollOffset: scrollOffset ?? this.scrollOffset,
    pageFraction: pageFraction.present ? pageFraction.value : this.pageFraction,
    viewportFraction: viewportFraction ?? this.viewportFraction,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ReadingProgressRow copyWithCompanion(ReadingProgressesCompanion data) {
    return ReadingProgressRow(
      id: data.id.present ? data.id.value : this.id,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      chapterId: data.chapterId.present ? data.chapterId.value : this.chapterId,
      page: data.page.present ? data.page.value : this.page,
      pagePart: data.pagePart.present ? data.pagePart.value : this.pagePart,
      scrollOffset: data.scrollOffset.present
          ? data.scrollOffset.value
          : this.scrollOffset,
      pageFraction: data.pageFraction.present
          ? data.pageFraction.value
          : this.pageFraction,
      viewportFraction: data.viewportFraction.present
          ? data.viewportFraction.value
          : this.viewportFraction,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReadingProgressRow(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('page: $page, ')
          ..write('pagePart: $pagePart, ')
          ..write('scrollOffset: $scrollOffset, ')
          ..write('pageFraction: $pageFraction, ')
          ..write('viewportFraction: $viewportFraction, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    comicId,
    chapterId,
    page,
    pagePart,
    scrollOffset,
    pageFraction,
    viewportFraction,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReadingProgressRow &&
          other.id == this.id &&
          other.comicId == this.comicId &&
          other.chapterId == this.chapterId &&
          other.page == this.page &&
          other.pagePart == this.pagePart &&
          other.scrollOffset == this.scrollOffset &&
          other.pageFraction == this.pageFraction &&
          other.viewportFraction == this.viewportFraction &&
          other.updatedAt == this.updatedAt);
}

class ReadingProgressesCompanion extends UpdateCompanion<ReadingProgressRow> {
  final Value<int> id;
  final Value<int> comicId;
  final Value<int?> chapterId;
  final Value<int> page;
  final Value<String> pagePart;
  final Value<double> scrollOffset;
  final Value<double?> pageFraction;
  final Value<double> viewportFraction;
  final Value<DateTime> updatedAt;
  const ReadingProgressesCompanion({
    this.id = const Value.absent(),
    this.comicId = const Value.absent(),
    this.chapterId = const Value.absent(),
    this.page = const Value.absent(),
    this.pagePart = const Value.absent(),
    this.scrollOffset = const Value.absent(),
    this.pageFraction = const Value.absent(),
    this.viewportFraction = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  ReadingProgressesCompanion.insert({
    this.id = const Value.absent(),
    required int comicId,
    this.chapterId = const Value.absent(),
    this.page = const Value.absent(),
    this.pagePart = const Value.absent(),
    this.scrollOffset = const Value.absent(),
    this.pageFraction = const Value.absent(),
    this.viewportFraction = const Value.absent(),
    this.updatedAt = const Value.absent(),
  }) : comicId = Value(comicId);
  static Insertable<ReadingProgressRow> custom({
    Expression<int>? id,
    Expression<int>? comicId,
    Expression<int>? chapterId,
    Expression<int>? page,
    Expression<String>? pagePart,
    Expression<double>? scrollOffset,
    Expression<double>? pageFraction,
    Expression<double>? viewportFraction,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (comicId != null) 'comic_id': comicId,
      if (chapterId != null) 'chapter_id': chapterId,
      if (page != null) 'page': page,
      if (pagePart != null) 'page_part': pagePart,
      if (scrollOffset != null) 'scroll_offset': scrollOffset,
      if (pageFraction != null) 'page_fraction': pageFraction,
      if (viewportFraction != null) 'viewport_fraction': viewportFraction,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  ReadingProgressesCompanion copyWith({
    Value<int>? id,
    Value<int>? comicId,
    Value<int?>? chapterId,
    Value<int>? page,
    Value<String>? pagePart,
    Value<double>? scrollOffset,
    Value<double?>? pageFraction,
    Value<double>? viewportFraction,
    Value<DateTime>? updatedAt,
  }) {
    return ReadingProgressesCompanion(
      id: id ?? this.id,
      comicId: comicId ?? this.comicId,
      chapterId: chapterId ?? this.chapterId,
      page: page ?? this.page,
      pagePart: pagePart ?? this.pagePart,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      pageFraction: pageFraction ?? this.pageFraction,
      viewportFraction: viewportFraction ?? this.viewportFraction,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (chapterId.present) {
      map['chapter_id'] = Variable<int>(chapterId.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (pagePart.present) {
      map['page_part'] = Variable<String>(pagePart.value);
    }
    if (scrollOffset.present) {
      map['scroll_offset'] = Variable<double>(scrollOffset.value);
    }
    if (pageFraction.present) {
      map['page_fraction'] = Variable<double>(pageFraction.value);
    }
    if (viewportFraction.present) {
      map['viewport_fraction'] = Variable<double>(viewportFraction.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadingProgressesCompanion(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('page: $page, ')
          ..write('pagePart: $pagePart, ')
          ..write('scrollOffset: $scrollOffset, ')
          ..write('pageFraction: $pageFraction, ')
          ..write('viewportFraction: $viewportFraction, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSettingRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<AppSettingRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSettingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSettingRow(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSettingRow extends DataClass implements Insertable<AppSettingRow> {
  final String key;
  final String value;
  const AppSettingRow({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(key: Value(key), value: Value(value));
  }

  factory AppSettingRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSettingRow(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  AppSettingRow copyWith({String? key, String? value}) =>
      AppSettingRow(key: key ?? this.key, value: value ?? this.value);
  AppSettingRow copyWithCompanion(AppSettingsCompanion data) {
    return AppSettingRow(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingRow(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSettingRow &&
          other.key == this.key &&
          other.value == this.value);
}

class AppSettingsCompanion extends UpdateCompanion<AppSettingRow> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<AppSettingRow> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $FileReferencesTable extends FileReferences
    with TableInfo<$FileReferencesTable, FileReferenceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $FileReferencesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _chapterIdMeta = const VerificationMeta(
    'chapterId',
  );
  @override
  late final GeneratedColumn<int> chapterId = GeneratedColumn<int>(
    'chapter_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES chapters (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _pathMeta = const VerificationMeta('path');
  @override
  late final GeneratedColumn<String> path = GeneratedColumn<String>(
    'path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _fileHashMeta = const VerificationMeta(
    'fileHash',
  );
  @override
  late final GeneratedColumn<String> fileHash = GeneratedColumn<String>(
    'file_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _modifiedAtMeta = const VerificationMeta(
    'modifiedAt',
  );
  @override
  late final GeneratedColumn<DateTime> modifiedAt = GeneratedColumn<DateTime>(
    'modified_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    chapterId,
    path,
    fileSize,
    fileHash,
    modifiedAt,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'file_references';
  @override
  VerificationContext validateIntegrity(
    Insertable<FileReferenceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('chapter_id')) {
      context.handle(
        _chapterIdMeta,
        chapterId.isAcceptableOrUnknown(data['chapter_id']!, _chapterIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chapterIdMeta);
    }
    if (data.containsKey('path')) {
      context.handle(
        _pathMeta,
        path.isAcceptableOrUnknown(data['path']!, _pathMeta),
      );
    } else if (isInserting) {
      context.missing(_pathMeta);
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    }
    if (data.containsKey('file_hash')) {
      context.handle(
        _fileHashMeta,
        fileHash.isAcceptableOrUnknown(data['file_hash']!, _fileHashMeta),
      );
    }
    if (data.containsKey('modified_at')) {
      context.handle(
        _modifiedAtMeta,
        modifiedAt.isAcceptableOrUnknown(data['modified_at']!, _modifiedAtMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  FileReferenceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return FileReferenceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      chapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_id'],
      )!,
      path: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}path'],
      )!,
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      )!,
      fileHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_hash'],
      ),
      modifiedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}modified_at'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $FileReferencesTable createAlias(String alias) {
    return $FileReferencesTable(attachedDatabase, alias);
  }
}

class FileReferenceRow extends DataClass
    implements Insertable<FileReferenceRow> {
  final int id;

  /// 关联章节（章节被删除时级联删除）
  final int chapterId;

  /// 物理路径（文件夹或压缩包）
  final String path;
  final int fileSize;

  /// 内容 Hash（惰性计算，Phase 6 Hash 缓存 / Phase 11 去重时填充）
  final String? fileHash;
  final DateTime? modifiedAt;
  final DateTime createdAt;
  const FileReferenceRow({
    required this.id,
    required this.chapterId,
    required this.path,
    required this.fileSize,
    this.fileHash,
    this.modifiedAt,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['chapter_id'] = Variable<int>(chapterId);
    map['path'] = Variable<String>(path);
    map['file_size'] = Variable<int>(fileSize);
    if (!nullToAbsent || fileHash != null) {
      map['file_hash'] = Variable<String>(fileHash);
    }
    if (!nullToAbsent || modifiedAt != null) {
      map['modified_at'] = Variable<DateTime>(modifiedAt);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  FileReferencesCompanion toCompanion(bool nullToAbsent) {
    return FileReferencesCompanion(
      id: Value(id),
      chapterId: Value(chapterId),
      path: Value(path),
      fileSize: Value(fileSize),
      fileHash: fileHash == null && nullToAbsent
          ? const Value.absent()
          : Value(fileHash),
      modifiedAt: modifiedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(modifiedAt),
      createdAt: Value(createdAt),
    );
  }

  factory FileReferenceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return FileReferenceRow(
      id: serializer.fromJson<int>(json['id']),
      chapterId: serializer.fromJson<int>(json['chapterId']),
      path: serializer.fromJson<String>(json['path']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      fileHash: serializer.fromJson<String?>(json['fileHash']),
      modifiedAt: serializer.fromJson<DateTime?>(json['modifiedAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'chapterId': serializer.toJson<int>(chapterId),
      'path': serializer.toJson<String>(path),
      'fileSize': serializer.toJson<int>(fileSize),
      'fileHash': serializer.toJson<String?>(fileHash),
      'modifiedAt': serializer.toJson<DateTime?>(modifiedAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  FileReferenceRow copyWith({
    int? id,
    int? chapterId,
    String? path,
    int? fileSize,
    Value<String?> fileHash = const Value.absent(),
    Value<DateTime?> modifiedAt = const Value.absent(),
    DateTime? createdAt,
  }) => FileReferenceRow(
    id: id ?? this.id,
    chapterId: chapterId ?? this.chapterId,
    path: path ?? this.path,
    fileSize: fileSize ?? this.fileSize,
    fileHash: fileHash.present ? fileHash.value : this.fileHash,
    modifiedAt: modifiedAt.present ? modifiedAt.value : this.modifiedAt,
    createdAt: createdAt ?? this.createdAt,
  );
  FileReferenceRow copyWithCompanion(FileReferencesCompanion data) {
    return FileReferenceRow(
      id: data.id.present ? data.id.value : this.id,
      chapterId: data.chapterId.present ? data.chapterId.value : this.chapterId,
      path: data.path.present ? data.path.value : this.path,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      fileHash: data.fileHash.present ? data.fileHash.value : this.fileHash,
      modifiedAt: data.modifiedAt.present
          ? data.modifiedAt.value
          : this.modifiedAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('FileReferenceRow(')
          ..write('id: $id, ')
          ..write('chapterId: $chapterId, ')
          ..write('path: $path, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileHash: $fileHash, ')
          ..write('modifiedAt: $modifiedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    chapterId,
    path,
    fileSize,
    fileHash,
    modifiedAt,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FileReferenceRow &&
          other.id == this.id &&
          other.chapterId == this.chapterId &&
          other.path == this.path &&
          other.fileSize == this.fileSize &&
          other.fileHash == this.fileHash &&
          other.modifiedAt == this.modifiedAt &&
          other.createdAt == this.createdAt);
}

class FileReferencesCompanion extends UpdateCompanion<FileReferenceRow> {
  final Value<int> id;
  final Value<int> chapterId;
  final Value<String> path;
  final Value<int> fileSize;
  final Value<String?> fileHash;
  final Value<DateTime?> modifiedAt;
  final Value<DateTime> createdAt;
  const FileReferencesCompanion({
    this.id = const Value.absent(),
    this.chapterId = const Value.absent(),
    this.path = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.fileHash = const Value.absent(),
    this.modifiedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  FileReferencesCompanion.insert({
    this.id = const Value.absent(),
    required int chapterId,
    required String path,
    this.fileSize = const Value.absent(),
    this.fileHash = const Value.absent(),
    this.modifiedAt = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : chapterId = Value(chapterId),
       path = Value(path);
  static Insertable<FileReferenceRow> custom({
    Expression<int>? id,
    Expression<int>? chapterId,
    Expression<String>? path,
    Expression<int>? fileSize,
    Expression<String>? fileHash,
    Expression<DateTime>? modifiedAt,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (chapterId != null) 'chapter_id': chapterId,
      if (path != null) 'path': path,
      if (fileSize != null) 'file_size': fileSize,
      if (fileHash != null) 'file_hash': fileHash,
      if (modifiedAt != null) 'modified_at': modifiedAt,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  FileReferencesCompanion copyWith({
    Value<int>? id,
    Value<int>? chapterId,
    Value<String>? path,
    Value<int>? fileSize,
    Value<String?>? fileHash,
    Value<DateTime?>? modifiedAt,
    Value<DateTime>? createdAt,
  }) {
    return FileReferencesCompanion(
      id: id ?? this.id,
      chapterId: chapterId ?? this.chapterId,
      path: path ?? this.path,
      fileSize: fileSize ?? this.fileSize,
      fileHash: fileHash ?? this.fileHash,
      modifiedAt: modifiedAt ?? this.modifiedAt,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (chapterId.present) {
      map['chapter_id'] = Variable<int>(chapterId.value);
    }
    if (path.present) {
      map['path'] = Variable<String>(path.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (fileHash.present) {
      map['file_hash'] = Variable<String>(fileHash.value);
    }
    if (modifiedAt.present) {
      map['modified_at'] = Variable<DateTime>(modifiedAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('FileReferencesCompanion(')
          ..write('id: $id, ')
          ..write('chapterId: $chapterId, ')
          ..write('path: $path, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileHash: $fileHash, ')
          ..write('modifiedAt: $modifiedAt, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $TagsTable extends Tags with TableInfo<$TagsTable, TagRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TagsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<TagRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TagRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TagRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $TagsTable createAlias(String alias) {
    return $TagsTable(attachedDatabase, alias);
  }
}

class TagRow extends DataClass implements Insertable<TagRow> {
  final int id;
  final String name;
  final DateTime createdAt;
  const TagRow({required this.id, required this.name, required this.createdAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  TagsCompanion toCompanion(bool nullToAbsent) {
    return TagsCompanion(
      id: Value(id),
      name: Value(name),
      createdAt: Value(createdAt),
    );
  }

  factory TagRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TagRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  TagRow copyWith({int? id, String? name, DateTime? createdAt}) => TagRow(
    id: id ?? this.id,
    name: name ?? this.name,
    createdAt: createdAt ?? this.createdAt,
  );
  TagRow copyWithCompanion(TagsCompanion data) {
    return TagRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TagRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TagRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.createdAt == this.createdAt);
}

class TagsCompanion extends UpdateCompanion<TagRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<DateTime> createdAt;
  const TagsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  TagsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.createdAt = const Value.absent(),
  }) : name = Value(name);
  static Insertable<TagRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  TagsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<DateTime>? createdAt,
  }) {
    return TagsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TagsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $ComicTagsTable extends ComicTags
    with TableInfo<$ComicTagsTable, ComicTagRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ComicTagsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _tagIdMeta = const VerificationMeta('tagId');
  @override
  late final GeneratedColumn<int> tagId = GeneratedColumn<int>(
    'tag_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES tags (id) ON DELETE CASCADE',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [comicId, tagId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'comic_tags';
  @override
  VerificationContext validateIntegrity(
    Insertable<ComicTagRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('tag_id')) {
      context.handle(
        _tagIdMeta,
        tagId.isAcceptableOrUnknown(data['tag_id']!, _tagIdMeta),
      );
    } else if (isInserting) {
      context.missing(_tagIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {comicId, tagId};
  @override
  ComicTagRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ComicTagRow(
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      tagId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}tag_id'],
      )!,
    );
  }

  @override
  $ComicTagsTable createAlias(String alias) {
    return $ComicTagsTable(attachedDatabase, alias);
  }
}

class ComicTagRow extends DataClass implements Insertable<ComicTagRow> {
  final int comicId;
  final int tagId;
  const ComicTagRow({required this.comicId, required this.tagId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['comic_id'] = Variable<int>(comicId);
    map['tag_id'] = Variable<int>(tagId);
    return map;
  }

  ComicTagsCompanion toCompanion(bool nullToAbsent) {
    return ComicTagsCompanion(comicId: Value(comicId), tagId: Value(tagId));
  }

  factory ComicTagRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ComicTagRow(
      comicId: serializer.fromJson<int>(json['comicId']),
      tagId: serializer.fromJson<int>(json['tagId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'comicId': serializer.toJson<int>(comicId),
      'tagId': serializer.toJson<int>(tagId),
    };
  }

  ComicTagRow copyWith({int? comicId, int? tagId}) =>
      ComicTagRow(comicId: comicId ?? this.comicId, tagId: tagId ?? this.tagId);
  ComicTagRow copyWithCompanion(ComicTagsCompanion data) {
    return ComicTagRow(
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      tagId: data.tagId.present ? data.tagId.value : this.tagId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ComicTagRow(')
          ..write('comicId: $comicId, ')
          ..write('tagId: $tagId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(comicId, tagId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicTagRow &&
          other.comicId == this.comicId &&
          other.tagId == this.tagId);
}

class ComicTagsCompanion extends UpdateCompanion<ComicTagRow> {
  final Value<int> comicId;
  final Value<int> tagId;
  final Value<int> rowid;
  const ComicTagsCompanion({
    this.comicId = const Value.absent(),
    this.tagId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ComicTagsCompanion.insert({
    required int comicId,
    required int tagId,
    this.rowid = const Value.absent(),
  }) : comicId = Value(comicId),
       tagId = Value(tagId);
  static Insertable<ComicTagRow> custom({
    Expression<int>? comicId,
    Expression<int>? tagId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (comicId != null) 'comic_id': comicId,
      if (tagId != null) 'tag_id': tagId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ComicTagsCompanion copyWith({
    Value<int>? comicId,
    Value<int>? tagId,
    Value<int>? rowid,
  }) {
    return ComicTagsCompanion(
      comicId: comicId ?? this.comicId,
      tagId: tagId ?? this.tagId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (tagId.present) {
      map['tag_id'] = Variable<int>(tagId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ComicTagsCompanion(')
          ..write('comicId: $comicId, ')
          ..write('tagId: $tagId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CollectionsTable extends Collections
    with TableInfo<$CollectionsTable, CollectionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CollectionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'collections';
  @override
  VerificationContext validateIntegrity(
    Insertable<CollectionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CollectionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CollectionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $CollectionsTable createAlias(String alias) {
    return $CollectionsTable(attachedDatabase, alias);
  }
}

class CollectionRow extends DataClass implements Insertable<CollectionRow> {
  final int id;
  final String name;
  final DateTime createdAt;
  const CollectionRow({
    required this.id,
    required this.name,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['name'] = Variable<String>(name);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  CollectionsCompanion toCompanion(bool nullToAbsent) {
    return CollectionsCompanion(
      id: Value(id),
      name: Value(name),
      createdAt: Value(createdAt),
    );
  }

  factory CollectionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CollectionRow(
      id: serializer.fromJson<int>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'name': serializer.toJson<String>(name),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  CollectionRow copyWith({int? id, String? name, DateTime? createdAt}) =>
      CollectionRow(
        id: id ?? this.id,
        name: name ?? this.name,
        createdAt: createdAt ?? this.createdAt,
      );
  CollectionRow copyWithCompanion(CollectionsCompanion data) {
    return CollectionRow(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CollectionRow(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CollectionRow &&
          other.id == this.id &&
          other.name == this.name &&
          other.createdAt == this.createdAt);
}

class CollectionsCompanion extends UpdateCompanion<CollectionRow> {
  final Value<int> id;
  final Value<String> name;
  final Value<DateTime> createdAt;
  const CollectionsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  CollectionsCompanion.insert({
    this.id = const Value.absent(),
    required String name,
    this.createdAt = const Value.absent(),
  }) : name = Value(name);
  static Insertable<CollectionRow> custom({
    Expression<int>? id,
    Expression<String>? name,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  CollectionsCompanion copyWith({
    Value<int>? id,
    Value<String>? name,
    Value<DateTime>? createdAt,
  }) {
    return CollectionsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CollectionsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $CollectionComicsTable extends CollectionComics
    with TableInfo<$CollectionComicsTable, CollectionComicRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CollectionComicsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _collectionIdMeta = const VerificationMeta(
    'collectionId',
  );
  @override
  late final GeneratedColumn<int> collectionId = GeneratedColumn<int>(
    'collection_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES collections (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [collectionId, comicId];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'collection_comics';
  @override
  VerificationContext validateIntegrity(
    Insertable<CollectionComicRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('collection_id')) {
      context.handle(
        _collectionIdMeta,
        collectionId.isAcceptableOrUnknown(
          data['collection_id']!,
          _collectionIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_collectionIdMeta);
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {collectionId, comicId};
  @override
  CollectionComicRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CollectionComicRow(
      collectionId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}collection_id'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
    );
  }

  @override
  $CollectionComicsTable createAlias(String alias) {
    return $CollectionComicsTable(attachedDatabase, alias);
  }
}

class CollectionComicRow extends DataClass
    implements Insertable<CollectionComicRow> {
  final int collectionId;
  final int comicId;
  const CollectionComicRow({required this.collectionId, required this.comicId});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['collection_id'] = Variable<int>(collectionId);
    map['comic_id'] = Variable<int>(comicId);
    return map;
  }

  CollectionComicsCompanion toCompanion(bool nullToAbsent) {
    return CollectionComicsCompanion(
      collectionId: Value(collectionId),
      comicId: Value(comicId),
    );
  }

  factory CollectionComicRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CollectionComicRow(
      collectionId: serializer.fromJson<int>(json['collectionId']),
      comicId: serializer.fromJson<int>(json['comicId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'collectionId': serializer.toJson<int>(collectionId),
      'comicId': serializer.toJson<int>(comicId),
    };
  }

  CollectionComicRow copyWith({int? collectionId, int? comicId}) =>
      CollectionComicRow(
        collectionId: collectionId ?? this.collectionId,
        comicId: comicId ?? this.comicId,
      );
  CollectionComicRow copyWithCompanion(CollectionComicsCompanion data) {
    return CollectionComicRow(
      collectionId: data.collectionId.present
          ? data.collectionId.value
          : this.collectionId,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CollectionComicRow(')
          ..write('collectionId: $collectionId, ')
          ..write('comicId: $comicId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(collectionId, comicId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CollectionComicRow &&
          other.collectionId == this.collectionId &&
          other.comicId == this.comicId);
}

class CollectionComicsCompanion extends UpdateCompanion<CollectionComicRow> {
  final Value<int> collectionId;
  final Value<int> comicId;
  final Value<int> rowid;
  const CollectionComicsCompanion({
    this.collectionId = const Value.absent(),
    this.comicId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CollectionComicsCompanion.insert({
    required int collectionId,
    required int comicId,
    this.rowid = const Value.absent(),
  }) : collectionId = Value(collectionId),
       comicId = Value(comicId);
  static Insertable<CollectionComicRow> custom({
    Expression<int>? collectionId,
    Expression<int>? comicId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (collectionId != null) 'collection_id': collectionId,
      if (comicId != null) 'comic_id': comicId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CollectionComicsCompanion copyWith({
    Value<int>? collectionId,
    Value<int>? comicId,
    Value<int>? rowid,
  }) {
    return CollectionComicsCompanion(
      collectionId: collectionId ?? this.collectionId,
      comicId: comicId ?? this.comicId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (collectionId.present) {
      map['collection_id'] = Variable<int>(collectionId.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CollectionComicsCompanion(')
          ..write('collectionId: $collectionId, ')
          ..write('comicId: $comicId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ComicFavoritePagesTable extends ComicFavoritePages
    with TableInfo<$ComicFavoritePagesTable, ComicFavoritePageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ComicFavoritePagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chapterIdMeta = const VerificationMeta(
    'chapterId',
  );
  @override
  late final GeneratedColumn<int> chapterId = GeneratedColumn<int>(
    'chapter_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES chapters (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    comicId,
    chapterId,
    page,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'comic_favorite_pages';
  @override
  VerificationContext validateIntegrity(
    Insertable<ComicFavoritePageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('chapter_id')) {
      context.handle(
        _chapterIdMeta,
        chapterId.isAcceptableOrUnknown(data['chapter_id']!, _chapterIdMeta),
      );
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    } else if (isInserting) {
      context.missing(_pageMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ComicFavoritePageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ComicFavoritePageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      chapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_id'],
      ),
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ComicFavoritePagesTable createAlias(String alias) {
    return $ComicFavoritePagesTable(attachedDatabase, alias);
  }
}

class ComicFavoritePageRow extends DataClass
    implements Insertable<ComicFavoritePageRow> {
  final int id;
  final int comicId;
  final int? chapterId;
  final int page;
  final DateTime createdAt;
  const ComicFavoritePageRow({
    required this.id,
    required this.comicId,
    this.chapterId,
    required this.page,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['comic_id'] = Variable<int>(comicId);
    if (!nullToAbsent || chapterId != null) {
      map['chapter_id'] = Variable<int>(chapterId);
    }
    map['page'] = Variable<int>(page);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  ComicFavoritePagesCompanion toCompanion(bool nullToAbsent) {
    return ComicFavoritePagesCompanion(
      id: Value(id),
      comicId: Value(comicId),
      chapterId: chapterId == null && nullToAbsent
          ? const Value.absent()
          : Value(chapterId),
      page: Value(page),
      createdAt: Value(createdAt),
    );
  }

  factory ComicFavoritePageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ComicFavoritePageRow(
      id: serializer.fromJson<int>(json['id']),
      comicId: serializer.fromJson<int>(json['comicId']),
      chapterId: serializer.fromJson<int?>(json['chapterId']),
      page: serializer.fromJson<int>(json['page']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'comicId': serializer.toJson<int>(comicId),
      'chapterId': serializer.toJson<int?>(chapterId),
      'page': serializer.toJson<int>(page),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  ComicFavoritePageRow copyWith({
    int? id,
    int? comicId,
    Value<int?> chapterId = const Value.absent(),
    int? page,
    DateTime? createdAt,
  }) => ComicFavoritePageRow(
    id: id ?? this.id,
    comicId: comicId ?? this.comicId,
    chapterId: chapterId.present ? chapterId.value : this.chapterId,
    page: page ?? this.page,
    createdAt: createdAt ?? this.createdAt,
  );
  ComicFavoritePageRow copyWithCompanion(ComicFavoritePagesCompanion data) {
    return ComicFavoritePageRow(
      id: data.id.present ? data.id.value : this.id,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      chapterId: data.chapterId.present ? data.chapterId.value : this.chapterId,
      page: data.page.present ? data.page.value : this.page,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ComicFavoritePageRow(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('page: $page, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, comicId, chapterId, page, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ComicFavoritePageRow &&
          other.id == this.id &&
          other.comicId == this.comicId &&
          other.chapterId == this.chapterId &&
          other.page == this.page &&
          other.createdAt == this.createdAt);
}

class ComicFavoritePagesCompanion
    extends UpdateCompanion<ComicFavoritePageRow> {
  final Value<int> id;
  final Value<int> comicId;
  final Value<int?> chapterId;
  final Value<int> page;
  final Value<DateTime> createdAt;
  const ComicFavoritePagesCompanion({
    this.id = const Value.absent(),
    this.comicId = const Value.absent(),
    this.chapterId = const Value.absent(),
    this.page = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  ComicFavoritePagesCompanion.insert({
    this.id = const Value.absent(),
    required int comicId,
    this.chapterId = const Value.absent(),
    required int page,
    this.createdAt = const Value.absent(),
  }) : comicId = Value(comicId),
       page = Value(page);
  static Insertable<ComicFavoritePageRow> custom({
    Expression<int>? id,
    Expression<int>? comicId,
    Expression<int>? chapterId,
    Expression<int>? page,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (comicId != null) 'comic_id': comicId,
      if (chapterId != null) 'chapter_id': chapterId,
      if (page != null) 'page': page,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  ComicFavoritePagesCompanion copyWith({
    Value<int>? id,
    Value<int>? comicId,
    Value<int?>? chapterId,
    Value<int>? page,
    Value<DateTime>? createdAt,
  }) {
    return ComicFavoritePagesCompanion(
      id: id ?? this.id,
      comicId: comicId ?? this.comicId,
      chapterId: chapterId ?? this.chapterId,
      page: page ?? this.page,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (chapterId.present) {
      map['chapter_id'] = Variable<int>(chapterId.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ComicFavoritePagesCompanion(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('page: $page, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $DevicesTable extends Devices with TableInfo<$DevicesTable, DeviceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DevicesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _platformMeta = const VerificationMeta(
    'platform',
  );
  @override
  late final GeneratedColumn<String> platform = GeneratedColumn<String>(
    'platform',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _appVersionMeta = const VerificationMeta(
    'appVersion',
  );
  @override
  late final GeneratedColumn<String> appVersion = GeneratedColumn<String>(
    'app_version',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addressMeta = const VerificationMeta(
    'address',
  );
  @override
  late final GeneratedColumn<String> address = GeneratedColumn<String>(
    'address',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pairStatusMeta = const VerificationMeta(
    'pairStatus',
  );
  @override
  late final GeneratedColumn<String> pairStatus = GeneratedColumn<String>(
    'pair_status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pairedAtMeta = const VerificationMeta(
    'pairedAt',
  );
  @override
  late final GeneratedColumn<DateTime> pairedAt = GeneratedColumn<DateTime>(
    'paired_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastSeenAtMeta = const VerificationMeta(
    'lastSeenAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSeenAt = GeneratedColumn<DateTime>(
    'last_seen_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    deviceId,
    name,
    platform,
    appVersion,
    address,
    pairStatus,
    pairedAt,
    lastSeenAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'devices';
  @override
  VerificationContext validateIntegrity(
    Insertable<DeviceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('platform')) {
      context.handle(
        _platformMeta,
        platform.isAcceptableOrUnknown(data['platform']!, _platformMeta),
      );
    } else if (isInserting) {
      context.missing(_platformMeta);
    }
    if (data.containsKey('app_version')) {
      context.handle(
        _appVersionMeta,
        appVersion.isAcceptableOrUnknown(data['app_version']!, _appVersionMeta),
      );
    }
    if (data.containsKey('address')) {
      context.handle(
        _addressMeta,
        address.isAcceptableOrUnknown(data['address']!, _addressMeta),
      );
    }
    if (data.containsKey('pair_status')) {
      context.handle(
        _pairStatusMeta,
        pairStatus.isAcceptableOrUnknown(data['pair_status']!, _pairStatusMeta),
      );
    } else if (isInserting) {
      context.missing(_pairStatusMeta);
    }
    if (data.containsKey('paired_at')) {
      context.handle(
        _pairedAtMeta,
        pairedAt.isAcceptableOrUnknown(data['paired_at']!, _pairedAtMeta),
      );
    }
    if (data.containsKey('last_seen_at')) {
      context.handle(
        _lastSeenAtMeta,
        lastSeenAt.isAcceptableOrUnknown(
          data['last_seen_at']!,
          _lastSeenAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceId};
  @override
  DeviceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeviceRow(
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      platform: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}platform'],
      )!,
      appVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}app_version'],
      ),
      address: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}address'],
      ),
      pairStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pair_status'],
      )!,
      pairedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}paired_at'],
      ),
      lastSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_seen_at'],
      ),
    );
  }

  @override
  $DevicesTable createAlias(String alias) {
    return $DevicesTable(attachedDatabase, alias);
  }
}

class DeviceRow extends DataClass implements Insertable<DeviceRow> {
  /// 设备唯一标识（对端首次启动生成，配对时上报）
  final String deviceId;

  /// 设备名称（如 "Lan 的 MacBook Pro"）
  final String name;

  /// 平台（DevicePlatform.name：windows / macOS / iOS / android / linux）
  final String platform;

  /// 应用版本
  final String? appVersion;

  /// 最近已知网络地址（ip:port）
  final String? address;

  /// 配对状态（PairStatus.name；本表只存 pairing / paired / blocked）
  final String pairStatus;

  /// 配对完成时间
  final DateTime? pairedAt;

  /// 最近一次在线时间（发现 / ping 更新）
  final DateTime? lastSeenAt;
  const DeviceRow({
    required this.deviceId,
    required this.name,
    required this.platform,
    this.appVersion,
    this.address,
    required this.pairStatus,
    this.pairedAt,
    this.lastSeenAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_id'] = Variable<String>(deviceId);
    map['name'] = Variable<String>(name);
    map['platform'] = Variable<String>(platform);
    if (!nullToAbsent || appVersion != null) {
      map['app_version'] = Variable<String>(appVersion);
    }
    if (!nullToAbsent || address != null) {
      map['address'] = Variable<String>(address);
    }
    map['pair_status'] = Variable<String>(pairStatus);
    if (!nullToAbsent || pairedAt != null) {
      map['paired_at'] = Variable<DateTime>(pairedAt);
    }
    if (!nullToAbsent || lastSeenAt != null) {
      map['last_seen_at'] = Variable<DateTime>(lastSeenAt);
    }
    return map;
  }

  DevicesCompanion toCompanion(bool nullToAbsent) {
    return DevicesCompanion(
      deviceId: Value(deviceId),
      name: Value(name),
      platform: Value(platform),
      appVersion: appVersion == null && nullToAbsent
          ? const Value.absent()
          : Value(appVersion),
      address: address == null && nullToAbsent
          ? const Value.absent()
          : Value(address),
      pairStatus: Value(pairStatus),
      pairedAt: pairedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(pairedAt),
      lastSeenAt: lastSeenAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSeenAt),
    );
  }

  factory DeviceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeviceRow(
      deviceId: serializer.fromJson<String>(json['deviceId']),
      name: serializer.fromJson<String>(json['name']),
      platform: serializer.fromJson<String>(json['platform']),
      appVersion: serializer.fromJson<String?>(json['appVersion']),
      address: serializer.fromJson<String?>(json['address']),
      pairStatus: serializer.fromJson<String>(json['pairStatus']),
      pairedAt: serializer.fromJson<DateTime?>(json['pairedAt']),
      lastSeenAt: serializer.fromJson<DateTime?>(json['lastSeenAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceId': serializer.toJson<String>(deviceId),
      'name': serializer.toJson<String>(name),
      'platform': serializer.toJson<String>(platform),
      'appVersion': serializer.toJson<String?>(appVersion),
      'address': serializer.toJson<String?>(address),
      'pairStatus': serializer.toJson<String>(pairStatus),
      'pairedAt': serializer.toJson<DateTime?>(pairedAt),
      'lastSeenAt': serializer.toJson<DateTime?>(lastSeenAt),
    };
  }

  DeviceRow copyWith({
    String? deviceId,
    String? name,
    String? platform,
    Value<String?> appVersion = const Value.absent(),
    Value<String?> address = const Value.absent(),
    String? pairStatus,
    Value<DateTime?> pairedAt = const Value.absent(),
    Value<DateTime?> lastSeenAt = const Value.absent(),
  }) => DeviceRow(
    deviceId: deviceId ?? this.deviceId,
    name: name ?? this.name,
    platform: platform ?? this.platform,
    appVersion: appVersion.present ? appVersion.value : this.appVersion,
    address: address.present ? address.value : this.address,
    pairStatus: pairStatus ?? this.pairStatus,
    pairedAt: pairedAt.present ? pairedAt.value : this.pairedAt,
    lastSeenAt: lastSeenAt.present ? lastSeenAt.value : this.lastSeenAt,
  );
  DeviceRow copyWithCompanion(DevicesCompanion data) {
    return DeviceRow(
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      name: data.name.present ? data.name.value : this.name,
      platform: data.platform.present ? data.platform.value : this.platform,
      appVersion: data.appVersion.present
          ? data.appVersion.value
          : this.appVersion,
      address: data.address.present ? data.address.value : this.address,
      pairStatus: data.pairStatus.present
          ? data.pairStatus.value
          : this.pairStatus,
      pairedAt: data.pairedAt.present ? data.pairedAt.value : this.pairedAt,
      lastSeenAt: data.lastSeenAt.present
          ? data.lastSeenAt.value
          : this.lastSeenAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeviceRow(')
          ..write('deviceId: $deviceId, ')
          ..write('name: $name, ')
          ..write('platform: $platform, ')
          ..write('appVersion: $appVersion, ')
          ..write('address: $address, ')
          ..write('pairStatus: $pairStatus, ')
          ..write('pairedAt: $pairedAt, ')
          ..write('lastSeenAt: $lastSeenAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    deviceId,
    name,
    platform,
    appVersion,
    address,
    pairStatus,
    pairedAt,
    lastSeenAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeviceRow &&
          other.deviceId == this.deviceId &&
          other.name == this.name &&
          other.platform == this.platform &&
          other.appVersion == this.appVersion &&
          other.address == this.address &&
          other.pairStatus == this.pairStatus &&
          other.pairedAt == this.pairedAt &&
          other.lastSeenAt == this.lastSeenAt);
}

class DevicesCompanion extends UpdateCompanion<DeviceRow> {
  final Value<String> deviceId;
  final Value<String> name;
  final Value<String> platform;
  final Value<String?> appVersion;
  final Value<String?> address;
  final Value<String> pairStatus;
  final Value<DateTime?> pairedAt;
  final Value<DateTime?> lastSeenAt;
  final Value<int> rowid;
  const DevicesCompanion({
    this.deviceId = const Value.absent(),
    this.name = const Value.absent(),
    this.platform = const Value.absent(),
    this.appVersion = const Value.absent(),
    this.address = const Value.absent(),
    this.pairStatus = const Value.absent(),
    this.pairedAt = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DevicesCompanion.insert({
    required String deviceId,
    required String name,
    required String platform,
    this.appVersion = const Value.absent(),
    this.address = const Value.absent(),
    required String pairStatus,
    this.pairedAt = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : deviceId = Value(deviceId),
       name = Value(name),
       platform = Value(platform),
       pairStatus = Value(pairStatus);
  static Insertable<DeviceRow> custom({
    Expression<String>? deviceId,
    Expression<String>? name,
    Expression<String>? platform,
    Expression<String>? appVersion,
    Expression<String>? address,
    Expression<String>? pairStatus,
    Expression<DateTime>? pairedAt,
    Expression<DateTime>? lastSeenAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceId != null) 'device_id': deviceId,
      if (name != null) 'name': name,
      if (platform != null) 'platform': platform,
      if (appVersion != null) 'app_version': appVersion,
      if (address != null) 'address': address,
      if (pairStatus != null) 'pair_status': pairStatus,
      if (pairedAt != null) 'paired_at': pairedAt,
      if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DevicesCompanion copyWith({
    Value<String>? deviceId,
    Value<String>? name,
    Value<String>? platform,
    Value<String?>? appVersion,
    Value<String?>? address,
    Value<String>? pairStatus,
    Value<DateTime?>? pairedAt,
    Value<DateTime?>? lastSeenAt,
    Value<int>? rowid,
  }) {
    return DevicesCompanion(
      deviceId: deviceId ?? this.deviceId,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      appVersion: appVersion ?? this.appVersion,
      address: address ?? this.address,
      pairStatus: pairStatus ?? this.pairStatus,
      pairedAt: pairedAt ?? this.pairedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (platform.present) {
      map['platform'] = Variable<String>(platform.value);
    }
    if (appVersion.present) {
      map['app_version'] = Variable<String>(appVersion.value);
    }
    if (address.present) {
      map['address'] = Variable<String>(address.value);
    }
    if (pairStatus.present) {
      map['pair_status'] = Variable<String>(pairStatus.value);
    }
    if (pairedAt.present) {
      map['paired_at'] = Variable<DateTime>(pairedAt.value);
    }
    if (lastSeenAt.present) {
      map['last_seen_at'] = Variable<DateTime>(lastSeenAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DevicesCompanion(')
          ..write('deviceId: $deviceId, ')
          ..write('name: $name, ')
          ..write('platform: $platform, ')
          ..write('appVersion: $appVersion, ')
          ..write('address: $address, ')
          ..write('pairStatus: $pairStatus, ')
          ..write('pairedAt: $pairedAt, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncEventsTable extends SyncEvents
    with TableInfo<$SyncEventsTable, SyncEventRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _eventIdMeta = const VerificationMeta(
    'eventId',
  );
  @override
  late final GeneratedColumn<String> eventId = GeneratedColumn<String>(
    'event_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationMeta = const VerificationMeta(
    'operation',
  );
  @override
  late final GeneratedColumn<String> operation = GeneratedColumn<String>(
    'operation',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _timestampMeta = const VerificationMeta(
    'timestamp',
  );
  @override
  late final GeneratedColumn<DateTime> timestamp = GeneratedColumn<DateTime>(
    'timestamp',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('{}'),
  );
  static const VerificationMeta _receivedAtMeta = const VerificationMeta(
    'receivedAt',
  );
  @override
  late final GeneratedColumn<DateTime> receivedAt = GeneratedColumn<DateTime>(
    'received_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    eventId,
    deviceId,
    entityType,
    entityId,
    operation,
    timestamp,
    version,
    payload,
    receivedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncEventRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('event_id')) {
      context.handle(
        _eventIdMeta,
        eventId.isAcceptableOrUnknown(data['event_id']!, _eventIdMeta),
      );
    } else if (isInserting) {
      context.missing(_eventIdMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('operation')) {
      context.handle(
        _operationMeta,
        operation.isAcceptableOrUnknown(data['operation']!, _operationMeta),
      );
    } else if (isInserting) {
      context.missing(_operationMeta);
    }
    if (data.containsKey('timestamp')) {
      context.handle(
        _timestampMeta,
        timestamp.isAcceptableOrUnknown(data['timestamp']!, _timestampMeta),
      );
    } else if (isInserting) {
      context.missing(_timestampMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    }
    if (data.containsKey('received_at')) {
      context.handle(
        _receivedAtMeta,
        receivedAt.isAcceptableOrUnknown(data['received_at']!, _receivedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {eventId};
  @override
  SyncEventRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncEventRow(
      eventId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}event_id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      operation: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation'],
      )!,
      timestamp: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}timestamp'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      receivedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}received_at'],
      )!,
    );
  }

  @override
  $SyncEventsTable createAlias(String alias) {
    return $SyncEventsTable(attachedDatabase, alias);
  }
}

class SyncEventRow extends DataClass implements Insertable<SyncEventRow> {
  /// 事件唯一标识（UUID，来源设备生成）
  final String eventId;

  /// 来源设备（事件的生产者）
  final String deviceId;

  /// 实体类型：reading_progress / favorite / tag / comic_tag /
  /// collection / collection_comic
  final String entityType;

  /// 实体跨设备标识（漫画用 sourcePath 基名、标签/集合用名称）
  final String entityId;

  /// 操作：create / update / delete（delete = 墓碑）
  final String operation;

  /// 事件时间戳（LWW 冲突解决依据）
  final DateTime timestamp;
  final int version;

  /// 变更内容（JSON）
  final String payload;

  /// 本机收到 / 产生该事件的时间
  final DateTime receivedAt;
  const SyncEventRow({
    required this.eventId,
    required this.deviceId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.timestamp,
    required this.version,
    required this.payload,
    required this.receivedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['event_id'] = Variable<String>(eventId);
    map['device_id'] = Variable<String>(deviceId);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['operation'] = Variable<String>(operation);
    map['timestamp'] = Variable<DateTime>(timestamp);
    map['version'] = Variable<int>(version);
    map['payload'] = Variable<String>(payload);
    map['received_at'] = Variable<DateTime>(receivedAt);
    return map;
  }

  SyncEventsCompanion toCompanion(bool nullToAbsent) {
    return SyncEventsCompanion(
      eventId: Value(eventId),
      deviceId: Value(deviceId),
      entityType: Value(entityType),
      entityId: Value(entityId),
      operation: Value(operation),
      timestamp: Value(timestamp),
      version: Value(version),
      payload: Value(payload),
      receivedAt: Value(receivedAt),
    );
  }

  factory SyncEventRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncEventRow(
      eventId: serializer.fromJson<String>(json['eventId']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      operation: serializer.fromJson<String>(json['operation']),
      timestamp: serializer.fromJson<DateTime>(json['timestamp']),
      version: serializer.fromJson<int>(json['version']),
      payload: serializer.fromJson<String>(json['payload']),
      receivedAt: serializer.fromJson<DateTime>(json['receivedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'eventId': serializer.toJson<String>(eventId),
      'deviceId': serializer.toJson<String>(deviceId),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'operation': serializer.toJson<String>(operation),
      'timestamp': serializer.toJson<DateTime>(timestamp),
      'version': serializer.toJson<int>(version),
      'payload': serializer.toJson<String>(payload),
      'receivedAt': serializer.toJson<DateTime>(receivedAt),
    };
  }

  SyncEventRow copyWith({
    String? eventId,
    String? deviceId,
    String? entityType,
    String? entityId,
    String? operation,
    DateTime? timestamp,
    int? version,
    String? payload,
    DateTime? receivedAt,
  }) => SyncEventRow(
    eventId: eventId ?? this.eventId,
    deviceId: deviceId ?? this.deviceId,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    operation: operation ?? this.operation,
    timestamp: timestamp ?? this.timestamp,
    version: version ?? this.version,
    payload: payload ?? this.payload,
    receivedAt: receivedAt ?? this.receivedAt,
  );
  SyncEventRow copyWithCompanion(SyncEventsCompanion data) {
    return SyncEventRow(
      eventId: data.eventId.present ? data.eventId.value : this.eventId,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      operation: data.operation.present ? data.operation.value : this.operation,
      timestamp: data.timestamp.present ? data.timestamp.value : this.timestamp,
      version: data.version.present ? data.version.value : this.version,
      payload: data.payload.present ? data.payload.value : this.payload,
      receivedAt: data.receivedAt.present
          ? data.receivedAt.value
          : this.receivedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncEventRow(')
          ..write('eventId: $eventId, ')
          ..write('deviceId: $deviceId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('operation: $operation, ')
          ..write('timestamp: $timestamp, ')
          ..write('version: $version, ')
          ..write('payload: $payload, ')
          ..write('receivedAt: $receivedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    eventId,
    deviceId,
    entityType,
    entityId,
    operation,
    timestamp,
    version,
    payload,
    receivedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncEventRow &&
          other.eventId == this.eventId &&
          other.deviceId == this.deviceId &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.operation == this.operation &&
          other.timestamp == this.timestamp &&
          other.version == this.version &&
          other.payload == this.payload &&
          other.receivedAt == this.receivedAt);
}

class SyncEventsCompanion extends UpdateCompanion<SyncEventRow> {
  final Value<String> eventId;
  final Value<String> deviceId;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> operation;
  final Value<DateTime> timestamp;
  final Value<int> version;
  final Value<String> payload;
  final Value<DateTime> receivedAt;
  final Value<int> rowid;
  const SyncEventsCompanion({
    this.eventId = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.operation = const Value.absent(),
    this.timestamp = const Value.absent(),
    this.version = const Value.absent(),
    this.payload = const Value.absent(),
    this.receivedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncEventsCompanion.insert({
    required String eventId,
    required String deviceId,
    required String entityType,
    required String entityId,
    required String operation,
    required DateTime timestamp,
    this.version = const Value.absent(),
    this.payload = const Value.absent(),
    this.receivedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : eventId = Value(eventId),
       deviceId = Value(deviceId),
       entityType = Value(entityType),
       entityId = Value(entityId),
       operation = Value(operation),
       timestamp = Value(timestamp);
  static Insertable<SyncEventRow> custom({
    Expression<String>? eventId,
    Expression<String>? deviceId,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? operation,
    Expression<DateTime>? timestamp,
    Expression<int>? version,
    Expression<String>? payload,
    Expression<DateTime>? receivedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (eventId != null) 'event_id': eventId,
      if (deviceId != null) 'device_id': deviceId,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (operation != null) 'operation': operation,
      if (timestamp != null) 'timestamp': timestamp,
      if (version != null) 'version': version,
      if (payload != null) 'payload': payload,
      if (receivedAt != null) 'received_at': receivedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncEventsCompanion copyWith({
    Value<String>? eventId,
    Value<String>? deviceId,
    Value<String>? entityType,
    Value<String>? entityId,
    Value<String>? operation,
    Value<DateTime>? timestamp,
    Value<int>? version,
    Value<String>? payload,
    Value<DateTime>? receivedAt,
    Value<int>? rowid,
  }) {
    return SyncEventsCompanion(
      eventId: eventId ?? this.eventId,
      deviceId: deviceId ?? this.deviceId,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      operation: operation ?? this.operation,
      timestamp: timestamp ?? this.timestamp,
      version: version ?? this.version,
      payload: payload ?? this.payload,
      receivedAt: receivedAt ?? this.receivedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (eventId.present) {
      map['event_id'] = Variable<String>(eventId.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (operation.present) {
      map['operation'] = Variable<String>(operation.value);
    }
    if (timestamp.present) {
      map['timestamp'] = Variable<DateTime>(timestamp.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (receivedAt.present) {
      map['received_at'] = Variable<DateTime>(receivedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncEventsCompanion(')
          ..write('eventId: $eventId, ')
          ..write('deviceId: $deviceId, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('operation: $operation, ')
          ..write('timestamp: $timestamp, ')
          ..write('version: $version, ')
          ..write('payload: $payload, ')
          ..write('receivedAt: $receivedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncCursorsTable extends SyncCursors
    with TableInfo<$SyncCursorsTable, SyncCursorRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncCursorsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastPullAtMeta = const VerificationMeta(
    'lastPullAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPullAt = GeneratedColumn<DateTime>(
    'last_pull_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPushAtMeta = const VerificationMeta(
    'lastPushAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPushAt = GeneratedColumn<DateTime>(
    'last_push_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastSyncAtMeta = const VerificationMeta(
    'lastSyncAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSyncAt = GeneratedColumn<DateTime>(
    'last_sync_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastErrorMeta = const VerificationMeta(
    'lastError',
  );
  @override
  late final GeneratedColumn<String> lastError = GeneratedColumn<String>(
    'last_error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    deviceId,
    lastPullAt,
    lastPushAt,
    lastSyncAt,
    lastError,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_cursors';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncCursorRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('last_pull_at')) {
      context.handle(
        _lastPullAtMeta,
        lastPullAt.isAcceptableOrUnknown(
          data['last_pull_at']!,
          _lastPullAtMeta,
        ),
      );
    }
    if (data.containsKey('last_push_at')) {
      context.handle(
        _lastPushAtMeta,
        lastPushAt.isAcceptableOrUnknown(
          data['last_push_at']!,
          _lastPushAtMeta,
        ),
      );
    }
    if (data.containsKey('last_sync_at')) {
      context.handle(
        _lastSyncAtMeta,
        lastSyncAt.isAcceptableOrUnknown(
          data['last_sync_at']!,
          _lastSyncAtMeta,
        ),
      );
    }
    if (data.containsKey('last_error')) {
      context.handle(
        _lastErrorMeta,
        lastError.isAcceptableOrUnknown(data['last_error']!, _lastErrorMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {deviceId};
  @override
  SyncCursorRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncCursorRow(
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      lastPullAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_pull_at'],
      ),
      lastPushAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_push_at'],
      ),
      lastSyncAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_sync_at'],
      ),
      lastError: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_error'],
      ),
    );
  }

  @override
  $SyncCursorsTable createAlias(String alias) {
    return $SyncCursorsTable(attachedDatabase, alias);
  }
}

class SyncCursorRow extends DataClass implements Insertable<SyncCursorRow> {
  final String deviceId;

  /// 上次从对端拉取到的事件时间戳（增量 Pull 游标）
  final DateTime? lastPullAt;

  /// 上次推送给对端的事件时间戳（增量 Push 游标）
  final DateTime? lastPushAt;

  /// 最近一次成功同步时间（UI 展示 Last Sync Time）
  final DateTime? lastSyncAt;

  /// 最近一次失败原因（UI 展示 Error / Retry）
  final String? lastError;
  const SyncCursorRow({
    required this.deviceId,
    this.lastPullAt,
    this.lastPushAt,
    this.lastSyncAt,
    this.lastError,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['device_id'] = Variable<String>(deviceId);
    if (!nullToAbsent || lastPullAt != null) {
      map['last_pull_at'] = Variable<DateTime>(lastPullAt);
    }
    if (!nullToAbsent || lastPushAt != null) {
      map['last_push_at'] = Variable<DateTime>(lastPushAt);
    }
    if (!nullToAbsent || lastSyncAt != null) {
      map['last_sync_at'] = Variable<DateTime>(lastSyncAt);
    }
    if (!nullToAbsent || lastError != null) {
      map['last_error'] = Variable<String>(lastError);
    }
    return map;
  }

  SyncCursorsCompanion toCompanion(bool nullToAbsent) {
    return SyncCursorsCompanion(
      deviceId: Value(deviceId),
      lastPullAt: lastPullAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPullAt),
      lastPushAt: lastPushAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPushAt),
      lastSyncAt: lastSyncAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncAt),
      lastError: lastError == null && nullToAbsent
          ? const Value.absent()
          : Value(lastError),
    );
  }

  factory SyncCursorRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncCursorRow(
      deviceId: serializer.fromJson<String>(json['deviceId']),
      lastPullAt: serializer.fromJson<DateTime?>(json['lastPullAt']),
      lastPushAt: serializer.fromJson<DateTime?>(json['lastPushAt']),
      lastSyncAt: serializer.fromJson<DateTime?>(json['lastSyncAt']),
      lastError: serializer.fromJson<String?>(json['lastError']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'deviceId': serializer.toJson<String>(deviceId),
      'lastPullAt': serializer.toJson<DateTime?>(lastPullAt),
      'lastPushAt': serializer.toJson<DateTime?>(lastPushAt),
      'lastSyncAt': serializer.toJson<DateTime?>(lastSyncAt),
      'lastError': serializer.toJson<String?>(lastError),
    };
  }

  SyncCursorRow copyWith({
    String? deviceId,
    Value<DateTime?> lastPullAt = const Value.absent(),
    Value<DateTime?> lastPushAt = const Value.absent(),
    Value<DateTime?> lastSyncAt = const Value.absent(),
    Value<String?> lastError = const Value.absent(),
  }) => SyncCursorRow(
    deviceId: deviceId ?? this.deviceId,
    lastPullAt: lastPullAt.present ? lastPullAt.value : this.lastPullAt,
    lastPushAt: lastPushAt.present ? lastPushAt.value : this.lastPushAt,
    lastSyncAt: lastSyncAt.present ? lastSyncAt.value : this.lastSyncAt,
    lastError: lastError.present ? lastError.value : this.lastError,
  );
  SyncCursorRow copyWithCompanion(SyncCursorsCompanion data) {
    return SyncCursorRow(
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      lastPullAt: data.lastPullAt.present
          ? data.lastPullAt.value
          : this.lastPullAt,
      lastPushAt: data.lastPushAt.present
          ? data.lastPushAt.value
          : this.lastPushAt,
      lastSyncAt: data.lastSyncAt.present
          ? data.lastSyncAt.value
          : this.lastSyncAt,
      lastError: data.lastError.present ? data.lastError.value : this.lastError,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncCursorRow(')
          ..write('deviceId: $deviceId, ')
          ..write('lastPullAt: $lastPullAt, ')
          ..write('lastPushAt: $lastPushAt, ')
          ..write('lastSyncAt: $lastSyncAt, ')
          ..write('lastError: $lastError')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(deviceId, lastPullAt, lastPushAt, lastSyncAt, lastError);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncCursorRow &&
          other.deviceId == this.deviceId &&
          other.lastPullAt == this.lastPullAt &&
          other.lastPushAt == this.lastPushAt &&
          other.lastSyncAt == this.lastSyncAt &&
          other.lastError == this.lastError);
}

class SyncCursorsCompanion extends UpdateCompanion<SyncCursorRow> {
  final Value<String> deviceId;
  final Value<DateTime?> lastPullAt;
  final Value<DateTime?> lastPushAt;
  final Value<DateTime?> lastSyncAt;
  final Value<String?> lastError;
  final Value<int> rowid;
  const SyncCursorsCompanion({
    this.deviceId = const Value.absent(),
    this.lastPullAt = const Value.absent(),
    this.lastPushAt = const Value.absent(),
    this.lastSyncAt = const Value.absent(),
    this.lastError = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncCursorsCompanion.insert({
    required String deviceId,
    this.lastPullAt = const Value.absent(),
    this.lastPushAt = const Value.absent(),
    this.lastSyncAt = const Value.absent(),
    this.lastError = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : deviceId = Value(deviceId);
  static Insertable<SyncCursorRow> custom({
    Expression<String>? deviceId,
    Expression<DateTime>? lastPullAt,
    Expression<DateTime>? lastPushAt,
    Expression<DateTime>? lastSyncAt,
    Expression<String>? lastError,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (deviceId != null) 'device_id': deviceId,
      if (lastPullAt != null) 'last_pull_at': lastPullAt,
      if (lastPushAt != null) 'last_push_at': lastPushAt,
      if (lastSyncAt != null) 'last_sync_at': lastSyncAt,
      if (lastError != null) 'last_error': lastError,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncCursorsCompanion copyWith({
    Value<String>? deviceId,
    Value<DateTime?>? lastPullAt,
    Value<DateTime?>? lastPushAt,
    Value<DateTime?>? lastSyncAt,
    Value<String?>? lastError,
    Value<int>? rowid,
  }) {
    return SyncCursorsCompanion(
      deviceId: deviceId ?? this.deviceId,
      lastPullAt: lastPullAt ?? this.lastPullAt,
      lastPushAt: lastPushAt ?? this.lastPushAt,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      lastError: lastError ?? this.lastError,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (lastPullAt.present) {
      map['last_pull_at'] = Variable<DateTime>(lastPullAt.value);
    }
    if (lastPushAt.present) {
      map['last_push_at'] = Variable<DateTime>(lastPushAt.value);
    }
    if (lastSyncAt.present) {
      map['last_sync_at'] = Variable<DateTime>(lastSyncAt.value);
    }
    if (lastError.present) {
      map['last_error'] = Variable<String>(lastError.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncCursorsCompanion(')
          ..write('deviceId: $deviceId, ')
          ..write('lastPullAt: $lastPullAt, ')
          ..write('lastPushAt: $lastPushAt, ')
          ..write('lastSyncAt: $lastSyncAt, ')
          ..write('lastError: $lastError, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncConflictsTable extends SyncConflicts
    with TableInfo<$SyncConflictsTable, SyncConflictRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncConflictsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _entityTypeMeta = const VerificationMeta(
    'entityType',
  );
  @override
  late final GeneratedColumn<String> entityType = GeneratedColumn<String>(
    'entity_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _resolutionMeta = const VerificationMeta(
    'resolution',
  );
  @override
  late final GeneratedColumn<String> resolution = GeneratedColumn<String>(
    'resolution',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _detailMeta = const VerificationMeta('detail');
  @override
  late final GeneratedColumn<String> detail = GeneratedColumn<String>(
    'detail',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    entityType,
    entityId,
    resolution,
    detail,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sync_conflicts';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncConflictRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('entity_type')) {
      context.handle(
        _entityTypeMeta,
        entityType.isAcceptableOrUnknown(data['entity_type']!, _entityTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_entityTypeMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entityIdMeta);
    }
    if (data.containsKey('resolution')) {
      context.handle(
        _resolutionMeta,
        resolution.isAcceptableOrUnknown(data['resolution']!, _resolutionMeta),
      );
    } else if (isInserting) {
      context.missing(_resolutionMeta);
    }
    if (data.containsKey('detail')) {
      context.handle(
        _detailMeta,
        detail.isAcceptableOrUnknown(data['detail']!, _detailMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SyncConflictRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncConflictRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      entityType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_type'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      )!,
      resolution: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}resolution'],
      )!,
      detail: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}detail'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $SyncConflictsTable createAlias(String alias) {
    return $SyncConflictsTable(attachedDatabase, alias);
  }
}

class SyncConflictRow extends DataClass implements Insertable<SyncConflictRow> {
  final int id;
  final String entityType;
  final String entityId;

  /// 解决方式：local_wins / remote_wins / merged / skipped
  final String resolution;

  /// 冲突详情（本地值 / 远程值摘要）
  final String detail;
  final DateTime createdAt;
  const SyncConflictRow({
    required this.id,
    required this.entityType,
    required this.entityId,
    required this.resolution,
    required this.detail,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['entity_type'] = Variable<String>(entityType);
    map['entity_id'] = Variable<String>(entityId);
    map['resolution'] = Variable<String>(resolution);
    map['detail'] = Variable<String>(detail);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  SyncConflictsCompanion toCompanion(bool nullToAbsent) {
    return SyncConflictsCompanion(
      id: Value(id),
      entityType: Value(entityType),
      entityId: Value(entityId),
      resolution: Value(resolution),
      detail: Value(detail),
      createdAt: Value(createdAt),
    );
  }

  factory SyncConflictRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncConflictRow(
      id: serializer.fromJson<int>(json['id']),
      entityType: serializer.fromJson<String>(json['entityType']),
      entityId: serializer.fromJson<String>(json['entityId']),
      resolution: serializer.fromJson<String>(json['resolution']),
      detail: serializer.fromJson<String>(json['detail']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'entityType': serializer.toJson<String>(entityType),
      'entityId': serializer.toJson<String>(entityId),
      'resolution': serializer.toJson<String>(resolution),
      'detail': serializer.toJson<String>(detail),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  SyncConflictRow copyWith({
    int? id,
    String? entityType,
    String? entityId,
    String? resolution,
    String? detail,
    DateTime? createdAt,
  }) => SyncConflictRow(
    id: id ?? this.id,
    entityType: entityType ?? this.entityType,
    entityId: entityId ?? this.entityId,
    resolution: resolution ?? this.resolution,
    detail: detail ?? this.detail,
    createdAt: createdAt ?? this.createdAt,
  );
  SyncConflictRow copyWithCompanion(SyncConflictsCompanion data) {
    return SyncConflictRow(
      id: data.id.present ? data.id.value : this.id,
      entityType: data.entityType.present
          ? data.entityType.value
          : this.entityType,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      resolution: data.resolution.present
          ? data.resolution.value
          : this.resolution,
      detail: data.detail.present ? data.detail.value : this.detail,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncConflictRow(')
          ..write('id: $id, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('resolution: $resolution, ')
          ..write('detail: $detail, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, entityType, entityId, resolution, detail, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncConflictRow &&
          other.id == this.id &&
          other.entityType == this.entityType &&
          other.entityId == this.entityId &&
          other.resolution == this.resolution &&
          other.detail == this.detail &&
          other.createdAt == this.createdAt);
}

class SyncConflictsCompanion extends UpdateCompanion<SyncConflictRow> {
  final Value<int> id;
  final Value<String> entityType;
  final Value<String> entityId;
  final Value<String> resolution;
  final Value<String> detail;
  final Value<DateTime> createdAt;
  const SyncConflictsCompanion({
    this.id = const Value.absent(),
    this.entityType = const Value.absent(),
    this.entityId = const Value.absent(),
    this.resolution = const Value.absent(),
    this.detail = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  SyncConflictsCompanion.insert({
    this.id = const Value.absent(),
    required String entityType,
    required String entityId,
    required String resolution,
    this.detail = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : entityType = Value(entityType),
       entityId = Value(entityId),
       resolution = Value(resolution);
  static Insertable<SyncConflictRow> custom({
    Expression<int>? id,
    Expression<String>? entityType,
    Expression<String>? entityId,
    Expression<String>? resolution,
    Expression<String>? detail,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (entityType != null) 'entity_type': entityType,
      if (entityId != null) 'entity_id': entityId,
      if (resolution != null) 'resolution': resolution,
      if (detail != null) 'detail': detail,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  SyncConflictsCompanion copyWith({
    Value<int>? id,
    Value<String>? entityType,
    Value<String>? entityId,
    Value<String>? resolution,
    Value<String>? detail,
    Value<DateTime>? createdAt,
  }) {
    return SyncConflictsCompanion(
      id: id ?? this.id,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      resolution: resolution ?? this.resolution,
      detail: detail ?? this.detail,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (entityType.present) {
      map['entity_type'] = Variable<String>(entityType.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (resolution.present) {
      map['resolution'] = Variable<String>(resolution.value);
    }
    if (detail.present) {
      map['detail'] = Variable<String>(detail.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncConflictsCompanion(')
          ..write('id: $id, ')
          ..write('entityType: $entityType, ')
          ..write('entityId: $entityId, ')
          ..write('resolution: $resolution, ')
          ..write('detail: $detail, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $TransferTasksTable extends TransferTasks
    with TableInfo<$TransferTasksTable, TransferTaskRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TransferTasksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _deviceIdMeta = const VerificationMeta(
    'deviceId',
  );
  @override
  late final GeneratedColumn<String> deviceId = GeneratedColumn<String>(
    'device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _directionMeta = const VerificationMeta(
    'direction',
  );
  @override
  late final GeneratedColumn<String> direction = GeneratedColumn<String>(
    'direction',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('download'),
  );
  static const VerificationMeta _comicSyncKeyMeta = const VerificationMeta(
    'comicSyncKey',
  );
  @override
  late final GeneratedColumn<String> comicSyncKey = GeneratedColumn<String>(
    'comic_sync_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _comicTitleMeta = const VerificationMeta(
    'comicTitle',
  );
  @override
  late final GeneratedColumn<String> comicTitle = GeneratedColumn<String>(
    'comic_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _chapterSortKeyMeta = const VerificationMeta(
    'chapterSortKey',
  );
  @override
  late final GeneratedColumn<String> chapterSortKey = GeneratedColumn<String>(
    'chapter_sort_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _chapterTitleMeta = const VerificationMeta(
    'chapterTitle',
  );
  @override
  late final GeneratedColumn<String> chapterTitle = GeneratedColumn<String>(
    'chapter_title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _remoteRefMeta = const VerificationMeta(
    'remoteRef',
  );
  @override
  late final GeneratedColumn<String> remoteRef = GeneratedColumn<String>(
    'remote_ref',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _fileHashMeta = const VerificationMeta(
    'fileHash',
  );
  @override
  late final GeneratedColumn<String> fileHash = GeneratedColumn<String>(
    'file_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _remoteMtimeMeta = const VerificationMeta(
    'remoteMtime',
  );
  @override
  late final GeneratedColumn<int> remoteMtime = GeneratedColumn<int>(
    'remote_mtime',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _targetPathMeta = const VerificationMeta(
    'targetPath',
  );
  @override
  late final GeneratedColumn<String> targetPath = GeneratedColumn<String>(
    'target_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<String> state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('pending'),
  );
  static const VerificationMeta _transferredBytesMeta = const VerificationMeta(
    'transferredBytes',
  );
  @override
  late final GeneratedColumn<int> transferredBytes = GeneratedColumn<int>(
    'transferred_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _errorMeta = const VerificationMeta('error');
  @override
  late final GeneratedColumn<String> error = GeneratedColumn<String>(
    'error',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    deviceId,
    direction,
    comicSyncKey,
    comicTitle,
    chapterSortKey,
    chapterTitle,
    remoteRef,
    fileName,
    fileSize,
    fileHash,
    remoteMtime,
    targetPath,
    state,
    transferredBytes,
    attempts,
    error,
    createdAt,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'transfer_tasks';
  @override
  VerificationContext validateIntegrity(
    Insertable<TransferTaskRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('device_id')) {
      context.handle(
        _deviceIdMeta,
        deviceId.isAcceptableOrUnknown(data['device_id']!, _deviceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_deviceIdMeta);
    }
    if (data.containsKey('direction')) {
      context.handle(
        _directionMeta,
        direction.isAcceptableOrUnknown(data['direction']!, _directionMeta),
      );
    }
    if (data.containsKey('comic_sync_key')) {
      context.handle(
        _comicSyncKeyMeta,
        comicSyncKey.isAcceptableOrUnknown(
          data['comic_sync_key']!,
          _comicSyncKeyMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_comicSyncKeyMeta);
    }
    if (data.containsKey('comic_title')) {
      context.handle(
        _comicTitleMeta,
        comicTitle.isAcceptableOrUnknown(data['comic_title']!, _comicTitleMeta),
      );
    }
    if (data.containsKey('chapter_sort_key')) {
      context.handle(
        _chapterSortKeyMeta,
        chapterSortKey.isAcceptableOrUnknown(
          data['chapter_sort_key']!,
          _chapterSortKeyMeta,
        ),
      );
    }
    if (data.containsKey('chapter_title')) {
      context.handle(
        _chapterTitleMeta,
        chapterTitle.isAcceptableOrUnknown(
          data['chapter_title']!,
          _chapterTitleMeta,
        ),
      );
    }
    if (data.containsKey('remote_ref')) {
      context.handle(
        _remoteRefMeta,
        remoteRef.isAcceptableOrUnknown(data['remote_ref']!, _remoteRefMeta),
      );
    } else if (isInserting) {
      context.missing(_remoteRefMeta);
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    } else if (isInserting) {
      context.missing(_fileNameMeta);
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    }
    if (data.containsKey('file_hash')) {
      context.handle(
        _fileHashMeta,
        fileHash.isAcceptableOrUnknown(data['file_hash']!, _fileHashMeta),
      );
    }
    if (data.containsKey('remote_mtime')) {
      context.handle(
        _remoteMtimeMeta,
        remoteMtime.isAcceptableOrUnknown(
          data['remote_mtime']!,
          _remoteMtimeMeta,
        ),
      );
    }
    if (data.containsKey('target_path')) {
      context.handle(
        _targetPathMeta,
        targetPath.isAcceptableOrUnknown(data['target_path']!, _targetPathMeta),
      );
    } else if (isInserting) {
      context.missing(_targetPathMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    }
    if (data.containsKey('transferred_bytes')) {
      context.handle(
        _transferredBytesMeta,
        transferredBytes.isAcceptableOrUnknown(
          data['transferred_bytes']!,
          _transferredBytesMeta,
        ),
      );
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('error')) {
      context.handle(
        _errorMeta,
        error.isAcceptableOrUnknown(data['error']!, _errorMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TransferTaskRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TransferTaskRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      deviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}device_id'],
      )!,
      direction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}direction'],
      )!,
      comicSyncKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_sync_key'],
      )!,
      comicTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}comic_title'],
      )!,
      chapterSortKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chapter_sort_key'],
      )!,
      chapterTitle: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}chapter_title'],
      )!,
      remoteRef: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}remote_ref'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      )!,
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      )!,
      fileHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_hash'],
      ),
      remoteMtime: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}remote_mtime'],
      )!,
      targetPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_path'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state'],
      )!,
      transferredBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}transferred_bytes'],
      )!,
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      error: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error'],
      ),
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TransferTasksTable createAlias(String alias) {
    return $TransferTasksTable(attachedDatabase, alias);
  }
}

class TransferTaskRow extends DataClass implements Insertable<TransferTaskRow> {
  /// 任务唯一标识（UUID）
  final String id;

  /// 对端设备（下载 = 来源设备）
  final String deviceId;

  /// 传输方向：download / upload
  final String direction;

  /// 漫画跨设备标识（sourcePath 基名）
  final String comicSyncKey;
  final String comicTitle;

  /// 章节排序键（本地目录名）+ 标题
  final String chapterSortKey;
  final String chapterTitle;

  /// 服务端文件引用（base64url("chapterId\0fileName")，下载用）
  final String remoteRef;

  /// 文件名（章节目录内的相对名 / 压缩包文件名）
  final String fileName;
  final int fileSize;
  final String? fileHash;

  /// 远端文件修改时间（毫秒 epoch；下载完成后回写到本地文件，
  /// 保证幂等：再次比对时 mtime 一致不重复下载）
  final int remoteMtime;

  /// 本地目标路径（.part 临时文件 = targetPath + '.part'）
  final String targetPath;

  /// pending / running / paused / completed / failed / canceled
  final String state;
  final int transferredBytes;
  final int attempts;
  final String? error;
  final DateTime createdAt;
  final DateTime updatedAt;
  const TransferTaskRow({
    required this.id,
    required this.deviceId,
    required this.direction,
    required this.comicSyncKey,
    required this.comicTitle,
    required this.chapterSortKey,
    required this.chapterTitle,
    required this.remoteRef,
    required this.fileName,
    required this.fileSize,
    this.fileHash,
    required this.remoteMtime,
    required this.targetPath,
    required this.state,
    required this.transferredBytes,
    required this.attempts,
    this.error,
    required this.createdAt,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['device_id'] = Variable<String>(deviceId);
    map['direction'] = Variable<String>(direction);
    map['comic_sync_key'] = Variable<String>(comicSyncKey);
    map['comic_title'] = Variable<String>(comicTitle);
    map['chapter_sort_key'] = Variable<String>(chapterSortKey);
    map['chapter_title'] = Variable<String>(chapterTitle);
    map['remote_ref'] = Variable<String>(remoteRef);
    map['file_name'] = Variable<String>(fileName);
    map['file_size'] = Variable<int>(fileSize);
    if (!nullToAbsent || fileHash != null) {
      map['file_hash'] = Variable<String>(fileHash);
    }
    map['remote_mtime'] = Variable<int>(remoteMtime);
    map['target_path'] = Variable<String>(targetPath);
    map['state'] = Variable<String>(state);
    map['transferred_bytes'] = Variable<int>(transferredBytes);
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || error != null) {
      map['error'] = Variable<String>(error);
    }
    map['created_at'] = Variable<DateTime>(createdAt);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TransferTasksCompanion toCompanion(bool nullToAbsent) {
    return TransferTasksCompanion(
      id: Value(id),
      deviceId: Value(deviceId),
      direction: Value(direction),
      comicSyncKey: Value(comicSyncKey),
      comicTitle: Value(comicTitle),
      chapterSortKey: Value(chapterSortKey),
      chapterTitle: Value(chapterTitle),
      remoteRef: Value(remoteRef),
      fileName: Value(fileName),
      fileSize: Value(fileSize),
      fileHash: fileHash == null && nullToAbsent
          ? const Value.absent()
          : Value(fileHash),
      remoteMtime: Value(remoteMtime),
      targetPath: Value(targetPath),
      state: Value(state),
      transferredBytes: Value(transferredBytes),
      attempts: Value(attempts),
      error: error == null && nullToAbsent
          ? const Value.absent()
          : Value(error),
      createdAt: Value(createdAt),
      updatedAt: Value(updatedAt),
    );
  }

  factory TransferTaskRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TransferTaskRow(
      id: serializer.fromJson<String>(json['id']),
      deviceId: serializer.fromJson<String>(json['deviceId']),
      direction: serializer.fromJson<String>(json['direction']),
      comicSyncKey: serializer.fromJson<String>(json['comicSyncKey']),
      comicTitle: serializer.fromJson<String>(json['comicTitle']),
      chapterSortKey: serializer.fromJson<String>(json['chapterSortKey']),
      chapterTitle: serializer.fromJson<String>(json['chapterTitle']),
      remoteRef: serializer.fromJson<String>(json['remoteRef']),
      fileName: serializer.fromJson<String>(json['fileName']),
      fileSize: serializer.fromJson<int>(json['fileSize']),
      fileHash: serializer.fromJson<String?>(json['fileHash']),
      remoteMtime: serializer.fromJson<int>(json['remoteMtime']),
      targetPath: serializer.fromJson<String>(json['targetPath']),
      state: serializer.fromJson<String>(json['state']),
      transferredBytes: serializer.fromJson<int>(json['transferredBytes']),
      attempts: serializer.fromJson<int>(json['attempts']),
      error: serializer.fromJson<String?>(json['error']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'deviceId': serializer.toJson<String>(deviceId),
      'direction': serializer.toJson<String>(direction),
      'comicSyncKey': serializer.toJson<String>(comicSyncKey),
      'comicTitle': serializer.toJson<String>(comicTitle),
      'chapterSortKey': serializer.toJson<String>(chapterSortKey),
      'chapterTitle': serializer.toJson<String>(chapterTitle),
      'remoteRef': serializer.toJson<String>(remoteRef),
      'fileName': serializer.toJson<String>(fileName),
      'fileSize': serializer.toJson<int>(fileSize),
      'fileHash': serializer.toJson<String?>(fileHash),
      'remoteMtime': serializer.toJson<int>(remoteMtime),
      'targetPath': serializer.toJson<String>(targetPath),
      'state': serializer.toJson<String>(state),
      'transferredBytes': serializer.toJson<int>(transferredBytes),
      'attempts': serializer.toJson<int>(attempts),
      'error': serializer.toJson<String?>(error),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  TransferTaskRow copyWith({
    String? id,
    String? deviceId,
    String? direction,
    String? comicSyncKey,
    String? comicTitle,
    String? chapterSortKey,
    String? chapterTitle,
    String? remoteRef,
    String? fileName,
    int? fileSize,
    Value<String?> fileHash = const Value.absent(),
    int? remoteMtime,
    String? targetPath,
    String? state,
    int? transferredBytes,
    int? attempts,
    Value<String?> error = const Value.absent(),
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TransferTaskRow(
    id: id ?? this.id,
    deviceId: deviceId ?? this.deviceId,
    direction: direction ?? this.direction,
    comicSyncKey: comicSyncKey ?? this.comicSyncKey,
    comicTitle: comicTitle ?? this.comicTitle,
    chapterSortKey: chapterSortKey ?? this.chapterSortKey,
    chapterTitle: chapterTitle ?? this.chapterTitle,
    remoteRef: remoteRef ?? this.remoteRef,
    fileName: fileName ?? this.fileName,
    fileSize: fileSize ?? this.fileSize,
    fileHash: fileHash.present ? fileHash.value : this.fileHash,
    remoteMtime: remoteMtime ?? this.remoteMtime,
    targetPath: targetPath ?? this.targetPath,
    state: state ?? this.state,
    transferredBytes: transferredBytes ?? this.transferredBytes,
    attempts: attempts ?? this.attempts,
    error: error.present ? error.value : this.error,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TransferTaskRow copyWithCompanion(TransferTasksCompanion data) {
    return TransferTaskRow(
      id: data.id.present ? data.id.value : this.id,
      deviceId: data.deviceId.present ? data.deviceId.value : this.deviceId,
      direction: data.direction.present ? data.direction.value : this.direction,
      comicSyncKey: data.comicSyncKey.present
          ? data.comicSyncKey.value
          : this.comicSyncKey,
      comicTitle: data.comicTitle.present
          ? data.comicTitle.value
          : this.comicTitle,
      chapterSortKey: data.chapterSortKey.present
          ? data.chapterSortKey.value
          : this.chapterSortKey,
      chapterTitle: data.chapterTitle.present
          ? data.chapterTitle.value
          : this.chapterTitle,
      remoteRef: data.remoteRef.present ? data.remoteRef.value : this.remoteRef,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      fileHash: data.fileHash.present ? data.fileHash.value : this.fileHash,
      remoteMtime: data.remoteMtime.present
          ? data.remoteMtime.value
          : this.remoteMtime,
      targetPath: data.targetPath.present
          ? data.targetPath.value
          : this.targetPath,
      state: data.state.present ? data.state.value : this.state,
      transferredBytes: data.transferredBytes.present
          ? data.transferredBytes.value
          : this.transferredBytes,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      error: data.error.present ? data.error.value : this.error,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TransferTaskRow(')
          ..write('id: $id, ')
          ..write('deviceId: $deviceId, ')
          ..write('direction: $direction, ')
          ..write('comicSyncKey: $comicSyncKey, ')
          ..write('comicTitle: $comicTitle, ')
          ..write('chapterSortKey: $chapterSortKey, ')
          ..write('chapterTitle: $chapterTitle, ')
          ..write('remoteRef: $remoteRef, ')
          ..write('fileName: $fileName, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileHash: $fileHash, ')
          ..write('remoteMtime: $remoteMtime, ')
          ..write('targetPath: $targetPath, ')
          ..write('state: $state, ')
          ..write('transferredBytes: $transferredBytes, ')
          ..write('attempts: $attempts, ')
          ..write('error: $error, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    deviceId,
    direction,
    comicSyncKey,
    comicTitle,
    chapterSortKey,
    chapterTitle,
    remoteRef,
    fileName,
    fileSize,
    fileHash,
    remoteMtime,
    targetPath,
    state,
    transferredBytes,
    attempts,
    error,
    createdAt,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TransferTaskRow &&
          other.id == this.id &&
          other.deviceId == this.deviceId &&
          other.direction == this.direction &&
          other.comicSyncKey == this.comicSyncKey &&
          other.comicTitle == this.comicTitle &&
          other.chapterSortKey == this.chapterSortKey &&
          other.chapterTitle == this.chapterTitle &&
          other.remoteRef == this.remoteRef &&
          other.fileName == this.fileName &&
          other.fileSize == this.fileSize &&
          other.fileHash == this.fileHash &&
          other.remoteMtime == this.remoteMtime &&
          other.targetPath == this.targetPath &&
          other.state == this.state &&
          other.transferredBytes == this.transferredBytes &&
          other.attempts == this.attempts &&
          other.error == this.error &&
          other.createdAt == this.createdAt &&
          other.updatedAt == this.updatedAt);
}

class TransferTasksCompanion extends UpdateCompanion<TransferTaskRow> {
  final Value<String> id;
  final Value<String> deviceId;
  final Value<String> direction;
  final Value<String> comicSyncKey;
  final Value<String> comicTitle;
  final Value<String> chapterSortKey;
  final Value<String> chapterTitle;
  final Value<String> remoteRef;
  final Value<String> fileName;
  final Value<int> fileSize;
  final Value<String?> fileHash;
  final Value<int> remoteMtime;
  final Value<String> targetPath;
  final Value<String> state;
  final Value<int> transferredBytes;
  final Value<int> attempts;
  final Value<String?> error;
  final Value<DateTime> createdAt;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const TransferTasksCompanion({
    this.id = const Value.absent(),
    this.deviceId = const Value.absent(),
    this.direction = const Value.absent(),
    this.comicSyncKey = const Value.absent(),
    this.comicTitle = const Value.absent(),
    this.chapterSortKey = const Value.absent(),
    this.chapterTitle = const Value.absent(),
    this.remoteRef = const Value.absent(),
    this.fileName = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.fileHash = const Value.absent(),
    this.remoteMtime = const Value.absent(),
    this.targetPath = const Value.absent(),
    this.state = const Value.absent(),
    this.transferredBytes = const Value.absent(),
    this.attempts = const Value.absent(),
    this.error = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TransferTasksCompanion.insert({
    required String id,
    required String deviceId,
    this.direction = const Value.absent(),
    required String comicSyncKey,
    this.comicTitle = const Value.absent(),
    this.chapterSortKey = const Value.absent(),
    this.chapterTitle = const Value.absent(),
    required String remoteRef,
    required String fileName,
    this.fileSize = const Value.absent(),
    this.fileHash = const Value.absent(),
    this.remoteMtime = const Value.absent(),
    required String targetPath,
    this.state = const Value.absent(),
    this.transferredBytes = const Value.absent(),
    this.attempts = const Value.absent(),
    this.error = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       deviceId = Value(deviceId),
       comicSyncKey = Value(comicSyncKey),
       remoteRef = Value(remoteRef),
       fileName = Value(fileName),
       targetPath = Value(targetPath);
  static Insertable<TransferTaskRow> custom({
    Expression<String>? id,
    Expression<String>? deviceId,
    Expression<String>? direction,
    Expression<String>? comicSyncKey,
    Expression<String>? comicTitle,
    Expression<String>? chapterSortKey,
    Expression<String>? chapterTitle,
    Expression<String>? remoteRef,
    Expression<String>? fileName,
    Expression<int>? fileSize,
    Expression<String>? fileHash,
    Expression<int>? remoteMtime,
    Expression<String>? targetPath,
    Expression<String>? state,
    Expression<int>? transferredBytes,
    Expression<int>? attempts,
    Expression<String>? error,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (deviceId != null) 'device_id': deviceId,
      if (direction != null) 'direction': direction,
      if (comicSyncKey != null) 'comic_sync_key': comicSyncKey,
      if (comicTitle != null) 'comic_title': comicTitle,
      if (chapterSortKey != null) 'chapter_sort_key': chapterSortKey,
      if (chapterTitle != null) 'chapter_title': chapterTitle,
      if (remoteRef != null) 'remote_ref': remoteRef,
      if (fileName != null) 'file_name': fileName,
      if (fileSize != null) 'file_size': fileSize,
      if (fileHash != null) 'file_hash': fileHash,
      if (remoteMtime != null) 'remote_mtime': remoteMtime,
      if (targetPath != null) 'target_path': targetPath,
      if (state != null) 'state': state,
      if (transferredBytes != null) 'transferred_bytes': transferredBytes,
      if (attempts != null) 'attempts': attempts,
      if (error != null) 'error': error,
      if (createdAt != null) 'created_at': createdAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TransferTasksCompanion copyWith({
    Value<String>? id,
    Value<String>? deviceId,
    Value<String>? direction,
    Value<String>? comicSyncKey,
    Value<String>? comicTitle,
    Value<String>? chapterSortKey,
    Value<String>? chapterTitle,
    Value<String>? remoteRef,
    Value<String>? fileName,
    Value<int>? fileSize,
    Value<String?>? fileHash,
    Value<int>? remoteMtime,
    Value<String>? targetPath,
    Value<String>? state,
    Value<int>? transferredBytes,
    Value<int>? attempts,
    Value<String?>? error,
    Value<DateTime>? createdAt,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return TransferTasksCompanion(
      id: id ?? this.id,
      deviceId: deviceId ?? this.deviceId,
      direction: direction ?? this.direction,
      comicSyncKey: comicSyncKey ?? this.comicSyncKey,
      comicTitle: comicTitle ?? this.comicTitle,
      chapterSortKey: chapterSortKey ?? this.chapterSortKey,
      chapterTitle: chapterTitle ?? this.chapterTitle,
      remoteRef: remoteRef ?? this.remoteRef,
      fileName: fileName ?? this.fileName,
      fileSize: fileSize ?? this.fileSize,
      fileHash: fileHash ?? this.fileHash,
      remoteMtime: remoteMtime ?? this.remoteMtime,
      targetPath: targetPath ?? this.targetPath,
      state: state ?? this.state,
      transferredBytes: transferredBytes ?? this.transferredBytes,
      attempts: attempts ?? this.attempts,
      error: error ?? this.error,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (deviceId.present) {
      map['device_id'] = Variable<String>(deviceId.value);
    }
    if (direction.present) {
      map['direction'] = Variable<String>(direction.value);
    }
    if (comicSyncKey.present) {
      map['comic_sync_key'] = Variable<String>(comicSyncKey.value);
    }
    if (comicTitle.present) {
      map['comic_title'] = Variable<String>(comicTitle.value);
    }
    if (chapterSortKey.present) {
      map['chapter_sort_key'] = Variable<String>(chapterSortKey.value);
    }
    if (chapterTitle.present) {
      map['chapter_title'] = Variable<String>(chapterTitle.value);
    }
    if (remoteRef.present) {
      map['remote_ref'] = Variable<String>(remoteRef.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (fileHash.present) {
      map['file_hash'] = Variable<String>(fileHash.value);
    }
    if (remoteMtime.present) {
      map['remote_mtime'] = Variable<int>(remoteMtime.value);
    }
    if (targetPath.present) {
      map['target_path'] = Variable<String>(targetPath.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(state.value);
    }
    if (transferredBytes.present) {
      map['transferred_bytes'] = Variable<int>(transferredBytes.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (error.present) {
      map['error'] = Variable<String>(error.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TransferTasksCompanion(')
          ..write('id: $id, ')
          ..write('deviceId: $deviceId, ')
          ..write('direction: $direction, ')
          ..write('comicSyncKey: $comicSyncKey, ')
          ..write('comicTitle: $comicTitle, ')
          ..write('chapterSortKey: $chapterSortKey, ')
          ..write('chapterTitle: $chapterTitle, ')
          ..write('remoteRef: $remoteRef, ')
          ..write('fileName: $fileName, ')
          ..write('fileSize: $fileSize, ')
          ..write('fileHash: $fileHash, ')
          ..write('remoteMtime: $remoteMtime, ')
          ..write('targetPath: $targetPath, ')
          ..write('state: $state, ')
          ..write('transferredBytes: $transferredBytes, ')
          ..write('attempts: $attempts, ')
          ..write('error: $error, ')
          ..write('createdAt: $createdAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CharacterGroupsTable extends CharacterGroups
    with TableInfo<$CharacterGroupsTable, CharacterGroupRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CharacterGroupsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _localNumberMeta = const VerificationMeta(
    'localNumber',
  );
  @override
  late final GeneratedColumn<int> localNumber = GeneratedColumn<int>(
    'local_number',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    comicId,
    localNumber,
    name,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'character_groups';
  @override
  VerificationContext validateIntegrity(
    Insertable<CharacterGroupRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('local_number')) {
      context.handle(
        _localNumberMeta,
        localNumber.isAcceptableOrUnknown(
          data['local_number']!,
          _localNumberMeta,
        ),
      );
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CharacterGroupRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CharacterGroupRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      localNumber: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}local_number'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $CharacterGroupsTable createAlias(String alias) {
    return $CharacterGroupsTable(attachedDatabase, alias);
  }
}

class CharacterGroupRow extends DataClass
    implements Insertable<CharacterGroupRow> {
  final int id;
  final int comicId;
  final int localNumber;
  final String name;
  final DateTime createdAt;
  const CharacterGroupRow({
    required this.id,
    required this.comicId,
    required this.localNumber,
    required this.name,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['comic_id'] = Variable<int>(comicId);
    map['local_number'] = Variable<int>(localNumber);
    map['name'] = Variable<String>(name);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  CharacterGroupsCompanion toCompanion(bool nullToAbsent) {
    return CharacterGroupsCompanion(
      id: Value(id),
      comicId: Value(comicId),
      localNumber: Value(localNumber),
      name: Value(name),
      createdAt: Value(createdAt),
    );
  }

  factory CharacterGroupRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CharacterGroupRow(
      id: serializer.fromJson<int>(json['id']),
      comicId: serializer.fromJson<int>(json['comicId']),
      localNumber: serializer.fromJson<int>(json['localNumber']),
      name: serializer.fromJson<String>(json['name']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'comicId': serializer.toJson<int>(comicId),
      'localNumber': serializer.toJson<int>(localNumber),
      'name': serializer.toJson<String>(name),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  CharacterGroupRow copyWith({
    int? id,
    int? comicId,
    int? localNumber,
    String? name,
    DateTime? createdAt,
  }) => CharacterGroupRow(
    id: id ?? this.id,
    comicId: comicId ?? this.comicId,
    localNumber: localNumber ?? this.localNumber,
    name: name ?? this.name,
    createdAt: createdAt ?? this.createdAt,
  );
  CharacterGroupRow copyWithCompanion(CharacterGroupsCompanion data) {
    return CharacterGroupRow(
      id: data.id.present ? data.id.value : this.id,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      localNumber: data.localNumber.present
          ? data.localNumber.value
          : this.localNumber,
      name: data.name.present ? data.name.value : this.name,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CharacterGroupRow(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('localNumber: $localNumber, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, comicId, localNumber, name, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CharacterGroupRow &&
          other.id == this.id &&
          other.comicId == this.comicId &&
          other.localNumber == this.localNumber &&
          other.name == this.name &&
          other.createdAt == this.createdAt);
}

class CharacterGroupsCompanion extends UpdateCompanion<CharacterGroupRow> {
  final Value<int> id;
  final Value<int> comicId;
  final Value<int> localNumber;
  final Value<String> name;
  final Value<DateTime> createdAt;
  const CharacterGroupsCompanion({
    this.id = const Value.absent(),
    this.comicId = const Value.absent(),
    this.localNumber = const Value.absent(),
    this.name = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  CharacterGroupsCompanion.insert({
    this.id = const Value.absent(),
    required int comicId,
    this.localNumber = const Value.absent(),
    this.name = const Value.absent(),
    this.createdAt = const Value.absent(),
  }) : comicId = Value(comicId);
  static Insertable<CharacterGroupRow> custom({
    Expression<int>? id,
    Expression<int>? comicId,
    Expression<int>? localNumber,
    Expression<String>? name,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (comicId != null) 'comic_id': comicId,
      if (localNumber != null) 'local_number': localNumber,
      if (name != null) 'name': name,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  CharacterGroupsCompanion copyWith({
    Value<int>? id,
    Value<int>? comicId,
    Value<int>? localNumber,
    Value<String>? name,
    Value<DateTime>? createdAt,
  }) {
    return CharacterGroupsCompanion(
      id: id ?? this.id,
      comicId: comicId ?? this.comicId,
      localNumber: localNumber ?? this.localNumber,
      name: name ?? this.name,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (localNumber.present) {
      map['local_number'] = Variable<int>(localNumber.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CharacterGroupsCompanion(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('localNumber: $localNumber, ')
          ..write('name: $name, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $CharacterAppearancesTable extends CharacterAppearances
    with TableInfo<$CharacterAppearancesTable, CharacterAppearanceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CharacterAppearancesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chapterIdMeta = const VerificationMeta(
    'chapterId',
  );
  @override
  late final GeneratedColumn<int> chapterId = GeneratedColumn<int>(
    'chapter_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES chapters (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _groupIdMeta = const VerificationMeta(
    'groupId',
  );
  @override
  late final GeneratedColumn<int> groupId = GeneratedColumn<int>(
    'group_id',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES character_groups (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceRevisionMeta = const VerificationMeta(
    'sourceRevision',
  );
  @override
  late final GeneratedColumn<String> sourceRevision = GeneratedColumn<String>(
    'source_revision',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelVersionMeta = const VerificationMeta(
    'modelVersion',
  );
  @override
  late final GeneratedColumn<String> modelVersion = GeneratedColumn<String>(
    'model_version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _leftMeta = const VerificationMeta('left');
  @override
  late final GeneratedColumn<double> left = GeneratedColumn<double>(
    'left',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _topMeta = const VerificationMeta('top');
  @override
  late final GeneratedColumn<double> top = GeneratedColumn<double>(
    'top',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _widthMeta = const VerificationMeta('width');
  @override
  late final GeneratedColumn<double> width = GeneratedColumn<double>(
    'width',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _heightMeta = const VerificationMeta('height');
  @override
  late final GeneratedColumn<double> height = GeneratedColumn<double>(
    'height',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confidenceMeta = const VerificationMeta(
    'confidence',
  );
  @override
  late final GeneratedColumn<double> confidence = GeneratedColumn<double>(
    'confidence',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _embeddingMeta = const VerificationMeta(
    'embedding',
  );
  @override
  late final GeneratedColumn<Uint8List> embedding = GeneratedColumn<Uint8List>(
    'embedding',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _thumbnailMeta = const VerificationMeta(
    'thumbnail',
  );
  @override
  late final GeneratedColumn<Uint8List> thumbnail = GeneratedColumn<Uint8List>(
    'thumbnail',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _manuallyAssignedMeta = const VerificationMeta(
    'manuallyAssigned',
  );
  @override
  late final GeneratedColumn<bool> manuallyAssigned = GeneratedColumn<bool>(
    'manually_assigned',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("manually_assigned" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    comicId,
    chapterId,
    groupId,
    page,
    sourceKey,
    sourceRevision,
    modelVersion,
    left,
    top,
    width,
    height,
    confidence,
    embedding,
    thumbnail,
    manuallyAssigned,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'character_appearances';
  @override
  VerificationContext validateIntegrity(
    Insertable<CharacterAppearanceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('chapter_id')) {
      context.handle(
        _chapterIdMeta,
        chapterId.isAcceptableOrUnknown(data['chapter_id']!, _chapterIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chapterIdMeta);
    }
    if (data.containsKey('group_id')) {
      context.handle(
        _groupIdMeta,
        groupId.isAcceptableOrUnknown(data['group_id']!, _groupIdMeta),
      );
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    } else if (isInserting) {
      context.missing(_pageMeta);
    }
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('source_revision')) {
      context.handle(
        _sourceRevisionMeta,
        sourceRevision.isAcceptableOrUnknown(
          data['source_revision']!,
          _sourceRevisionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceRevisionMeta);
    }
    if (data.containsKey('model_version')) {
      context.handle(
        _modelVersionMeta,
        modelVersion.isAcceptableOrUnknown(
          data['model_version']!,
          _modelVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_modelVersionMeta);
    }
    if (data.containsKey('left')) {
      context.handle(
        _leftMeta,
        left.isAcceptableOrUnknown(data['left']!, _leftMeta),
      );
    } else if (isInserting) {
      context.missing(_leftMeta);
    }
    if (data.containsKey('top')) {
      context.handle(
        _topMeta,
        top.isAcceptableOrUnknown(data['top']!, _topMeta),
      );
    } else if (isInserting) {
      context.missing(_topMeta);
    }
    if (data.containsKey('width')) {
      context.handle(
        _widthMeta,
        width.isAcceptableOrUnknown(data['width']!, _widthMeta),
      );
    } else if (isInserting) {
      context.missing(_widthMeta);
    }
    if (data.containsKey('height')) {
      context.handle(
        _heightMeta,
        height.isAcceptableOrUnknown(data['height']!, _heightMeta),
      );
    } else if (isInserting) {
      context.missing(_heightMeta);
    }
    if (data.containsKey('confidence')) {
      context.handle(
        _confidenceMeta,
        confidence.isAcceptableOrUnknown(data['confidence']!, _confidenceMeta),
      );
    } else if (isInserting) {
      context.missing(_confidenceMeta);
    }
    if (data.containsKey('embedding')) {
      context.handle(
        _embeddingMeta,
        embedding.isAcceptableOrUnknown(data['embedding']!, _embeddingMeta),
      );
    } else if (isInserting) {
      context.missing(_embeddingMeta);
    }
    if (data.containsKey('thumbnail')) {
      context.handle(
        _thumbnailMeta,
        thumbnail.isAcceptableOrUnknown(data['thumbnail']!, _thumbnailMeta),
      );
    }
    if (data.containsKey('manually_assigned')) {
      context.handle(
        _manuallyAssignedMeta,
        manuallyAssigned.isAcceptableOrUnknown(
          data['manually_assigned']!,
          _manuallyAssignedMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CharacterAppearanceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CharacterAppearanceRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      chapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_id'],
      )!,
      groupId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}group_id'],
      ),
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      sourceRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_revision'],
      )!,
      modelVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_version'],
      )!,
      left: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}left'],
      )!,
      top: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}top'],
      )!,
      width: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}width'],
      )!,
      height: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}height'],
      )!,
      confidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}confidence'],
      )!,
      embedding: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}embedding'],
      )!,
      thumbnail: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}thumbnail'],
      ),
      manuallyAssigned: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}manually_assigned'],
      )!,
    );
  }

  @override
  $CharacterAppearancesTable createAlias(String alias) {
    return $CharacterAppearancesTable(attachedDatabase, alias);
  }
}

class CharacterAppearanceRow extends DataClass
    implements Insertable<CharacterAppearanceRow> {
  final int id;
  final int comicId;
  final int chapterId;
  final int? groupId;
  final int page;
  final String sourceKey;
  final String sourceRevision;
  final String modelVersion;
  final double left;
  final double top;
  final double width;
  final double height;
  final double confidence;
  final Uint8List embedding;
  final Uint8List? thumbnail;
  final bool manuallyAssigned;
  const CharacterAppearanceRow({
    required this.id,
    required this.comicId,
    required this.chapterId,
    this.groupId,
    required this.page,
    required this.sourceKey,
    required this.sourceRevision,
    required this.modelVersion,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.confidence,
    required this.embedding,
    this.thumbnail,
    required this.manuallyAssigned,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['comic_id'] = Variable<int>(comicId);
    map['chapter_id'] = Variable<int>(chapterId);
    if (!nullToAbsent || groupId != null) {
      map['group_id'] = Variable<int>(groupId);
    }
    map['page'] = Variable<int>(page);
    map['source_key'] = Variable<String>(sourceKey);
    map['source_revision'] = Variable<String>(sourceRevision);
    map['model_version'] = Variable<String>(modelVersion);
    map['left'] = Variable<double>(left);
    map['top'] = Variable<double>(top);
    map['width'] = Variable<double>(width);
    map['height'] = Variable<double>(height);
    map['confidence'] = Variable<double>(confidence);
    map['embedding'] = Variable<Uint8List>(embedding);
    if (!nullToAbsent || thumbnail != null) {
      map['thumbnail'] = Variable<Uint8List>(thumbnail);
    }
    map['manually_assigned'] = Variable<bool>(manuallyAssigned);
    return map;
  }

  CharacterAppearancesCompanion toCompanion(bool nullToAbsent) {
    return CharacterAppearancesCompanion(
      id: Value(id),
      comicId: Value(comicId),
      chapterId: Value(chapterId),
      groupId: groupId == null && nullToAbsent
          ? const Value.absent()
          : Value(groupId),
      page: Value(page),
      sourceKey: Value(sourceKey),
      sourceRevision: Value(sourceRevision),
      modelVersion: Value(modelVersion),
      left: Value(left),
      top: Value(top),
      width: Value(width),
      height: Value(height),
      confidence: Value(confidence),
      embedding: Value(embedding),
      thumbnail: thumbnail == null && nullToAbsent
          ? const Value.absent()
          : Value(thumbnail),
      manuallyAssigned: Value(manuallyAssigned),
    );
  }

  factory CharacterAppearanceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CharacterAppearanceRow(
      id: serializer.fromJson<int>(json['id']),
      comicId: serializer.fromJson<int>(json['comicId']),
      chapterId: serializer.fromJson<int>(json['chapterId']),
      groupId: serializer.fromJson<int?>(json['groupId']),
      page: serializer.fromJson<int>(json['page']),
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      sourceRevision: serializer.fromJson<String>(json['sourceRevision']),
      modelVersion: serializer.fromJson<String>(json['modelVersion']),
      left: serializer.fromJson<double>(json['left']),
      top: serializer.fromJson<double>(json['top']),
      width: serializer.fromJson<double>(json['width']),
      height: serializer.fromJson<double>(json['height']),
      confidence: serializer.fromJson<double>(json['confidence']),
      embedding: serializer.fromJson<Uint8List>(json['embedding']),
      thumbnail: serializer.fromJson<Uint8List?>(json['thumbnail']),
      manuallyAssigned: serializer.fromJson<bool>(json['manuallyAssigned']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'comicId': serializer.toJson<int>(comicId),
      'chapterId': serializer.toJson<int>(chapterId),
      'groupId': serializer.toJson<int?>(groupId),
      'page': serializer.toJson<int>(page),
      'sourceKey': serializer.toJson<String>(sourceKey),
      'sourceRevision': serializer.toJson<String>(sourceRevision),
      'modelVersion': serializer.toJson<String>(modelVersion),
      'left': serializer.toJson<double>(left),
      'top': serializer.toJson<double>(top),
      'width': serializer.toJson<double>(width),
      'height': serializer.toJson<double>(height),
      'confidence': serializer.toJson<double>(confidence),
      'embedding': serializer.toJson<Uint8List>(embedding),
      'thumbnail': serializer.toJson<Uint8List?>(thumbnail),
      'manuallyAssigned': serializer.toJson<bool>(manuallyAssigned),
    };
  }

  CharacterAppearanceRow copyWith({
    int? id,
    int? comicId,
    int? chapterId,
    Value<int?> groupId = const Value.absent(),
    int? page,
    String? sourceKey,
    String? sourceRevision,
    String? modelVersion,
    double? left,
    double? top,
    double? width,
    double? height,
    double? confidence,
    Uint8List? embedding,
    Value<Uint8List?> thumbnail = const Value.absent(),
    bool? manuallyAssigned,
  }) => CharacterAppearanceRow(
    id: id ?? this.id,
    comicId: comicId ?? this.comicId,
    chapterId: chapterId ?? this.chapterId,
    groupId: groupId.present ? groupId.value : this.groupId,
    page: page ?? this.page,
    sourceKey: sourceKey ?? this.sourceKey,
    sourceRevision: sourceRevision ?? this.sourceRevision,
    modelVersion: modelVersion ?? this.modelVersion,
    left: left ?? this.left,
    top: top ?? this.top,
    width: width ?? this.width,
    height: height ?? this.height,
    confidence: confidence ?? this.confidence,
    embedding: embedding ?? this.embedding,
    thumbnail: thumbnail.present ? thumbnail.value : this.thumbnail,
    manuallyAssigned: manuallyAssigned ?? this.manuallyAssigned,
  );
  CharacterAppearanceRow copyWithCompanion(CharacterAppearancesCompanion data) {
    return CharacterAppearanceRow(
      id: data.id.present ? data.id.value : this.id,
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      chapterId: data.chapterId.present ? data.chapterId.value : this.chapterId,
      groupId: data.groupId.present ? data.groupId.value : this.groupId,
      page: data.page.present ? data.page.value : this.page,
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      sourceRevision: data.sourceRevision.present
          ? data.sourceRevision.value
          : this.sourceRevision,
      modelVersion: data.modelVersion.present
          ? data.modelVersion.value
          : this.modelVersion,
      left: data.left.present ? data.left.value : this.left,
      top: data.top.present ? data.top.value : this.top,
      width: data.width.present ? data.width.value : this.width,
      height: data.height.present ? data.height.value : this.height,
      confidence: data.confidence.present
          ? data.confidence.value
          : this.confidence,
      embedding: data.embedding.present ? data.embedding.value : this.embedding,
      thumbnail: data.thumbnail.present ? data.thumbnail.value : this.thumbnail,
      manuallyAssigned: data.manuallyAssigned.present
          ? data.manuallyAssigned.value
          : this.manuallyAssigned,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CharacterAppearanceRow(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('groupId: $groupId, ')
          ..write('page: $page, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('sourceRevision: $sourceRevision, ')
          ..write('modelVersion: $modelVersion, ')
          ..write('left: $left, ')
          ..write('top: $top, ')
          ..write('width: $width, ')
          ..write('height: $height, ')
          ..write('confidence: $confidence, ')
          ..write('embedding: $embedding, ')
          ..write('thumbnail: $thumbnail, ')
          ..write('manuallyAssigned: $manuallyAssigned')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    comicId,
    chapterId,
    groupId,
    page,
    sourceKey,
    sourceRevision,
    modelVersion,
    left,
    top,
    width,
    height,
    confidence,
    $driftBlobEquality.hash(embedding),
    $driftBlobEquality.hash(thumbnail),
    manuallyAssigned,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CharacterAppearanceRow &&
          other.id == this.id &&
          other.comicId == this.comicId &&
          other.chapterId == this.chapterId &&
          other.groupId == this.groupId &&
          other.page == this.page &&
          other.sourceKey == this.sourceKey &&
          other.sourceRevision == this.sourceRevision &&
          other.modelVersion == this.modelVersion &&
          other.left == this.left &&
          other.top == this.top &&
          other.width == this.width &&
          other.height == this.height &&
          other.confidence == this.confidence &&
          $driftBlobEquality.equals(other.embedding, this.embedding) &&
          $driftBlobEquality.equals(other.thumbnail, this.thumbnail) &&
          other.manuallyAssigned == this.manuallyAssigned);
}

class CharacterAppearancesCompanion
    extends UpdateCompanion<CharacterAppearanceRow> {
  final Value<int> id;
  final Value<int> comicId;
  final Value<int> chapterId;
  final Value<int?> groupId;
  final Value<int> page;
  final Value<String> sourceKey;
  final Value<String> sourceRevision;
  final Value<String> modelVersion;
  final Value<double> left;
  final Value<double> top;
  final Value<double> width;
  final Value<double> height;
  final Value<double> confidence;
  final Value<Uint8List> embedding;
  final Value<Uint8List?> thumbnail;
  final Value<bool> manuallyAssigned;
  const CharacterAppearancesCompanion({
    this.id = const Value.absent(),
    this.comicId = const Value.absent(),
    this.chapterId = const Value.absent(),
    this.groupId = const Value.absent(),
    this.page = const Value.absent(),
    this.sourceKey = const Value.absent(),
    this.sourceRevision = const Value.absent(),
    this.modelVersion = const Value.absent(),
    this.left = const Value.absent(),
    this.top = const Value.absent(),
    this.width = const Value.absent(),
    this.height = const Value.absent(),
    this.confidence = const Value.absent(),
    this.embedding = const Value.absent(),
    this.thumbnail = const Value.absent(),
    this.manuallyAssigned = const Value.absent(),
  });
  CharacterAppearancesCompanion.insert({
    this.id = const Value.absent(),
    required int comicId,
    required int chapterId,
    this.groupId = const Value.absent(),
    required int page,
    required String sourceKey,
    required String sourceRevision,
    required String modelVersion,
    required double left,
    required double top,
    required double width,
    required double height,
    required double confidence,
    required Uint8List embedding,
    this.thumbnail = const Value.absent(),
    this.manuallyAssigned = const Value.absent(),
  }) : comicId = Value(comicId),
       chapterId = Value(chapterId),
       page = Value(page),
       sourceKey = Value(sourceKey),
       sourceRevision = Value(sourceRevision),
       modelVersion = Value(modelVersion),
       left = Value(left),
       top = Value(top),
       width = Value(width),
       height = Value(height),
       confidence = Value(confidence),
       embedding = Value(embedding);
  static Insertable<CharacterAppearanceRow> custom({
    Expression<int>? id,
    Expression<int>? comicId,
    Expression<int>? chapterId,
    Expression<int>? groupId,
    Expression<int>? page,
    Expression<String>? sourceKey,
    Expression<String>? sourceRevision,
    Expression<String>? modelVersion,
    Expression<double>? left,
    Expression<double>? top,
    Expression<double>? width,
    Expression<double>? height,
    Expression<double>? confidence,
    Expression<Uint8List>? embedding,
    Expression<Uint8List>? thumbnail,
    Expression<bool>? manuallyAssigned,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (comicId != null) 'comic_id': comicId,
      if (chapterId != null) 'chapter_id': chapterId,
      if (groupId != null) 'group_id': groupId,
      if (page != null) 'page': page,
      if (sourceKey != null) 'source_key': sourceKey,
      if (sourceRevision != null) 'source_revision': sourceRevision,
      if (modelVersion != null) 'model_version': modelVersion,
      if (left != null) 'left': left,
      if (top != null) 'top': top,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (confidence != null) 'confidence': confidence,
      if (embedding != null) 'embedding': embedding,
      if (thumbnail != null) 'thumbnail': thumbnail,
      if (manuallyAssigned != null) 'manually_assigned': manuallyAssigned,
    });
  }

  CharacterAppearancesCompanion copyWith({
    Value<int>? id,
    Value<int>? comicId,
    Value<int>? chapterId,
    Value<int?>? groupId,
    Value<int>? page,
    Value<String>? sourceKey,
    Value<String>? sourceRevision,
    Value<String>? modelVersion,
    Value<double>? left,
    Value<double>? top,
    Value<double>? width,
    Value<double>? height,
    Value<double>? confidence,
    Value<Uint8List>? embedding,
    Value<Uint8List?>? thumbnail,
    Value<bool>? manuallyAssigned,
  }) {
    return CharacterAppearancesCompanion(
      id: id ?? this.id,
      comicId: comicId ?? this.comicId,
      chapterId: chapterId ?? this.chapterId,
      groupId: groupId ?? this.groupId,
      page: page ?? this.page,
      sourceKey: sourceKey ?? this.sourceKey,
      sourceRevision: sourceRevision ?? this.sourceRevision,
      modelVersion: modelVersion ?? this.modelVersion,
      left: left ?? this.left,
      top: top ?? this.top,
      width: width ?? this.width,
      height: height ?? this.height,
      confidence: confidence ?? this.confidence,
      embedding: embedding ?? this.embedding,
      thumbnail: thumbnail ?? this.thumbnail,
      manuallyAssigned: manuallyAssigned ?? this.manuallyAssigned,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (chapterId.present) {
      map['chapter_id'] = Variable<int>(chapterId.value);
    }
    if (groupId.present) {
      map['group_id'] = Variable<int>(groupId.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (sourceRevision.present) {
      map['source_revision'] = Variable<String>(sourceRevision.value);
    }
    if (modelVersion.present) {
      map['model_version'] = Variable<String>(modelVersion.value);
    }
    if (left.present) {
      map['left'] = Variable<double>(left.value);
    }
    if (top.present) {
      map['top'] = Variable<double>(top.value);
    }
    if (width.present) {
      map['width'] = Variable<double>(width.value);
    }
    if (height.present) {
      map['height'] = Variable<double>(height.value);
    }
    if (confidence.present) {
      map['confidence'] = Variable<double>(confidence.value);
    }
    if (embedding.present) {
      map['embedding'] = Variable<Uint8List>(embedding.value);
    }
    if (thumbnail.present) {
      map['thumbnail'] = Variable<Uint8List>(thumbnail.value);
    }
    if (manuallyAssigned.present) {
      map['manually_assigned'] = Variable<bool>(manuallyAssigned.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CharacterAppearancesCompanion(')
          ..write('id: $id, ')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('groupId: $groupId, ')
          ..write('page: $page, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('sourceRevision: $sourceRevision, ')
          ..write('modelVersion: $modelVersion, ')
          ..write('left: $left, ')
          ..write('top: $top, ')
          ..write('width: $width, ')
          ..write('height: $height, ')
          ..write('confidence: $confidence, ')
          ..write('embedding: $embedding, ')
          ..write('thumbnail: $thumbnail, ')
          ..write('manuallyAssigned: $manuallyAssigned')
          ..write(')'))
        .toString();
  }
}

class $CharacterAnalyzedPagesTable extends CharacterAnalyzedPages
    with TableInfo<$CharacterAnalyzedPagesTable, CharacterAnalyzedPageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CharacterAnalyzedPagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _comicIdMeta = const VerificationMeta(
    'comicId',
  );
  @override
  late final GeneratedColumn<int> comicId = GeneratedColumn<int>(
    'comic_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES comics (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chapterIdMeta = const VerificationMeta(
    'chapterId',
  );
  @override
  late final GeneratedColumn<int> chapterId = GeneratedColumn<int>(
    'chapter_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES chapters (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _sourceKeyMeta = const VerificationMeta(
    'sourceKey',
  );
  @override
  late final GeneratedColumn<String> sourceKey = GeneratedColumn<String>(
    'source_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pageMeta = const VerificationMeta('page');
  @override
  late final GeneratedColumn<int> page = GeneratedColumn<int>(
    'page',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceRevisionMeta = const VerificationMeta(
    'sourceRevision',
  );
  @override
  late final GeneratedColumn<String> sourceRevision = GeneratedColumn<String>(
    'source_revision',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelVersionMeta = const VerificationMeta(
    'modelVersion',
  );
  @override
  late final GeneratedColumn<String> modelVersion = GeneratedColumn<String>(
    'model_version',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _analyzedAtMeta = const VerificationMeta(
    'analyzedAt',
  );
  @override
  late final GeneratedColumn<DateTime> analyzedAt = GeneratedColumn<DateTime>(
    'analyzed_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  @override
  List<GeneratedColumn> get $columns => [
    comicId,
    chapterId,
    sourceKey,
    page,
    sourceRevision,
    modelVersion,
    analyzedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'character_analyzed_pages';
  @override
  VerificationContext validateIntegrity(
    Insertable<CharacterAnalyzedPageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('comic_id')) {
      context.handle(
        _comicIdMeta,
        comicId.isAcceptableOrUnknown(data['comic_id']!, _comicIdMeta),
      );
    } else if (isInserting) {
      context.missing(_comicIdMeta);
    }
    if (data.containsKey('chapter_id')) {
      context.handle(
        _chapterIdMeta,
        chapterId.isAcceptableOrUnknown(data['chapter_id']!, _chapterIdMeta),
      );
    } else if (isInserting) {
      context.missing(_chapterIdMeta);
    }
    if (data.containsKey('source_key')) {
      context.handle(
        _sourceKeyMeta,
        sourceKey.isAcceptableOrUnknown(data['source_key']!, _sourceKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKeyMeta);
    }
    if (data.containsKey('page')) {
      context.handle(
        _pageMeta,
        page.isAcceptableOrUnknown(data['page']!, _pageMeta),
      );
    } else if (isInserting) {
      context.missing(_pageMeta);
    }
    if (data.containsKey('source_revision')) {
      context.handle(
        _sourceRevisionMeta,
        sourceRevision.isAcceptableOrUnknown(
          data['source_revision']!,
          _sourceRevisionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sourceRevisionMeta);
    }
    if (data.containsKey('model_version')) {
      context.handle(
        _modelVersionMeta,
        modelVersion.isAcceptableOrUnknown(
          data['model_version']!,
          _modelVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_modelVersionMeta);
    }
    if (data.containsKey('analyzed_at')) {
      context.handle(
        _analyzedAtMeta,
        analyzedAt.isAcceptableOrUnknown(data['analyzed_at']!, _analyzedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {chapterId, sourceKey};
  @override
  CharacterAnalyzedPageRow map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CharacterAnalyzedPageRow(
      comicId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}comic_id'],
      )!,
      chapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_id'],
      )!,
      sourceKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_key'],
      )!,
      page: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}page'],
      )!,
      sourceRevision: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_revision'],
      )!,
      modelVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_version'],
      )!,
      analyzedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}analyzed_at'],
      )!,
    );
  }

  @override
  $CharacterAnalyzedPagesTable createAlias(String alias) {
    return $CharacterAnalyzedPagesTable(attachedDatabase, alias);
  }
}

class CharacterAnalyzedPageRow extends DataClass
    implements Insertable<CharacterAnalyzedPageRow> {
  final int comicId;
  final int chapterId;
  final String sourceKey;
  final int page;
  final String sourceRevision;
  final String modelVersion;
  final DateTime analyzedAt;
  const CharacterAnalyzedPageRow({
    required this.comicId,
    required this.chapterId,
    required this.sourceKey,
    required this.page,
    required this.sourceRevision,
    required this.modelVersion,
    required this.analyzedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['comic_id'] = Variable<int>(comicId);
    map['chapter_id'] = Variable<int>(chapterId);
    map['source_key'] = Variable<String>(sourceKey);
    map['page'] = Variable<int>(page);
    map['source_revision'] = Variable<String>(sourceRevision);
    map['model_version'] = Variable<String>(modelVersion);
    map['analyzed_at'] = Variable<DateTime>(analyzedAt);
    return map;
  }

  CharacterAnalyzedPagesCompanion toCompanion(bool nullToAbsent) {
    return CharacterAnalyzedPagesCompanion(
      comicId: Value(comicId),
      chapterId: Value(chapterId),
      sourceKey: Value(sourceKey),
      page: Value(page),
      sourceRevision: Value(sourceRevision),
      modelVersion: Value(modelVersion),
      analyzedAt: Value(analyzedAt),
    );
  }

  factory CharacterAnalyzedPageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CharacterAnalyzedPageRow(
      comicId: serializer.fromJson<int>(json['comicId']),
      chapterId: serializer.fromJson<int>(json['chapterId']),
      sourceKey: serializer.fromJson<String>(json['sourceKey']),
      page: serializer.fromJson<int>(json['page']),
      sourceRevision: serializer.fromJson<String>(json['sourceRevision']),
      modelVersion: serializer.fromJson<String>(json['modelVersion']),
      analyzedAt: serializer.fromJson<DateTime>(json['analyzedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'comicId': serializer.toJson<int>(comicId),
      'chapterId': serializer.toJson<int>(chapterId),
      'sourceKey': serializer.toJson<String>(sourceKey),
      'page': serializer.toJson<int>(page),
      'sourceRevision': serializer.toJson<String>(sourceRevision),
      'modelVersion': serializer.toJson<String>(modelVersion),
      'analyzedAt': serializer.toJson<DateTime>(analyzedAt),
    };
  }

  CharacterAnalyzedPageRow copyWith({
    int? comicId,
    int? chapterId,
    String? sourceKey,
    int? page,
    String? sourceRevision,
    String? modelVersion,
    DateTime? analyzedAt,
  }) => CharacterAnalyzedPageRow(
    comicId: comicId ?? this.comicId,
    chapterId: chapterId ?? this.chapterId,
    sourceKey: sourceKey ?? this.sourceKey,
    page: page ?? this.page,
    sourceRevision: sourceRevision ?? this.sourceRevision,
    modelVersion: modelVersion ?? this.modelVersion,
    analyzedAt: analyzedAt ?? this.analyzedAt,
  );
  CharacterAnalyzedPageRow copyWithCompanion(
    CharacterAnalyzedPagesCompanion data,
  ) {
    return CharacterAnalyzedPageRow(
      comicId: data.comicId.present ? data.comicId.value : this.comicId,
      chapterId: data.chapterId.present ? data.chapterId.value : this.chapterId,
      sourceKey: data.sourceKey.present ? data.sourceKey.value : this.sourceKey,
      page: data.page.present ? data.page.value : this.page,
      sourceRevision: data.sourceRevision.present
          ? data.sourceRevision.value
          : this.sourceRevision,
      modelVersion: data.modelVersion.present
          ? data.modelVersion.value
          : this.modelVersion,
      analyzedAt: data.analyzedAt.present
          ? data.analyzedAt.value
          : this.analyzedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CharacterAnalyzedPageRow(')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('page: $page, ')
          ..write('sourceRevision: $sourceRevision, ')
          ..write('modelVersion: $modelVersion, ')
          ..write('analyzedAt: $analyzedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    comicId,
    chapterId,
    sourceKey,
    page,
    sourceRevision,
    modelVersion,
    analyzedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CharacterAnalyzedPageRow &&
          other.comicId == this.comicId &&
          other.chapterId == this.chapterId &&
          other.sourceKey == this.sourceKey &&
          other.page == this.page &&
          other.sourceRevision == this.sourceRevision &&
          other.modelVersion == this.modelVersion &&
          other.analyzedAt == this.analyzedAt);
}

class CharacterAnalyzedPagesCompanion
    extends UpdateCompanion<CharacterAnalyzedPageRow> {
  final Value<int> comicId;
  final Value<int> chapterId;
  final Value<String> sourceKey;
  final Value<int> page;
  final Value<String> sourceRevision;
  final Value<String> modelVersion;
  final Value<DateTime> analyzedAt;
  final Value<int> rowid;
  const CharacterAnalyzedPagesCompanion({
    this.comicId = const Value.absent(),
    this.chapterId = const Value.absent(),
    this.sourceKey = const Value.absent(),
    this.page = const Value.absent(),
    this.sourceRevision = const Value.absent(),
    this.modelVersion = const Value.absent(),
    this.analyzedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CharacterAnalyzedPagesCompanion.insert({
    required int comicId,
    required int chapterId,
    required String sourceKey,
    required int page,
    required String sourceRevision,
    required String modelVersion,
    this.analyzedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : comicId = Value(comicId),
       chapterId = Value(chapterId),
       sourceKey = Value(sourceKey),
       page = Value(page),
       sourceRevision = Value(sourceRevision),
       modelVersion = Value(modelVersion);
  static Insertable<CharacterAnalyzedPageRow> custom({
    Expression<int>? comicId,
    Expression<int>? chapterId,
    Expression<String>? sourceKey,
    Expression<int>? page,
    Expression<String>? sourceRevision,
    Expression<String>? modelVersion,
    Expression<DateTime>? analyzedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (comicId != null) 'comic_id': comicId,
      if (chapterId != null) 'chapter_id': chapterId,
      if (sourceKey != null) 'source_key': sourceKey,
      if (page != null) 'page': page,
      if (sourceRevision != null) 'source_revision': sourceRevision,
      if (modelVersion != null) 'model_version': modelVersion,
      if (analyzedAt != null) 'analyzed_at': analyzedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CharacterAnalyzedPagesCompanion copyWith({
    Value<int>? comicId,
    Value<int>? chapterId,
    Value<String>? sourceKey,
    Value<int>? page,
    Value<String>? sourceRevision,
    Value<String>? modelVersion,
    Value<DateTime>? analyzedAt,
    Value<int>? rowid,
  }) {
    return CharacterAnalyzedPagesCompanion(
      comicId: comicId ?? this.comicId,
      chapterId: chapterId ?? this.chapterId,
      sourceKey: sourceKey ?? this.sourceKey,
      page: page ?? this.page,
      sourceRevision: sourceRevision ?? this.sourceRevision,
      modelVersion: modelVersion ?? this.modelVersion,
      analyzedAt: analyzedAt ?? this.analyzedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (comicId.present) {
      map['comic_id'] = Variable<int>(comicId.value);
    }
    if (chapterId.present) {
      map['chapter_id'] = Variable<int>(chapterId.value);
    }
    if (sourceKey.present) {
      map['source_key'] = Variable<String>(sourceKey.value);
    }
    if (page.present) {
      map['page'] = Variable<int>(page.value);
    }
    if (sourceRevision.present) {
      map['source_revision'] = Variable<String>(sourceRevision.value);
    }
    if (modelVersion.present) {
      map['model_version'] = Variable<String>(modelVersion.value);
    }
    if (analyzedAt.present) {
      map['analyzed_at'] = Variable<DateTime>(analyzedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CharacterAnalyzedPagesCompanion(')
          ..write('comicId: $comicId, ')
          ..write('chapterId: $chapterId, ')
          ..write('sourceKey: $sourceKey, ')
          ..write('page: $page, ')
          ..write('sourceRevision: $sourceRevision, ')
          ..write('modelVersion: $modelVersion, ')
          ..write('analyzedAt: $analyzedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $LibraryRootsTable libraryRoots = $LibraryRootsTable(this);
  late final $ComicsTable comics = $ComicsTable(this);
  late final $ChaptersTable chapters = $ChaptersTable(this);
  late final $ReadingProgressesTable readingProgresses =
      $ReadingProgressesTable(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final $FileReferencesTable fileReferences = $FileReferencesTable(this);
  late final $TagsTable tags = $TagsTable(this);
  late final $ComicTagsTable comicTags = $ComicTagsTable(this);
  late final $CollectionsTable collections = $CollectionsTable(this);
  late final $CollectionComicsTable collectionComics = $CollectionComicsTable(
    this,
  );
  late final $ComicFavoritePagesTable comicFavoritePages =
      $ComicFavoritePagesTable(this);
  late final $DevicesTable devices = $DevicesTable(this);
  late final $SyncEventsTable syncEvents = $SyncEventsTable(this);
  late final $SyncCursorsTable syncCursors = $SyncCursorsTable(this);
  late final $SyncConflictsTable syncConflicts = $SyncConflictsTable(this);
  late final $TransferTasksTable transferTasks = $TransferTasksTable(this);
  late final $CharacterGroupsTable characterGroups = $CharacterGroupsTable(
    this,
  );
  late final $CharacterAppearancesTable characterAppearances =
      $CharacterAppearancesTable(this);
  late final $CharacterAnalyzedPagesTable characterAnalyzedPages =
      $CharacterAnalyzedPagesTable(this);
  late final Index idxComicsLibraryRootId = Index(
    'idx_comics_library_root_id',
    'CREATE INDEX idx_comics_library_root_id ON comics (library_root_id)',
  );
  late final Index idxComicsSourcePath = Index(
    'idx_comics_source_path',
    'CREATE INDEX idx_comics_source_path ON comics (source_path)',
  );
  late final Index idxChaptersComicId = Index(
    'idx_chapters_comic_id',
    'CREATE INDEX idx_chapters_comic_id ON chapters (comic_id)',
  );
  late final Index idxFileRefsChapterId = Index(
    'idx_file_refs_chapter_id',
    'CREATE INDEX idx_file_refs_chapter_id ON file_references (chapter_id)',
  );
  late final Index idxComicTagsComicId = Index(
    'idx_comic_tags_comic_id',
    'CREATE INDEX idx_comic_tags_comic_id ON comic_tags (comic_id)',
  );
  late final Index idxCollectionComicsCollectionId = Index(
    'idx_collection_comics_collection_id',
    'CREATE INDEX idx_collection_comics_collection_id ON collection_comics (collection_id)',
  );
  late final Index idxComicFavoritePagesUnique = Index(
    'idx_comic_favorite_pages_unique',
    'CREATE UNIQUE INDEX idx_comic_favorite_pages_unique ON comic_favorite_pages (comic_id, chapter_id, page)',
  );
  late final Index idxComicFavoritePagesComicId = Index(
    'idx_comic_favorite_pages_comic_id',
    'CREATE INDEX idx_comic_favorite_pages_comic_id ON comic_favorite_pages (comic_id)',
  );
  late final Index idxSyncEventsTimestamp = Index(
    'idx_sync_events_timestamp',
    'CREATE INDEX idx_sync_events_timestamp ON sync_events (timestamp)',
  );
  late final Index idxSyncEventsEntity = Index(
    'idx_sync_events_entity',
    'CREATE INDEX idx_sync_events_entity ON sync_events (entity_type, entity_id)',
  );
  late final Index idxTransferTasksState = Index(
    'idx_transfer_tasks_state',
    'CREATE INDEX idx_transfer_tasks_state ON transfer_tasks (state)',
  );
  late final Index idxCharacterGroupsComic = Index(
    'idx_character_groups_comic',
    'CREATE INDEX idx_character_groups_comic ON character_groups (comic_id)',
  );
  late final Index idxCharacterGroupsNumber = Index(
    'idx_character_groups_number',
    'CREATE UNIQUE INDEX idx_character_groups_number ON character_groups (comic_id, local_number)',
  );
  late final Index idxCharacterAppearancesComic = Index(
    'idx_character_appearances_comic',
    'CREATE INDEX idx_character_appearances_comic ON character_appearances (comic_id)',
  );
  late final Index idxCharacterAppearancesGroup = Index(
    'idx_character_appearances_group',
    'CREATE INDEX idx_character_appearances_group ON character_appearances (group_id)',
  );
  late final Index idxCharacterGroupSamples = Index(
    'idx_character_group_samples',
    'CREATE INDEX idx_character_group_samples ON character_appearances (group_id, manually_assigned DESC, confidence DESC, id)',
  );
  late final Index idxCharacterAppearancesSource = Index(
    'idx_character_appearances_source',
    'CREATE INDEX idx_character_appearances_source ON character_appearances (chapter_id, source_key)',
  );
  late final Index idxCharacterPagesComic = Index(
    'idx_character_pages_comic',
    'CREATE INDEX idx_character_pages_comic ON character_analyzed_pages (comic_id)',
  );
  late final LibraryRootDao libraryRootDao = LibraryRootDao(
    this as AppDatabase,
  );
  late final ComicDao comicDao = ComicDao(this as AppDatabase);
  late final ChapterDao chapterDao = ChapterDao(this as AppDatabase);
  late final ReadingProgressDao readingProgressDao = ReadingProgressDao(
    this as AppDatabase,
  );
  late final AppSettingDao appSettingDao = AppSettingDao(this as AppDatabase);
  late final FileReferenceDao fileReferenceDao = FileReferenceDao(
    this as AppDatabase,
  );
  late final TagDao tagDao = TagDao(this as AppDatabase);
  late final CollectionDao collectionDao = CollectionDao(this as AppDatabase);
  late final ComicFavoritePageDao comicFavoritePageDao = ComicFavoritePageDao(
    this as AppDatabase,
  );
  late final DeviceDao deviceDao = DeviceDao(this as AppDatabase);
  late final SyncEventDao syncEventDao = SyncEventDao(this as AppDatabase);
  late final SyncCursorDao syncCursorDao = SyncCursorDao(this as AppDatabase);
  late final SyncConflictDao syncConflictDao = SyncConflictDao(
    this as AppDatabase,
  );
  late final TransferTaskDao transferTaskDao = TransferTaskDao(
    this as AppDatabase,
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    libraryRoots,
    comics,
    chapters,
    readingProgresses,
    appSettings,
    fileReferences,
    tags,
    comicTags,
    collections,
    collectionComics,
    comicFavoritePages,
    devices,
    syncEvents,
    syncCursors,
    syncConflicts,
    transferTasks,
    characterGroups,
    characterAppearances,
    characterAnalyzedPages,
    idxComicsLibraryRootId,
    idxComicsSourcePath,
    idxChaptersComicId,
    idxFileRefsChapterId,
    idxComicTagsComicId,
    idxCollectionComicsCollectionId,
    idxComicFavoritePagesUnique,
    idxComicFavoritePagesComicId,
    idxSyncEventsTimestamp,
    idxSyncEventsEntity,
    idxTransferTasksState,
    idxCharacterGroupsComic,
    idxCharacterGroupsNumber,
    idxCharacterAppearancesComic,
    idxCharacterAppearancesGroup,
    idxCharacterGroupSamples,
    idxCharacterAppearancesSource,
    idxCharacterPagesComic,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'library_roots',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('comics', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('chapters', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('reading_progress', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chapters',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('reading_progress', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chapters',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('file_references', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('comic_tags', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'tags',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('comic_tags', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'collections',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('collection_comics', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('collection_comics', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('comic_favorite_pages', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chapters',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('comic_favorite_pages', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('character_groups', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('character_appearances', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chapters',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('character_appearances', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'character_groups',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('character_appearances', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'comics',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [
        TableUpdate('character_analyzed_pages', kind: UpdateKind.delete),
      ],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'chapters',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [
        TableUpdate('character_analyzed_pages', kind: UpdateKind.delete),
      ],
    ),
  ]);
}

typedef $$LibraryRootsTableCreateCompanionBuilder =
    LibraryRootsCompanion Function({
      Value<int> id,
      required String path,
      required String name,
      Value<bool> enabled,
      Value<DateTime> createdAt,
      Value<DateTime?> lastScanAt,
    });
typedef $$LibraryRootsTableUpdateCompanionBuilder =
    LibraryRootsCompanion Function({
      Value<int> id,
      Value<String> path,
      Value<String> name,
      Value<bool> enabled,
      Value<DateTime> createdAt,
      Value<DateTime?> lastScanAt,
    });

final class $$LibraryRootsTableReferences
    extends BaseReferences<_$AppDatabase, $LibraryRootsTable, LibraryRootRow> {
  $$LibraryRootsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ComicsTable, List<ComicRow>> _comicsRefsTable(
    _$AppDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.comics,
    aliasName: 'library_roots__id__comics__library_root_id',
  );

  $$ComicsTableProcessedTableManager get comicsRefs {
    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.libraryRootId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_comicsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$LibraryRootsTableFilterComposer
    extends Composer<_$AppDatabase, $LibraryRootsTable> {
  $$LibraryRootsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastScanAt => $composableBuilder(
    column: $table.lastScanAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> comicsRefs(
    Expression<bool> Function($$ComicsTableFilterComposer f) f,
  ) {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.libraryRootId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$LibraryRootsTableOrderingComposer
    extends Composer<_$AppDatabase, $LibraryRootsTable> {
  $$LibraryRootsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastScanAt => $composableBuilder(
    column: $table.lastScanAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LibraryRootsTableAnnotationComposer
    extends Composer<_$AppDatabase, $LibraryRootsTable> {
  $$LibraryRootsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastScanAt => $composableBuilder(
    column: $table.lastScanAt,
    builder: (column) => column,
  );

  Expression<T> comicsRefs<T extends Object>(
    Expression<T> Function($$ComicsTableAnnotationComposer a) f,
  ) {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.libraryRootId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$LibraryRootsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $LibraryRootsTable,
          LibraryRootRow,
          $$LibraryRootsTableFilterComposer,
          $$LibraryRootsTableOrderingComposer,
          $$LibraryRootsTableAnnotationComposer,
          $$LibraryRootsTableCreateCompanionBuilder,
          $$LibraryRootsTableUpdateCompanionBuilder,
          (LibraryRootRow, $$LibraryRootsTableReferences),
          LibraryRootRow,
          PrefetchHooks Function({bool comicsRefs})
        > {
  $$LibraryRootsTableTableManager(_$AppDatabase db, $LibraryRootsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LibraryRootsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LibraryRootsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LibraryRootsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<bool> enabled = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> lastScanAt = const Value.absent(),
              }) => LibraryRootsCompanion(
                id: id,
                path: path,
                name: name,
                enabled: enabled,
                createdAt: createdAt,
                lastScanAt: lastScanAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String path,
                required String name,
                Value<bool> enabled = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> lastScanAt = const Value.absent(),
              }) => LibraryRootsCompanion.insert(
                id: id,
                path: path,
                name: name,
                enabled: enabled,
                createdAt: createdAt,
                lastScanAt: lastScanAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$LibraryRootsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({comicsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (comicsRefs) db.comics],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (comicsRefs)
                    await $_getPrefetchedData<
                      LibraryRootRow,
                      $LibraryRootsTable,
                      ComicRow
                    >(
                      currentTable: table,
                      referencedTable: $$LibraryRootsTableReferences
                          ._comicsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$LibraryRootsTableReferences(
                            db,
                            table,
                            p0,
                          ).comicsRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where(
                            (e) => e.libraryRootId == item.id,
                          ),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$LibraryRootsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $LibraryRootsTable,
      LibraryRootRow,
      $$LibraryRootsTableFilterComposer,
      $$LibraryRootsTableOrderingComposer,
      $$LibraryRootsTableAnnotationComposer,
      $$LibraryRootsTableCreateCompanionBuilder,
      $$LibraryRootsTableUpdateCompanionBuilder,
      (LibraryRootRow, $$LibraryRootsTableReferences),
      LibraryRootRow,
      PrefetchHooks Function({bool comicsRefs})
    >;
typedef $$ComicsTableCreateCompanionBuilder =
    ComicsCompanion Function({
      Value<int> id,
      required String title,
      required String sortKey,
      required String sourcePath,
      Value<String?> author,
      Value<String?> coverPath,
      Value<int?> libraryRootId,
      Value<bool> favorite,
      Value<bool> isPrivate,
      Value<DateTime?> lastReadAt,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
    });
typedef $$ComicsTableUpdateCompanionBuilder =
    ComicsCompanion Function({
      Value<int> id,
      Value<String> title,
      Value<String> sortKey,
      Value<String> sourcePath,
      Value<String?> author,
      Value<String?> coverPath,
      Value<int?> libraryRootId,
      Value<bool> favorite,
      Value<bool> isPrivate,
      Value<DateTime?> lastReadAt,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
    });

final class $$ComicsTableReferences
    extends BaseReferences<_$AppDatabase, $ComicsTable, ComicRow> {
  $$ComicsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $LibraryRootsTable _libraryRootIdTable(_$AppDatabase db) =>
      db.libraryRoots.createAlias('comics__library_root_id__library_roots__id');

  $$LibraryRootsTableProcessedTableManager? get libraryRootId {
    final $_column = $_itemColumn<int>('library_root_id');
    if ($_column == null) return null;
    final manager = $$LibraryRootsTableTableManager(
      $_db,
      $_db.libraryRoots,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_libraryRootIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$ChaptersTable, List<ChapterRow>>
  _chaptersRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.chapters,
    aliasName: 'comics__id__chapters__comic_id',
  );

  $$ChaptersTableProcessedTableManager get chaptersRefs {
    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_chaptersRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ReadingProgressesTable, List<ReadingProgressRow>>
  _readingProgressesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.readingProgresses,
        aliasName: 'comics__id__reading_progress__comic_id',
      );

  $$ReadingProgressesTableProcessedTableManager get readingProgressesRefs {
    final manager = $$ReadingProgressesTableTableManager(
      $_db,
      $_db.readingProgresses,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _readingProgressesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ComicTagsTable, List<ComicTagRow>>
  _comicTagsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.comicTags,
    aliasName: 'comics__id__comic_tags__comic_id',
  );

  $$ComicTagsTableProcessedTableManager get comicTagsRefs {
    final manager = $$ComicTagsTableTableManager(
      $_db,
      $_db.comicTags,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_comicTagsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$CollectionComicsTable, List<CollectionComicRow>>
  _collectionComicsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.collectionComics,
    aliasName: 'comics__id__collection_comics__comic_id',
  );

  $$CollectionComicsTableProcessedTableManager get collectionComicsRefs {
    final manager = $$CollectionComicsTableTableManager(
      $_db,
      $_db.collectionComics,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _collectionComicsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $ComicFavoritePagesTable,
    List<ComicFavoritePageRow>
  >
  _comicFavoritePagesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.comicFavoritePages,
        aliasName: 'comics__id__comic_favorite_pages__comic_id',
      );

  $$ComicFavoritePagesTableProcessedTableManager get comicFavoritePagesRefs {
    final manager = $$ComicFavoritePagesTableTableManager(
      $_db,
      $_db.comicFavoritePages,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _comicFavoritePagesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$CharacterGroupsTable, List<CharacterGroupRow>>
  _characterGroupsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.characterGroups,
    aliasName: 'comics__id__character_groups__comic_id',
  );

  $$CharacterGroupsTableProcessedTableManager get characterGroupsRefs {
    final manager = $$CharacterGroupsTableTableManager(
      $_db,
      $_db.characterGroups,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _characterGroupsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $CharacterAppearancesTable,
    List<CharacterAppearanceRow>
  >
  _characterAppearancesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.characterAppearances,
        aliasName: 'comics__id__character_appearances__comic_id',
      );

  $$CharacterAppearancesTableProcessedTableManager
  get characterAppearancesRefs {
    final manager = $$CharacterAppearancesTableTableManager(
      $_db,
      $_db.characterAppearances,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _characterAppearancesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $CharacterAnalyzedPagesTable,
    List<CharacterAnalyzedPageRow>
  >
  _characterAnalyzedPagesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.characterAnalyzedPages,
        aliasName: 'comics__id__character_analyzed_pages__comic_id',
      );

  $$CharacterAnalyzedPagesTableProcessedTableManager
  get characterAnalyzedPagesRefs {
    final manager = $$CharacterAnalyzedPagesTableTableManager(
      $_db,
      $_db.characterAnalyzedPages,
    ).filter((f) => f.comicId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _characterAnalyzedPagesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ComicsTableFilterComposer
    extends Composer<_$AppDatabase, $ComicsTable> {
  $$ComicsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sortKey => $composableBuilder(
    column: $table.sortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourcePath => $composableBuilder(
    column: $table.sourcePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get favorite => $composableBuilder(
    column: $table.favorite,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isPrivate => $composableBuilder(
    column: $table.isPrivate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastReadAt => $composableBuilder(
    column: $table.lastReadAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$LibraryRootsTableFilterComposer get libraryRootId {
    final $$LibraryRootsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.libraryRootId,
      referencedTable: $db.libraryRoots,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryRootsTableFilterComposer(
            $db: $db,
            $table: $db.libraryRoots,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> chaptersRefs(
    Expression<bool> Function($$ChaptersTableFilterComposer f) f,
  ) {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> readingProgressesRefs(
    Expression<bool> Function($$ReadingProgressesTableFilterComposer f) f,
  ) {
    final $$ReadingProgressesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.readingProgresses,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReadingProgressesTableFilterComposer(
            $db: $db,
            $table: $db.readingProgresses,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> comicTagsRefs(
    Expression<bool> Function($$ComicTagsTableFilterComposer f) f,
  ) {
    final $$ComicTagsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comicTags,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicTagsTableFilterComposer(
            $db: $db,
            $table: $db.comicTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> collectionComicsRefs(
    Expression<bool> Function($$CollectionComicsTableFilterComposer f) f,
  ) {
    final $$CollectionComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.collectionComics,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionComicsTableFilterComposer(
            $db: $db,
            $table: $db.collectionComics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> comicFavoritePagesRefs(
    Expression<bool> Function($$ComicFavoritePagesTableFilterComposer f) f,
  ) {
    final $$ComicFavoritePagesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comicFavoritePages,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicFavoritePagesTableFilterComposer(
            $db: $db,
            $table: $db.comicFavoritePages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> characterGroupsRefs(
    Expression<bool> Function($$CharacterGroupsTableFilterComposer f) f,
  ) {
    final $$CharacterGroupsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.characterGroups,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterGroupsTableFilterComposer(
            $db: $db,
            $table: $db.characterGroups,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> characterAppearancesRefs(
    Expression<bool> Function($$CharacterAppearancesTableFilterComposer f) f,
  ) {
    final $$CharacterAppearancesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.characterAppearances,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterAppearancesTableFilterComposer(
            $db: $db,
            $table: $db.characterAppearances,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> characterAnalyzedPagesRefs(
    Expression<bool> Function($$CharacterAnalyzedPagesTableFilterComposer f) f,
  ) {
    final $$CharacterAnalyzedPagesTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAnalyzedPages,
          getReferencedColumn: (t) => t.comicId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAnalyzedPagesTableFilterComposer(
                $db: $db,
                $table: $db.characterAnalyzedPages,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ComicsTableOrderingComposer
    extends Composer<_$AppDatabase, $ComicsTable> {
  $$ComicsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sortKey => $composableBuilder(
    column: $table.sortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourcePath => $composableBuilder(
    column: $table.sourcePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get favorite => $composableBuilder(
    column: $table.favorite,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isPrivate => $composableBuilder(
    column: $table.isPrivate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastReadAt => $composableBuilder(
    column: $table.lastReadAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$LibraryRootsTableOrderingComposer get libraryRootId {
    final $$LibraryRootsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.libraryRootId,
      referencedTable: $db.libraryRoots,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryRootsTableOrderingComposer(
            $db: $db,
            $table: $db.libraryRoots,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ComicsTable> {
  $$ComicsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get sortKey =>
      $composableBuilder(column: $table.sortKey, builder: (column) => column);

  GeneratedColumn<String> get sourcePath => $composableBuilder(
    column: $table.sourcePath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get author =>
      $composableBuilder(column: $table.author, builder: (column) => column);

  GeneratedColumn<String> get coverPath =>
      $composableBuilder(column: $table.coverPath, builder: (column) => column);

  GeneratedColumn<bool> get favorite =>
      $composableBuilder(column: $table.favorite, builder: (column) => column);

  GeneratedColumn<bool> get isPrivate =>
      $composableBuilder(column: $table.isPrivate, builder: (column) => column);

  GeneratedColumn<DateTime> get lastReadAt => $composableBuilder(
    column: $table.lastReadAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$LibraryRootsTableAnnotationComposer get libraryRootId {
    final $$LibraryRootsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.libraryRootId,
      referencedTable: $db.libraryRoots,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$LibraryRootsTableAnnotationComposer(
            $db: $db,
            $table: $db.libraryRoots,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> chaptersRefs<T extends Object>(
    Expression<T> Function($$ChaptersTableAnnotationComposer a) f,
  ) {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> readingProgressesRefs<T extends Object>(
    Expression<T> Function($$ReadingProgressesTableAnnotationComposer a) f,
  ) {
    final $$ReadingProgressesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.readingProgresses,
          getReferencedColumn: (t) => t.comicId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ReadingProgressesTableAnnotationComposer(
                $db: $db,
                $table: $db.readingProgresses,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> comicTagsRefs<T extends Object>(
    Expression<T> Function($$ComicTagsTableAnnotationComposer a) f,
  ) {
    final $$ComicTagsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comicTags,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicTagsTableAnnotationComposer(
            $db: $db,
            $table: $db.comicTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> collectionComicsRefs<T extends Object>(
    Expression<T> Function($$CollectionComicsTableAnnotationComposer a) f,
  ) {
    final $$CollectionComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.collectionComics,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.collectionComics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> comicFavoritePagesRefs<T extends Object>(
    Expression<T> Function($$ComicFavoritePagesTableAnnotationComposer a) f,
  ) {
    final $$ComicFavoritePagesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.comicFavoritePages,
          getReferencedColumn: (t) => t.comicId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ComicFavoritePagesTableAnnotationComposer(
                $db: $db,
                $table: $db.comicFavoritePages,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> characterGroupsRefs<T extends Object>(
    Expression<T> Function($$CharacterGroupsTableAnnotationComposer a) f,
  ) {
    final $$CharacterGroupsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.characterGroups,
      getReferencedColumn: (t) => t.comicId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterGroupsTableAnnotationComposer(
            $db: $db,
            $table: $db.characterGroups,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> characterAppearancesRefs<T extends Object>(
    Expression<T> Function($$CharacterAppearancesTableAnnotationComposer a) f,
  ) {
    final $$CharacterAppearancesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAppearances,
          getReferencedColumn: (t) => t.comicId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAppearancesTableAnnotationComposer(
                $db: $db,
                $table: $db.characterAppearances,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> characterAnalyzedPagesRefs<T extends Object>(
    Expression<T> Function($$CharacterAnalyzedPagesTableAnnotationComposer a) f,
  ) {
    final $$CharacterAnalyzedPagesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAnalyzedPages,
          getReferencedColumn: (t) => t.comicId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAnalyzedPagesTableAnnotationComposer(
                $db: $db,
                $table: $db.characterAnalyzedPages,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ComicsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ComicsTable,
          ComicRow,
          $$ComicsTableFilterComposer,
          $$ComicsTableOrderingComposer,
          $$ComicsTableAnnotationComposer,
          $$ComicsTableCreateCompanionBuilder,
          $$ComicsTableUpdateCompanionBuilder,
          (ComicRow, $$ComicsTableReferences),
          ComicRow,
          PrefetchHooks Function({
            bool libraryRootId,
            bool chaptersRefs,
            bool readingProgressesRefs,
            bool comicTagsRefs,
            bool collectionComicsRefs,
            bool comicFavoritePagesRefs,
            bool characterGroupsRefs,
            bool characterAppearancesRefs,
            bool characterAnalyzedPagesRefs,
          })
        > {
  $$ComicsTableTableManager(_$AppDatabase db, $ComicsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ComicsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ComicsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ComicsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> sortKey = const Value.absent(),
                Value<String> sourcePath = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<int?> libraryRootId = const Value.absent(),
                Value<bool> favorite = const Value.absent(),
                Value<bool> isPrivate = const Value.absent(),
                Value<DateTime?> lastReadAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => ComicsCompanion(
                id: id,
                title: title,
                sortKey: sortKey,
                sourcePath: sourcePath,
                author: author,
                coverPath: coverPath,
                libraryRootId: libraryRootId,
                favorite: favorite,
                isPrivate: isPrivate,
                lastReadAt: lastReadAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String title,
                required String sortKey,
                required String sourcePath,
                Value<String?> author = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<int?> libraryRootId = const Value.absent(),
                Value<bool> favorite = const Value.absent(),
                Value<bool> isPrivate = const Value.absent(),
                Value<DateTime?> lastReadAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => ComicsCompanion.insert(
                id: id,
                title: title,
                sortKey: sortKey,
                sourcePath: sourcePath,
                author: author,
                coverPath: coverPath,
                libraryRootId: libraryRootId,
                favorite: favorite,
                isPrivate: isPrivate,
                lastReadAt: lastReadAt,
                createdAt: createdAt,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) =>
                    (e.readTable(table), $$ComicsTableReferences(db, table, e)),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                libraryRootId = false,
                chaptersRefs = false,
                readingProgressesRefs = false,
                comicTagsRefs = false,
                collectionComicsRefs = false,
                comicFavoritePagesRefs = false,
                characterGroupsRefs = false,
                characterAppearancesRefs = false,
                characterAnalyzedPagesRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (chaptersRefs) db.chapters,
                    if (readingProgressesRefs) db.readingProgresses,
                    if (comicTagsRefs) db.comicTags,
                    if (collectionComicsRefs) db.collectionComics,
                    if (comicFavoritePagesRefs) db.comicFavoritePages,
                    if (characterGroupsRefs) db.characterGroups,
                    if (characterAppearancesRefs) db.characterAppearances,
                    if (characterAnalyzedPagesRefs) db.characterAnalyzedPages,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (libraryRootId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.libraryRootId,
                                    referencedTable: $$ComicsTableReferences
                                        ._libraryRootIdTable(db),
                                    referencedColumn: $$ComicsTableReferences
                                        ._libraryRootIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (chaptersRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          ChapterRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._chaptersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).chaptersRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (readingProgressesRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          ReadingProgressRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._readingProgressesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).readingProgressesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (comicTagsRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          ComicTagRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._comicTagsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).comicTagsRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (collectionComicsRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          CollectionComicRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._collectionComicsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).collectionComicsRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (comicFavoritePagesRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          ComicFavoritePageRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._comicFavoritePagesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).comicFavoritePagesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (characterGroupsRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          CharacterGroupRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._characterGroupsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).characterGroupsRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (characterAppearancesRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          CharacterAppearanceRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._characterAppearancesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).characterAppearancesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (characterAnalyzedPagesRefs)
                        await $_getPrefetchedData<
                          ComicRow,
                          $ComicsTable,
                          CharacterAnalyzedPageRow
                        >(
                          currentTable: table,
                          referencedTable: $$ComicsTableReferences
                              ._characterAnalyzedPagesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ComicsTableReferences(
                                db,
                                table,
                                p0,
                              ).characterAnalyzedPagesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.comicId == item.id,
                              ),
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ComicsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ComicsTable,
      ComicRow,
      $$ComicsTableFilterComposer,
      $$ComicsTableOrderingComposer,
      $$ComicsTableAnnotationComposer,
      $$ComicsTableCreateCompanionBuilder,
      $$ComicsTableUpdateCompanionBuilder,
      (ComicRow, $$ComicsTableReferences),
      ComicRow,
      PrefetchHooks Function({
        bool libraryRootId,
        bool chaptersRefs,
        bool readingProgressesRefs,
        bool comicTagsRefs,
        bool collectionComicsRefs,
        bool comicFavoritePagesRefs,
        bool characterGroupsRefs,
        bool characterAppearancesRefs,
        bool characterAnalyzedPagesRefs,
      })
    >;
typedef $$ChaptersTableCreateCompanionBuilder =
    ChaptersCompanion Function({
      Value<int> id,
      required int comicId,
      required String title,
      required String path,
      required String sortKey,
      Value<int> pageCount,
      Value<int> fileSize,
      Value<DateTime?> fileModifiedAt,
      Value<DateTime> createdAt,
    });
typedef $$ChaptersTableUpdateCompanionBuilder =
    ChaptersCompanion Function({
      Value<int> id,
      Value<int> comicId,
      Value<String> title,
      Value<String> path,
      Value<String> sortKey,
      Value<int> pageCount,
      Value<int> fileSize,
      Value<DateTime?> fileModifiedAt,
      Value<DateTime> createdAt,
    });

final class $$ChaptersTableReferences
    extends BaseReferences<_$AppDatabase, $ChaptersTable, ChapterRow> {
  $$ChaptersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('chapters__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$ReadingProgressesTable, List<ReadingProgressRow>>
  _readingProgressesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.readingProgresses,
        aliasName: 'chapters__id__reading_progress__chapter_id',
      );

  $$ReadingProgressesTableProcessedTableManager get readingProgressesRefs {
    final manager = $$ReadingProgressesTableTableManager(
      $_db,
      $_db.readingProgresses,
    ).filter((f) => f.chapterId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _readingProgressesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$FileReferencesTable, List<FileReferenceRow>>
  _fileReferencesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.fileReferences,
    aliasName: 'chapters__id__file_references__chapter_id',
  );

  $$FileReferencesTableProcessedTableManager get fileReferencesRefs {
    final manager = $$FileReferencesTableTableManager(
      $_db,
      $_db.fileReferences,
    ).filter((f) => f.chapterId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_fileReferencesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $ComicFavoritePagesTable,
    List<ComicFavoritePageRow>
  >
  _comicFavoritePagesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.comicFavoritePages,
        aliasName: 'chapters__id__comic_favorite_pages__chapter_id',
      );

  $$ComicFavoritePagesTableProcessedTableManager get comicFavoritePagesRefs {
    final manager = $$ComicFavoritePagesTableTableManager(
      $_db,
      $_db.comicFavoritePages,
    ).filter((f) => f.chapterId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _comicFavoritePagesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $CharacterAppearancesTable,
    List<CharacterAppearanceRow>
  >
  _characterAppearancesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.characterAppearances,
        aliasName: 'chapters__id__character_appearances__chapter_id',
      );

  $$CharacterAppearancesTableProcessedTableManager
  get characterAppearancesRefs {
    final manager = $$CharacterAppearancesTableTableManager(
      $_db,
      $_db.characterAppearances,
    ).filter((f) => f.chapterId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _characterAppearancesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $CharacterAnalyzedPagesTable,
    List<CharacterAnalyzedPageRow>
  >
  _characterAnalyzedPagesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.characterAnalyzedPages,
        aliasName: 'chapters__id__character_analyzed_pages__chapter_id',
      );

  $$CharacterAnalyzedPagesTableProcessedTableManager
  get characterAnalyzedPagesRefs {
    final manager = $$CharacterAnalyzedPagesTableTableManager(
      $_db,
      $_db.characterAnalyzedPages,
    ).filter((f) => f.chapterId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _characterAnalyzedPagesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ChaptersTableFilterComposer
    extends Composer<_$AppDatabase, $ChaptersTable> {
  $$ChaptersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sortKey => $composableBuilder(
    column: $table.sortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get pageCount => $composableBuilder(
    column: $table.pageCount,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get fileModifiedAt => $composableBuilder(
    column: $table.fileModifiedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> readingProgressesRefs(
    Expression<bool> Function($$ReadingProgressesTableFilterComposer f) f,
  ) {
    final $$ReadingProgressesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.readingProgresses,
      getReferencedColumn: (t) => t.chapterId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ReadingProgressesTableFilterComposer(
            $db: $db,
            $table: $db.readingProgresses,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> fileReferencesRefs(
    Expression<bool> Function($$FileReferencesTableFilterComposer f) f,
  ) {
    final $$FileReferencesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.fileReferences,
      getReferencedColumn: (t) => t.chapterId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$FileReferencesTableFilterComposer(
            $db: $db,
            $table: $db.fileReferences,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> comicFavoritePagesRefs(
    Expression<bool> Function($$ComicFavoritePagesTableFilterComposer f) f,
  ) {
    final $$ComicFavoritePagesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comicFavoritePages,
      getReferencedColumn: (t) => t.chapterId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicFavoritePagesTableFilterComposer(
            $db: $db,
            $table: $db.comicFavoritePages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> characterAppearancesRefs(
    Expression<bool> Function($$CharacterAppearancesTableFilterComposer f) f,
  ) {
    final $$CharacterAppearancesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.characterAppearances,
      getReferencedColumn: (t) => t.chapterId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterAppearancesTableFilterComposer(
            $db: $db,
            $table: $db.characterAppearances,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> characterAnalyzedPagesRefs(
    Expression<bool> Function($$CharacterAnalyzedPagesTableFilterComposer f) f,
  ) {
    final $$CharacterAnalyzedPagesTableFilterComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAnalyzedPages,
          getReferencedColumn: (t) => t.chapterId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAnalyzedPagesTableFilterComposer(
                $db: $db,
                $table: $db.characterAnalyzedPages,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ChaptersTableOrderingComposer
    extends Composer<_$AppDatabase, $ChaptersTable> {
  $$ChaptersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sortKey => $composableBuilder(
    column: $table.sortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get pageCount => $composableBuilder(
    column: $table.pageCount,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get fileModifiedAt => $composableBuilder(
    column: $table.fileModifiedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableAnnotationComposer
    extends Composer<_$AppDatabase, $ChaptersTable> {
  $$ChaptersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<String> get sortKey =>
      $composableBuilder(column: $table.sortKey, builder: (column) => column);

  GeneratedColumn<int> get pageCount =>
      $composableBuilder(column: $table.pageCount, builder: (column) => column);

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumn<DateTime> get fileModifiedAt => $composableBuilder(
    column: $table.fileModifiedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> readingProgressesRefs<T extends Object>(
    Expression<T> Function($$ReadingProgressesTableAnnotationComposer a) f,
  ) {
    final $$ReadingProgressesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.readingProgresses,
          getReferencedColumn: (t) => t.chapterId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ReadingProgressesTableAnnotationComposer(
                $db: $db,
                $table: $db.readingProgresses,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> fileReferencesRefs<T extends Object>(
    Expression<T> Function($$FileReferencesTableAnnotationComposer a) f,
  ) {
    final $$FileReferencesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.fileReferences,
      getReferencedColumn: (t) => t.chapterId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$FileReferencesTableAnnotationComposer(
            $db: $db,
            $table: $db.fileReferences,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> comicFavoritePagesRefs<T extends Object>(
    Expression<T> Function($$ComicFavoritePagesTableAnnotationComposer a) f,
  ) {
    final $$ComicFavoritePagesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.comicFavoritePages,
          getReferencedColumn: (t) => t.chapterId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$ComicFavoritePagesTableAnnotationComposer(
                $db: $db,
                $table: $db.comicFavoritePages,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> characterAppearancesRefs<T extends Object>(
    Expression<T> Function($$CharacterAppearancesTableAnnotationComposer a) f,
  ) {
    final $$CharacterAppearancesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAppearances,
          getReferencedColumn: (t) => t.chapterId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAppearancesTableAnnotationComposer(
                $db: $db,
                $table: $db.characterAppearances,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> characterAnalyzedPagesRefs<T extends Object>(
    Expression<T> Function($$CharacterAnalyzedPagesTableAnnotationComposer a) f,
  ) {
    final $$CharacterAnalyzedPagesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAnalyzedPages,
          getReferencedColumn: (t) => t.chapterId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAnalyzedPagesTableAnnotationComposer(
                $db: $db,
                $table: $db.characterAnalyzedPages,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ChaptersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ChaptersTable,
          ChapterRow,
          $$ChaptersTableFilterComposer,
          $$ChaptersTableOrderingComposer,
          $$ChaptersTableAnnotationComposer,
          $$ChaptersTableCreateCompanionBuilder,
          $$ChaptersTableUpdateCompanionBuilder,
          (ChapterRow, $$ChaptersTableReferences),
          ChapterRow,
          PrefetchHooks Function({
            bool comicId,
            bool readingProgressesRefs,
            bool fileReferencesRefs,
            bool comicFavoritePagesRefs,
            bool characterAppearancesRefs,
            bool characterAnalyzedPagesRefs,
          })
        > {
  $$ChaptersTableTableManager(_$AppDatabase db, $ChaptersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChaptersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChaptersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChaptersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> comicId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<String> sortKey = const Value.absent(),
                Value<int> pageCount = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<DateTime?> fileModifiedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => ChaptersCompanion(
                id: id,
                comicId: comicId,
                title: title,
                path: path,
                sortKey: sortKey,
                pageCount: pageCount,
                fileSize: fileSize,
                fileModifiedAt: fileModifiedAt,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int comicId,
                required String title,
                required String path,
                required String sortKey,
                Value<int> pageCount = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<DateTime?> fileModifiedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => ChaptersCompanion.insert(
                id: id,
                comicId: comicId,
                title: title,
                path: path,
                sortKey: sortKey,
                pageCount: pageCount,
                fileSize: fileSize,
                fileModifiedAt: fileModifiedAt,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$ChaptersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                comicId = false,
                readingProgressesRefs = false,
                fileReferencesRefs = false,
                comicFavoritePagesRefs = false,
                characterAppearancesRefs = false,
                characterAnalyzedPagesRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (readingProgressesRefs) db.readingProgresses,
                    if (fileReferencesRefs) db.fileReferences,
                    if (comicFavoritePagesRefs) db.comicFavoritePages,
                    if (characterAppearancesRefs) db.characterAppearances,
                    if (characterAnalyzedPagesRefs) db.characterAnalyzedPages,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (comicId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.comicId,
                                    referencedTable: $$ChaptersTableReferences
                                        ._comicIdTable(db),
                                    referencedColumn: $$ChaptersTableReferences
                                        ._comicIdTable(db)
                                        .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (readingProgressesRefs)
                        await $_getPrefetchedData<
                          ChapterRow,
                          $ChaptersTable,
                          ReadingProgressRow
                        >(
                          currentTable: table,
                          referencedTable: $$ChaptersTableReferences
                              ._readingProgressesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ChaptersTableReferences(
                                db,
                                table,
                                p0,
                              ).readingProgressesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.chapterId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (fileReferencesRefs)
                        await $_getPrefetchedData<
                          ChapterRow,
                          $ChaptersTable,
                          FileReferenceRow
                        >(
                          currentTable: table,
                          referencedTable: $$ChaptersTableReferences
                              ._fileReferencesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ChaptersTableReferences(
                                db,
                                table,
                                p0,
                              ).fileReferencesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.chapterId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (comicFavoritePagesRefs)
                        await $_getPrefetchedData<
                          ChapterRow,
                          $ChaptersTable,
                          ComicFavoritePageRow
                        >(
                          currentTable: table,
                          referencedTable: $$ChaptersTableReferences
                              ._comicFavoritePagesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ChaptersTableReferences(
                                db,
                                table,
                                p0,
                              ).comicFavoritePagesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.chapterId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (characterAppearancesRefs)
                        await $_getPrefetchedData<
                          ChapterRow,
                          $ChaptersTable,
                          CharacterAppearanceRow
                        >(
                          currentTable: table,
                          referencedTable: $$ChaptersTableReferences
                              ._characterAppearancesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ChaptersTableReferences(
                                db,
                                table,
                                p0,
                              ).characterAppearancesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.chapterId == item.id,
                              ),
                          typedResults: items,
                        ),
                      if (characterAnalyzedPagesRefs)
                        await $_getPrefetchedData<
                          ChapterRow,
                          $ChaptersTable,
                          CharacterAnalyzedPageRow
                        >(
                          currentTable: table,
                          referencedTable: $$ChaptersTableReferences
                              ._characterAnalyzedPagesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ChaptersTableReferences(
                                db,
                                table,
                                p0,
                              ).characterAnalyzedPagesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.chapterId == item.id,
                              ),
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ChaptersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ChaptersTable,
      ChapterRow,
      $$ChaptersTableFilterComposer,
      $$ChaptersTableOrderingComposer,
      $$ChaptersTableAnnotationComposer,
      $$ChaptersTableCreateCompanionBuilder,
      $$ChaptersTableUpdateCompanionBuilder,
      (ChapterRow, $$ChaptersTableReferences),
      ChapterRow,
      PrefetchHooks Function({
        bool comicId,
        bool readingProgressesRefs,
        bool fileReferencesRefs,
        bool comicFavoritePagesRefs,
        bool characterAppearancesRefs,
        bool characterAnalyzedPagesRefs,
      })
    >;
typedef $$ReadingProgressesTableCreateCompanionBuilder =
    ReadingProgressesCompanion Function({
      Value<int> id,
      required int comicId,
      Value<int?> chapterId,
      Value<int> page,
      Value<String> pagePart,
      Value<double> scrollOffset,
      Value<double?> pageFraction,
      Value<double> viewportFraction,
      Value<DateTime> updatedAt,
    });
typedef $$ReadingProgressesTableUpdateCompanionBuilder =
    ReadingProgressesCompanion Function({
      Value<int> id,
      Value<int> comicId,
      Value<int?> chapterId,
      Value<int> page,
      Value<String> pagePart,
      Value<double> scrollOffset,
      Value<double?> pageFraction,
      Value<double> viewportFraction,
      Value<DateTime> updatedAt,
    });

final class $$ReadingProgressesTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $ReadingProgressesTable,
          ReadingProgressRow
        > {
  $$ReadingProgressesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('reading_progress__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ChaptersTable _chapterIdTable(_$AppDatabase db) =>
      db.chapters.createAlias('reading_progress__chapter_id__chapters__id');

  $$ChaptersTableProcessedTableManager? get chapterId {
    final $_column = $_itemColumn<int>('chapter_id');
    if ($_column == null) return null;
    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_chapterIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ReadingProgressesTableFilterComposer
    extends Composer<_$AppDatabase, $ReadingProgressesTable> {
  $$ReadingProgressesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pagePart => $composableBuilder(
    column: $table.pagePart,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get scrollOffset => $composableBuilder(
    column: $table.scrollOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get pageFraction => $composableBuilder(
    column: $table.pageFraction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get viewportFraction => $composableBuilder(
    column: $table.viewportFraction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableFilterComposer get chapterId {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ReadingProgressesTableOrderingComposer
    extends Composer<_$AppDatabase, $ReadingProgressesTable> {
  $$ReadingProgressesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pagePart => $composableBuilder(
    column: $table.pagePart,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get scrollOffset => $composableBuilder(
    column: $table.scrollOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get pageFraction => $composableBuilder(
    column: $table.pageFraction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get viewportFraction => $composableBuilder(
    column: $table.viewportFraction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableOrderingComposer get chapterId {
    final $$ChaptersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableOrderingComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ReadingProgressesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ReadingProgressesTable> {
  $$ReadingProgressesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<String> get pagePart =>
      $composableBuilder(column: $table.pagePart, builder: (column) => column);

  GeneratedColumn<double> get scrollOffset => $composableBuilder(
    column: $table.scrollOffset,
    builder: (column) => column,
  );

  GeneratedColumn<double> get pageFraction => $composableBuilder(
    column: $table.pageFraction,
    builder: (column) => column,
  );

  GeneratedColumn<double> get viewportFraction => $composableBuilder(
    column: $table.viewportFraction,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableAnnotationComposer get chapterId {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ReadingProgressesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ReadingProgressesTable,
          ReadingProgressRow,
          $$ReadingProgressesTableFilterComposer,
          $$ReadingProgressesTableOrderingComposer,
          $$ReadingProgressesTableAnnotationComposer,
          $$ReadingProgressesTableCreateCompanionBuilder,
          $$ReadingProgressesTableUpdateCompanionBuilder,
          (ReadingProgressRow, $$ReadingProgressesTableReferences),
          ReadingProgressRow,
          PrefetchHooks Function({bool comicId, bool chapterId})
        > {
  $$ReadingProgressesTableTableManager(
    _$AppDatabase db,
    $ReadingProgressesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReadingProgressesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReadingProgressesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReadingProgressesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> comicId = const Value.absent(),
                Value<int?> chapterId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<String> pagePart = const Value.absent(),
                Value<double> scrollOffset = const Value.absent(),
                Value<double?> pageFraction = const Value.absent(),
                Value<double> viewportFraction = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => ReadingProgressesCompanion(
                id: id,
                comicId: comicId,
                chapterId: chapterId,
                page: page,
                pagePart: pagePart,
                scrollOffset: scrollOffset,
                pageFraction: pageFraction,
                viewportFraction: viewportFraction,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int comicId,
                Value<int?> chapterId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<String> pagePart = const Value.absent(),
                Value<double> scrollOffset = const Value.absent(),
                Value<double?> pageFraction = const Value.absent(),
                Value<double> viewportFraction = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => ReadingProgressesCompanion.insert(
                id: id,
                comicId: comicId,
                chapterId: chapterId,
                page: page,
                pagePart: pagePart,
                scrollOffset: scrollOffset,
                pageFraction: pageFraction,
                viewportFraction: viewportFraction,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$ReadingProgressesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({comicId = false, chapterId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (comicId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.comicId,
                                referencedTable:
                                    $$ReadingProgressesTableReferences
                                        ._comicIdTable(db),
                                referencedColumn:
                                    $$ReadingProgressesTableReferences
                                        ._comicIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (chapterId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.chapterId,
                                referencedTable:
                                    $$ReadingProgressesTableReferences
                                        ._chapterIdTable(db),
                                referencedColumn:
                                    $$ReadingProgressesTableReferences
                                        ._chapterIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ReadingProgressesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ReadingProgressesTable,
      ReadingProgressRow,
      $$ReadingProgressesTableFilterComposer,
      $$ReadingProgressesTableOrderingComposer,
      $$ReadingProgressesTableAnnotationComposer,
      $$ReadingProgressesTableCreateCompanionBuilder,
      $$ReadingProgressesTableUpdateCompanionBuilder,
      (ReadingProgressRow, $$ReadingProgressesTableReferences),
      ReadingProgressRow,
      PrefetchHooks Function({bool comicId, bool chapterId})
    >;
typedef $$AppSettingsTableCreateCompanionBuilder =
    AppSettingsCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$AppSettingsTableUpdateCompanionBuilder =
    AppSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$AppSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AppSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AppSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$AppSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AppSettingsTable,
          AppSettingRow,
          $$AppSettingsTableFilterComposer,
          $$AppSettingsTableOrderingComposer,
          $$AppSettingsTableAnnotationComposer,
          $$AppSettingsTableCreateCompanionBuilder,
          $$AppSettingsTableUpdateCompanionBuilder,
          (
            AppSettingRow,
            BaseReferences<_$AppDatabase, $AppSettingsTable, AppSettingRow>,
          ),
          AppSettingRow,
          PrefetchHooks Function()
        > {
  $$AppSettingsTableTableManager(_$AppDatabase db, $AppSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AppSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> key = const Value.absent(),
                Value<String> value = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AppSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AppSettingsTable,
      AppSettingRow,
      $$AppSettingsTableFilterComposer,
      $$AppSettingsTableOrderingComposer,
      $$AppSettingsTableAnnotationComposer,
      $$AppSettingsTableCreateCompanionBuilder,
      $$AppSettingsTableUpdateCompanionBuilder,
      (
        AppSettingRow,
        BaseReferences<_$AppDatabase, $AppSettingsTable, AppSettingRow>,
      ),
      AppSettingRow,
      PrefetchHooks Function()
    >;
typedef $$FileReferencesTableCreateCompanionBuilder =
    FileReferencesCompanion Function({
      Value<int> id,
      required int chapterId,
      required String path,
      Value<int> fileSize,
      Value<String?> fileHash,
      Value<DateTime?> modifiedAt,
      Value<DateTime> createdAt,
    });
typedef $$FileReferencesTableUpdateCompanionBuilder =
    FileReferencesCompanion Function({
      Value<int> id,
      Value<int> chapterId,
      Value<String> path,
      Value<int> fileSize,
      Value<String?> fileHash,
      Value<DateTime?> modifiedAt,
      Value<DateTime> createdAt,
    });

final class $$FileReferencesTableReferences
    extends
        BaseReferences<_$AppDatabase, $FileReferencesTable, FileReferenceRow> {
  $$FileReferencesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ChaptersTable _chapterIdTable(_$AppDatabase db) =>
      db.chapters.createAlias('file_references__chapter_id__chapters__id');

  $$ChaptersTableProcessedTableManager get chapterId {
    final $_column = $_itemColumn<int>('chapter_id')!;

    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_chapterIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$FileReferencesTableFilterComposer
    extends Composer<_$AppDatabase, $FileReferencesTable> {
  $$FileReferencesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileHash => $composableBuilder(
    column: $table.fileHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get modifiedAt => $composableBuilder(
    column: $table.modifiedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ChaptersTableFilterComposer get chapterId {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FileReferencesTableOrderingComposer
    extends Composer<_$AppDatabase, $FileReferencesTable> {
  $$FileReferencesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get path => $composableBuilder(
    column: $table.path,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileHash => $composableBuilder(
    column: $table.fileHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get modifiedAt => $composableBuilder(
    column: $table.modifiedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ChaptersTableOrderingComposer get chapterId {
    final $$ChaptersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableOrderingComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FileReferencesTableAnnotationComposer
    extends Composer<_$AppDatabase, $FileReferencesTable> {
  $$FileReferencesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get path =>
      $composableBuilder(column: $table.path, builder: (column) => column);

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumn<String> get fileHash =>
      $composableBuilder(column: $table.fileHash, builder: (column) => column);

  GeneratedColumn<DateTime> get modifiedAt => $composableBuilder(
    column: $table.modifiedAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ChaptersTableAnnotationComposer get chapterId {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$FileReferencesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $FileReferencesTable,
          FileReferenceRow,
          $$FileReferencesTableFilterComposer,
          $$FileReferencesTableOrderingComposer,
          $$FileReferencesTableAnnotationComposer,
          $$FileReferencesTableCreateCompanionBuilder,
          $$FileReferencesTableUpdateCompanionBuilder,
          (FileReferenceRow, $$FileReferencesTableReferences),
          FileReferenceRow,
          PrefetchHooks Function({bool chapterId})
        > {
  $$FileReferencesTableTableManager(
    _$AppDatabase db,
    $FileReferencesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$FileReferencesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$FileReferencesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$FileReferencesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> chapterId = const Value.absent(),
                Value<String> path = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<String?> fileHash = const Value.absent(),
                Value<DateTime?> modifiedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => FileReferencesCompanion(
                id: id,
                chapterId: chapterId,
                path: path,
                fileSize: fileSize,
                fileHash: fileHash,
                modifiedAt: modifiedAt,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int chapterId,
                required String path,
                Value<int> fileSize = const Value.absent(),
                Value<String?> fileHash = const Value.absent(),
                Value<DateTime?> modifiedAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => FileReferencesCompanion.insert(
                id: id,
                chapterId: chapterId,
                path: path,
                fileSize: fileSize,
                fileHash: fileHash,
                modifiedAt: modifiedAt,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$FileReferencesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({chapterId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (chapterId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.chapterId,
                                referencedTable: $$FileReferencesTableReferences
                                    ._chapterIdTable(db),
                                referencedColumn:
                                    $$FileReferencesTableReferences
                                        ._chapterIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$FileReferencesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $FileReferencesTable,
      FileReferenceRow,
      $$FileReferencesTableFilterComposer,
      $$FileReferencesTableOrderingComposer,
      $$FileReferencesTableAnnotationComposer,
      $$FileReferencesTableCreateCompanionBuilder,
      $$FileReferencesTableUpdateCompanionBuilder,
      (FileReferenceRow, $$FileReferencesTableReferences),
      FileReferenceRow,
      PrefetchHooks Function({bool chapterId})
    >;
typedef $$TagsTableCreateCompanionBuilder =
    TagsCompanion Function({
      Value<int> id,
      required String name,
      Value<DateTime> createdAt,
    });
typedef $$TagsTableUpdateCompanionBuilder =
    TagsCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<DateTime> createdAt,
    });

final class $$TagsTableReferences
    extends BaseReferences<_$AppDatabase, $TagsTable, TagRow> {
  $$TagsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ComicTagsTable, List<ComicTagRow>>
  _comicTagsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.comicTags,
    aliasName: 'tags__id__comic_tags__tag_id',
  );

  $$ComicTagsTableProcessedTableManager get comicTagsRefs {
    final manager = $$ComicTagsTableTableManager(
      $_db,
      $_db.comicTags,
    ).filter((f) => f.tagId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(_comicTagsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$TagsTableFilterComposer extends Composer<_$AppDatabase, $TagsTable> {
  $$TagsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> comicTagsRefs(
    Expression<bool> Function($$ComicTagsTableFilterComposer f) f,
  ) {
    final $$ComicTagsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comicTags,
      getReferencedColumn: (t) => t.tagId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicTagsTableFilterComposer(
            $db: $db,
            $table: $db.comicTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TagsTableOrderingComposer extends Composer<_$AppDatabase, $TagsTable> {
  $$TagsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TagsTableAnnotationComposer
    extends Composer<_$AppDatabase, $TagsTable> {
  $$TagsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  Expression<T> comicTagsRefs<T extends Object>(
    Expression<T> Function($$ComicTagsTableAnnotationComposer a) f,
  ) {
    final $$ComicTagsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.comicTags,
      getReferencedColumn: (t) => t.tagId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicTagsTableAnnotationComposer(
            $db: $db,
            $table: $db.comicTags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$TagsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TagsTable,
          TagRow,
          $$TagsTableFilterComposer,
          $$TagsTableOrderingComposer,
          $$TagsTableAnnotationComposer,
          $$TagsTableCreateCompanionBuilder,
          $$TagsTableUpdateCompanionBuilder,
          (TagRow, $$TagsTableReferences),
          TagRow,
          PrefetchHooks Function({bool comicTagsRefs})
        > {
  $$TagsTableTableManager(_$AppDatabase db, $TagsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TagsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TagsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TagsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => TagsCompanion(id: id, name: name, createdAt: createdAt),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<DateTime> createdAt = const Value.absent(),
              }) => TagsCompanion.insert(
                id: id,
                name: name,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) =>
                    (e.readTable(table), $$TagsTableReferences(db, table, e)),
              )
              .toList(),
          prefetchHooksCallback: ({comicTagsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [if (comicTagsRefs) db.comicTags],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (comicTagsRefs)
                    await $_getPrefetchedData<TagRow, $TagsTable, ComicTagRow>(
                      currentTable: table,
                      referencedTable: $$TagsTableReferences
                          ._comicTagsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$TagsTableReferences(db, table, p0).comicTagsRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where((e) => e.tagId == item.id),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$TagsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TagsTable,
      TagRow,
      $$TagsTableFilterComposer,
      $$TagsTableOrderingComposer,
      $$TagsTableAnnotationComposer,
      $$TagsTableCreateCompanionBuilder,
      $$TagsTableUpdateCompanionBuilder,
      (TagRow, $$TagsTableReferences),
      TagRow,
      PrefetchHooks Function({bool comicTagsRefs})
    >;
typedef $$ComicTagsTableCreateCompanionBuilder =
    ComicTagsCompanion Function({
      required int comicId,
      required int tagId,
      Value<int> rowid,
    });
typedef $$ComicTagsTableUpdateCompanionBuilder =
    ComicTagsCompanion Function({
      Value<int> comicId,
      Value<int> tagId,
      Value<int> rowid,
    });

final class $$ComicTagsTableReferences
    extends BaseReferences<_$AppDatabase, $ComicTagsTable, ComicTagRow> {
  $$ComicTagsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('comic_tags__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $TagsTable _tagIdTable(_$AppDatabase db) =>
      db.tags.createAlias('comic_tags__tag_id__tags__id');

  $$TagsTableProcessedTableManager get tagId {
    final $_column = $_itemColumn<int>('tag_id')!;

    final manager = $$TagsTableTableManager(
      $_db,
      $_db.tags,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_tagIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ComicTagsTableFilterComposer
    extends Composer<_$AppDatabase, $ComicTagsTable> {
  $$ComicTagsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TagsTableFilterComposer get tagId {
    final $$TagsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.tagId,
      referencedTable: $db.tags,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TagsTableFilterComposer(
            $db: $db,
            $table: $db.tags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicTagsTableOrderingComposer
    extends Composer<_$AppDatabase, $ComicTagsTable> {
  $$ComicTagsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TagsTableOrderingComposer get tagId {
    final $$TagsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.tagId,
      referencedTable: $db.tags,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TagsTableOrderingComposer(
            $db: $db,
            $table: $db.tags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicTagsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ComicTagsTable> {
  $$ComicTagsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$TagsTableAnnotationComposer get tagId {
    final $$TagsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.tagId,
      referencedTable: $db.tags,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TagsTableAnnotationComposer(
            $db: $db,
            $table: $db.tags,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicTagsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ComicTagsTable,
          ComicTagRow,
          $$ComicTagsTableFilterComposer,
          $$ComicTagsTableOrderingComposer,
          $$ComicTagsTableAnnotationComposer,
          $$ComicTagsTableCreateCompanionBuilder,
          $$ComicTagsTableUpdateCompanionBuilder,
          (ComicTagRow, $$ComicTagsTableReferences),
          ComicTagRow,
          PrefetchHooks Function({bool comicId, bool tagId})
        > {
  $$ComicTagsTableTableManager(_$AppDatabase db, $ComicTagsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ComicTagsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ComicTagsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ComicTagsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> comicId = const Value.absent(),
                Value<int> tagId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ComicTagsCompanion(
                comicId: comicId,
                tagId: tagId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int comicId,
                required int tagId,
                Value<int> rowid = const Value.absent(),
              }) => ComicTagsCompanion.insert(
                comicId: comicId,
                tagId: tagId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$ComicTagsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({comicId = false, tagId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (comicId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.comicId,
                                referencedTable: $$ComicTagsTableReferences
                                    ._comicIdTable(db),
                                referencedColumn: $$ComicTagsTableReferences
                                    ._comicIdTable(db)
                                    .id,
                              )
                              as T;
                    }
                    if (tagId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.tagId,
                                referencedTable: $$ComicTagsTableReferences
                                    ._tagIdTable(db),
                                referencedColumn: $$ComicTagsTableReferences
                                    ._tagIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ComicTagsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ComicTagsTable,
      ComicTagRow,
      $$ComicTagsTableFilterComposer,
      $$ComicTagsTableOrderingComposer,
      $$ComicTagsTableAnnotationComposer,
      $$ComicTagsTableCreateCompanionBuilder,
      $$ComicTagsTableUpdateCompanionBuilder,
      (ComicTagRow, $$ComicTagsTableReferences),
      ComicTagRow,
      PrefetchHooks Function({bool comicId, bool tagId})
    >;
typedef $$CollectionsTableCreateCompanionBuilder =
    CollectionsCompanion Function({
      Value<int> id,
      required String name,
      Value<DateTime> createdAt,
    });
typedef $$CollectionsTableUpdateCompanionBuilder =
    CollectionsCompanion Function({
      Value<int> id,
      Value<String> name,
      Value<DateTime> createdAt,
    });

final class $$CollectionsTableReferences
    extends BaseReferences<_$AppDatabase, $CollectionsTable, CollectionRow> {
  $$CollectionsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$CollectionComicsTable, List<CollectionComicRow>>
  _collectionComicsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.collectionComics,
    aliasName: 'collections__id__collection_comics__collection_id',
  );

  $$CollectionComicsTableProcessedTableManager get collectionComicsRefs {
    final manager = $$CollectionComicsTableTableManager(
      $_db,
      $_db.collectionComics,
    ).filter((f) => f.collectionId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _collectionComicsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$CollectionsTableFilterComposer
    extends Composer<_$AppDatabase, $CollectionsTable> {
  $$CollectionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> collectionComicsRefs(
    Expression<bool> Function($$CollectionComicsTableFilterComposer f) f,
  ) {
    final $$CollectionComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.collectionComics,
      getReferencedColumn: (t) => t.collectionId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionComicsTableFilterComposer(
            $db: $db,
            $table: $db.collectionComics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$CollectionsTableOrderingComposer
    extends Composer<_$AppDatabase, $CollectionsTable> {
  $$CollectionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CollectionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CollectionsTable> {
  $$CollectionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  Expression<T> collectionComicsRefs<T extends Object>(
    Expression<T> Function($$CollectionComicsTableAnnotationComposer a) f,
  ) {
    final $$CollectionComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.collectionComics,
      getReferencedColumn: (t) => t.collectionId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.collectionComics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$CollectionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CollectionsTable,
          CollectionRow,
          $$CollectionsTableFilterComposer,
          $$CollectionsTableOrderingComposer,
          $$CollectionsTableAnnotationComposer,
          $$CollectionsTableCreateCompanionBuilder,
          $$CollectionsTableUpdateCompanionBuilder,
          (CollectionRow, $$CollectionsTableReferences),
          CollectionRow,
          PrefetchHooks Function({bool collectionComicsRefs})
        > {
  $$CollectionsTableTableManager(_$AppDatabase db, $CollectionsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CollectionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CollectionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CollectionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => CollectionsCompanion(
                id: id,
                name: name,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String name,
                Value<DateTime> createdAt = const Value.absent(),
              }) => CollectionsCompanion.insert(
                id: id,
                name: name,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$CollectionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({collectionComicsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (collectionComicsRefs) db.collectionComics,
              ],
              addJoins: null,
              getPrefetchedDataCallback: (items) async {
                return [
                  if (collectionComicsRefs)
                    await $_getPrefetchedData<
                      CollectionRow,
                      $CollectionsTable,
                      CollectionComicRow
                    >(
                      currentTable: table,
                      referencedTable: $$CollectionsTableReferences
                          ._collectionComicsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$CollectionsTableReferences(
                            db,
                            table,
                            p0,
                          ).collectionComicsRefs,
                      referencedItemsForCurrentItem: (item, referencedItems) =>
                          referencedItems.where(
                            (e) => e.collectionId == item.id,
                          ),
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$CollectionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CollectionsTable,
      CollectionRow,
      $$CollectionsTableFilterComposer,
      $$CollectionsTableOrderingComposer,
      $$CollectionsTableAnnotationComposer,
      $$CollectionsTableCreateCompanionBuilder,
      $$CollectionsTableUpdateCompanionBuilder,
      (CollectionRow, $$CollectionsTableReferences),
      CollectionRow,
      PrefetchHooks Function({bool collectionComicsRefs})
    >;
typedef $$CollectionComicsTableCreateCompanionBuilder =
    CollectionComicsCompanion Function({
      required int collectionId,
      required int comicId,
      Value<int> rowid,
    });
typedef $$CollectionComicsTableUpdateCompanionBuilder =
    CollectionComicsCompanion Function({
      Value<int> collectionId,
      Value<int> comicId,
      Value<int> rowid,
    });

final class $$CollectionComicsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $CollectionComicsTable,
          CollectionComicRow
        > {
  $$CollectionComicsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $CollectionsTable _collectionIdTable(_$AppDatabase db) => db
      .collections
      .createAlias('collection_comics__collection_id__collections__id');

  $$CollectionsTableProcessedTableManager get collectionId {
    final $_column = $_itemColumn<int>('collection_id')!;

    final manager = $$CollectionsTableTableManager(
      $_db,
      $_db.collections,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_collectionIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('collection_comics__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$CollectionComicsTableFilterComposer
    extends Composer<_$AppDatabase, $CollectionComicsTable> {
  $$CollectionComicsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$CollectionsTableFilterComposer get collectionId {
    final $$CollectionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.collectionId,
      referencedTable: $db.collections,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionsTableFilterComposer(
            $db: $db,
            $table: $db.collections,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CollectionComicsTableOrderingComposer
    extends Composer<_$AppDatabase, $CollectionComicsTable> {
  $$CollectionComicsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$CollectionsTableOrderingComposer get collectionId {
    final $$CollectionsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.collectionId,
      referencedTable: $db.collections,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionsTableOrderingComposer(
            $db: $db,
            $table: $db.collections,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CollectionComicsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CollectionComicsTable> {
  $$CollectionComicsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  $$CollectionsTableAnnotationComposer get collectionId {
    final $$CollectionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.collectionId,
      referencedTable: $db.collections,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CollectionsTableAnnotationComposer(
            $db: $db,
            $table: $db.collections,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CollectionComicsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CollectionComicsTable,
          CollectionComicRow,
          $$CollectionComicsTableFilterComposer,
          $$CollectionComicsTableOrderingComposer,
          $$CollectionComicsTableAnnotationComposer,
          $$CollectionComicsTableCreateCompanionBuilder,
          $$CollectionComicsTableUpdateCompanionBuilder,
          (CollectionComicRow, $$CollectionComicsTableReferences),
          CollectionComicRow,
          PrefetchHooks Function({bool collectionId, bool comicId})
        > {
  $$CollectionComicsTableTableManager(
    _$AppDatabase db,
    $CollectionComicsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CollectionComicsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CollectionComicsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CollectionComicsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> collectionId = const Value.absent(),
                Value<int> comicId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CollectionComicsCompanion(
                collectionId: collectionId,
                comicId: comicId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int collectionId,
                required int comicId,
                Value<int> rowid = const Value.absent(),
              }) => CollectionComicsCompanion.insert(
                collectionId: collectionId,
                comicId: comicId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$CollectionComicsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({collectionId = false, comicId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (collectionId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.collectionId,
                                referencedTable:
                                    $$CollectionComicsTableReferences
                                        ._collectionIdTable(db),
                                referencedColumn:
                                    $$CollectionComicsTableReferences
                                        ._collectionIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (comicId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.comicId,
                                referencedTable:
                                    $$CollectionComicsTableReferences
                                        ._comicIdTable(db),
                                referencedColumn:
                                    $$CollectionComicsTableReferences
                                        ._comicIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$CollectionComicsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CollectionComicsTable,
      CollectionComicRow,
      $$CollectionComicsTableFilterComposer,
      $$CollectionComicsTableOrderingComposer,
      $$CollectionComicsTableAnnotationComposer,
      $$CollectionComicsTableCreateCompanionBuilder,
      $$CollectionComicsTableUpdateCompanionBuilder,
      (CollectionComicRow, $$CollectionComicsTableReferences),
      CollectionComicRow,
      PrefetchHooks Function({bool collectionId, bool comicId})
    >;
typedef $$ComicFavoritePagesTableCreateCompanionBuilder =
    ComicFavoritePagesCompanion Function({
      Value<int> id,
      required int comicId,
      Value<int?> chapterId,
      required int page,
      Value<DateTime> createdAt,
    });
typedef $$ComicFavoritePagesTableUpdateCompanionBuilder =
    ComicFavoritePagesCompanion Function({
      Value<int> id,
      Value<int> comicId,
      Value<int?> chapterId,
      Value<int> page,
      Value<DateTime> createdAt,
    });

final class $$ComicFavoritePagesTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $ComicFavoritePagesTable,
          ComicFavoritePageRow
        > {
  $$ComicFavoritePagesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('comic_favorite_pages__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ChaptersTable _chapterIdTable(_$AppDatabase db) =>
      db.chapters.createAlias('comic_favorite_pages__chapter_id__chapters__id');

  $$ChaptersTableProcessedTableManager? get chapterId {
    final $_column = $_itemColumn<int>('chapter_id');
    if ($_column == null) return null;
    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_chapterIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ComicFavoritePagesTableFilterComposer
    extends Composer<_$AppDatabase, $ComicFavoritePagesTable> {
  $$ComicFavoritePagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableFilterComposer get chapterId {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicFavoritePagesTableOrderingComposer
    extends Composer<_$AppDatabase, $ComicFavoritePagesTable> {
  $$ComicFavoritePagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableOrderingComposer get chapterId {
    final $$ChaptersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableOrderingComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicFavoritePagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $ComicFavoritePagesTable> {
  $$ComicFavoritePagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableAnnotationComposer get chapterId {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ComicFavoritePagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ComicFavoritePagesTable,
          ComicFavoritePageRow,
          $$ComicFavoritePagesTableFilterComposer,
          $$ComicFavoritePagesTableOrderingComposer,
          $$ComicFavoritePagesTableAnnotationComposer,
          $$ComicFavoritePagesTableCreateCompanionBuilder,
          $$ComicFavoritePagesTableUpdateCompanionBuilder,
          (ComicFavoritePageRow, $$ComicFavoritePagesTableReferences),
          ComicFavoritePageRow,
          PrefetchHooks Function({bool comicId, bool chapterId})
        > {
  $$ComicFavoritePagesTableTableManager(
    _$AppDatabase db,
    $ComicFavoritePagesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ComicFavoritePagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ComicFavoritePagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ComicFavoritePagesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> comicId = const Value.absent(),
                Value<int?> chapterId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => ComicFavoritePagesCompanion(
                id: id,
                comicId: comicId,
                chapterId: chapterId,
                page: page,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int comicId,
                Value<int?> chapterId = const Value.absent(),
                required int page,
                Value<DateTime> createdAt = const Value.absent(),
              }) => ComicFavoritePagesCompanion.insert(
                id: id,
                comicId: comicId,
                chapterId: chapterId,
                page: page,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$ComicFavoritePagesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({comicId = false, chapterId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (comicId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.comicId,
                                referencedTable:
                                    $$ComicFavoritePagesTableReferences
                                        ._comicIdTable(db),
                                referencedColumn:
                                    $$ComicFavoritePagesTableReferences
                                        ._comicIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (chapterId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.chapterId,
                                referencedTable:
                                    $$ComicFavoritePagesTableReferences
                                        ._chapterIdTable(db),
                                referencedColumn:
                                    $$ComicFavoritePagesTableReferences
                                        ._chapterIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ComicFavoritePagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ComicFavoritePagesTable,
      ComicFavoritePageRow,
      $$ComicFavoritePagesTableFilterComposer,
      $$ComicFavoritePagesTableOrderingComposer,
      $$ComicFavoritePagesTableAnnotationComposer,
      $$ComicFavoritePagesTableCreateCompanionBuilder,
      $$ComicFavoritePagesTableUpdateCompanionBuilder,
      (ComicFavoritePageRow, $$ComicFavoritePagesTableReferences),
      ComicFavoritePageRow,
      PrefetchHooks Function({bool comicId, bool chapterId})
    >;
typedef $$DevicesTableCreateCompanionBuilder =
    DevicesCompanion Function({
      required String deviceId,
      required String name,
      required String platform,
      Value<String?> appVersion,
      Value<String?> address,
      required String pairStatus,
      Value<DateTime?> pairedAt,
      Value<DateTime?> lastSeenAt,
      Value<int> rowid,
    });
typedef $$DevicesTableUpdateCompanionBuilder =
    DevicesCompanion Function({
      Value<String> deviceId,
      Value<String> name,
      Value<String> platform,
      Value<String?> appVersion,
      Value<String?> address,
      Value<String> pairStatus,
      Value<DateTime?> pairedAt,
      Value<DateTime?> lastSeenAt,
      Value<int> rowid,
    });

class $$DevicesTableFilterComposer
    extends Composer<_$AppDatabase, $DevicesTable> {
  $$DevicesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get platform => $composableBuilder(
    column: $table.platform,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get appVersion => $composableBuilder(
    column: $table.appVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get address => $composableBuilder(
    column: $table.address,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pairStatus => $composableBuilder(
    column: $table.pairStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get pairedAt => $composableBuilder(
    column: $table.pairedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DevicesTableOrderingComposer
    extends Composer<_$AppDatabase, $DevicesTable> {
  $$DevicesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get platform => $composableBuilder(
    column: $table.platform,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get appVersion => $composableBuilder(
    column: $table.appVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get address => $composableBuilder(
    column: $table.address,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pairStatus => $composableBuilder(
    column: $table.pairStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get pairedAt => $composableBuilder(
    column: $table.pairedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DevicesTableAnnotationComposer
    extends Composer<_$AppDatabase, $DevicesTable> {
  $$DevicesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get platform =>
      $composableBuilder(column: $table.platform, builder: (column) => column);

  GeneratedColumn<String> get appVersion => $composableBuilder(
    column: $table.appVersion,
    builder: (column) => column,
  );

  GeneratedColumn<String> get address =>
      $composableBuilder(column: $table.address, builder: (column) => column);

  GeneratedColumn<String> get pairStatus => $composableBuilder(
    column: $table.pairStatus,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get pairedAt =>
      $composableBuilder(column: $table.pairedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => column,
  );
}

class $$DevicesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $DevicesTable,
          DeviceRow,
          $$DevicesTableFilterComposer,
          $$DevicesTableOrderingComposer,
          $$DevicesTableAnnotationComposer,
          $$DevicesTableCreateCompanionBuilder,
          $$DevicesTableUpdateCompanionBuilder,
          (DeviceRow, BaseReferences<_$AppDatabase, $DevicesTable, DeviceRow>),
          DeviceRow,
          PrefetchHooks Function()
        > {
  $$DevicesTableTableManager(_$AppDatabase db, $DevicesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DevicesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DevicesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DevicesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> deviceId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> platform = const Value.absent(),
                Value<String?> appVersion = const Value.absent(),
                Value<String?> address = const Value.absent(),
                Value<String> pairStatus = const Value.absent(),
                Value<DateTime?> pairedAt = const Value.absent(),
                Value<DateTime?> lastSeenAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DevicesCompanion(
                deviceId: deviceId,
                name: name,
                platform: platform,
                appVersion: appVersion,
                address: address,
                pairStatus: pairStatus,
                pairedAt: pairedAt,
                lastSeenAt: lastSeenAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String deviceId,
                required String name,
                required String platform,
                Value<String?> appVersion = const Value.absent(),
                Value<String?> address = const Value.absent(),
                required String pairStatus,
                Value<DateTime?> pairedAt = const Value.absent(),
                Value<DateTime?> lastSeenAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DevicesCompanion.insert(
                deviceId: deviceId,
                name: name,
                platform: platform,
                appVersion: appVersion,
                address: address,
                pairStatus: pairStatus,
                pairedAt: pairedAt,
                lastSeenAt: lastSeenAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DevicesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $DevicesTable,
      DeviceRow,
      $$DevicesTableFilterComposer,
      $$DevicesTableOrderingComposer,
      $$DevicesTableAnnotationComposer,
      $$DevicesTableCreateCompanionBuilder,
      $$DevicesTableUpdateCompanionBuilder,
      (DeviceRow, BaseReferences<_$AppDatabase, $DevicesTable, DeviceRow>),
      DeviceRow,
      PrefetchHooks Function()
    >;
typedef $$SyncEventsTableCreateCompanionBuilder =
    SyncEventsCompanion Function({
      required String eventId,
      required String deviceId,
      required String entityType,
      required String entityId,
      required String operation,
      required DateTime timestamp,
      Value<int> version,
      Value<String> payload,
      Value<DateTime> receivedAt,
      Value<int> rowid,
    });
typedef $$SyncEventsTableUpdateCompanionBuilder =
    SyncEventsCompanion Function({
      Value<String> eventId,
      Value<String> deviceId,
      Value<String> entityType,
      Value<String> entityId,
      Value<String> operation,
      Value<DateTime> timestamp,
      Value<int> version,
      Value<String> payload,
      Value<DateTime> receivedAt,
      Value<int> rowid,
    });

class $$SyncEventsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncEventsTable> {
  $$SyncEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get timestamp => $composableBuilder(
    column: $table.timestamp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncEventsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncEventsTable> {
  $$SyncEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get eventId => $composableBuilder(
    column: $table.eventId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operation => $composableBuilder(
    column: $table.operation,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get timestamp => $composableBuilder(
    column: $table.timestamp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncEventsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncEventsTable> {
  $$SyncEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get eventId =>
      $composableBuilder(column: $table.eventId, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get operation =>
      $composableBuilder(column: $table.operation, builder: (column) => column);

  GeneratedColumn<DateTime> get timestamp =>
      $composableBuilder(column: $table.timestamp, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get receivedAt => $composableBuilder(
    column: $table.receivedAt,
    builder: (column) => column,
  );
}

class $$SyncEventsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncEventsTable,
          SyncEventRow,
          $$SyncEventsTableFilterComposer,
          $$SyncEventsTableOrderingComposer,
          $$SyncEventsTableAnnotationComposer,
          $$SyncEventsTableCreateCompanionBuilder,
          $$SyncEventsTableUpdateCompanionBuilder,
          (
            SyncEventRow,
            BaseReferences<_$AppDatabase, $SyncEventsTable, SyncEventRow>,
          ),
          SyncEventRow,
          PrefetchHooks Function()
        > {
  $$SyncEventsTableTableManager(_$AppDatabase db, $SyncEventsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> eventId = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> operation = const Value.absent(),
                Value<DateTime> timestamp = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> receivedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncEventsCompanion(
                eventId: eventId,
                deviceId: deviceId,
                entityType: entityType,
                entityId: entityId,
                operation: operation,
                timestamp: timestamp,
                version: version,
                payload: payload,
                receivedAt: receivedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String eventId,
                required String deviceId,
                required String entityType,
                required String entityId,
                required String operation,
                required DateTime timestamp,
                Value<int> version = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> receivedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncEventsCompanion.insert(
                eventId: eventId,
                deviceId: deviceId,
                entityType: entityType,
                entityId: entityId,
                operation: operation,
                timestamp: timestamp,
                version: version,
                payload: payload,
                receivedAt: receivedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncEventsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncEventsTable,
      SyncEventRow,
      $$SyncEventsTableFilterComposer,
      $$SyncEventsTableOrderingComposer,
      $$SyncEventsTableAnnotationComposer,
      $$SyncEventsTableCreateCompanionBuilder,
      $$SyncEventsTableUpdateCompanionBuilder,
      (
        SyncEventRow,
        BaseReferences<_$AppDatabase, $SyncEventsTable, SyncEventRow>,
      ),
      SyncEventRow,
      PrefetchHooks Function()
    >;
typedef $$SyncCursorsTableCreateCompanionBuilder =
    SyncCursorsCompanion Function({
      required String deviceId,
      Value<DateTime?> lastPullAt,
      Value<DateTime?> lastPushAt,
      Value<DateTime?> lastSyncAt,
      Value<String?> lastError,
      Value<int> rowid,
    });
typedef $$SyncCursorsTableUpdateCompanionBuilder =
    SyncCursorsCompanion Function({
      Value<String> deviceId,
      Value<DateTime?> lastPullAt,
      Value<DateTime?> lastPushAt,
      Value<DateTime?> lastSyncAt,
      Value<String?> lastError,
      Value<int> rowid,
    });

class $$SyncCursorsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncCursorsTable> {
  $$SyncCursorsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPullAt => $composableBuilder(
    column: $table.lastPullAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPushAt => $composableBuilder(
    column: $table.lastPushAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncCursorsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncCursorsTable> {
  $$SyncCursorsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPullAt => $composableBuilder(
    column: $table.lastPullAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPushAt => $composableBuilder(
    column: $table.lastPushAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastError => $composableBuilder(
    column: $table.lastError,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncCursorsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncCursorsTable> {
  $$SyncCursorsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<DateTime> get lastPullAt => $composableBuilder(
    column: $table.lastPullAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastPushAt => $composableBuilder(
    column: $table.lastPushAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastError =>
      $composableBuilder(column: $table.lastError, builder: (column) => column);
}

class $$SyncCursorsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncCursorsTable,
          SyncCursorRow,
          $$SyncCursorsTableFilterComposer,
          $$SyncCursorsTableOrderingComposer,
          $$SyncCursorsTableAnnotationComposer,
          $$SyncCursorsTableCreateCompanionBuilder,
          $$SyncCursorsTableUpdateCompanionBuilder,
          (
            SyncCursorRow,
            BaseReferences<_$AppDatabase, $SyncCursorsTable, SyncCursorRow>,
          ),
          SyncCursorRow,
          PrefetchHooks Function()
        > {
  $$SyncCursorsTableTableManager(_$AppDatabase db, $SyncCursorsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncCursorsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncCursorsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncCursorsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> deviceId = const Value.absent(),
                Value<DateTime?> lastPullAt = const Value.absent(),
                Value<DateTime?> lastPushAt = const Value.absent(),
                Value<DateTime?> lastSyncAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncCursorsCompanion(
                deviceId: deviceId,
                lastPullAt: lastPullAt,
                lastPushAt: lastPushAt,
                lastSyncAt: lastSyncAt,
                lastError: lastError,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String deviceId,
                Value<DateTime?> lastPullAt = const Value.absent(),
                Value<DateTime?> lastPushAt = const Value.absent(),
                Value<DateTime?> lastSyncAt = const Value.absent(),
                Value<String?> lastError = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncCursorsCompanion.insert(
                deviceId: deviceId,
                lastPullAt: lastPullAt,
                lastPushAt: lastPushAt,
                lastSyncAt: lastSyncAt,
                lastError: lastError,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncCursorsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncCursorsTable,
      SyncCursorRow,
      $$SyncCursorsTableFilterComposer,
      $$SyncCursorsTableOrderingComposer,
      $$SyncCursorsTableAnnotationComposer,
      $$SyncCursorsTableCreateCompanionBuilder,
      $$SyncCursorsTableUpdateCompanionBuilder,
      (
        SyncCursorRow,
        BaseReferences<_$AppDatabase, $SyncCursorsTable, SyncCursorRow>,
      ),
      SyncCursorRow,
      PrefetchHooks Function()
    >;
typedef $$SyncConflictsTableCreateCompanionBuilder =
    SyncConflictsCompanion Function({
      Value<int> id,
      required String entityType,
      required String entityId,
      required String resolution,
      Value<String> detail,
      Value<DateTime> createdAt,
    });
typedef $$SyncConflictsTableUpdateCompanionBuilder =
    SyncConflictsCompanion Function({
      Value<int> id,
      Value<String> entityType,
      Value<String> entityId,
      Value<String> resolution,
      Value<String> detail,
      Value<DateTime> createdAt,
    });

class $$SyncConflictsTableFilterComposer
    extends Composer<_$AppDatabase, $SyncConflictsTable> {
  $$SyncConflictsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get resolution => $composableBuilder(
    column: $table.resolution,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get detail => $composableBuilder(
    column: $table.detail,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncConflictsTableOrderingComposer
    extends Composer<_$AppDatabase, $SyncConflictsTable> {
  $$SyncConflictsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get resolution => $composableBuilder(
    column: $table.resolution,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get detail => $composableBuilder(
    column: $table.detail,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncConflictsTableAnnotationComposer
    extends Composer<_$AppDatabase, $SyncConflictsTable> {
  $$SyncConflictsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get entityType => $composableBuilder(
    column: $table.entityType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get resolution => $composableBuilder(
    column: $table.resolution,
    builder: (column) => column,
  );

  GeneratedColumn<String> get detail =>
      $composableBuilder(column: $table.detail, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$SyncConflictsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $SyncConflictsTable,
          SyncConflictRow,
          $$SyncConflictsTableFilterComposer,
          $$SyncConflictsTableOrderingComposer,
          $$SyncConflictsTableAnnotationComposer,
          $$SyncConflictsTableCreateCompanionBuilder,
          $$SyncConflictsTableUpdateCompanionBuilder,
          (
            SyncConflictRow,
            BaseReferences<_$AppDatabase, $SyncConflictsTable, SyncConflictRow>,
          ),
          SyncConflictRow,
          PrefetchHooks Function()
        > {
  $$SyncConflictsTableTableManager(_$AppDatabase db, $SyncConflictsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncConflictsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncConflictsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncConflictsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> entityType = const Value.absent(),
                Value<String> entityId = const Value.absent(),
                Value<String> resolution = const Value.absent(),
                Value<String> detail = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => SyncConflictsCompanion(
                id: id,
                entityType: entityType,
                entityId: entityId,
                resolution: resolution,
                detail: detail,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String entityType,
                required String entityId,
                required String resolution,
                Value<String> detail = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => SyncConflictsCompanion.insert(
                id: id,
                entityType: entityType,
                entityId: entityId,
                resolution: resolution,
                detail: detail,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncConflictsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $SyncConflictsTable,
      SyncConflictRow,
      $$SyncConflictsTableFilterComposer,
      $$SyncConflictsTableOrderingComposer,
      $$SyncConflictsTableAnnotationComposer,
      $$SyncConflictsTableCreateCompanionBuilder,
      $$SyncConflictsTableUpdateCompanionBuilder,
      (
        SyncConflictRow,
        BaseReferences<_$AppDatabase, $SyncConflictsTable, SyncConflictRow>,
      ),
      SyncConflictRow,
      PrefetchHooks Function()
    >;
typedef $$TransferTasksTableCreateCompanionBuilder =
    TransferTasksCompanion Function({
      required String id,
      required String deviceId,
      Value<String> direction,
      required String comicSyncKey,
      Value<String> comicTitle,
      Value<String> chapterSortKey,
      Value<String> chapterTitle,
      required String remoteRef,
      required String fileName,
      Value<int> fileSize,
      Value<String?> fileHash,
      Value<int> remoteMtime,
      required String targetPath,
      Value<String> state,
      Value<int> transferredBytes,
      Value<int> attempts,
      Value<String?> error,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });
typedef $$TransferTasksTableUpdateCompanionBuilder =
    TransferTasksCompanion Function({
      Value<String> id,
      Value<String> deviceId,
      Value<String> direction,
      Value<String> comicSyncKey,
      Value<String> comicTitle,
      Value<String> chapterSortKey,
      Value<String> chapterTitle,
      Value<String> remoteRef,
      Value<String> fileName,
      Value<int> fileSize,
      Value<String?> fileHash,
      Value<int> remoteMtime,
      Value<String> targetPath,
      Value<String> state,
      Value<int> transferredBytes,
      Value<int> attempts,
      Value<String?> error,
      Value<DateTime> createdAt,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

class $$TransferTasksTableFilterComposer
    extends Composer<_$AppDatabase, $TransferTasksTable> {
  $$TransferTasksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get comicSyncKey => $composableBuilder(
    column: $table.comicSyncKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get comicTitle => $composableBuilder(
    column: $table.comicTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chapterSortKey => $composableBuilder(
    column: $table.chapterSortKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get chapterTitle => $composableBuilder(
    column: $table.chapterTitle,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get remoteRef => $composableBuilder(
    column: $table.remoteRef,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileHash => $composableBuilder(
    column: $table.fileHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get remoteMtime => $composableBuilder(
    column: $table.remoteMtime,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetPath => $composableBuilder(
    column: $table.targetPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get transferredBytes => $composableBuilder(
    column: $table.transferredBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TransferTasksTableOrderingComposer
    extends Composer<_$AppDatabase, $TransferTasksTable> {
  $$TransferTasksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get deviceId => $composableBuilder(
    column: $table.deviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get direction => $composableBuilder(
    column: $table.direction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get comicSyncKey => $composableBuilder(
    column: $table.comicSyncKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get comicTitle => $composableBuilder(
    column: $table.comicTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chapterSortKey => $composableBuilder(
    column: $table.chapterSortKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get chapterTitle => $composableBuilder(
    column: $table.chapterTitle,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get remoteRef => $composableBuilder(
    column: $table.remoteRef,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileHash => $composableBuilder(
    column: $table.fileHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get remoteMtime => $composableBuilder(
    column: $table.remoteMtime,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetPath => $composableBuilder(
    column: $table.targetPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get transferredBytes => $composableBuilder(
    column: $table.transferredBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get error => $composableBuilder(
    column: $table.error,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TransferTasksTableAnnotationComposer
    extends Composer<_$AppDatabase, $TransferTasksTable> {
  $$TransferTasksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get deviceId =>
      $composableBuilder(column: $table.deviceId, builder: (column) => column);

  GeneratedColumn<String> get direction =>
      $composableBuilder(column: $table.direction, builder: (column) => column);

  GeneratedColumn<String> get comicSyncKey => $composableBuilder(
    column: $table.comicSyncKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get comicTitle => $composableBuilder(
    column: $table.comicTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get chapterSortKey => $composableBuilder(
    column: $table.chapterSortKey,
    builder: (column) => column,
  );

  GeneratedColumn<String> get chapterTitle => $composableBuilder(
    column: $table.chapterTitle,
    builder: (column) => column,
  );

  GeneratedColumn<String> get remoteRef =>
      $composableBuilder(column: $table.remoteRef, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumn<String> get fileHash =>
      $composableBuilder(column: $table.fileHash, builder: (column) => column);

  GeneratedColumn<int> get remoteMtime => $composableBuilder(
    column: $table.remoteMtime,
    builder: (column) => column,
  );

  GeneratedColumn<String> get targetPath => $composableBuilder(
    column: $table.targetPath,
    builder: (column) => column,
  );

  GeneratedColumn<String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get transferredBytes => $composableBuilder(
    column: $table.transferredBytes,
    builder: (column) => column,
  );

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get error =>
      $composableBuilder(column: $table.error, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$TransferTasksTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $TransferTasksTable,
          TransferTaskRow,
          $$TransferTasksTableFilterComposer,
          $$TransferTasksTableOrderingComposer,
          $$TransferTasksTableAnnotationComposer,
          $$TransferTasksTableCreateCompanionBuilder,
          $$TransferTasksTableUpdateCompanionBuilder,
          (
            TransferTaskRow,
            BaseReferences<_$AppDatabase, $TransferTasksTable, TransferTaskRow>,
          ),
          TransferTaskRow,
          PrefetchHooks Function()
        > {
  $$TransferTasksTableTableManager(_$AppDatabase db, $TransferTasksTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TransferTasksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TransferTasksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TransferTasksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> deviceId = const Value.absent(),
                Value<String> direction = const Value.absent(),
                Value<String> comicSyncKey = const Value.absent(),
                Value<String> comicTitle = const Value.absent(),
                Value<String> chapterSortKey = const Value.absent(),
                Value<String> chapterTitle = const Value.absent(),
                Value<String> remoteRef = const Value.absent(),
                Value<String> fileName = const Value.absent(),
                Value<int> fileSize = const Value.absent(),
                Value<String?> fileHash = const Value.absent(),
                Value<int> remoteMtime = const Value.absent(),
                Value<String> targetPath = const Value.absent(),
                Value<String> state = const Value.absent(),
                Value<int> transferredBytes = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> error = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TransferTasksCompanion(
                id: id,
                deviceId: deviceId,
                direction: direction,
                comicSyncKey: comicSyncKey,
                comicTitle: comicTitle,
                chapterSortKey: chapterSortKey,
                chapterTitle: chapterTitle,
                remoteRef: remoteRef,
                fileName: fileName,
                fileSize: fileSize,
                fileHash: fileHash,
                remoteMtime: remoteMtime,
                targetPath: targetPath,
                state: state,
                transferredBytes: transferredBytes,
                attempts: attempts,
                error: error,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String deviceId,
                Value<String> direction = const Value.absent(),
                required String comicSyncKey,
                Value<String> comicTitle = const Value.absent(),
                Value<String> chapterSortKey = const Value.absent(),
                Value<String> chapterTitle = const Value.absent(),
                required String remoteRef,
                required String fileName,
                Value<int> fileSize = const Value.absent(),
                Value<String?> fileHash = const Value.absent(),
                Value<int> remoteMtime = const Value.absent(),
                required String targetPath,
                Value<String> state = const Value.absent(),
                Value<int> transferredBytes = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> error = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TransferTasksCompanion.insert(
                id: id,
                deviceId: deviceId,
                direction: direction,
                comicSyncKey: comicSyncKey,
                comicTitle: comicTitle,
                chapterSortKey: chapterSortKey,
                chapterTitle: chapterTitle,
                remoteRef: remoteRef,
                fileName: fileName,
                fileSize: fileSize,
                fileHash: fileHash,
                remoteMtime: remoteMtime,
                targetPath: targetPath,
                state: state,
                transferredBytes: transferredBytes,
                attempts: attempts,
                error: error,
                createdAt: createdAt,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TransferTasksTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $TransferTasksTable,
      TransferTaskRow,
      $$TransferTasksTableFilterComposer,
      $$TransferTasksTableOrderingComposer,
      $$TransferTasksTableAnnotationComposer,
      $$TransferTasksTableCreateCompanionBuilder,
      $$TransferTasksTableUpdateCompanionBuilder,
      (
        TransferTaskRow,
        BaseReferences<_$AppDatabase, $TransferTasksTable, TransferTaskRow>,
      ),
      TransferTaskRow,
      PrefetchHooks Function()
    >;
typedef $$CharacterGroupsTableCreateCompanionBuilder =
    CharacterGroupsCompanion Function({
      Value<int> id,
      required int comicId,
      Value<int> localNumber,
      Value<String> name,
      Value<DateTime> createdAt,
    });
typedef $$CharacterGroupsTableUpdateCompanionBuilder =
    CharacterGroupsCompanion Function({
      Value<int> id,
      Value<int> comicId,
      Value<int> localNumber,
      Value<String> name,
      Value<DateTime> createdAt,
    });

final class $$CharacterGroupsTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $CharacterGroupsTable,
          CharacterGroupRow
        > {
  $$CharacterGroupsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('character_groups__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<
    $CharacterAppearancesTable,
    List<CharacterAppearanceRow>
  >
  _characterAppearancesRefsTable(_$AppDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.characterAppearances,
        aliasName: 'character_groups__id__character_appearances__group_id',
      );

  $$CharacterAppearancesTableProcessedTableManager
  get characterAppearancesRefs {
    final manager = $$CharacterAppearancesTableTableManager(
      $_db,
      $_db.characterAppearances,
    ).filter((f) => f.groupId.id.sqlEquals($_itemColumn<int>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _characterAppearancesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$CharacterGroupsTableFilterComposer
    extends Composer<_$AppDatabase, $CharacterGroupsTable> {
  $$CharacterGroupsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get localNumber => $composableBuilder(
    column: $table.localNumber,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> characterAppearancesRefs(
    Expression<bool> Function($$CharacterAppearancesTableFilterComposer f) f,
  ) {
    final $$CharacterAppearancesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.characterAppearances,
      getReferencedColumn: (t) => t.groupId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterAppearancesTableFilterComposer(
            $db: $db,
            $table: $db.characterAppearances,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$CharacterGroupsTableOrderingComposer
    extends Composer<_$AppDatabase, $CharacterGroupsTable> {
  $$CharacterGroupsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get localNumber => $composableBuilder(
    column: $table.localNumber,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterGroupsTableAnnotationComposer
    extends Composer<_$AppDatabase, $CharacterGroupsTable> {
  $$CharacterGroupsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get localNumber => $composableBuilder(
    column: $table.localNumber,
    builder: (column) => column,
  );

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> characterAppearancesRefs<T extends Object>(
    Expression<T> Function($$CharacterAppearancesTableAnnotationComposer a) f,
  ) {
    final $$CharacterAppearancesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.characterAppearances,
          getReferencedColumn: (t) => t.groupId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$CharacterAppearancesTableAnnotationComposer(
                $db: $db,
                $table: $db.characterAppearances,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$CharacterGroupsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CharacterGroupsTable,
          CharacterGroupRow,
          $$CharacterGroupsTableFilterComposer,
          $$CharacterGroupsTableOrderingComposer,
          $$CharacterGroupsTableAnnotationComposer,
          $$CharacterGroupsTableCreateCompanionBuilder,
          $$CharacterGroupsTableUpdateCompanionBuilder,
          (CharacterGroupRow, $$CharacterGroupsTableReferences),
          CharacterGroupRow,
          PrefetchHooks Function({bool comicId, bool characterAppearancesRefs})
        > {
  $$CharacterGroupsTableTableManager(
    _$AppDatabase db,
    $CharacterGroupsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CharacterGroupsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CharacterGroupsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CharacterGroupsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> comicId = const Value.absent(),
                Value<int> localNumber = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => CharacterGroupsCompanion(
                id: id,
                comicId: comicId,
                localNumber: localNumber,
                name: name,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int comicId,
                Value<int> localNumber = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => CharacterGroupsCompanion.insert(
                id: id,
                comicId: comicId,
                localNumber: localNumber,
                name: name,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$CharacterGroupsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({comicId = false, characterAppearancesRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (characterAppearancesRefs) db.characterAppearances,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (comicId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.comicId,
                                    referencedTable:
                                        $$CharacterGroupsTableReferences
                                            ._comicIdTable(db),
                                    referencedColumn:
                                        $$CharacterGroupsTableReferences
                                            ._comicIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (characterAppearancesRefs)
                        await $_getPrefetchedData<
                          CharacterGroupRow,
                          $CharacterGroupsTable,
                          CharacterAppearanceRow
                        >(
                          currentTable: table,
                          referencedTable: $$CharacterGroupsTableReferences
                              ._characterAppearancesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CharacterGroupsTableReferences(
                                db,
                                table,
                                p0,
                              ).characterAppearancesRefs,
                          referencedItemsForCurrentItem:
                              (item, referencedItems) => referencedItems.where(
                                (e) => e.groupId == item.id,
                              ),
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$CharacterGroupsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CharacterGroupsTable,
      CharacterGroupRow,
      $$CharacterGroupsTableFilterComposer,
      $$CharacterGroupsTableOrderingComposer,
      $$CharacterGroupsTableAnnotationComposer,
      $$CharacterGroupsTableCreateCompanionBuilder,
      $$CharacterGroupsTableUpdateCompanionBuilder,
      (CharacterGroupRow, $$CharacterGroupsTableReferences),
      CharacterGroupRow,
      PrefetchHooks Function({bool comicId, bool characterAppearancesRefs})
    >;
typedef $$CharacterAppearancesTableCreateCompanionBuilder =
    CharacterAppearancesCompanion Function({
      Value<int> id,
      required int comicId,
      required int chapterId,
      Value<int?> groupId,
      required int page,
      required String sourceKey,
      required String sourceRevision,
      required String modelVersion,
      required double left,
      required double top,
      required double width,
      required double height,
      required double confidence,
      required Uint8List embedding,
      Value<Uint8List?> thumbnail,
      Value<bool> manuallyAssigned,
    });
typedef $$CharacterAppearancesTableUpdateCompanionBuilder =
    CharacterAppearancesCompanion Function({
      Value<int> id,
      Value<int> comicId,
      Value<int> chapterId,
      Value<int?> groupId,
      Value<int> page,
      Value<String> sourceKey,
      Value<String> sourceRevision,
      Value<String> modelVersion,
      Value<double> left,
      Value<double> top,
      Value<double> width,
      Value<double> height,
      Value<double> confidence,
      Value<Uint8List> embedding,
      Value<Uint8List?> thumbnail,
      Value<bool> manuallyAssigned,
    });

final class $$CharacterAppearancesTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $CharacterAppearancesTable,
          CharacterAppearanceRow
        > {
  $$CharacterAppearancesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('character_appearances__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ChaptersTable _chapterIdTable(_$AppDatabase db) => db.chapters
      .createAlias('character_appearances__chapter_id__chapters__id');

  $$ChaptersTableProcessedTableManager get chapterId {
    final $_column = $_itemColumn<int>('chapter_id')!;

    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_chapterIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $CharacterGroupsTable _groupIdTable(_$AppDatabase db) => db
      .characterGroups
      .createAlias('character_appearances__group_id__character_groups__id');

  $$CharacterGroupsTableProcessedTableManager? get groupId {
    final $_column = $_itemColumn<int>('group_id');
    if ($_column == null) return null;
    final manager = $$CharacterGroupsTableTableManager(
      $_db,
      $_db.characterGroups,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_groupIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$CharacterAppearancesTableFilterComposer
    extends Composer<_$AppDatabase, $CharacterAppearancesTable> {
  $$CharacterAppearancesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceRevision => $composableBuilder(
    column: $table.sourceRevision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get left => $composableBuilder(
    column: $table.left,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get top => $composableBuilder(
    column: $table.top,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get embedding => $composableBuilder(
    column: $table.embedding,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get thumbnail => $composableBuilder(
    column: $table.thumbnail,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get manuallyAssigned => $composableBuilder(
    column: $table.manuallyAssigned,
    builder: (column) => ColumnFilters(column),
  );

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableFilterComposer get chapterId {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CharacterGroupsTableFilterComposer get groupId {
    final $$CharacterGroupsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.groupId,
      referencedTable: $db.characterGroups,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterGroupsTableFilterComposer(
            $db: $db,
            $table: $db.characterGroups,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterAppearancesTableOrderingComposer
    extends Composer<_$AppDatabase, $CharacterAppearancesTable> {
  $$CharacterAppearancesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceRevision => $composableBuilder(
    column: $table.sourceRevision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get left => $composableBuilder(
    column: $table.left,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get top => $composableBuilder(
    column: $table.top,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get height => $composableBuilder(
    column: $table.height,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get embedding => $composableBuilder(
    column: $table.embedding,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get thumbnail => $composableBuilder(
    column: $table.thumbnail,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get manuallyAssigned => $composableBuilder(
    column: $table.manuallyAssigned,
    builder: (column) => ColumnOrderings(column),
  );

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableOrderingComposer get chapterId {
    final $$ChaptersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableOrderingComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CharacterGroupsTableOrderingComposer get groupId {
    final $$CharacterGroupsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.groupId,
      referencedTable: $db.characterGroups,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterGroupsTableOrderingComposer(
            $db: $db,
            $table: $db.characterGroups,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterAppearancesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CharacterAppearancesTable> {
  $$CharacterAppearancesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<String> get sourceRevision => $composableBuilder(
    column: $table.sourceRevision,
    builder: (column) => column,
  );

  GeneratedColumn<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => column,
  );

  GeneratedColumn<double> get left =>
      $composableBuilder(column: $table.left, builder: (column) => column);

  GeneratedColumn<double> get top =>
      $composableBuilder(column: $table.top, builder: (column) => column);

  GeneratedColumn<double> get width =>
      $composableBuilder(column: $table.width, builder: (column) => column);

  GeneratedColumn<double> get height =>
      $composableBuilder(column: $table.height, builder: (column) => column);

  GeneratedColumn<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get embedding =>
      $composableBuilder(column: $table.embedding, builder: (column) => column);

  GeneratedColumn<Uint8List> get thumbnail =>
      $composableBuilder(column: $table.thumbnail, builder: (column) => column);

  GeneratedColumn<bool> get manuallyAssigned => $composableBuilder(
    column: $table.manuallyAssigned,
    builder: (column) => column,
  );

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableAnnotationComposer get chapterId {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CharacterGroupsTableAnnotationComposer get groupId {
    final $$CharacterGroupsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.groupId,
      referencedTable: $db.characterGroups,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CharacterGroupsTableAnnotationComposer(
            $db: $db,
            $table: $db.characterGroups,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterAppearancesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CharacterAppearancesTable,
          CharacterAppearanceRow,
          $$CharacterAppearancesTableFilterComposer,
          $$CharacterAppearancesTableOrderingComposer,
          $$CharacterAppearancesTableAnnotationComposer,
          $$CharacterAppearancesTableCreateCompanionBuilder,
          $$CharacterAppearancesTableUpdateCompanionBuilder,
          (CharacterAppearanceRow, $$CharacterAppearancesTableReferences),
          CharacterAppearanceRow,
          PrefetchHooks Function({bool comicId, bool chapterId, bool groupId})
        > {
  $$CharacterAppearancesTableTableManager(
    _$AppDatabase db,
    $CharacterAppearancesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CharacterAppearancesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CharacterAppearancesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$CharacterAppearancesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<int> comicId = const Value.absent(),
                Value<int> chapterId = const Value.absent(),
                Value<int?> groupId = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<String> sourceKey = const Value.absent(),
                Value<String> sourceRevision = const Value.absent(),
                Value<String> modelVersion = const Value.absent(),
                Value<double> left = const Value.absent(),
                Value<double> top = const Value.absent(),
                Value<double> width = const Value.absent(),
                Value<double> height = const Value.absent(),
                Value<double> confidence = const Value.absent(),
                Value<Uint8List> embedding = const Value.absent(),
                Value<Uint8List?> thumbnail = const Value.absent(),
                Value<bool> manuallyAssigned = const Value.absent(),
              }) => CharacterAppearancesCompanion(
                id: id,
                comicId: comicId,
                chapterId: chapterId,
                groupId: groupId,
                page: page,
                sourceKey: sourceKey,
                sourceRevision: sourceRevision,
                modelVersion: modelVersion,
                left: left,
                top: top,
                width: width,
                height: height,
                confidence: confidence,
                embedding: embedding,
                thumbnail: thumbnail,
                manuallyAssigned: manuallyAssigned,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required int comicId,
                required int chapterId,
                Value<int?> groupId = const Value.absent(),
                required int page,
                required String sourceKey,
                required String sourceRevision,
                required String modelVersion,
                required double left,
                required double top,
                required double width,
                required double height,
                required double confidence,
                required Uint8List embedding,
                Value<Uint8List?> thumbnail = const Value.absent(),
                Value<bool> manuallyAssigned = const Value.absent(),
              }) => CharacterAppearancesCompanion.insert(
                id: id,
                comicId: comicId,
                chapterId: chapterId,
                groupId: groupId,
                page: page,
                sourceKey: sourceKey,
                sourceRevision: sourceRevision,
                modelVersion: modelVersion,
                left: left,
                top: top,
                width: width,
                height: height,
                confidence: confidence,
                embedding: embedding,
                thumbnail: thumbnail,
                manuallyAssigned: manuallyAssigned,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$CharacterAppearancesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({comicId = false, chapterId = false, groupId = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (comicId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.comicId,
                                    referencedTable:
                                        $$CharacterAppearancesTableReferences
                                            ._comicIdTable(db),
                                    referencedColumn:
                                        $$CharacterAppearancesTableReferences
                                            ._comicIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }
                        if (chapterId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.chapterId,
                                    referencedTable:
                                        $$CharacterAppearancesTableReferences
                                            ._chapterIdTable(db),
                                    referencedColumn:
                                        $$CharacterAppearancesTableReferences
                                            ._chapterIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }
                        if (groupId) {
                          state =
                              state.withJoin(
                                    currentTable: table,
                                    currentColumn: table.groupId,
                                    referencedTable:
                                        $$CharacterAppearancesTableReferences
                                            ._groupIdTable(db),
                                    referencedColumn:
                                        $$CharacterAppearancesTableReferences
                                            ._groupIdTable(db)
                                            .id,
                                  )
                                  as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [];
                  },
                );
              },
        ),
      );
}

typedef $$CharacterAppearancesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CharacterAppearancesTable,
      CharacterAppearanceRow,
      $$CharacterAppearancesTableFilterComposer,
      $$CharacterAppearancesTableOrderingComposer,
      $$CharacterAppearancesTableAnnotationComposer,
      $$CharacterAppearancesTableCreateCompanionBuilder,
      $$CharacterAppearancesTableUpdateCompanionBuilder,
      (CharacterAppearanceRow, $$CharacterAppearancesTableReferences),
      CharacterAppearanceRow,
      PrefetchHooks Function({bool comicId, bool chapterId, bool groupId})
    >;
typedef $$CharacterAnalyzedPagesTableCreateCompanionBuilder =
    CharacterAnalyzedPagesCompanion Function({
      required int comicId,
      required int chapterId,
      required String sourceKey,
      required int page,
      required String sourceRevision,
      required String modelVersion,
      Value<DateTime> analyzedAt,
      Value<int> rowid,
    });
typedef $$CharacterAnalyzedPagesTableUpdateCompanionBuilder =
    CharacterAnalyzedPagesCompanion Function({
      Value<int> comicId,
      Value<int> chapterId,
      Value<String> sourceKey,
      Value<int> page,
      Value<String> sourceRevision,
      Value<String> modelVersion,
      Value<DateTime> analyzedAt,
      Value<int> rowid,
    });

final class $$CharacterAnalyzedPagesTableReferences
    extends
        BaseReferences<
          _$AppDatabase,
          $CharacterAnalyzedPagesTable,
          CharacterAnalyzedPageRow
        > {
  $$CharacterAnalyzedPagesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ComicsTable _comicIdTable(_$AppDatabase db) =>
      db.comics.createAlias('character_analyzed_pages__comic_id__comics__id');

  $$ComicsTableProcessedTableManager get comicId {
    final $_column = $_itemColumn<int>('comic_id')!;

    final manager = $$ComicsTableTableManager(
      $_db,
      $_db.comics,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_comicIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $ChaptersTable _chapterIdTable(_$AppDatabase db) => db.chapters
      .createAlias('character_analyzed_pages__chapter_id__chapters__id');

  $$ChaptersTableProcessedTableManager get chapterId {
    final $_column = $_itemColumn<int>('chapter_id')!;

    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_chapterIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$CharacterAnalyzedPagesTableFilterComposer
    extends Composer<_$AppDatabase, $CharacterAnalyzedPagesTable> {
  $$CharacterAnalyzedPagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceRevision => $composableBuilder(
    column: $table.sourceRevision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get analyzedAt => $composableBuilder(
    column: $table.analyzedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ComicsTableFilterComposer get comicId {
    final $$ComicsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableFilterComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableFilterComposer get chapterId {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterAnalyzedPagesTableOrderingComposer
    extends Composer<_$AppDatabase, $CharacterAnalyzedPagesTable> {
  $$CharacterAnalyzedPagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get sourceKey => $composableBuilder(
    column: $table.sourceKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get page => $composableBuilder(
    column: $table.page,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceRevision => $composableBuilder(
    column: $table.sourceRevision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get analyzedAt => $composableBuilder(
    column: $table.analyzedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ComicsTableOrderingComposer get comicId {
    final $$ComicsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableOrderingComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableOrderingComposer get chapterId {
    final $$ChaptersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableOrderingComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterAnalyzedPagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $CharacterAnalyzedPagesTable> {
  $$CharacterAnalyzedPagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get sourceKey =>
      $composableBuilder(column: $table.sourceKey, builder: (column) => column);

  GeneratedColumn<int> get page =>
      $composableBuilder(column: $table.page, builder: (column) => column);

  GeneratedColumn<String> get sourceRevision => $composableBuilder(
    column: $table.sourceRevision,
    builder: (column) => column,
  );

  GeneratedColumn<String> get modelVersion => $composableBuilder(
    column: $table.modelVersion,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get analyzedAt => $composableBuilder(
    column: $table.analyzedAt,
    builder: (column) => column,
  );

  $$ComicsTableAnnotationComposer get comicId {
    final $$ComicsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.comicId,
      referencedTable: $db.comics,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ComicsTableAnnotationComposer(
            $db: $db,
            $table: $db.comics,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$ChaptersTableAnnotationComposer get chapterId {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.chapterId,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CharacterAnalyzedPagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CharacterAnalyzedPagesTable,
          CharacterAnalyzedPageRow,
          $$CharacterAnalyzedPagesTableFilterComposer,
          $$CharacterAnalyzedPagesTableOrderingComposer,
          $$CharacterAnalyzedPagesTableAnnotationComposer,
          $$CharacterAnalyzedPagesTableCreateCompanionBuilder,
          $$CharacterAnalyzedPagesTableUpdateCompanionBuilder,
          (CharacterAnalyzedPageRow, $$CharacterAnalyzedPagesTableReferences),
          CharacterAnalyzedPageRow,
          PrefetchHooks Function({bool comicId, bool chapterId})
        > {
  $$CharacterAnalyzedPagesTableTableManager(
    _$AppDatabase db,
    $CharacterAnalyzedPagesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CharacterAnalyzedPagesTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$CharacterAnalyzedPagesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$CharacterAnalyzedPagesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> comicId = const Value.absent(),
                Value<int> chapterId = const Value.absent(),
                Value<String> sourceKey = const Value.absent(),
                Value<int> page = const Value.absent(),
                Value<String> sourceRevision = const Value.absent(),
                Value<String> modelVersion = const Value.absent(),
                Value<DateTime> analyzedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CharacterAnalyzedPagesCompanion(
                comicId: comicId,
                chapterId: chapterId,
                sourceKey: sourceKey,
                page: page,
                sourceRevision: sourceRevision,
                modelVersion: modelVersion,
                analyzedAt: analyzedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int comicId,
                required int chapterId,
                required String sourceKey,
                required int page,
                required String sourceRevision,
                required String modelVersion,
                Value<DateTime> analyzedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CharacterAnalyzedPagesCompanion.insert(
                comicId: comicId,
                chapterId: chapterId,
                sourceKey: sourceKey,
                page: page,
                sourceRevision: sourceRevision,
                modelVersion: modelVersion,
                analyzedAt: analyzedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable(table),
                  $$CharacterAnalyzedPagesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({comicId = false, chapterId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (comicId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.comicId,
                                referencedTable:
                                    $$CharacterAnalyzedPagesTableReferences
                                        ._comicIdTable(db),
                                referencedColumn:
                                    $$CharacterAnalyzedPagesTableReferences
                                        ._comicIdTable(db)
                                        .id,
                              )
                              as T;
                    }
                    if (chapterId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.chapterId,
                                referencedTable:
                                    $$CharacterAnalyzedPagesTableReferences
                                        ._chapterIdTable(db),
                                referencedColumn:
                                    $$CharacterAnalyzedPagesTableReferences
                                        ._chapterIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$CharacterAnalyzedPagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CharacterAnalyzedPagesTable,
      CharacterAnalyzedPageRow,
      $$CharacterAnalyzedPagesTableFilterComposer,
      $$CharacterAnalyzedPagesTableOrderingComposer,
      $$CharacterAnalyzedPagesTableAnnotationComposer,
      $$CharacterAnalyzedPagesTableCreateCompanionBuilder,
      $$CharacterAnalyzedPagesTableUpdateCompanionBuilder,
      (CharacterAnalyzedPageRow, $$CharacterAnalyzedPagesTableReferences),
      CharacterAnalyzedPageRow,
      PrefetchHooks Function({bool comicId, bool chapterId})
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$LibraryRootsTableTableManager get libraryRoots =>
      $$LibraryRootsTableTableManager(_db, _db.libraryRoots);
  $$ComicsTableTableManager get comics =>
      $$ComicsTableTableManager(_db, _db.comics);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db, _db.chapters);
  $$ReadingProgressesTableTableManager get readingProgresses =>
      $$ReadingProgressesTableTableManager(_db, _db.readingProgresses);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db, _db.appSettings);
  $$FileReferencesTableTableManager get fileReferences =>
      $$FileReferencesTableTableManager(_db, _db.fileReferences);
  $$TagsTableTableManager get tags => $$TagsTableTableManager(_db, _db.tags);
  $$ComicTagsTableTableManager get comicTags =>
      $$ComicTagsTableTableManager(_db, _db.comicTags);
  $$CollectionsTableTableManager get collections =>
      $$CollectionsTableTableManager(_db, _db.collections);
  $$CollectionComicsTableTableManager get collectionComics =>
      $$CollectionComicsTableTableManager(_db, _db.collectionComics);
  $$ComicFavoritePagesTableTableManager get comicFavoritePages =>
      $$ComicFavoritePagesTableTableManager(_db, _db.comicFavoritePages);
  $$DevicesTableTableManager get devices =>
      $$DevicesTableTableManager(_db, _db.devices);
  $$SyncEventsTableTableManager get syncEvents =>
      $$SyncEventsTableTableManager(_db, _db.syncEvents);
  $$SyncCursorsTableTableManager get syncCursors =>
      $$SyncCursorsTableTableManager(_db, _db.syncCursors);
  $$SyncConflictsTableTableManager get syncConflicts =>
      $$SyncConflictsTableTableManager(_db, _db.syncConflicts);
  $$TransferTasksTableTableManager get transferTasks =>
      $$TransferTasksTableTableManager(_db, _db.transferTasks);
  $$CharacterGroupsTableTableManager get characterGroups =>
      $$CharacterGroupsTableTableManager(_db, _db.characterGroups);
  $$CharacterAppearancesTableTableManager get characterAppearances =>
      $$CharacterAppearancesTableTableManager(_db, _db.characterAppearances);
  $$CharacterAnalyzedPagesTableTableManager get characterAnalyzedPages =>
      $$CharacterAnalyzedPagesTableTableManager(
        _db,
        _db.characterAnalyzedPages,
      );
}

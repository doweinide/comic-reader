import 'dart:convert';

import '../domain/entities/manifest.dart';
import '../domain/entities/sync_event.dart';

/// 同步协议 JSON 序列化（Phase 9 / 10）
///
/// HTTP 报文与 [SyncEvent] / Manifest 实体的双向转换。
class SyncProtocol {
  const SyncProtocol._();

  /// Current metadata contract: sequence pages and negotiated content scope.
  static const version = '1';
  static const versionHeader = 'x-sync-protocol';
  static const archiveProofHeader = 'x-sync-archive-proof';
  static const versionMismatch = '同步版本不一致，请将两台设备更新到相同版本后重试';

  // ---------------- SyncEvent ----------------

  /// Snapshots are local/backup content. A receiving device derives bookmark
  /// thumbnails from its own chapter and page instead of transferring images.
  /// Copy before removing the field so old event logs retain their local data.
  static Map<String, dynamic> metadataPayload(
    String entityType,
    Map<String, dynamic> payload,
  ) => SyncEvent.bookmarkTypes.contains(entityType)
      ? (Map<String, dynamic>.of(payload)..remove('snapshotBase64'))
      : payload;

  static Map<String, dynamic> eventToJson(SyncEvent event) => {
    'eventId': event.eventId,
    'deviceId': event.deviceId,
    'entityType': event.entityType,
    'entityId': event.entityId,
    'operation': event.operation.name,
    'timestamp': event.timestamp.millisecondsSinceEpoch,
    'version': event.version,
    'payload': metadataPayload(event.entityType, event.payload),
  };

  static SyncEvent eventFromJson(Map<String, dynamic> json) => SyncEvent(
    eventId: json['eventId'] as String,
    deviceId: json['deviceId'] as String,
    entityType: json['entityType'] as String,
    entityId: json['entityId'] as String,
    operation: _operationOf(json['operation'] as String? ?? 'update'),
    timestamp: DateTime.fromMillisecondsSinceEpoch(
      (json['timestamp'] as num?)?.toInt() ?? 0,
    ),
    version: (json['version'] as num?)?.toInt() ?? 0,
    payload: metadataPayload(
      json['entityType'] as String,
      _mapOf(json['payload']),
    ),
  );

  static SyncOperation _operationOf(String name) {
    for (final op in SyncOperation.values) {
      if (op.name == name) return op;
    }
    return SyncOperation.update;
  }

  static List<Map<String, dynamic>> eventsToJson(Iterable<SyncEvent> events) =>
      events.map(eventToJson).toList();

  static List<SyncEvent> eventsFromJson(dynamic json) => [
    if (json is List)
      for (final item in json)
        if (item is Map<String, dynamic>) eventFromJson(item),
  ];

  // ---------------- Library / Manifest ----------------

  static Map<String, dynamic> remoteComicToJson(RemoteComicEntry entry) => {
    'syncKey': entry.syncKey,
    'title': entry.title,
    'chapterCount': entry.chapterCount,
    'totalBytes': entry.totalBytes,
    'private': entry.private,
    if (entry.ambiguous) 'ambiguous': true,
    if (entry.archiveDigest != null) 'archiveDigest': entry.archiveDigest,
  };

  static RemoteComicEntry remoteComicFromJson(Map<String, dynamic> json) =>
      RemoteComicEntry(
        syncKey: json['syncKey'] as String,
        title: json['title'] as String? ?? '',
        chapterCount: (json['chapterCount'] as num?)?.toInt() ?? 0,
        totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
        private: json['private'] as bool? ?? false,
        ambiguous: json['ambiguous'] == true,
        archiveDigest: json['archiveDigest'] as String?,
      );

  static Map<String, dynamic> manifestToJson(ComicManifest manifest) => {
    'syncKey': manifest.syncKey,
    'title': manifest.title,
    'chapters': [
      for (final chapter in manifest.chapters)
        {
          'sortKey': chapter.sortKey,
          'title': chapter.title,
          'isDirectory': chapter.isDirectory,
          'files': [
            for (final file in chapter.files)
              {
                'name': file.name,
                'size': file.size,
                'mtimeMs': file.modifiedAtMs,
                'hash': file.hash,
                if (file.supportsArchiveSample) 'archiveSample': 1,
                'indexedArchiveDigest': ?file.indexedArchiveDigest,
                'ref': file.ref,
              },
          ],
        },
    ],
  };

  static ComicManifest manifestFromJson(Map<String, dynamic> json) =>
      ComicManifest(
        syncKey: json['syncKey'] as String,
        title: json['title'] as String? ?? '',
        chapters: [
          if (json['chapters'] is List)
            for (final raw in json['chapters'] as List)
              if (raw is Map<String, dynamic>)
                ChapterManifestEntry(
                  sortKey: raw['sortKey'] as String? ?? '',
                  title: raw['title'] as String? ?? '',
                  isDirectory: raw['isDirectory'] as bool? ?? true,
                  files: [
                    if (raw['files'] is List)
                      for (final f in raw['files'] as List)
                        if (f is Map<String, dynamic>)
                          FileManifestEntry(
                            name: f['name'] as String? ?? '',
                            size: (f['size'] as num?)?.toInt() ?? 0,
                            modifiedAtMs: (f['mtimeMs'] as num?)?.toInt() ?? 0,
                            hash: f['hash'] as String?,
                            supportsArchiveSample: f['archiveSample'] == 1,
                            indexedArchiveDigest:
                                f['indexedArchiveDigest'] as String?,
                            ref: f['ref'] as String?,
                          ),
                  ],
                ),
        ],
      );

  // ---------------- 工具 ----------------

  static Map<String, dynamic> _mapOf(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.cast<String, dynamic>();
    return const {};
  }

  static Map<String, dynamic> decodeJson(String body) {
    if (body.isEmpty) return const {};
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  static String encodeJson(Map<String, dynamic> body) => jsonEncode(body);
}

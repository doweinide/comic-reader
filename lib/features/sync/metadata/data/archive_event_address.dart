import '../../data/local/sync_archive_identities.dart';
import '../../domain/entities/sync_event.dart';
import '../../domain/sync_keys.dart';

const archiveDigestField = 'archiveSha256';
const archiveEventTypes = {
  ...SyncEvent.pageAnnotationTypes,
  'collection_comic',
  'reading_progress',
};

String? archiveComicKeyOf(SyncEvent event) {
  final key = event.entityType == 'reading_progress'
      ? event.entityId
      : event.payload['comicSyncKey'];
  return key is String ? key : null;
}

/// Resolve the key from the indexed event identity without reading its payload.
String? archiveComicKeyFromEntity(String type, String id) {
  if (type == 'reading_progress') return id;
  if (type == 'collection_comic') return id.split('\x1f').lastOrNull;
  if (SyncEvent.pageAnnotationTypes.contains(type)) {
    try {
      return Uri.splitQueryString(id)['comic'];
    } on FormatException {
      return null;
    }
  }
  return null;
}

bool archiveProofMatchesEntity(
  String type,
  String id,
  String? proof,
  SyncArchiveIdentities archives,
) =>
    proof == null ||
    archives.byComicKey[archiveComicKeyFromEntity(type, id)]?.digest == proof;

/// Confirm an already-addressed mutation still belongs to its local edition.
/// Legacy events with no proof retain their original compatibility rules.
bool archiveEventMatches(SyncEvent event, SyncArchiveIdentities archives) {
  if (!event.payload.containsKey(archiveDigestField)) return true;
  final identity = archives.byComicKey[archiveComicKeyOf(event)];
  if (identity == null ||
      identity.digest != event.payload[archiveDigestField]) {
    return false;
  }
  return event.entityType == 'collection_comic' ||
      (event.entityType == 'reading_progress' &&
          event.operation == SyncOperation.delete) ||
      identity.chapterKey == event.payload['chapterSortKey'];
}

/// Never replace an existing proof with the digest of a different edition
/// now occupying the same filename.
SyncEvent? verifiedArchiveEvent(
  SyncEvent event,
  SyncArchiveIdentities archives,
) {
  if (event.payload.containsKey(archiveDigestField)) {
    return archiveEventMatches(event, archives) ? event : null;
  }
  final source = archives.byComicKey[archiveComicKeyOf(event)];
  return withArchiveDigest(
    event,
    event.entityType == 'collection_comic' ||
            (event.entityType == 'reading_progress' &&
                event.operation == SyncOperation.delete) ||
            source?.chapterKey == event.payload['chapterSortKey']
        ? source?.digest
        : null,
  );
}

/// Preserve the mutation and its ordering when a peer uses a different
/// filename and chapter sort key for the same verified single-archive book.
SyncEvent readdressArchiveEvent(
  SyncEvent event, {
  required String comicKey,
  required String chapterKey,
}) => SyncEvent(
  eventId: event.eventId,
  deviceId: event.deviceId,
  entityType: event.entityType,
  entityId: switch (event.entityType) {
    'reading_progress' => comicKey,
    'collection_comic' => SyncKeys.collectionComicId(
      event.payload['collectionName'] as String,
      comicKey,
    ),
    _ => SyncKeys.pageAnnotationId(
      comicKey,
      chapterKey,
      event.payload['page'] as int,
      entryId: event.payload['entryId'] as String?,
    ),
  },
  operation: event.operation,
  timestamp: event.timestamp,
  version: event.version,
  payload: {
    ...event.payload,
    if (event.entityType != 'reading_progress') 'comicSyncKey': comicKey,
    if (event.entityType != 'collection_comic') 'chapterSortKey': chapterKey,
  },
);

SyncEvent withArchiveDigest(SyncEvent event, String? digest) {
  if (event.payload[archiveDigestField] == digest) return event;
  final payload = Map<String, dynamic>.of(event.payload)
    ..remove(archiveDigestField);
  if (digest != null) payload[archiveDigestField] = digest;
  return SyncEvent(
    eventId: event.eventId,
    deviceId: event.deviceId,
    entityType: event.entityType,
    entityId: event.entityId,
    operation: event.operation,
    timestamp: event.timestamp,
    version: event.version,
    payload: payload,
  );
}

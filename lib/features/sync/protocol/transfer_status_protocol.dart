import '../domain/entities/sync_task.dart';

/// An authenticated peer sees its own transfers, with no references, paths,
/// private names or raw exceptions in this wire format.
class PeerTransferEntry {
  const PeerTransferEntry({
    required this.id,
    required this.state,
    required this.ownerSending,
    required this.bytes,
    required this.total,
    required this.attempts,
    this.sourceChapterId,
    this.error,
    this.updatedAt,
  });

  static const path = '/sync/transfers';
  static const pageSize = 128;

  final String id;
  final SyncTaskState state;
  final bool ownerSending;
  final int bytes;
  final int total;
  final int attempts;

  /// The chapter ID originally supplied by the peer in its own manifest.
  final int? sourceChapterId;
  final String? error;
  final DateTime? updatedAt;

  factory PeerTransferEntry.fromJson(Map<String, dynamic> data) =>
      PeerTransferEntry(
        id: data['id'] as String,
        state: SyncTaskState.values.byName(data['state'] as String),
        ownerSending: data['upload'] as bool,
        bytes: data['bytes'] as int,
        total: data['total'] as int,
        attempts: data['attempts'] as int,
        sourceChapterId: data['sourceChapter'] as int?,
        error: data['error'] as String?,
        updatedAt: data['updatedAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                data['updatedAt'] as int,
                isUtc: true,
              ),
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'state': state.name,
    'upload': ownerSending,
    'bytes': bytes,
    'total': total,
    'attempts': attempts,
    if (sourceChapterId != null) 'sourceChapter': sourceChapterId,
    if (error != null) 'error': error,
    if (updatedAt != null) 'updatedAt': updatedAt!.millisecondsSinceEpoch,
  };
}

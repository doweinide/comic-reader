import '../domain/entities/sync_round.dart';
import '../domain/sync_diagnostic_error.dart';

class SyncRoundNotice {
  const SyncRoundNotice(
    this.id,
    this.sequence,
    this.phase, {
    this.files = 0,
    this.httpStatus = 0,
    this.reason,
  });

  final String id;
  final int sequence;
  final SyncRoundPhase phase;
  final int files;
  final int httpStatus;
  final String? reason;

  static const header = 'x-sync-round';
  static String? validId(String? id) =>
      id != null && _uuid.hasMatch(id) ? id : null;
  static final _uuid = RegExp(
    r'^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$',
  );
  static SyncRoundNotice? parse(Map<String, String> fields) {
    final id = fields['round'] ?? '';
    final sequence = int.tryParse(fields['sequence'] ?? '');
    final files = int.tryParse(fields['files'] ?? '');
    final status = int.tryParse(fields['http'] ?? '0');
    final phase = SyncRoundPhase.values
        .where((p) => p.name == fields['phase'])
        .firstOrNull;
    final reason = fields['reason'];
    if ((reason != null && reason.length > 240) ||
        !_uuid.hasMatch(id) ||
        sequence == null ||
        sequence < 0 ||
        files == null ||
        files < 0 ||
        status == null ||
        (status != 0 && (status < 400 || status > 599)) ||
        phase == null ||
        (sequence == 0 && !phase.isActive)) {
      return null;
    }
    return SyncRoundNotice(
      id,
      sequence,
      phase,
      files: files,
      httpStatus: status,
      reason: reason == null ? null : syncDiagnosticError(reason),
    );
  }

  Map<String, String> toQuery() => {
    'round': id,
    'sequence': '$sequence',
    'phase': phase.name,
    'files': '$files',
    'reason': ?reason,
    if (httpStatus > 0) 'http': '$httpStatus',
  };
}

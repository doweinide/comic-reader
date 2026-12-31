import 'dart:typed_data';

/// A validated single-file comic copied into persistent application storage.
class ImportedArchive {
  const ImportedArchive({
    required this.path,
    required this.title,
    required this.pageCount,
    required this.size,
    required this.modifiedAt,
    this.contentHash,
  });

  final String path;
  final String title;
  final int pageCount;
  final int size;
  final DateTime modifiedAt;

  /// SHA-256 computed from the actual copied bytes, never inferred from a name.
  final String? contentHash;
}

/// System file selection and safe, persistent archive imports.
///
/// Imported files are independent copies. Source files are never moved or
/// overwritten; picker caches and temporary URI grants are not durable storage.
abstract interface class ArchiveImportService {
  /// Selects supported single-file comics. Cancellation returns an empty list.
  Future<List<String>> pickArchives();

  Future<ImportedArchive> importArchive(
    String path, {
    Uint8List? accessBookmark,
  });
}

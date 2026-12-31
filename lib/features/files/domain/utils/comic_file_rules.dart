import '../entities/file_entry.dart';

class ComicFileRules {
  const ComicFileRules._();

  static const Set<String> imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'avif',
  };

  /// Single-file chapters share the archive import, hashing and transfer paths.
  /// PDFs keep their own extension and are rendered outside the archive parser.
  static const Set<String> archiveExtensions = {
    'zip',
    'cbz',
    'tar',
    'cbt',
    'pdf',
    'rar',
    'cbr',
    '7z',
    'cb7',
    'epub',
    'tgz',
    'tbz',
    'tbz2',
    'txz',
    'tar.gz',
    'tar.bz2',
    'tar.xz',
  };

  // File pickers filter only the final suffix. The scanner and importer
  // still require a full compound extension for compressed TAR.
  static final pickerExtensions = archiveExtensions
      .map((e) => e.split('.').last)
      .toSet()
      .toList(growable: false);

  static String archiveExtension(String path) {
    final ext = _extensionOf(path);
    if (archiveExtensions.contains(ext)) return ext;
    if (const {'gz', 'bz2', 'xz'}.contains(ext) &&
        path.toLowerCase().endsWith('.tar.$ext')) {
      return 'tar.$ext';
    }
    return '';
  }

  static String stripArchiveExtension(String name) {
    final ext = archiveExtension(name);
    return ext.isEmpty ? name : name.substring(0, name.length - ext.length - 1);
  }

  static bool isEpubPath(String path) => _extensionOf(path) == 'epub';

  static bool isPdfPath(String path) => _extensionOf(path) == 'pdf';

  static bool isArchivePath(String path) => archiveExtension(path).isNotEmpty;

  static bool isImageName(String name) =>
      imageExtensions.contains(_extensionOf(name));

  static const maxComicInfoBytes = 1024 * 1024;

  static bool isComicInfoName(String name) =>
      name.toLowerCase() == 'comicinfo.xml';

  static bool isComicInfoEntry(FileEntry entry) =>
      entry.type == FileEntryType.file &&
      isComicInfoName(entry.name) &&
      entry.size > 0 &&
      entry.size <= maxComicInfoBytes;

  static String managedArchiveExtension(String path) =>
      switch (archiveExtension(path)) {
        'rar' || 'cbr' => 'cbr',
        '7z' || 'cb7' => 'cb7',
        'epub' => 'epub',
        'tgz' || 'tar.gz' => 'tgz',
        'tbz' || 'tbz2' || 'tar.bz2' => 'tbz2',
        'txz' || 'tar.xz' => 'txz',
        'pdf' => 'pdf',
        'tar' || 'cbt' => 'cbt',
        _ => 'cbz',
      };

  static const Set<String> temporaryExtensions = {
    'tmp',
    'part',
    'crdownload',
    'download',
  };

  static bool isIgnoredEntry(String name) =>
      name.startsWith('.') ||
      name.startsWith('__MACOSX') ||
      name.endsWith('~') ||
      temporaryExtensions.contains(_extensionOf(name));

  static bool isImageEntry(FileEntry entry) =>
      entry.type != FileEntryType.directory &&
      imageExtensions.contains(_extensionOf(entry.name));

  static bool isArchiveEntry(FileEntry entry) =>
      entry.type != FileEntryType.directory && isArchivePath(entry.name);

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }
}

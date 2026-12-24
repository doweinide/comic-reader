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

  static const Set<String> archiveExtensions = {'zip', 'cbz', 'tar', 'cbt'};

  static bool isArchivePath(String path) =>
      archiveExtensions.contains(_extensionOf(path));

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
      const {'tar', 'cbt'}.contains(_extensionOf(path)) ? 'cbt' : 'cbz';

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
      entry.type != FileEntryType.directory &&
      archiveExtensions.contains(_extensionOf(entry.name));

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }
}

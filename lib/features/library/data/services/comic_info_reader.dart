import 'dart:convert';
import 'dart:isolate';

import 'package:xml/xml.dart';

import '../../../files/data/archive/comic_archive.dart';
import '../../../files/domain/contracts/file_system_service.dart';
import '../../../files/domain/entities/file_entry.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../domain/entities/comic_info.dart';

/// Reads standard ComicInfo.xml from a book folder or archive without extracting
/// the book. Missing, oversized or malformed optional XML cannot block reading.
class ComicInfoReader {
  const ComicInfoReader(this._files);

  final FileSystemService _files;

  Future<ComicInfo?> read(String source, {String? firstChapter}) async {
    for (final path in {source, ?firstChapter}) {
      try {
        final directory = await _files.isDirectory(path);
        if (!directory &&
            (ComicFileRules.isPdfPath(path) ||
                ComicFileRules.isEpubPath(path))) {
          continue;
        }
        final bytes = directory
            ? await _readFolder(path)
            : await _readArchive(await _files.cacheFile(path));
        if (bytes == null) continue;
        final info = await _parseInBackground(bytes);
        if (info != null) return info;
      } catch (_) {
        // ComicInfo is optional; retain the book and try chapter metadata.
      }
    }
    return null;
  }

  Future<List<int>?> _readFolder(String path) async {
    final entry = findComicInfoFile(await _files.listDirectory(path));
    if (entry == null || entry.size > maxComicInfoBytes) return null;
    // FileSystemService owns directory/document permission checks.
    final bytes = await _files.readFile(entry.path);
    return bytes.length <= maxComicInfoBytes ? bytes : null;
  }
}

Future<ComicInfo?> _parseInBackground(List<int> bytes) =>
    Isolate.run(() => parseComicInfo(bytes));

Future<List<int>?> _readArchive(String path) =>
    Isolate.run(() => readArchiveComicInfo(path));

FileEntry? findComicInfoFile(List<FileEntry> entries) {
  final candidates = entries.where(ComicFileRules.isComicInfoEntry).toList();
  // Ambiguous case variants must not silently select the wrong source.
  return candidates.singleOrNull;
}

ComicInfo? parseComicInfo(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > maxComicInfoBytes) return null;
  try {
    final source = utf8.decode(bytes).replaceFirst('\uFEFF', '');
    // No DTD or entity declarations from untrusted archive metadata.
    if (RegExp(
      r'<!\s*(DOCTYPE|ENTITY)',
      caseSensitive: false,
    ).hasMatch(source)) {
      return null;
    }
    final root = XmlDocument.parse(source).rootElement;
    if (root.name.local != 'ComicInfo') return null;
    const supported = {
      'Title',
      'Series',
      'Number',
      'Count',
      'Volume',
      'Summary',
      'Writer',
      'Penciller',
      'Inker',
      'Colorist',
      'Letterer',
      'CoverArtist',
      'Editor',
      'Publisher',
      'Imprint',
      'Year',
      'Month',
      'Day',
      'Genre',
      'Tags',
      'LanguageISO',
      'Format',
      'Manga',
      'BlackAndWhite',
      'AgeRating',
      'Characters',
      'Teams',
      'Locations',
      'StoryArc',
      'SeriesGroup',
      'Web',
      'PageCount',
      'ISBN',
    };
    final fields = <String, String>{};
    for (final child in root.childElements) {
      final name = child.name.local;
      if (!supported.contains(name)) continue;
      final value = child.innerText.trim();
      if (value.isEmpty || value == '-1' || value == 'Unknown') continue;
      // An enormous field should not turn a detail page into an unbounded
      // text layout task. Preserve ordinary summaries and metadata.
      final limit = name == 'Summary' ? 16384 : 2048;
      fields.putIfAbsent(
        name,
        () => value.length <= limit
            ? value
            : '${String.fromCharCodes(value.runes.take(limit))}…',
      );
    }
    return fields.isEmpty ? null : ComicInfo(Map.unmodifiable(fields));
  } catch (_) {
    return null;
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../domain/entities/bookmark.dart';
import '../../domain/entities/bookmark_image_palette.dart';

final _sourceRevision = RegExp(r'^sha256-(file|pages):[a-f0-9]{64}$');
final _validKey = RegExp(r'^[a-f0-9]{64}$');

/// Called once per new cover in bounded batches. Hash stored snapshot bytes off
/// the UI isolate. No source files, notes or user-assigned labels enter a key.
Future<List<String?>> bookmarkPaletteCacheKeys(
  List<BookmarkOverviewEntry> entries,
) async {
  final keys = List<String?>.filled(entries.length, null);
  final snapshots = <(int, Uint8List)>[];
  for (final (i, entry) in entries.indexed) {
    final mark = entry.bookmark;
    final crop = mark.coverCrop;
    final snapshot = mark.snapshot;
    if (snapshot != null && crop == null) {
      snapshots.add((i, snapshot));
      continue;
    }
    final revision = entry.sourceRevision;
    if (revision == null || !_sourceRevision.hasMatch(revision)) continue;
    keys[i] = _key([
      revision,
      crop?.firstPage ?? mark.page,
      crop?.secondPage,
      if (crop != null) ...[
        crop.layout.name,
        crop.left,
        crop.top,
        crop.width,
        crop.height,
      ],
    ]);
  }
  if (snapshots.isNotEmpty) {
    final digests = await Isolate.run(
      () => [
        for (final (_, bytes) in snapshots)
          _key([sha256.convert(bytes).toString()]),
      ],
    );
    for (var i = 0; i < digests.length; i++) {
      keys[snapshots[i].$1] = digests[i];
    }
  }
  return keys;
}

// Bump when sampling, quantization or crop rendering changes.
String _key(List<Object?> identity) => sha256
    .convert(utf8.encode(jsonEncode(['cover-palette-1', ...identity])))
    .toString();

/// An app-local, bounded journal of derived colors. Records contain only a
/// content digest and swatches. Batches append; compaction replaces atomically.
/// The index only requests keys derived from currently public bookmarks.
class BookmarkPaletteCache {
  BookmarkPaletteCache(this.file, {this.createParent = true});

  static const fileName = 'bookmark_palette_v1.cache';

  final File file;
  final bool createParent;
  static const _maxEntries = 8192;
  static const _maxBytes = 4 * 1024 * 1024;

  Map<String, String>? _records;
  var _diskLength = 0;
  int _generation = 0;
  int get generation => _generation;
  Future<void> _tail = Future.value();

  Future<T> _ordered<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _open() async {
    if (_records != null) return;
    try {
      final path = file.path;
      final (length, records) = await Isolate.run(() => _readJournal(path));
      _diskLength = length;
      _records = records;
    } on FileSystemException {
      _records = {};
    }
  }

  static Future<(int, Map<String, String>)> _readJournal(String path) async {
    final records = <String, String>{};
    final file = File(path);
    if (!await file.exists()) return (0, records);
    final length = await file.length();
    if (length > _maxBytes) return (length, records);
    // Tolerate an interrupted final append or malformed UTF-8.
    final lines = file
        .openRead(0, length)
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (line.length < 67 || line.length > 512 || line[64] != ' ') continue;
      final key = line.substring(0, 64);
      if (!_validKey.hasMatch(key)) continue;
      records.remove(key);
      records[key] = line.substring(65);
      if (records.length > _maxEntries) records.remove(records.keys.first);
    }
    return (length, records);
  }

  /// Keys depend on the bookmark snapshot or chapter digest, so they work
  /// after the library's paths change. Only validated swatches are published.
  Future<void> copyTo(BookmarkPaletteCache destination) => _ordered(() async {
    await _open();
    final palettes = <String, BookmarkImagePalette>{
      for (final entry in _records!.entries) entry.key: ?_decode(entry.value),
    };
    await destination.writeMany(palettes);
  });

  Future<Map<String, BookmarkImagePalette>> readMany(Iterable<String> keys) =>
      _ordered(() async {
        await _open();
        final result = <String, BookmarkImagePalette>{};
        for (final key in keys) {
          final raw = _records![key];
          if (raw == null) continue;
          final palette = _decode(raw);
          if (palette != null) {
            result[key] = palette;
          } else {
            _records!.remove(key);
          }
        }
        return result;
      });

  static BookmarkImagePalette? _decode(String raw) {
    try {
      final values = jsonDecode(raw);
      if (values is! List || values.length > 16 || values.length.isOdd) {
        return null;
      }
      final swatches = <BookmarkImageSwatch>[];
      for (var i = 0; i < values.length; i += 2) {
        final rgb = values[i], fraction = values[i + 1];
        if (rgb is! int ||
            rgb < 0 ||
            rgb > 0xffffff ||
            fraction is! num ||
            !fraction.isFinite ||
            fraction <= 0 ||
            fraction > 1) {
          return null;
        }
        swatches.add(
          BookmarkImageSwatch(rgb: rgb, fraction: fraction.toDouble()),
        );
      }
      return BookmarkImagePalette(swatches);
    } on FormatException {
      return null;
    }
  }

  Future<void> writeMany(
    Map<String, BookmarkImagePalette> entries, {
    int? generation,
  }) => _ordered(() async {
    if (entries.isEmpty || (generation != null && generation != _generation)) {
      return;
    }
    await _open();
    if (generation != null && generation != _generation) return;
    final records = _records!;
    final batch = StringBuffer();
    for (final entry in entries.entries) {
      if (!_validKey.hasMatch(entry.key)) continue;
      final value = jsonEncode([
        for (final swatch in entry.value.swatches) ...[
          swatch.rgb,
          swatch.fraction,
        ],
      ]);
      if (records[entry.key] == value) continue;
      records.remove(entry.key);
      records[entry.key] = value;
      batch.write('\n${entry.key} $value');
      if (records.length > _maxEntries) records.remove(records.keys.first);
    }
    if (batch.isEmpty) return;
    try {
      if (createParent) await file.parent.create(recursive: true);
      if (_diskLength + batch.length > _maxBytes) {
        final data = records.entries
            .map((r) => '${r.key} ${r.value}')
            .join('\n');
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(data, flush: true);
        await tmp.rename(file.path);
        _diskLength = data.length;
      } else {
        // The leading newline separates a partial record from a clean batch.
        await file.writeAsString(
          batch.toString(),
          mode: FileMode.append,
          flush: true,
        );
        _diskLength += batch.length;
      }
    } on FileSystemException {
      // Cache storage is optional. Retry against actual disk state next time.
      _records = null;
    }
  });

  Future<void> clear() {
    _generation++;
    return _ordered(() async {
      _records = {};
      _diskLength = 0;
      for (final item in [file, File('${file.path}.tmp')]) {
        if (await item.exists()) await item.delete();
      }
    });
  }
}

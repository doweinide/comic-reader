import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:ffi/ffi.dart';
import 'package:xml/xml.dart';

import '../../../../shared/utils/natural_sort.dart';
import '../../domain/utils/comic_file_rules.dart';

part 'epub.dart';
part 'native_archive.dart';

/// An index contains offsets or stream ordinals, never decompressed image data. Also works for
/// staged files without an extension (and localized SAF documents).
class ComicArchiveEntry {
  const ComicArchiveEntry({
    required this.name,
    required this.size,
    required this.offset,
    this.compressedSize,
    this.crc32,
    this.nativeFormat,
  });

  final String name;
  final int size;
  final int offset;
  final int? compressedSize;
  final int? crc32;
  final String? nativeFormat;

  String get basename => name.split('/').last;
  bool get isPage => ComicFileRules.isImageName(basename);
  bool get isComicInfo => basename.toLowerCase() == 'comicinfo.xml';
}

const maxComicInfoBytes = ComicFileRules.maxComicInfoBytes;
const _maxEntries = 1000000;
const _maxPageBytes = 128 * 1024 * 1024;

bool isSafeComicArchiveName(String name) =>
    name.isNotEmpty &&
    !name.startsWith('/') &&
    !name.contains('\\') &&
    !name.contains(':') &&
    !name.contains('\x00') &&
    !name.split('/').contains('..');

bool _visible(String name) =>
    isSafeComicArchiveName(name) &&
    !name.endsWith('/') &&
    name
        .split('/')
        .every((part) => part == '.' || !ComicFileRules.isIgnoredEntry(part));

bool _wanted(String name) =>
    _visible(name) &&
    (ComicFileRules.isImageName(name.split('/').last) ||
        name.split('/').last.toLowerCase() == 'comicinfo.xml');

List<ComicArchiveEntry> indexComicArchive(
  String path, {
  String? sourceName,
  bool verifyNative = false,
}) {
  final epub = ComicFileRules.isEpubPath(sourceName ?? path);
  final file = File(path).openSync();
  final length = file.lengthSync();
  List<ComicArchiveEntry>? indexedEntries;
  try {
    final header = file.readSync(length < 512 ? length : 512);
    if (epub) {
      if (header.length < 4 || header[0] != 0x50 || header[1] != 0x4b) {
        throw const FormatException('EPUB 文件头无效');
      }
    } else if (_nativeFormat(header) case final format?) {
      indexedEntries = _nativeEntries(path, format, verify: verifyNative);
    } else if (_validTarChecksum(header)) {
      file.setPositionSync(0);
      indexedEntries = _indexTar(file, length);
    } else if (header.length < 4 || header[0] != 0x50 || header[1] != 0x4b) {
      // Don't walk the entire contents of a multi-gigabyte unsupported file
      // searching for a ZIP directory. Self-extracting archives are not comics.
      throw const FormatException('漫画归档损坏或格式不受支持');
    }
  } finally {
    file.closeSync();
  }
  if (epub) return _epubPages(path, _indexZip(path, epub: true));
  final entries = indexedEntries ?? _indexZip(path);
  // Preserve the original ZIP basename ordering and use archive order for
  // ties (some books repeat page names in different subdirectories).
  final indexed = entries.indexed.toList()
    ..sort((a, b) {
      final order = naturalCompare(a.$2.basename, b.$2.basename);
      return order == 0 ? a.$1.compareTo(b.$1) : order;
    });
  return indexed.map((item) => item.$2).toList();
}

List<ComicArchiveEntry> _indexZip(String path, {bool epub = false}) {
  final input = InputFileStream(path);
  try {
    final directory = ZipDirectory()..read(input);
    if (directory.filePosition < 0 ||
        directory.fileHeaders.length !=
            directory.totalCentralDirectoryEntries ||
        directory.numberOfThisDisk != 0 ||
        directory.diskWithTheStartOfTheCentralDirectory != 0 ||
        directory.fileHeaders.length > _maxEntries) {
      throw const FormatException('ZIP 目录损坏或格式不受支持');
    }
    final result = <ComicArchiveEntry>[];
    for (final header in directory.fileHeaders) {
      if (!(epub ? _visible(header.filename) : _wanted(header.filename))) {
        continue;
      }
      if ((header.generalPurposeBitFlag & 1) != 0) {
        if (ComicFileRules.isImageName(header.filename.split('/').last)) {
          throw const FormatException('暂不支持加密的漫画压缩包');
        }
        continue;
      }
      result.add(
        ComicArchiveEntry(
          name: header.filename,
          size: header.uncompressedSize,
          offset: header.localHeaderOffset,
          compressedSize: header.compressedSize,
          crc32: header.crc32,
        ),
      );
    }
    return result;
  } finally {
    input.closeSync();
  }
}

String _field(Uint8List bytes, int start, int end) {
  final field = bytes.sublist(start, end);
  final zero = field.indexOf(0);
  return utf8.decode(zero < 0 ? field : field.sublist(0, zero));
}

int? _octal(Uint8List header, int start, int end) =>
    int.tryParse(_field(header, start, end).trim(), radix: 8);

bool _validTarChecksum(Uint8List header) {
  if (header.length != 512) return false;
  // Do not try to decode a binary ZIP header as a UTF-8 tar number.
  try {
    final expected = _octal(header, 148, 156);
    var sum = 0;
    for (var i = 0; i < header.length; i++) {
      sum += i >= 148 && i < 156 ? 32 : header[i];
    }
    return expected != null && expected == sum;
  } on FormatException {
    return false;
  }
}

/// Supports ordinary GNU/POSIX tar, including bounded long names and PAX
/// path records. No extraction, links, sparse files or special files.
List<ComicArchiveEntry> _indexTar(RandomAccessFile file, int length) {
  final entries = <ComicArchiveEntry>[];
  String? nextName;
  var headers = 0;
  while (file.positionSync() + 512 <= length) {
    if (++headers > _maxEntries) {
      throw const FormatException('TAR 条目过多');
    }
    final header = file.readSync(512);
    if (header.every((byte) => byte == 0)) break;
    if (!_validTarChecksum(header)) {
      throw const FormatException('TAR 文件头校验失败');
    }
    final size = _octal(header, 124, 136);
    final offset = file.positionSync();
    if (size == null || size < 0 || size > length - offset) {
      throw const FormatException('TAR 文件大小无效');
    }
    final end = offset + ((size + 511) ~/ 512) * 512;
    if (end > length) throw const FormatException('TAR 文件不完整');
    final type = header[156];
    if (type == 76 || type == 120 || type == 103) {
      // GNU L, PAX x/g.
      if (size > maxComicInfoBytes) {
        throw const FormatException('TAR 扩展头过大');
      }
      final data = file.readSync(size);
      if (type == 76) {
        nextName = _field(data, 0, data.length);
      } else {
        // Length-prefixed PAX records may contain newlines in values.
        var index = 0;
        while (index < data.length) {
          final space = data.indexOf(32, index);
          final count = space < 0
              ? null
              : int.tryParse(utf8.decode(data.sublist(index, space)));
          if (count == null ||
              count <= space - index + 1 ||
              index + count > data.length ||
              data[index + count - 1] != 10) {
            throw const FormatException('TAR PAX 记录无效');
          }
          final record = utf8.decode(
            data.sublist(space + 1, index + count - 1),
          );
          final equal = record.indexOf('=');
          final key = equal < 0 ? record : record.substring(0, equal);
          if (key == 'size' || key.startsWith('GNU.sparse')) {
            throw const FormatException('不支持此 TAR 扩展大小或稀疏文件');
          }
          if (type == 120 && key == 'path') {
            nextName = record.substring(equal + 1);
          }
          index += count;
        }
      }
    } else {
      var name = nextName ?? _field(header, 0, 100);
      if (nextName == null && _field(header, 257, 263) == 'ustar') {
        final prefix = _field(header, 345, 500);
        if (prefix.isNotEmpty) name = '$prefix/$name';
      }
      nextName = null;
      if ((type == 0 || type == 48) && _wanted(name)) {
        entries.add(ComicArchiveEntry(name: name, size: size, offset: offset));
      }
    }
    file.setPositionSync(end);
  }
  return entries;
}

Uint8List readComicArchiveEntry(String path, ComicArchiveEntry entry) {
  final maxBytes = entry.isComicInfo ? maxComicInfoBytes : _maxPageBytes;
  if (!_wanted(entry.name) || entry.size <= 0 || entry.size > maxBytes) {
    throw const FormatException('漫画条目路径或大小无效');
  }
  if (entry.nativeFormat case final format?) {
    Uint8List? page;
    _nativeEntries(
      path,
      format,
      target: entry,
      onRead: (bytes) => page = bytes,
    );
    if (page == null) throw const FormatException('漫画页已不存在');
    return page!;
  }
  if (entry.compressedSize == null) {
    final input = File(path).openSync();
    try {
      input.setPositionSync(entry.offset);
      final bytes = input.readSync(entry.size);
      if (bytes.length != entry.size) {
        throw const FormatException('TAR 条目不完整');
      }
      return bytes;
    } finally {
      input.closeSync();
    }
  }
  return _readZipEntry(path, entry);
}

Uint8List _readZipEntry(
  String path,
  ComicArchiveEntry entry, {
  bool epubXml = false,
}) {
  final input = InputFileStream(path);
  try {
    input.position = entry.offset;
    final header = ZipFileHeader()
      ..filename = entry.name
      ..localHeaderOffset = entry.offset
      ..compressedSize = entry.compressedSize!
      ..uncompressedSize = entry.size;
    final file = ZipFile(header)..read(input);
    if (file.filename != entry.name || (file.flags & 1) != 0) {
      throw const FormatException('ZIP 条目与目录不一致');
    }
    final bytes = epubXml ? _readEpubXml(file, entry.size) : file.readBytes();
    if (bytes.length != entry.size || getCrc32(bytes) != entry.crc32) {
      throw const FormatException('ZIP 条目校验失败');
    }
    return bytes;
  } finally {
    input.closeSync();
  }
}

/// A book's root ComicInfo takes precedence over chapter-level metadata.
Uint8List? readArchiveComicInfo(String path) {
  final entries =
      indexComicArchive(path).where((entry) => entry.isComicInfo).toList()
        ..sort((a, b) {
          final depth = a.name
              .split('/')
              .length
              .compareTo(b.name.split('/').length);
          return depth == 0 ? a.name.compareTo(b.name) : depth;
        });
  return entries.isEmpty ? null : readComicArchiveEntry(path, entries.first);
}

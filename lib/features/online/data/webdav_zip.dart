import 'dart:convert';
import 'dart:io' as io;
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../core/error/exceptions.dart';
import '../../../shared/utils/natural_sort.dart';
import '../../files/domain/utils/comic_file_rules.dart';
import '../domain/online_source.dart';
import 'online_http.dart';

const _invalid = ParseException(
  message: '无法读取远程 ZIP 目录，请使用未加密、非分卷的普通 ZIP 或 CBZ',
);
const _badPage = ParseException(message: '压缩页不完整或超过大小限制，请刷新书库重试');
const _maxPage = 32 << 20;

typedef _Entry = ({
  String name,
  int start,
  int end,
  int size,
  int packed,
  int method,
  int crc,
});

/// Only the central directory and requested local entries cross the network.
/// No remote file names are ever used as paths on this device.
Future<OnlinePages> webDavZip(
  OnlineHttp http,
  Uri uri,
  int length,
  String? etag,
) async {
  if (length < 22 || length >= 0xffffffff) throw _invalid;
  Future<Uint8List> read(int start, int end) =>
      http.range(uri, start, end, length, etag);
  final tailAt = max(0, length - 65557);
  final tail = await read(tailAt, length - 1);
  final data = ByteData.sublistView(tail);
  int u16(int i) => data.getUint16(i, Endian.little);
  int u32(int i) => data.getUint32(i, Endian.little);
  int end = tail.length - 22;
  while (end >= 0 &&
      (u32(end) != 0x06054b50 || end + 22 + u16(end + 20) != tail.length)) {
    end--;
  }
  if (end < 0 || u32(end + 4) != 0 || u16(end + 8) != u16(end + 10)) {
    throw _invalid;
  }
  final count = u16(end + 10);
  final size = u32(end + 12);
  final start = u32(end + 16);
  if (count < 1 ||
      count > 20000 ||
      size < 46 ||
      size > 8 << 20 ||
      start + size != end + tailAt) {
    throw _invalid;
  }
  final directory = start >= tailAt
      ? Uint8List.sublistView(tail, start - tailAt, end)
      : await read(start, start + size - 1);
  final entries = await _indexOffThread(directory, count, start);
  return OnlinePages(
    keys: entries.map((e) => jsonEncode([e.name, e.size, e.crc])),
    read: (i) async {
      final entry = entries[i];
      final bytes = await read(entry.start, entry.end);
      return _decodeOffThread(bytes, entry);
    },
  );
}

Future<List<_Entry>> _indexOffThread(Uint8List bytes, int count, int start) =>
    Isolate.run(() => _index(bytes, count, start));

List<_Entry> _index(Uint8List bytes, int count, int start) {
  try {
    final input = InputMemoryStream(bytes);
    final headers = <ZipFileHeader>[];
    for (int i = 0; i < count; i++) {
      if (input.length < 46 || input.readUint32() != ZipFileHeader.signature) {
        throw _invalid;
      }
      final h = ZipFileHeader()..read(input);
      if (h.diskNumberStart != 0 || h.localHeaderOffset >= start) {
        throw _invalid;
      }
      headers.add(h);
    }
    if (!input.isEOS) throw _invalid;
    headers.sort((a, b) => a.localHeaderOffset.compareTo(b.localHeaderOffset));
    final entries = <_Entry>[];
    for (final (i, h) in headers.indexed) {
      final parts = h.filename.split('/');
      if (parts.any((p) => p.isEmpty || ComicFileRules.isIgnoredEntry(p)) ||
          !ComicFileRules.isImageName(parts.last)) {
        continue;
      }
      final end =
          (i + 1 < headers.length ? headers[i + 1].localHeaderOffset : start) -
          1;
      if (h.generalPurposeBitFlag & 1 != 0 ||
          !const {0, 8}.contains(h.compressionMethod) ||
          h.uncompressedSize < 1 ||
          h.uncompressedSize > _maxPage ||
          h.compressedSize < 1 ||
          h.compressedSize > 33 << 20 ||
          end - h.localHeaderOffset + 1 < 30 + h.compressedSize ||
          end - h.localHeaderOffset + 1 >= (34 << 20)) {
        throw _invalid;
      }
      entries.add((
        name: h.filename,
        start: h.localHeaderOffset,
        end: end,
        size: h.uncompressedSize,
        packed: h.compressedSize,
        method: h.compressionMethod,
        crc: h.crc32,
      ));
    }
    if (entries.isEmpty || entries.length > 10000) throw _invalid;
    entries.sort((a, b) {
      final order = naturalCompare(
        a.name.split('/').last,
        b.name.split('/').last,
      );
      return order == 0 ? a.start.compareTo(b.start) : order;
    });
    return entries;
  } catch (_) {
    throw _invalid;
  }
}

Future<Uint8List> _decodeOffThread(Uint8List bytes, _Entry entry) =>
    Isolate.run(() => _decode(bytes, entry));

Uint8List _decode(Uint8List bytes, _Entry entry) {
  try {
    final data = ByteData.sublistView(bytes);
    int u16(int i) => data.getUint16(i, Endian.little);
    if (data.getUint32(0, Endian.little) != 0x04034b50 ||
        u16(6) & 1 != 0 ||
        u16(8) != entry.method) {
      throw _badPage;
    }
    final offset = 30 + u16(26) + u16(28);
    if (offset + entry.packed > bytes.length) throw _badPage;
    final packed = Uint8List.sublistView(bytes, offset, offset + entry.packed);
    Uint8List image = packed;
    if (entry.method == 8) {
      final sink = _PageSink(entry.size);
      final decoder = io.ZLibDecoder(raw: true).startChunkedConversion(sink);
      decoder.add(packed);
      decoder.close();
      image = sink.out.takeBytes();
    }
    if (image.length != entry.size || getCrc32(image) != entry.crc) {
      throw _badPage;
    }
    return OnlineHttp.checkedImage(image);
  } catch (_) {
    throw _badPage;
  }
}

class _PageSink implements Sink<List<int>> {
  _PageSink(this.limit);
  final int limit;
  final out = BytesBuilder(copy: false);
  @override
  void add(List<int> data) {
    if (out.length + data.length > limit) throw _badPage;
    out.add(data);
  }

  @override
  void close() {}
}

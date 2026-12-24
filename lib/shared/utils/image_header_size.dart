import 'dart:typed_data';

/// 取用于头解析的字节前缀（上限 [_headerCap]）。
///
/// 大图文件头都在前几十 KB 内；截断可避免把数 MB 原图整段扫一遍。
const int _headerCap = 128 * 1024;

Uint8List imageHeaderBytes(Uint8List bytes) {
  if (bytes.length <= _headerCap) return bytes;
  return Uint8List.sublistView(bytes, 0, _headerCap);
}

/// 纯 Dart 解析图片文件头宽高（可在任意 Isolate 调用）。
///
/// 覆盖漫画常见容器：JPEG / PNG / GIF / WebP / BMP。
/// 只读文件头，不完整解码，供阅读器和缩略图快速取尺寸，
/// 避免 `ImageDescriptor.encoded` 占满 UI 线程。
({int width, int height})? readImageHeaderSize(Uint8List bytes) {
  if (bytes.length < 12) return null;
  // 只在前 [_headerCap] 字节内找头：大图 SOF/IHDR 都在文件开头附近。
  final data = imageHeaderBytes(bytes);

  // PNG: 89 50 4E 47 0D 0A 1A 0A | IHDR 宽高大端 @16
  if (data[0] == 0x89 &&
      data[1] == 0x50 &&
      data[2] == 0x4E &&
      data[3] == 0x47 &&
      data[4] == 0x0D &&
      data[5] == 0x0A &&
      data[6] == 0x1A &&
      data[7] == 0x0A) {
    if (data.length < 24) return null;
    final width = _be32(data, 16);
    final height = _be32(data, 20);
    return width > 0 && height > 0 ? (width: width, height: height) : null;
  }

  // JPEG: FF D8 … SOFn
  if (data[0] == 0xFF && data[1] == 0xD8) {
    return _readJpegSize(data);
  }

  // GIF: "GIF87a"/"GIF89a" | 宽高小端 @6
  if (data[0] == 0x47 && data[1] == 0x49 && data[2] == 0x46) {
    if (data.length < 10) return null;
    final width = _le16(data, 6);
    final height = _le16(data, 8);
    return width > 0 && height > 0 ? (width: width, height: height) : null;
  }

  // WebP: RIFF....WEBP
  if (data.length >= 16 &&
      data[0] == 0x52 &&
      data[1] == 0x49 &&
      data[2] == 0x46 &&
      data[3] == 0x46 &&
      data[8] == 0x57 &&
      data[9] == 0x45 &&
      data[10] == 0x42 &&
      data[11] == 0x50) {
    return _readWebpSize(data);
  }

  // BMP: "BM" | 宽高小端 @18（高度可能为负，取绝对值）
  if (data[0] == 0x42 && data[1] == 0x4D) {
    if (data.length < 26) return null;
    final width = _le32(data, 18).abs();
    final height = _le32(data, 22).abs();
    return width > 0 && height > 0 ? (width: width, height: height) : null;
  }

  return null;
}

({int width, int height})? _readJpegSize(Uint8List bytes) {
  // 跳过 SOI(2)；段结构：FF marker length(2) payload
  var i = 2;
  while (i + 9 < bytes.length) {
    if (bytes[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = bytes[i + 1];
    // 填充 / 无长度段
    if (marker == 0xFF) {
      i++;
      continue;
    }
    if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD9)) {
      i += 2;
      continue;
    }
    // SOF0-15，排除 DHT(C4)/JPG(C8)/DAC(CC)
    final isSof =
        marker >= 0xC0 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xC8 &&
        marker != 0xCC;
    if (isSof) {
      // FF Cn | len(2) | precision(1) | height(2) | width(2)
      if (i + 9 >= bytes.length) return null;
      final height = _be16(bytes, i + 5);
      final width = _be16(bytes, i + 7);
      return width > 0 && height > 0 ? (width: width, height: height) : null;
    }
    if (i + 3 >= bytes.length) return null;
    final segmentLength = _be16(bytes, i + 2);
    if (segmentLength < 2) return null;
    i += 2 + segmentLength;
  }
  return null;
}

({int width, int height})? _readWebpSize(Uint8List bytes) {
  if (bytes.length < 30) return null;
  final fourCC = String.fromCharCodes(bytes, 12, 16);
  switch (fourCC) {
    case 'VP8X':
      // 24-bit LE canvas size minus one
      final width = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
      final height = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
      return (width: width, height: height);
    case 'VP8 ':
      // lossy: key frame header after 3-byte frame tag + 3-byte sync
      if (bytes.length < 30) return null;
      final width = _le16(bytes, 26) & 0x3FFF;
      final height = _le16(bytes, 28) & 0x3FFF;
      return width > 0 && height > 0 ? (width: width, height: height) : null;
    case 'VP8L':
      // lossless: 14-bit width-1 / height-1 packed
      if (bytes.length < 25) return null;
      final bits =
          bytes[21] | (bytes[22] << 8) | (bytes[23] << 16) | (bytes[24] << 24);
      final width = (bits & 0x3FFF) + 1;
      final height = ((bits >> 14) & 0x3FFF) + 1;
      return (width: width, height: height);
  }
  return null;
}

int _be16(Uint8List b, int o) => (b[o] << 8) | b[o + 1];

int _be32(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

int _le16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);

int _le32(Uint8List b, int o) =>
    b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

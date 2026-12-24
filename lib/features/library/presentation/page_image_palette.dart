import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../domain/entities/bookmark_image_palette.dart';

/// Sample the whole physical page, before any reader crop, rotation or split.
/// A small rectangular grid gives tall comic strips samples across their width.
Future<BookmarkImagePalette> extractPageImagePalette(
  Uint8List encoded, {
  bool Function()? isCancelled,
}) async {
  final empty = BookmarkImagePalette(const []);
  if (isCancelled?.call() == true) return empty;
  final buffer = await ui.ImmutableBuffer.fromUint8List(encoded);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (isCancelled?.call() == true) return empty;
    codec = await descriptor.instantiateCodec(
      targetWidth: math.min(64, descriptor.width),
      targetHeight: math.min(64, descriptor.height),
    );
    image = (await codec.getNextFrame()).image;
    if (isCancelled?.call() == true) return empty;
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (bytes == null) throw const FormatException('无法取样漫画页颜色');
    if (isCancelled?.call() == true) return empty;
    return BookmarkImagePalette.fromRgba(Uint8List.sublistView(bytes));
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

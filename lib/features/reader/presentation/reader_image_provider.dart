import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// A decode key that does not keep the encoded page alive through ImageCache.
/// The weak association preserves MemoryImage's byte-instance identity without
/// placing the Uint8List (or its provider) inside retained bitmap cache keys.
@immutable
class ReaderMemoryImageKey {
  const ReaderMemoryImageKey._(this.identity, this.scale);

  final Object identity;
  final double scale;

  @override
  bool operator ==(Object other) =>
      other is ReaderMemoryImageKey &&
      identical(other.identity, identity) &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(identity, scale);
}

@immutable
class ReaderMemoryImage extends ImageProvider<ReaderMemoryImageKey> {
  const ReaderMemoryImage(this.bytes, {this.scale = 1.0});

  static final _identities = Expando<Object>('reader encoded page identity');

  final Uint8List bytes;
  final double scale;

  @override
  SynchronousFuture<ReaderMemoryImageKey> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture(
    ReaderMemoryImageKey._(_identities[bytes] ??= Object(), scale),
  );

  @override
  ImageStreamCompleter loadImage(
    ReaderMemoryImageKey key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _decodePage(bytes, key, decode),
    scale: key.scale,
    debugLabel: 'ReaderMemoryImage(${identityHashCode(key.identity)})',
  );

  @override
  bool operator ==(Object other) =>
      other is ReaderMemoryImage &&
      identical(other.bytes, bytes) &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(identityHashCode(bytes), scale);
}

Future<ui.Codec> _decodePage(
  Uint8List bytes,
  ReaderMemoryImageKey key,
  ImageDecoderCallback decode,
) async {
  try {
    return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  } catch (_) {
    // Resolution may not yet have inserted the failed key into ImageCache.
    scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
    rethrow;
  }
}

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../sync/presentation/providers/sync_providers.dart'
    show syncEventSinkProvider;
import '../../data/services/reader_engine_impl.dart';
import '../../domain/contracts/reader_engine.dart';
import '../../domain/contracts/comic_source.dart';
import '../../../../shared/utils/image_header_size.dart';
import '../reader_debug_log.dart';
import 'reader_cache_providers.dart';

// ============================================================
// 基础设施 Provider
// ============================================================

/// 阅读器引擎（按章节形态分发 FolderSource / ArchiveSource）
final readerEngineProvider = Provider<ReaderEngine>((ref) {
  return ReaderEngineImpl(ref.watch(fileSystemServiceProvider));
});

/// 阅读器配置存储
final readerConfigLocalProvider = Provider<ReaderConfigLocalDataSource>((ref) {
  return ReaderConfigLocalDataSource(
    ref.watch(appDatabaseProvider),
    events: ref.watch(syncEventSinkProvider),
  );
});

/// 自动裁边缓存存储
final readerCropCacheProvider = Provider<ReaderCropCacheLocalDataSource>((ref) {
  return ReaderCropCacheLocalDataSource(ref.watch(appDatabaseProvider));
});

// ============================================================
// 页面字节缓存
// ============================================================

/// 页面原始字节（key：章节路径 + 页码）
///
/// Only an in-flight request is kept alive. Completed encoded bytes live in the
/// bounded LRU rather than one permanent Provider per visited page.
final readerPageCacheKeyProvider = FutureProvider.autoDispose
    .family<({String key, bool persist}), (String, int)>((ref, pageKey) async {
      final source = ref.watch(readerEngineProvider).sourceFor(pageKey.$1);
      final revisionFuture = ref.watch(
        readerSourceRevisionProvider(pageKey.$1).future,
      );
      final revision = await revisionFuture;
      final pages = await source.getPages(pageKey.$1);
      if (pageKey.$2 < 0 || pageKey.$2 >= pages.length) {
        throw RangeError('页码越界');
      }
      final page = pages[pageKey.$2];
      final reliable =
          page.versioned ||
          revision?.startsWith('sha256-file:') == true ||
          revision?.startsWith('sha256-pages:') == true;
      return (
        key:
            '${pageKey.$1}\x00${revision ?? 'unverified'}\x00${page.sourceKey}\x00${page.index}',
        persist: reliable,
      );
    });

final pageBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, (String chapterPath, int pageIndex)>((ref, key) async {
      final engine = ref.watch(readerEngineProvider);
      final source = engine.sourceFor(key.$1);
      final cache = ref.watch(readerPageCacheProvider);
      final cacheGeneration = cache.generation;
      final request = ref.keepAlive();
      var cancelled = false;
      ref.onDispose(() => cancelled = true);
      final sw = Stopwatch()..start();
      try {
        final descriptor = await ref.watch(
          readerPageCacheKeyProvider(key).future,
        );
        final bytes = await cache.read(
          descriptor.key,
          load: () => source.readPage(key.$1, key.$2),
          persist: descriptor.persist,
          isCancelled: () => cancelled,
          expectedGeneration: cacheGeneration,
        );
        // 只在明显偏慢时打，避免预加载刷屏
        final ms = sw.elapsedMilliseconds;
        if (ms >= 80) {
          readerDebugLog(
            '读取第 ${key.$2 + 1} 页偏慢：${ms}ms，'
            '${bytes.length ~/ 1024}KB',
          );
        }
        return bytes;
      } finally {
        request.close();
      }
    });

/// 页面像素尺寸（key 同上；Smart Fit / 双页判断依据，解码即缓存）
///
/// 非 autoDispose：尺寸常驻内存（每页仅两个 double），向上回看时
/// 离屏页重新进入视口能立即拿到真实宽高比，占位高度不会先 300 再
/// 跳变到真实高度；阅读器关闭时由 controller 统一 invalidate。
///
/// PDF 直接查询原生页面尺寸，不渲染或编码。其他来源的字节经 [pageBytesProvider] 读取（keepAlive）：尺寸预热与页面显示
/// 共用一次 IO，避免慢速滚动过页时「读盘取尺寸 + 再读盘显示」双份开销。
///
/// 图头解析：纯 Dart 扫文件头，微秒级，不占用可感知的 UI 时间。
/// 避免 `ImageDescriptor.encoded` 在 UI 线程解析完整压缩流——
/// 慢滑跨页时它会把手指拖动打成「断触」。
/// 头解析失败（少见容器）再回退 dart:ui。
final pageDimensionsProvider = FutureProvider.family<ui.Size, (String, int)>((
  ref,
  key,
) async {
  // Only a lightweight source revision is retained. Watching pageBytes here
  // would pin every visited page's bytes for the whole reading lifetime.
  final source = ref.watch(readerEngineProvider).sourceFor(key.$1);
  await ref.watch(readerSourceRevisionProvider(key.$1).future);
  if (source is DocumentPageSource) {
    final size = await source.pagePixelSize(key.$1, key.$2);
    if (size != null) {
      return ui.Size(size.width.toDouble(), size.height.toDouble());
    }
  }
  await ref.read(readerPageCacheKeyProvider(key).future);
  final bytes = await ref.read(pageBytesProvider(key).future);
  final parsed = readImageHeaderSize(bytes);
  if (parsed != null) {
    return ui.Size(parsed.width.toDouble(), parsed.height.toDouble());
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      return ui.Size(descriptor.width.toDouble(), descriptor.height.toDouble());
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
});

/// 自动裁白边矩形（归一化 0~1，key 同上；采样算法）
///
/// 返回 null 表示无边框可裁。
final autoCropRectProvider = FutureProvider.autoDispose
    .family<RectNorm?, (String, int)>((ref, key) async {
      final cache = ref.watch(readerCropCacheProvider);
      final descriptor = await ref.watch(
        readerPageCacheKeyProvider(key).future,
      );
      final cached = descriptor.persist
          ? await cache.loadRaw(descriptor.key, key.$2)
          : null;
      if (cached != null) {
        if (cached['hit'] == true) {
          return RectNorm(
            (cached['l'] as num?)?.toDouble() ?? 0,
            (cached['t'] as num?)?.toDouble() ?? 0,
            (cached['r'] as num?)?.toDouble() ?? 1,
            (cached['b'] as num?)?.toDouble() ?? 1,
          );
        }
        return null;
      }
      final bytes = await ref.watch(pageBytesProvider(key).future);
      final rect = await computeCropRect(bytes);
      if (!descriptor.persist) return rect;
      if (rect == null) {
        await cache.saveMiss(descriptor.key, key.$2);
      } else {
        await cache.saveRect(
          descriptor.key,
          key.$2,
          left: rect.left,
          top: rect.top,
          right: rect.right,
          bottom: rect.bottom,
        );
      }
      return rect;
    });

/// 归一化矩形（图片坐标系 0~1）
class RectNorm {
  const RectNorm(this.left, this.top, this.right, this.bottom);

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;
}

/// 自动裁白边：低分辨率解码（≤256px）采样扫描，
/// 与四角颜色的差异小于阈值的连续边判定为边框。
Future<RectNorm?> computeCropRect(Uint8List bytes) async {
  const sampleWidth = 256;
  const threshold = 12; // RGB 通道差阈值
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: sampleWidth,
    );
    late ui.Image image;
    try {
      image = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    final w = image.width;
    final h = image.height;
    ByteData? data;
    try {
      data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      image.dispose();
    }
    if (data == null || w == 0 || h == 0) return null;

    final px = data.buffer.asUint8List();

    // 四角参考色
    int refAt(int x, int y) {
      final i = (y * w + x) * 4;
      return px[i]; // 取 R 通道近似（白/黑边判定足够）
    }

    final corners = {
      refAt(0, 0),
      refAt(w - 1, 0),
      refAt(0, h - 1),
      refAt(w - 1, h - 1),
    };
    final ref = corners.reduce((a, b) => a + b) ~/ corners.length;

    bool isBorder(int x, int y) =>
        (px[(y * w + x) * 4] - ref).abs() < threshold;

    final step = (w ~/ 64).clamp(1, 8);

    // 从左向右找内容起始列
    var left = 0;
    outerLeft:
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y += step) {
        if (!isBorder(x, y)) {
          left = x;
          break outerLeft;
        }
      }
    }
    // 从右向左
    var right = w - 1;
    outerRight:
    for (var x = w - 1; x >= 0; x--) {
      for (var y = 0; y < h; y += step) {
        if (!isBorder(x, y)) {
          right = x;
          break outerRight;
        }
      }
    }
    // 从上向下
    var top = 0;
    outerTop:
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x += step) {
        if (!isBorder(x, y)) {
          top = y;
          break outerTop;
        }
      }
    }
    // 从下向上
    var bottom = h - 1;
    outerBottom:
    for (var y = h - 1; y >= 0; y--) {
      for (var x = 0; x < w; x += step) {
        if (!isBorder(x, y)) {
          bottom = y;
          break outerBottom;
        }
      }
    }

    // 裁切收益太小（< 3%）视为无边框
    final cropW = right - left + 1;
    final cropH = bottom - top + 1;
    if (cropW < w * 0.97 || cropH < h * 0.97) {
      return RectNorm(left / w, top / h, (right + 1) / w, (bottom + 1) / h);
    }
    return null;
  } catch (_) {
    return null;
  }
}

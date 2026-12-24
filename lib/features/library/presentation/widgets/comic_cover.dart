import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/library/presentation/providers/library_providers.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/image_region_preview.dart';
import 'package:flutter_starter/shared/widgets/thumbnail_hover_preview.dart';

/// 漫画封面组件
///
/// 优先显示缩略图缓存，其次使用扫描记录的原图或占位图标。
class ComicCover extends ConsumerWidget {
  const ComicCover({
    super.key,
    this.comicId,
    this.coverPath,
    this.borderRadius,
    this.showMissingSourceBadge = true,
    this.allowHoverPreview = true,
  });

  /// 漫画 id（用于定位缩略图缓存）
  final int? comicId;

  /// 扫描记录的封面原图路径
  final String? coverPath;

  /// 圆角；null 时由外层裁切
  final BorderRadius? borderRadius;

  final bool showMissingSourceBadge;
  final bool allowHoverPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final placeholder = Container(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          AppIcons.bookOpen,
          size: 32,
          color: theme.colorScheme.outline,
        ),
      ),
    );

    final id = comicId;
    final thumbnail = id == null ? null : ref.watch(comicThumbnailProvider(id));

    Widget original({bool contain = false}) {
      final path = coverPath;
      if (path == null || path.isEmpty) {
        return placeholder;
      }
      final files = ref.read(fileSystemServiceProvider);
      return ImageRegionPreview.source(
        source: ImageRegionPageSource(
          identity: (id, path),
          pageCount: 1,
          readPage: (_) => files.readFile(path),
        ),
        crop: const Rect.fromLTWH(0, 0, 1, 1),
        axis: Axis.vertical,
        coverAlignment: contain ? null : Alignment.center,
        fallback: placeholder,
      );
    }

    final cached = thumbnail?.valueOrNull;
    final Widget image;
    if (cached != null) {
      image = Image.file(
        File(cached.path),
        key: ValueKey(cached),
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        frameBuilder: (_, child, frame, synchronous) =>
            synchronous || frame != null ? child : placeholder,
        errorBuilder: (_, _, _) => original(),
      );
    } else if (thumbnail != null &&
        thumbnail.isLoading &&
        !thumbnail.hasValue) {
      // 等缓存查询结束再读取原图，避免同时解码两份封面。
      image = placeholder;
    } else {
      image = original();
    }

    var body = image;
    if (showMissingSourceBadge &&
        id != null &&
        ref.watch(
          missingComicSourcesProvider.select(
            (sources) => sources.valueOrNull?.contains(id) ?? false,
          ),
        )) {
      body = _withMissingSourceBadge(image);
    }
    if (borderRadius case final radius?) {
      body = ClipRRect(borderRadius: radius, child: body);
    }
    if (!allowHoverPreview ||
        (cached == null && coverPath?.isNotEmpty != true)) {
      return body;
    }
    return ThumbnailHoverPreview(
      aspectRatio: 2 / 3,
      contentIdentity: (id, cached, coverPath),
      previewBuilder: (_, _) => cached == null
          ? original(contain: true)
          : Image.file(
              File(cached.path),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => original(contain: true),
            ),
      child: body,
    );
  }

  Widget _withMissingSourceBadge(Widget image) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        image,
        Positioned(
          left: 4,
          bottom: 4,
          child: Semantics(
            label: '漫画来源缺失',
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                child: Text(
                  '来源缺失',
                  style: TextStyle(fontSize: 10, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 装饰背景与前景封面复用同一个 FileImage，缓存缺失时只显示页面底色。
class ComicCoverBackdrop extends ConsumerWidget {
  const ComicCoverBackdrop({
    super.key,
    required this.comicId,
    required this.fade,
    this.verticalFade,
    this.blurred = false,
  });

  final int comicId;
  final LinearGradient fade;
  final LinearGradient? verticalFade;
  final bool blurred;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final thumbnail = ref.watch(comicThumbnailProvider(comicId)).valueOrNull;
    if (thumbnail == null) return const SizedBox.shrink();
    final cover = Image.file(
      File(thumbnail.path),
      key: ValueKey(thumbnail),
      fit: BoxFit.cover,
      alignment: const Alignment(0, -.22),
      filterQuality: FilterQuality.low,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    return RepaintBoundary(
      child: Align(
        alignment: Alignment.centerRight,
        child: FractionallySizedBox(
          widthFactor: blurred ? 1 : .56,
          heightFactor: 1,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: fade.createShader,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(gradient: verticalFade),
              child: blurred
                  ? ClipRect(
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(
                          sigmaX: 26,
                          sigmaY: 26,
                          tileMode: TileMode.clamp,
                        ),
                        child: cover,
                      ),
                    )
                  : cover,
            ),
          ),
        ),
      ),
    );
  }
}

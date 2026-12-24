import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_switch_row.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/image_region_picker.dart';
import '../../domain/entities/bookmark.dart';
import '../../domain/entities/bookmark_codec.dart';
import '../providers/library_providers.dart';

Future<void> showBookmarkEditor(
  BuildContext context, {
  required Bookmark bookmark,
  ImageRegionSelection? initialSelection,
  Future<Uint8List> Function(int page)? readPage,
  Future<Size> Function(int page)? readPageSize,
  bool hasPrevious = false,
  bool hasNext = false,
  int? pageCount,
  bool reverseHorizontal = false,
  Future<String?> Function(Bookmark bookmark)? onSave,
  bool creating = false,
}) => showUiDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _BookmarkEditor(
    bookmark: bookmark,
    initialSelection: initialSelection,
    readPage: readPage,
    readPageSize: readPageSize,
    hasPrevious: hasPrevious,
    hasNext: hasNext,
    pageCount: pageCount,
    reverseHorizontal: reverseHorizontal,
    onSave: onSave,
    creating: creating,
  ),
);

class _BookmarkEditor extends ConsumerStatefulWidget {
  const _BookmarkEditor({
    required this.bookmark,
    required this.initialSelection,
    required this.readPage,
    required this.readPageSize,
    required this.hasPrevious,
    required this.hasNext,
    required this.pageCount,
    required this.reverseHorizontal,
    required this.onSave,
    required this.creating,
  });

  final Bookmark bookmark;
  final ImageRegionSelection? initialSelection;
  final Future<Uint8List> Function(int)? readPage;
  final Future<Size> Function(int)? readPageSize;
  final bool hasPrevious, hasNext, reverseHorizontal, creating;
  final int? pageCount;
  final Future<String?> Function(Bookmark)? onSave;

  @override
  ConsumerState<_BookmarkEditor> createState() => _BookmarkEditorState();
}

class _BookmarkEditorState extends ConsumerState<_BookmarkEditor> {
  late final _note = TextEditingController(text: widget.bookmark.note);
  late final _tag = TextEditingController(text: widget.bookmark.category);
  late bool _keepSnapshot = widget.bookmark.snapshot != null;

  @override
  void dispose() {
    _note.dispose();
    _tag.dispose();
    super.dispose();
  }

  Future<Uint8List> _readPage(int page) async {
    final snapshot = page == widget.bookmark.page
        ? widget.bookmark.snapshot
        : null;
    try {
      final bytes = await widget.readPage?.call(page);
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } catch (_) {
      if (snapshot == null) rethrow;
    }
    if (snapshot != null && snapshot.isNotEmpty) return snapshot;
    throw const FormatException('页面图片不可用');
  }

  Future<String?> _save(ImageRegionSelection? selection) async {
    if (_note.text.length > BookmarkCodec.maxNoteLength) {
      return '注释最多 ${BookmarkCodec.maxNoteLength} 字';
    }
    final original = widget.bookmark;
    final note = _note.text.trim();
    final tag = _tag.text.trim();
    if (tag.length > BookmarkCodec.maxCategoryLength) {
      return '书签标签最多 ${BookmarkCodec.maxCategoryLength} 字';
    }
    final onSave = widget.onSave;
    final repository = onSave == null
        ? ref.read(bookmarkRepositoryProvider)
        : null;
    try {
      final snapshot = _keepSnapshot
          ? original.snapshot ??
                await createBookmarkSnapshot(await _readPage(original.page))
          : null;
      if (!mounted) return '书签编辑已关闭';
      final updated = Bookmark(
        id: original.id,
        entryId: original.entryId,
        comicId: original.comicId,
        chapterId: original.chapterId,
        page: original.page,
        note: note.isEmpty ? null : note,
        category: tag.isEmpty ? null : tag,
        color: original.color,
        createdAt: original.createdAt ?? DateTime.now(),
        updatedAt: DateTime.now(),
        pagePart: original.pagePart,
        pageFraction: original.pageFraction,
        viewportFraction: original.viewportFraction,
        snapshot: snapshot,
        coverCrop: selection == null ? null : _coverCrop(selection),
      );
      if (onSave != null) return await onSave(updated);
      final result = await repository!.save(updated);
      return result.failureOrNull?.displayMessage;
    } on FormatException catch (error) {
      return error.message;
    } on StateError catch (error) {
      return error.message;
    } catch (_) {
      return '保存书签失败，请重试。';
    }
  }

  BookmarkCoverCrop _coverCrop(ImageRegionSelection selection) {
    final original = widget.bookmark.coverCrop;
    // Keep legacy covers' absent aspect ratios until their region is edited.
    if (original != null && selection == _storedSelection) return original;
    return BookmarkCoverCrop(
      left: selection.rect.left,
      top: selection.rect.top,
      width: selection.rect.width,
      height: selection.rect.height,
      firstPage: selection.secondPage == null ? null : selection.firstPage,
      secondPage: selection.secondPage,
      layout: selection.axis == Axis.horizontal
          ? BookmarkCoverLayout.horizontal
          : BookmarkCoverLayout.vertical,
      aspectRatio: selection.aspectRatio,
    );
  }

  late final ImageRegionSelection? _storedSelection =
      switch (widget.bookmark.coverCrop) {
        final crop? => (
          rect: Rect.fromLTWH(crop.left, crop.top, crop.width, crop.height),
          aspectRatio: crop.aspectRatio,
          firstPage: crop.firstPage ?? widget.bookmark.page,
          secondPage: crop.secondPage,
          axis: crop.layout == BookmarkCoverLayout.horizontal
              ? Axis.horizontal
              : Axis.vertical,
        ),
        null => null,
      };

  @override
  Widget build(BuildContext context) => ImageRegionEditor(
    page: widget.bookmark.page,
    readPage: _readPage,
    readPageSize: widget.readPageSize,
    hasPrevious: widget.hasPrevious,
    hasNext: widget.hasNext,
    pageCount: widget.pageCount,
    reverseHorizontal: widget.reverseHorizontal,
    initial: widget.initialSelection ?? _storedSelection,
    title: widget.creating ? '添加书签' : '编辑书签',
    saveLabel: '保存书签',
    requireSelection: widget.creating,
    onSave: _save,
    details: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        FTextField(
          key: const ValueKey('bookmark-category'),
          control: FTextFieldControl.managed(controller: _tag),
          label: const Text('标签'),
          hint: '例如：分镜',
          textInputAction: TextInputAction.next,
          clearable: (value) => value.text.isNotEmpty,
        ),
        FTextField(
          key: const ValueKey('bookmark-note'),
          control: FTextFieldControl.managed(controller: _note),
          label: const Text('注释'),
          hint: '记下这一页的想法…',
          minLines: 3,
          maxLines: 5,
        ),
        Divider(height: 1, color: context.theme.colors.border),
        AppSwitchRow(
          title: const Text('保留页面快照'),
          subtitle: const Text('保存小图到本机，随备份保留'),
          contentPadding: const EdgeInsets.symmetric(vertical: 2),
          borderRadius: BorderRadius.circular(8),
          enabled: _canKeepSnapshot,
          value: _keepSnapshot,
          onChanged: _canKeepSnapshot ? _setKeepSnapshot : null,
        ),
      ],
    ),
  );

  bool get _canKeepSnapshot =>
      widget.readPage != null || widget.bookmark.snapshot != null;

  void _setKeepSnapshot(bool value) => setState(() => _keepSnapshot = value);
}

/// 从原物理页生成受限 PNG 快照，不应用临时缩放或改动源图。
Future<Uint8List> createBookmarkSnapshot(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      for (final maxWidth in [480, 320, 200, 120]) {
        final ratio = math.min(
          1.0,
          math.min(maxWidth / descriptor.width, 640 / descriptor.height),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (descriptor.width * ratio).round()),
          targetHeight: math.max(1, (descriptor.height * ratio).round()),
        );
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            if (data != null &&
                data.lengthInBytes <= BookmarkCodec.maxSnapshotBytes) {
              return data.buffer.asUint8List(
                data.offsetInBytes,
                data.lengthInBytes,
              );
            }
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  throw const FormatException('无法生成小尺寸页面快照，请关闭快照后保存');
}

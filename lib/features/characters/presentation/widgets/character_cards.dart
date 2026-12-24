import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_artwork_button.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/utils/image_header_size.dart';
import '../../../../shared/widgets/thumbnail_hover_preview.dart';
import '../../domain/character_models.dart';

class CharacterThumbnail extends StatelessWidget {
  const CharacterThumbnail({super.key, this.bytes, this.fit = BoxFit.cover});

  final Uint8List? bytes;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(
        child: Padding(
          padding: EdgeInsets.all(5),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Icon(AppIcons.person, size: 36),
          ),
        ),
      ),
    );
    final data = bytes;
    if (data == null || data.isEmpty) return fallback;
    final thumbnail = LayoutBuilder(
      builder: (context, constraints) {
        final pixels =
            math.max(constraints.maxWidth, constraints.maxHeight) *
            MediaQuery.devicePixelRatioOf(context);
        // Reuse the same decoded images across small window-size changes.
        final decodeSize = switch (pixels) {
          <= 64 => 64,
          <= 96 => 96,
          <= 128 => 128,
          <= 192 => 192,
          _ => 256,
        };
        return Image(
          image: ResizeImage(
            MemoryImage(data),
            width: decodeSize,
            height: decodeSize,
            policy: ResizeImagePolicy.fit,
          ),
          width: double.infinity,
          height: double.infinity,
          fit: fit,
          alignment: fit == BoxFit.contain
              ? Alignment.center
              : const Alignment(0, -.15),
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
    final size = readImageHeaderSize(data);
    return ThumbnailHoverPreview(
      aspectRatio: size == null ? 1 : size.width / size.height,
      contentIdentity: data,
      previewBuilder: (_, _) => Image.memory(
        data,
        fit: BoxFit.contain,
        cacheWidth: 960,
        errorBuilder: (_, _, _) => fallback,
      ),
      child: thumbnail,
    );
  }
}

enum CharacterGroupStyle {
  avatar,
  cover,
  stackedCover;

  // Reserve the same caption height for the whole grid, including long names.
  static CharacterGroupStyle forCover(
    double width,
    TextScaler scaler,
    List<CharacterGroup> groups,
  ) {
    // A typical label such as “角色 12” fits in four full-width characters.
    final needed = scaler.scale(14) * 4 + 23 + scaler.scale(12) * 1.85;
    if (width < needed || scaler.scale(14) > 18) return stackedCover;
    final longCaption = groups.any(
      (group) => group.name.length > 5 || group.appearanceCount > 999,
    );
    return longCaption ? stackedCover : cover;
  }
}

class CharacterGroupCard extends StatelessWidget {
  const CharacterGroupCard({
    super.key,
    required this.group,
    required this.onPressed,
    required this.style,
    this.listImageExtent,
  });

  final CharacterGroup group;
  final CharacterGroupStyle style;
  final VoidCallback onPressed;
  final double? listImageExtent;

  static const _nameSize = 15.0;
  static const _countSize = 12.0;
  static const _lineHeight = 1.35;
  static const _captionTop = 8.0;
  static const _stackGap = 3.0;

  static double captionExtent(TextScaler scaler, CharacterGroupStyle style) {
    final nameSize = style == CharacterGroupStyle.avatar ? _nameSize : 14.0;
    final title =
        _captionTop + (scaler.scale(nameSize) * _lineHeight).ceilToDouble();
    return style == CharacterGroupStyle.cover
        ? title
        : title +
              _stackGap +
              (scaler.scale(_countSize) * _lineHeight).ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cover = style != CharacterGroupStyle.avatar;
    final inline = style == CharacterGroupStyle.cover;
    final radius = BorderRadius.circular(cover ? 12 : 14);
    final extent = listImageExtent;
    final name = Text(
      group.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleMedium?.copyWith(
        color: colors.onSurface,
        fontSize: cover ? 14 : _nameSize,
        height: _lineHeight,
        fontWeight: cover ? FontWeight.w600 : FontWeight.w700,
      ),
    );
    final count = Text(
      inline ? '${group.appearanceCount}' : '${group.appearanceCount} 处出场',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: colors.onSurfaceVariant,
        fontSize: _countSize,
        height: _lineHeight,
      ),
    );
    final thumbnail = CharacterThumbnail(bytes: group.cover?.thumbnail);
    final artwork = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        shape: cover ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: cover ? radius : null,
        border: Border.all(color: colors.onSurface.withValues(alpha: .08)),
      ),
      child: cover
          ? ClipRRect(borderRadius: radius, child: thumbnail)
          : ClipOval(child: thumbnail),
    );
    final caption = inline
        ? Row(
            spacing: 4,
            children: [
              Expanded(child: name),
              Icon(AppIcons.layers, size: 13, color: colors.onSurfaceVariant),
              count,
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: extent == null && !cover
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            spacing: _stackGap,
            children: [name, count],
          );
    return Tooltip(
      message: group.name,
      excludeFromSemantics: true,
      child: AppArtworkButton(
        label: '${group.name}，${group.appearanceCount} 处出场',
        radius: radius,
        onPressed: onPressed,
        child: extent == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(aspectRatio: 1, child: artwork),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      1,
                      _captionTop,
                      1,
                      0,
                    ),
                    child: caption,
                  ),
                ],
              )
            : Row(
                spacing: 12,
                children: [
                  SizedBox.square(dimension: extent, child: artwork),
                  Expanded(child: caption),
                  Icon(
                    AppIcons.chevronRight,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 2),
                ],
              ),
      ),
    );
  }
}

class CharacterAppearanceCard extends StatefulWidget {
  const CharacterAppearanceCard({
    super.key,
    required this.appearance,
    required this.thumbnail,
    required this.chapterLabel,
    required this.showChapters,
    required this.onOpen,
    required this.onSelect,
    required this.onToggleSelection,
    required this.onAssign,
    this.onRemove,
    this.enabled = true,
    this.canOpen = true,
    this.selected = false,
    this.showMenuOnHover = false,
    this.listImageExtent,
  });

  final CharacterAppearance appearance;
  final Widget thumbnail;
  final String chapterLabel;
  final bool showChapters;
  final VoidCallback onOpen;
  final VoidCallback onSelect;
  final VoidCallback onToggleSelection;
  final VoidCallback onAssign;
  final VoidCallback? onRemove;
  final bool enabled, canOpen, selected, showMenuOnHover;
  final double? listImageExtent;

  static double captionExtent(
    TextScaler scaler, {
    required bool compact,
    required bool showChapters,
  }) {
    final lines =
        scaler.scale(compact ? 12 : 14) * 1.3 +
        (showChapters ? scaler.scale(compact ? 11 : 12) * 1.3 + 3 : 0);
    return math.max(compact ? 30 : 44, lines + 10);
  }

  @override
  State<CharacterAppearanceCard> createState() =>
      _CharacterAppearanceCardState();
}

class _CharacterAppearanceCardState extends State<CharacterAppearanceCard> {
  static const _imageRadius = BorderRadius.all(Radius.circular(10));
  bool _hovered = false;
  bool _focused = false;
  bool get _compact => widget.showMenuOnHover && widget.listImageExtent == null;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final showActions = !widget.showMenuOnHover || _hovered || _focused;
    final showCheckbox = showActions || widget.selected;
    final actions = widget.enabled
        ? IgnorePointer(
            ignoring: !showActions,
            child: Opacity(opacity: showActions ? 1 : 0, child: _menu()),
          )
        : null;
    final image = ClipRRect(
      borderRadius: _imageRadius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.thumbnail,
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.enabled ? widget.onSelect : null,
              excludeFromSemantics: true,
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: _imageRadius,
                color: widget.selected
                    ? colors.primary.withValues(alpha: .10)
                    : null,
                border: widget.selected
                    ? Border.all(color: colors.primary, width: 2)
                    : Border.all(
                        color: colors.onSurface.withValues(alpha: .12),
                      ),
              ),
            ),
          ),
          if (widget.enabled || widget.selected)
            PositionedDirectional(
              start: _compact ? 0 : null,
              end: _compact ? null : 0,
              top: 0,
              child: IgnorePointer(
                ignoring: !showCheckbox,
                child: Opacity(
                  opacity: showCheckbox ? 1 : 0,
                  child: _checkbox(colors),
                ),
              ),
            ),
          if (_compact && actions != null)
            PositionedDirectional(end: 4, bottom: 4, child: actions),
        ],
      ),
    );
    final extent = widget.listImageExtent;
    final caption = SizedBox(
      height: CharacterAppearanceCard.captionExtent(
        MediaQuery.textScalerOf(context),
        compact: _compact,
        showChapters: widget.showChapters,
      ),
      child: NavigationToolbar(
        middleSpacing: 0,
        centerMiddle: extent == null,
        middle: _pageLink(context),
        trailing: _compact ? null : actions,
      ),
    );
    final body = Material(
      type: MaterialType.transparency,
      child: extent == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: image),
                caption,
              ],
            )
          : Row(
              spacing: 4,
              children: [
                SizedBox.square(dimension: extent, child: image),
                Expanded(child: caption),
              ],
            ),
    );
    if (!widget.showMenuOnHover) return body;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: body,
      ),
    );
  }

  Widget _checkbox(ColorScheme colors) => SizedBox.square(
    dimension: _compact ? 32 : 44,
    child: FCheckbox(
      key: ValueKey('character-select-${widget.appearance.id}'),
      semanticsLabel: '选择面孔',
      value: widget.selected,
      enabled: widget.enabled,
      onChange: (_) => widget.onToggleSelection(),
      style: FCheckboxStyleDelta.delta(
        size: _compact ? 16 : 20,
        decoration: FVariants.all(
          BoxDecoration(
            shape: BoxShape.circle,
            color: widget.selected ? colors.primary : Colors.black26,
            border: Border.all(color: Colors.white, width: 1.5),
          ),
        ),
        trailingLabelStyle: FLabelStyleDelta.delta(
          childPadding: EdgeInsetsGeometryDelta.value(
            _compact
                ? const EdgeInsets.all(8)
                : const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 16),
          ),
        ),
      ),
    ),
  );

  Widget _menu() => UiMenu(
    menuAnchor: Alignment.topRight,
    childAnchor: Alignment.bottomRight,
    items: [
      UiMenuItem(
        leading: const Icon(AppIcons.person),
        child: Text(widget.appearance.groupId == null ? '指定角色' : '改归属'),
        onPressed: widget.onAssign,
      ),
      if (widget.onRemove case final remove?)
        UiMenuItem(
          leading: const Icon(AppIcons.inbox),
          child: const Text('移到待确认'),
          onPressed: remove,
        ),
    ],
    builder: (_, menu) => Tooltip(
      message: '更多操作',
      child: UiIconButton.ghost(
        size: _compact
            ? UiControlSize.compact
            : widget.showMenuOnHover
            ? UiControlSize.regular
            : UiControlSize.prominent,
        backgroundColor: _compact
            ? Theme.of(context).colorScheme.surface
            : null,
        icon: const Icon(AppIcons.more, size: 17),
        onPressed: menu.toggle,
      ),
    ),
  );

  Widget _pageLink(BuildContext context) {
    final appearance = widget.appearance;
    final theme = Theme.of(context);
    final smallLabel =
        _compact || (widget.listImageExtent == null && !widget.showChapters);
    return Tooltip(
      message: widget.canOpen ? '打开原页 · ${appearance.chapterTitle}' : '',
      child: InkWell(
        onTap: widget.canOpen ? widget.onOpen : null,
        borderRadius: const BorderRadius.all(Radius.circular(5)),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: smallLabel ? 2 : 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: widget.listImageExtent != null
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            spacing: 2,
            children: [
              Text(
                '第 ${appearance.page + 1} 页',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: smallLabel ? 12 : 14,
                  height: 1.25,
                  fontWeight: widget.selected
                      ? FontWeight.w600
                      : FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: widget.selected
                      ? theme.colorScheme.primary
                      : widget.chapterLabel.isEmpty
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.onSurface,
                ),
              ),
              if (widget.chapterLabel.isNotEmpty)
                Text(
                  widget.chapterLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: _compact ? 11 : 12,
                    height: 1.25,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

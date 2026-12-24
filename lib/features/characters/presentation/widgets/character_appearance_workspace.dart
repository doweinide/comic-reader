import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/providers/thumbnail_layout_provider.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/shortcuts/app_shortcuts.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../../library/domain/entities/comic.dart';
import '../../domain/character_models.dart';
import '../providers/character_providers.dart';
import 'character_appearance_selection.dart';
import 'character_cards.dart';
import 'character_drop_targets.dart';
import 'character_thumbnail_controls.dart';

const _pageSize = 80;
typedef _Entry = ({CharacterAppearance item, CharacterThumbnailBatch batch});
typedef _PageRequest = ({int comicId, int? groupId, int pages});
typedef _AlbumPages = ({
  List<_Entry> entries,
  List<int> ids,
  Set<int> available,
  List<CharacterAppearanceQuery> failures,
  bool loading,
  bool full,
});

// Only recompute the selection order when a page changes, never on pointer moves.
final _albumPages = Provider.autoDispose.family<_AlbumPages, _PageRequest>((
  ref,
  request,
) {
  final entries = <_Entry>[];
  final available = <int>{};
  final failures = <CharacterAppearanceQuery>[];
  var loading = false;
  var full = false;
  for (var page = 0; page < request.pages; page++) {
    final query = (
      comicId: request.comicId,
      groupId: request.groupId,
      unassignedOnly: request.groupId == null,
      limit: _pageSize,
      offset: page * _pageSize,
    );
    final result = ref.watch(characterAppearancesProvider(query));
    loading |= result.isLoading;
    if (result.hasError) failures.add(query);
    final items = result.valueOrNull;
    full = items?.length == _pageSize;
    if (items == null || items.isEmpty) continue;
    final batch = CharacterThumbnailBatch(items);
    // Live updates can briefly place a moved face in two successive pages.
    for (final item in items) {
      if (available.add(item.id)) entries.add((item: item, batch: batch));
    }
  }
  return (
    entries: entries,
    ids: available.toList(growable: false),
    available: available,
    failures: failures,
    loading: loading,
    full: full,
  );
});

/// One workspace for reviewing unassigned faces and correcting a role's cast.
class CharacterAppearanceWorkspace extends ConsumerStatefulWidget {
  const CharacterAppearanceWorkspace({
    super.key,
    required this.comicId,
    required this.comicTitle,
    required this.frame,
    required this.groupId,
    required this.totalCount,
    this.groupHeader,
    required this.groups,
    required this.enabled,
    required this.canOpen,
    required this.horizontalPadding,
    required this.onOpen,
    required this.onOpenGroup,
    required this.onPickRole,
    required this.onMove,
  });

  final int comicId;
  final String comicTitle;
  final Widget Function(Widget? actions, Widget content) frame;
  final int? groupId;
  final int totalCount;
  final Widget? groupHeader;
  final List<CharacterGroup> groups;
  final bool enabled, canOpen;
  final double horizontalPadding;
  final ValueChanged<CharacterAppearance> onOpen;
  final ValueChanged<int?> onOpenGroup;
  final Future<bool> Function(List<int> ids) onPickRole;
  final Future<bool> Function(List<int> ids, int? targetId) onMove;

  @override
  ConsumerState<CharacterAppearanceWorkspace> createState() =>
      _CharacterAppearanceWorkspaceState();
}

class _CharacterAppearanceWorkspaceState
    extends ConsumerState<CharacterAppearanceWorkspace>
    with SingleTickerProviderStateMixin {
  final _selection = CharacterAppearanceSelection();
  final _focus = FocusNode(debugLabel: 'character appearance selection');
  final _viewport = GlobalKey();
  final _gridAction = GlobalKey();
  final _scroll = ScrollController();
  late final Ticker _boxScroll;
  int _pageCount = 1;
  List<_Entry>? _previousEntries;
  bool _showChapters = false;
  bool _canAppend = false;
  _Marquee? _marquee;
  PointerDeviceKind? _selectionDevice;
  ({int sourceId, List<int> ids})? _drag;
  bool _dragCancelled = false;

  bool get _canSelect => widget.enabled && _drag == null;
  bool _selectionModifier(AppShortcut action) => AppShortcutScope.of(
    context,
  ).matchesModifiers(action, Theme.of(context).platform, allowExtra: true);

  @override
  void initState() {
    super.initState();
    _boxScroll = createTicker(_scrollWhileBoxSelecting);
  }

  @override
  void didUpdateWidget(CharacterAppearanceWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.comicTitle != oldWidget.comicTitle) _previousEntries = null;
  }

  @override
  void dispose() {
    _boxScroll.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gallery = CharacterThumbnailGallery.appearances;
    final list = gallery.usesList(ref);
    final scale = ref.watch(thumbnailScaleProvider(gallery.scaleKey));
    final fitWidthPreference = thumbnailFitWidthProvider(gallery.scaleKey);
    final fitWidth = ref.watch(fitWidthPreference);
    void cancelBox() {
      if (_marquee case final box?) _endBox(box.pointer, cancel: true);
    }

    ref.listen(thumbnailLayoutProvider(gallery.layoutKey), (_, _) {
      cancelBox();
    });
    ref.listen(thumbnailScaleProvider(gallery.scaleKey), (_, _) {
      cancelBox();
    });
    ref.listen(fitWidthPreference, (_, _) {
      cancelBox();
    });

    final pages = ref.watch(
      _albumPages((
        comicId: widget.comicId,
        groupId: widget.groupId,
        pages: _pageCount,
      )),
    );
    final ids = pages.ids;
    final errors = pages.failures;
    final ready = !pages.loading && errors.isEmpty;
    if (!identical(_previousEntries, pages.entries)) {
      if (ready) _selection.retain(pages.available);
      _showChapters = pages.entries.any(
        (entry) => _chapterLabel(entry.item).isNotEmpty,
      );
      _previousEntries = pages.entries;
    }
    _canAppend =
        ready && pages.full && _pageCount * _pageSize < widget.totalCount;

    Widget withShortcuts(Widget child) => Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: (_, event) => _handleShortcut(event, ids),
      child: child,
    );
    Widget content(
      BuildContext context,
      BoxConstraints constraints,
      bool desktop,
    ) {
      final short = constraints.maxHeight < 240;
      final grid = Expanded(
        key: const ValueKey('character-appearance-grid-slot'),
        child: _grid(
          pages.entries,
          ids,
          list: list,
          scale: scale,
          fitWidth: fitWidth,
          showRoleRail: desktop,
          loading: pages.loading,
          showChapters: _showChapters,
          retry: errors.isEmpty
              ? null
              : () {
                  for (final query in errors) {
                    ref.invalidate(characterAppearancesProvider(query));
                  }
                },
        ),
      );
      final header = widget.groupHeader == null
          ? null
          : Padding(
              padding: EdgeInsets.fromLTRB(
                widget.horizontalPadding,
                12,
                widget.horizontalPadding,
                0,
              ),
              child: widget.groupHeader,
            );
      if (desktop) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: withShortcuts(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [?header, grid],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: VerticalDivider(
                width: 1,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: .08),
              ),
            ),
            _roleRail(constraints.maxWidth, short: short),
          ],
        );
      }
      final toolbar = ids.isEmpty
          ? null
          : _mobileActions(context, ids, short: short);
      final boundedToolbar = toolbar != null && constraints.maxHeight < 140
          ? ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: constraints.maxHeight * .55,
              ),
              child: SingleChildScrollView(primary: false, child: toolbar),
            )
          : toolbar;
      final bottom =
          !short && MediaQuery.orientationOf(context) == Orientation.portrait;
      return withShortcuts(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?header,
            if (bottom) grid,
            if (boundedToolbar != null) ...[
              if (bottom) const Divider(height: 1),
              boundedToolbar,
              if (!bottom) const Divider(height: 1),
            ],
            if (!bottom) grid,
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, viewport) {
        final desktop = viewport.maxWidth >= 820;
        final actions =
            desktop && ids.isNotEmpty && (widget.enabled || !_selection.isEmpty)
            ? _desktopActions(context, ids, viewport.maxWidth)
            : null;
        return widget.frame(
          actions,
          PersistentThumbnailResizeRegion(
            storageKey: gallery.scaleKey,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return content(context, constraints, desktop);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _roleRail(double width, {required bool short}) => Padding(
    padding: EdgeInsetsDirectional.only(
      start: 10,
      end: math.max(0, widget.horizontalPadding - 14),
      top: short ? 4 : 8,
      bottom: short ? 4 : 16,
    ),
    child: SizedBox(
      width: (width * .24).clamp(216.0, 284.0),
      child: CharacterDropTargets(
        groups: widget.groups,
        enabled: widget.enabled && !_dragCancelled,
        hasSelection: !_selection.isEmpty,
        showReviewTarget: widget.groupId != null,
        onAssignSelection: (targetId) {
          if (_canSelect) {
            _move(_selection.ids.toList(), targetId);
          }
        },
        onOpenGroup: (targetId) {
          if (_drag == null) widget.onOpenGroup(targetId);
        },
        onDrop: (ids, targetId) {
          if (identical(ids, _drag?.ids) && !_dragCancelled) {
            _move(ids, targetId);
          }
        },
      ),
    ),
  );

  Widget _desktopActions(BuildContext context, List<int> ids, double width) {
    final shortcuts = AppShortcutScope.of(context);
    final platform = Theme.of(context).platform;
    String shortcut(AppShortcut action) => shortcuts.labelFor(action, platform);
    final small = width < MediaQuery.textScalerOf(context).scale(760);
    final canAssign = _canSelect && !_selection.isEmpty;
    return Row(
      key: const ValueKey('character-selection-toolbar'),
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (_selection.isEmpty)
          Tooltip(
            message:
                '全选已加载的 ${ids.length} 张面孔\n${shortcut(AppShortcut.characterToggleSelection)} 切换选择 · ${shortcut(AppShortcut.characterExtendSelection)} 连选 · 空白处拖动框选',
            child: UiButton.ghost(
              size: UiControlSize.compact,
              leading: const Icon(AppIcons.selectAll, size: 16),
              onPressed: _canSelect
                  ? () {
                      _focus.requestFocus();
                      setState(() => _selection.selectAll(ids));
                    }
                  : null,
              child: const Text('全选已加载'),
            ),
          )
        else ...[
          _selectionCount(context),
          Tooltip(
            message: '取消选择 · ${shortcut(AppShortcut.characterCancelSelection)}',
            child: UiIconButton.ghost(
              size: UiControlSize.compact,
              icon: const Icon(AppIcons.close, size: 15),
              onPressed: canAssign ? () => setState(_selection.clear) : null,
            ),
          ),
          if (small)
            Tooltip(
              message: '指定角色',
              child: UiIconButton(
                key: const ValueKey('character-assign-selection'),
                size: UiControlSize.compact,
                icon: const Icon(AppIcons.person),
                onPressed: canAssign
                    ? () => _pickRole(_selection.ids.toList())
                    : null,
              ),
            )
          else
            _assignButton(UiControlSize.compact, UiControlSize.compact.extent),
          _menu(ids, desktop: true, height: UiControlSize.compact.extent),
        ],
      ],
    );
  }

  Widget _selectionCount(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: '已选 '),
          TextSpan(
            text: '${_selection.ids.length}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const TextSpan(text: ' 项'),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );

  Widget _assignButton(UiControlSize size, double height) => UiButton(
    key: const ValueKey('character-assign-selection'),
    borderRadius: BorderRadius.circular(height / 2),
    size: size,
    height: height,
    enabled: _canSelect && !_selection.isEmpty,
    onPressed: () => _pickRole(_selection.ids.toList()),
    child: const Text('指定角色', maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  Widget _menu(List<int> ids, {required bool desktop, required double height}) {
    final size = desktop ? UiControlSize.compact : UiControlSize.prominent;
    final count = _selection.ids.length;
    final canEdit = _canSelect && ids.isNotEmpty;
    final canAssign = canEdit && count > 0;
    return UiMenu(
      menuAnchor: desktop ? Alignment.bottomRight : Alignment.topRight,
      childAnchor: desktop ? Alignment.topRight : Alignment.bottomRight,
      items: [
        UiMenuItem(
          key: const ValueKey('character-select-all'),
          enabled: count < ids.length,
          leading: const Icon(AppIcons.selectAll),
          child: const Text('全选已加载'),
          onPressed: () => setState(() => _selection.selectAll(ids)),
        ),
        UiMenuItem(
          enabled: canAssign,
          leading: const Icon(AppIcons.deselect),
          child: const Text('取消选择'),
          onPressed: () => setState(_selection.clear),
        ),
        if (widget.groupId != null)
          UiMenuItem(
            enabled: canAssign,
            dividerBefore: true,
            leading: const Icon(AppIcons.inbox),
            child: const Text('移到待确认'),
            onPressed: () => _move(_selection.ids.toList(), null),
          ),
      ],
      builder: (_, menu) => Tooltip(
        message: '选择操作',
        child: UiIconButton.ghost(
          key: const ValueKey('character-selection-actions'),
          size: size,
          height: height,
          icon: const Icon(AppIcons.more, size: 18),
          onPressed: canEdit ? menu.toggle : null,
        ),
      ),
    );
  }

  Widget _mobileActions(
    BuildContext context,
    List<int> ids, {
    required bool short,
  }) {
    const size = UiControlSize.prominent;
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final height = math.max(size.extent, scaler.scale(18) + 12);
    final count = _selection.ids.length;
    final countLabel = count > 0
        ? _selectionCount(context)
        : Text(
            widget.enabled ? '点选面孔' : '浏览面孔',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
    return Padding(
      key: const ValueKey('character-selection-toolbar'),
      padding: EdgeInsets.symmetric(
        horizontal: widget.horizontalPadding,
        vertical: short ? 2 : 8,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final separateCount = !short && width < scaler.scale(106) + 124;
          final controls = Row(
            spacing: 4,
            children: [
              if (separateCount)
                const Spacer()
              else
                Expanded(child: countLabel),
              if (width >= scaler.scale(208) + 96 ||
                  (count == 0 && width >= scaler.scale(150) + 90))
                UiButton.ghost(
                  key: const ValueKey('character-browse-roles'),
                  size: size,
                  height: height,
                  onPressed: _browseRoles,
                  child: const Text('已确认角色'),
                )
              else
                Tooltip(
                  message: '已确认角色',
                  child: UiIconButton.ghost(
                    key: const ValueKey('character-browse-roles'),
                    size: size,
                    height: height,
                    icon: const Icon(AppIcons.contactRound, size: 18),
                    onPressed: _browseRoles,
                  ),
                ),
              if (count > 0)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width * .55),
                  child: _assignButton(size, height),
                ),
              _menu(ids, desktop: false, height: height),
            ],
          );
          if (!separateCount) return controls;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 2,
            children: [countLabel, controls],
          );
        },
      ),
    );
  }

  Future<void> _browseRoles() async {
    final comicId = widget.comicId;
    final groupId = widget.groupId;
    final providers = ProviderScope.containerOf(context, listen: false);
    final result = await showUiDialog<({int? groupId})>(
      context: context,
      builder: (sheetContext) => UiDialog.custom(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .66,
          child: UncontrolledProviderScope(
            container: providers,
            child: Consumer(
              builder: (context, ref, _) {
                final groups = ref.watch(characterGroupsProvider(comicId));
                return groups.when(
                  skipLoadingOnReload: true,
                  loading: () => const Center(child: UiLoading()),
                  error: (_, _) => const Center(child: Text('角色读取失败')),
                  data: (groups) => CharacterDropTargets(
                    key: const ValueKey('character-role-browser'),
                    groups: [
                      for (final group in groups)
                        if (group.id != groupId) group,
                    ],
                    showReviewTarget: groupId != null,
                    onOpenGroup: (id) =>
                        Navigator.pop(sheetContext, (groupId: id)),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    if (mounted && result != null) widget.onOpenGroup(result.groupId);
  }

  // The tail is laid out inside the scroll cache, even if the first page
  // cannot fill a large viewport. Never mutate the widget tree during layout.
  Widget _pageTail() => SliverLayoutBuilder(
    builder: (_, constraints) {
      if (constraints.remainingCacheExtent > 0) {
        final current = _pageCount;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              !_canAppend ||
              current != _pageCount ||
              !_scroll.hasClients) {
            return;
          }
          final position = _scroll.position;
          if (position.extentAfter > position.viewportDimension) return;
          setState(() => _pageCount++);
        });
      }
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    },
  );

  Widget _grid(
    List<_Entry> items,
    List<int> ids, {
    required bool list,
    required double scale,
    required bool fitWidth,
    required bool showRoleRail,
    required bool loading,
    required bool showChapters,
    required VoidCallback? retry,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.max(
        0.0,
        constraints.maxWidth - 2 * widget.horizontalPadding,
      );
      final scaler = MediaQuery.textScalerOf(context);
      final gap = showRoleRail ? 16.0 : 12.0;
      // Share one immutable selection snapshot among all drag sources.
      late final selectedIds = _selection.ids.toList(growable: false);
      // Leave space for the touch menu next to chapter titles or large text.
      final wideCaption = showChapters || scaler.scale(14) > 16;
      final minTileWidth = showRoleRail
          ? 84.0
          : wideCaption
          ? 112.0
          : 96.0;
      final preferredWidth = showRoleRail
          ? 106.0
          : wideCaption
          ? 136.0
          : 108.0;
      final defaultColumns = math.max(
        1,
        ((width + gap) / (preferredWidth + gap)).floor(),
      );
      final defaultTileWidth =
          (width - gap * (defaultColumns - 1)) / defaultColumns;
      final (columns: columns, tileWidth: cellWidth) = list || width == 0
          ? (columns: 1, tileWidth: width)
          : scaleThumbnailGrid(
              width: width,
              defaultTileWidth: defaultTileWidth,
              gap: gap,
              scale: math.max(scale, minTileWidth / defaultTileWidth),
              fitWidth: fitWidth,
            );
      final layout = _AppearanceGridLayout(
        contentWidth: width,
        height: constraints.maxHeight,
        columns: columns,
        cellWidth: cellWidth,
        captionHeight: CharacterAppearanceCard.captionExtent(
          scaler,
          compact: showRoleRail && !list,
          showChapters: showChapters,
        ),
        listImageExtent: list ? math.min(width * .44, 84 * scale) : null,
        horizontalPadding: widget.horizontalPadding,
        verticalPadding: showRoleRail ? 20 : 14,
        gap: gap,
        direction: Directionality.of(context),
      );
      final box = _marquee;
      final colors = Theme.of(context).colorScheme;
      final visibleBox = box == null || !box.active
          ? null
          : box.rect
                .shift(Offset(0, -_scroll.offset))
                .intersect(Offset.zero & constraints.biggest);

      return Listener(
        key: _viewport,
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) => _beginBox(event, layout, ids),
        onPointerMove: _updateBox,
        onPointerUp: (event) => _endBox(event.pointer, cancel: !_canSelect),
        onPointerCancel: (event) => _endBox(event.pointer, cancel: true),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomScrollView(
              key: const ValueKey('character-appearance-grid'),
              controller: _scroll,
              scrollCacheExtent: thumbnailGalleryCacheExtent,
              slivers: [
                SliverPadding(
                  padding: layout.padding,
                  sliver: SliverGrid.builder(
                    gridDelegate: layout.delegate,
                    itemCount: items.length,
                    itemBuilder: (_, index) {
                      final entry = items[index];
                      final item = entry.item;
                      return _AppearanceTile(
                        key: ValueKey('character-appearance-${item.id}'),
                        entry: entry,
                        builder: (thumbnail) => _card(
                          item,
                          ids,
                          thumbnail: thumbnail,
                          selectedIds:
                              showRoleRail && _selection.ids.contains(item.id)
                              ? selectedIds
                              : null,
                          canDrag: showRoleRail,
                          showChapters: showChapters,
                          listImageExtent: layout.rowImageExtent,
                        ),
                      );
                    },
                  ),
                ),
                if (items.isEmpty && !loading && retry == null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 12,
                          children: [
                            Icon(
                              widget.groupId == null
                                  ? AppIcons.circleCheck
                                  : AppIcons.image,
                              size: 38,
                              color: colors.onSurfaceVariant,
                            ),
                            Text(
                              widget.groupId == null
                                  ? '没有待确认的面孔'
                                  : '这个角色还没有出场画面',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: colors.onSurfaceVariant),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (loading || retry != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Center(
                        child: loading
                            ? const UiLoading()
                            : UiButton.secondary(
                                key: _gridAction,
                                onPressed: retry,
                                child: const Text('读取失败，点击重试'),
                              ),
                      ),
                    ),
                  )
                else if (_canAppend)
                  _pageTail(),
              ],
            ),
            if (visibleBox != null && !visibleBox.isEmpty)
              Positioned.fromRect(
                rect: visibleBox,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: .13),
                      border: Border.all(color: colors.primary),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  String _chapterLabel(CharacterAppearance item) {
    final title = Comic.displayName(item.chapterTitle).trim();
    return title == widget.comicTitle.trim() ? '' : title;
  }

  Widget _card(
    CharacterAppearance item,
    List<int> orderedIds, {
    required Widget thumbnail,
    required List<int>? selectedIds,
    required bool canDrag,
    required bool showChapters,
    required double? listImageExtent,
  }) {
    final selected = _selection.ids.contains(item.id);
    final card = CharacterAppearanceCard(
      appearance: item,
      thumbnail: thumbnail,
      chapterLabel: _chapterLabel(item),
      showChapters: showChapters,
      showMenuOnHover: canDrag,
      listImageExtent: listImageExtent,
      selected: selected,
      enabled: _canSelect,
      canOpen: widget.canOpen && _drag == null,
      onSelect: () => _selectItem(item.id, orderedIds),
      onToggleSelection: () {
        _focus.requestFocus();
        setState(() => _selection.toggle(item.id));
      },
      onOpen: () => widget.onOpen(item),
      onAssign: () => _pickRole([item.id]),
      onRemove: widget.groupId == null ? null : () => _move([item.id], null),
    );
    if (!canDrag) return card;
    final payload = selectedIds ?? [item.id];
    final feedback = Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(10),
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: SizedBox.square(dimension: 34, child: thumbnail),
            ),
            Text('${payload.length} 张面孔'),
          ],
        ),
      ),
    );
    Widget draggable({required bool touch, required Widget child}) =>
        _AppearanceDraggable(
          touch: touch,
          canStart: () => _canSelect && _marquee == null,
          data: payload,
          maxSimultaneousDrags: _canSelect ? 1 : 0,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () {
            _focus.requestFocus();
            setState(() {
              if (!selected) _selection.selectOnly(item.id);
              _drag = (sourceId: item.id, ids: payload);
            });
          },
          onDragCompleted: () => _finishDrag(item.id),
          onDraggableCanceled: (_, _) => _finishDrag(item.id),
          feedback: feedback,
          child: child,
        );
    return draggable(touch: false, child: draggable(touch: true, child: card));
  }

  void _finishDrag(int sourceId) {
    if (!mounted || _drag?.sourceId != sourceId) return;
    setState(() {
      _drag = null;
      _dragCancelled = false;
    });
  }

  void _selectItem(int id, List<int> orderedIds) {
    if (!_canSelect) return;
    _focus.requestFocus();
    final toggle = _selectionModifier(AppShortcut.characterToggleSelection);
    final extend = _selectionModifier(AppShortcut.characterExtendSelection);
    setState(() {
      if (extend) {
        _selection.selectRange(id, orderedIds, additive: toggle);
      } else if (toggle || _selectionDevice == PointerDeviceKind.touch) {
        _selection.toggle(id);
      } else {
        _selection.selectOnly(id);
      }
    });
  }

  KeyEventResult _handleShortcut(KeyEvent event, List<int> ids) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final settings = AppShortcutScope.of(context);
    final platform = Theme.of(context).platform;
    if (settings.matchesKey(
      AppShortcut.characterCancelSelection,
      event,
      platform,
    )) {
      if (_marquee case final box?) {
        _endBox(box.pointer, cancel: true);
      } else if (_drag != null || !_selection.isEmpty) {
        setState(() {
          _dragCancelled = _drag != null;
          _selection.clear();
        });
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (_canSelect &&
        settings.matchesKey(AppShortcut.characterSelectAll, event, platform)) {
      setState(() => _selection.selectAll(ids));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _pickRole(List<int> ids) async {
    if (_canSelect && await widget.onPickRole(ids)) _forget(ids);
  }

  Future<void> _move(List<int> ids, int? targetId) async {
    if (widget.enabled &&
        ids.isNotEmpty &&
        await widget.onMove(ids, targetId)) {
      _forget(ids);
    }
  }

  void _forget(List<int> moved) {
    if (mounted) {
      setState(
        () => _selection.retain(_selection.ids.difference(moved.toSet())),
      );
    }
  }

  void _beginBox(
    PointerDownEvent event,
    _AppearanceGridLayout layout,
    List<int> ids,
  ) {
    _selectionDevice = event.kind;
    _focus.requestFocus();
    if (!_canSelect ||
        _marquee != null ||
        ids.isEmpty ||
        event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryMouseButton) {
      return;
    }
    final local = _localPosition(event.position);
    final origin = local.translate(0, _scroll.offset);
    final action = _gridAction.currentContext?.findRenderObject();
    if ((action is RenderBox &&
            action.hasSize &&
            (Offset.zero & action.size).contains(
              action.globalToLocal(event.position),
            )) ||
        layout
            .indicesOverlapping(origin & const Size(1, 1), ids.length)
            .isNotEmpty) {
      return;
    }
    _marquee = _Marquee(
      pointer: event.pointer,
      start: origin,
      position: local,
      layout: layout,
      orderedIds: ids,
      baseline: _selection.ids.toSet(),
      toggle: _selectionModifier(AppShortcut.characterToggleSelection),
      additive: _selectionModifier(AppShortcut.characterExtendSelection),
    );
  }

  void _updateBox(PointerMoveEvent event) {
    final box = _marquee;
    if (box == null || box.pointer != event.pointer) return;
    if (!_canSelect) {
      _endBox(event.pointer, cancel: true);
      return;
    }
    box.position = _localPosition(event.position);
    if (!box.active &&
        (box.position.translate(0, _scroll.offset) - box.start).distance < 5) {
      return;
    }
    box.active = true;
    _previewBox(box);
    final nearEdge = _edgeScrollSpeed(box.position.dy) != 0;
    if (nearEdge && !_boxScroll.isActive) {
      box.lastTick = Duration.zero;
      _boxScroll.start();
    } else if (!nearEdge && _boxScroll.isActive) {
      _boxScroll.stop();
    }
  }

  void _previewBox(_Marquee box) {
    final view = _viewport.currentContext!.findRenderObject()! as RenderBox;
    final point = Offset(
      box.position.dx.clamp(0.0, view.size.width),
      box.position.dy.clamp(0.0, view.size.height) + _scroll.offset,
    );
    box.rect = Rect.fromPoints(box.start, point);
    final matches = {
      for (final index in box.layout.indicesOverlapping(
        box.rect,
        box.orderedIds.length,
      ))
        box.orderedIds[index],
    };
    setState(() {
      _selection.replace(
        box.toggle
            ? {
                ...box.baseline.difference(matches),
                ...matches.difference(box.baseline),
              }
            : box.additive
            ? {...box.baseline, ...matches}
            : matches,
      );
    });
  }

  void _endBox(int pointer, {bool cancel = false}) {
    final box = _marquee;
    if (box == null || box.pointer != pointer) return;
    _boxScroll.stop();
    setState(() {
      _marquee = null;
      if (cancel) {
        _selection.replace(box.baseline);
      } else if (!box.active && !box.toggle && !box.additive) {
        _selection.clear();
      }
    });
  }

  Offset _localPosition(Offset position) {
    final view = _viewport.currentContext!.findRenderObject()! as RenderBox;
    return view.globalToLocal(position);
  }

  double _edgeScrollSpeed(double y) {
    const edge = 36.0;
    final height = _scroll.position.viewportDimension;
    if (y < edge) return -((edge - y) / edge).clamp(0.0, 1.0) * 520;
    if (y > height - edge) {
      return ((y - height + edge) / edge).clamp(0.0, 1.0) * 520;
    }
    return 0;
  }

  void _scrollWhileBoxSelecting(Duration elapsed) {
    final box = _marquee;
    if (box == null || !_scroll.hasClients) return;
    if (!_canSelect) {
      _endBox(box.pointer, cancel: true);
      return;
    }
    final seconds =
        (elapsed - box.lastTick).inMicroseconds /
        Duration.microsecondsPerSecond;
    box.lastTick = elapsed;
    final position = _scroll.position;
    final next = (_scroll.offset + _edgeScrollSpeed(box.position.dy) * seconds)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (next == _scroll.offset) return;
    _scroll.jumpTo(next);
    _previewBox(box);
  }
}

/// Share the query between mounted cards in a batch. Tiles passed during a
/// fast fling need neither a thumbnail query nor selection/drag controls.
class _AppearanceTile extends ConsumerStatefulWidget {
  const _AppearanceTile({
    super.key,
    required this.entry,
    required this.builder,
  });

  final _Entry entry;
  final Widget Function(Widget thumbnail) builder;

  @override
  ConsumerState<_AppearanceTile> createState() => _AppearanceTileState();
}

class _AppearanceTileState extends ConsumerState<_AppearanceTile> {
  late bool _ready = _shouldLoad();

  bool _shouldLoad() {
    if (!deferThumbnailLoading(context)) return true;
    onThumbnailReady(context, () => setState(() => _ready = true));
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    final provider = characterAppearanceThumbnailsProvider(widget.entry.batch);
    final images = ref.watch(provider);
    if (images.hasError && !images.hasValue) {
      return Center(
        child: Tooltip(
          message: '缩略图读取失败，点击重试',
          child: UiIconButton.ghost(
            icon: const Icon(AppIcons.refresh),
            onPressed: () => ref.invalidate(provider),
          ),
        ),
      );
    }
    return widget.builder(
      CharacterThumbnail(bytes: images.valueOrNull?[widget.entry.item.id]),
    );
  }
}

class _AppearanceGridLayout {
  _AppearanceGridLayout({
    required this.contentWidth,
    required double height,
    required this.columns,
    required this.cellWidth,
    required this.captionHeight,
    required this.listImageExtent,
    required this.horizontalPadding,
    required this.verticalPadding,
    required this.gap,
    required this.direction,
  }) : maxRowHeight = math.max(
         captionHeight + 48,
         height - verticalPadding * 2,
       );

  final int columns;
  final double contentWidth, cellWidth, maxRowHeight, captionHeight;
  final double? listImageExtent;
  final double horizontalPadding, verticalPadding, gap;
  final TextDirection direction;

  EdgeInsetsDirectional get padding => EdgeInsetsDirectional.fromSTEB(
    horizontalPadding,
    verticalPadding,
    horizontalPadding +
        math.max(0.0, contentWidth - columns * cellWidth - (columns - 1) * gap),
    verticalPadding,
  );

  double get rowHeight => math.min(switch (listImageExtent) {
    final extent? => math.max(extent, captionHeight),
    null => cellWidth + captionHeight,
  }, maxRowHeight);
  double? get rowImageExtent =>
      listImageExtent == null ? null : math.min(listImageExtent!, rowHeight);

  SliverGridDelegate get delegate => SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    mainAxisSpacing: gap,
    crossAxisSpacing: gap,
    mainAxisExtent: rowHeight,
  );

  Iterable<int> indicesOverlapping(Rect rect, int count) sync* {
    if (rect.isEmpty || count == 0) return;
    final stride = rowHeight + gap;
    final firstRow = math.max(
      0,
      ((rect.top - verticalPadding) / stride).floor(),
    );
    final lastRow = math.min(
      (count - 1) ~/ columns,
      ((rect.bottom - verticalPadding) / stride).floor(),
    );
    for (var row = firstRow; row <= lastRow; row++) {
      for (var column = 0; column < columns; column++) {
        final index = row * columns + column;
        if (index >= count) break;
        final columnOffset = column * (cellWidth + gap);
        final left = direction == TextDirection.rtl
            ? contentWidth - cellWidth - columnOffset
            : columnOffset;
        final cell = Rect.fromLTWH(
          horizontalPadding + left,
          verticalPadding + row * stride,
          cellWidth,
          rowHeight,
        );
        if (rect.overlaps(cell)) yield index;
      }
    }
  }
}

class _Marquee {
  _Marquee({
    required this.pointer,
    required this.start,
    required this.position,
    required this.layout,
    required this.orderedIds,
    required this.baseline,
    required this.toggle,
    required this.additive,
  });

  final int pointer;
  final Offset start;
  final _AppearanceGridLayout layout;
  final List<int> orderedIds;
  final Set<int> baseline;
  final bool toggle, additive;
  Offset position;
  bool active = false;
  Rect rect = Rect.zero;
  Duration lastTick = Duration.zero;
}

class _AppearanceDraggable extends Draggable<List<int>> {
  const _AppearanceDraggable({
    required this.touch,
    required this.canStart,
    required super.data,
    required super.maxSimultaneousDrags,
    required super.dragAnchorStrategy,
    required super.onDragStarted,
    required super.onDragCompleted,
    required super.onDraggableCanceled,
    required super.feedback,
    required super.child,
  }) : super(allowedButtonsFilter: _primaryOnly);

  final bool touch;
  final bool Function() canStart;

  static bool _primaryOnly(int buttons) => buttons == kPrimaryButton;

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) {
    final recognizer = touch
        ? DelayedMultiDragGestureRecognizer(
            delay: const Duration(milliseconds: 350),
            allowedButtonsFilter: allowedButtonsFilter,
            supportedDevices: {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
          )
        : ImmediateMultiDragGestureRecognizer(
            allowedButtonsFilter: allowedButtonsFilter,
            supportedDevices: {PointerDeviceKind.mouse},
          );
    return recognizer
      ..onStart = (position) => canStart() ? onStart(position) : null;
  }
}

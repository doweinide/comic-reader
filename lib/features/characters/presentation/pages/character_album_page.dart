import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/route_names.dart';
import '../../../../shared/providers/thumbnail_scale_provider.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_toast.dart';
import '../../../../shared/widgets/app_section_tab.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/thumbnail_gallery_layout.dart';
import '../../../../shared/widgets/thumbnail_resize_region.dart';
import '../../../../shared/widgets/thumbnail_size_control.dart';
import '../../../files/presentation/providers/privacy_providers.dart';
import '../../../library/domain/entities/comic.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../../library/presentation/providers/scan_controller.dart';
import '../../../reader/presentation/providers/reader_controller.dart';
import '../../../reader/presentation/providers/reader_cache_providers.dart';
import '../../application/character_analysis_controller.dart';
import '../../domain/character_models.dart';
import '../providers/character_providers.dart';
import '../widgets/character_album_bar.dart';
import '../widgets/character_appearance_workspace.dart';
import '../widgets/character_cards.dart';
import '../widgets/character_dialogs.dart';
import '../widgets/character_search_field.dart';
import '../widgets/character_thumbnail_controls.dart';

/// A single comic's cast. Navigation never starts a download or analysis.
class CharacterAlbumPage extends ConsumerStatefulWidget {
  const CharacterAlbumPage({super.key, required this.comicId});
  final int comicId;

  @override
  ConsumerState<CharacterAlbumPage> createState() => _CharacterAlbumPageState();
}

class _CharacterAlbumPageState extends ConsumerState<CharacterAlbumPage> {
  static const _modelHint = '首次使用需下载约 155 MiB 模型，之后可离线识别。';
  static const _shortBodyHeight = 320.0;

  late final CharacterAnalysisController _analysis;
  int? _groupId;
  bool _review = false;
  bool _saving = false;
  bool _searchOpen = false;
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter(String query) {
    if (query != _query) setState(() => _query = query);
  }

  bool get _searchActive => _searchOpen || _query.isNotEmpty;
  bool get _atRoot => _groupId == null && !_review && !_searchActive;

  void _resetSearch() {
    _searchOpen = false;
    _query = '';
    _search.clear();
  }

  @override
  void initState() {
    super.initState();
    _analysis = ref.read(characterAnalysisProvider.notifier);
  }

  @override
  void didUpdateWidget(covariant CharacterAlbumPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.comicId != widget.comicId) {
      _groupId = null;
      _review = false;
      _resetSearch();
    }
  }

  void _select(int? groupId, {bool review = false}) => setState(() {
    _resetSearch();
    _groupId = groupId;
    _review = review;
  });

  void _back() {
    if (_searchActive) {
      setState(_resetSearch);
    } else if (_groupId != null || _review) {
      _select(null);
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.comicDetailPath(widget.comicId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final comic = ref.watch(comicByIdProvider(widget.comicId));
    final unlocked = ref.watch(privacyFolderUnlockedProvider);
    ref.listen(privacyFolderUnlockedProvider, (_, unlocked) {
      if (!unlocked && comic.valueOrNull?.isPrivate == true) _select(null);
    });
    return PopScope(
      canPop: _atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_atRoot) _back();
      },
      child: comic.when(
        loading: () => _scaffold(const Center(child: UiLoading())),
        error: (_, _) => _scaffold(
          _error(
            '漫画信息读取失败',
            () => ref.invalidate(comicByIdProvider(widget.comicId)),
          ),
        ),
        data: (book) {
          if (book == null) {
            return _scaffold(const Center(child: Text('漫画已被移除')));
          }
          if (book.isPrivate && !unlocked) {
            return _scaffold(
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('请先在隐私文件夹中解锁这本漫画'),
                ),
              ),
            );
          }
          return _album(book);
        },
      ),
    );
  }

  Widget _scaffold(Widget body) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: _back),
      title: const Text('角色相册'),
      actions: const [AppHeaderControls()],
    ),
    body: AppPageBody(horizontalPadding: 0, child: body),
  );

  Widget _album(Comic comic) {
    final groupsProvider = characterGroupsProvider(widget.comicId);
    final groups = ref.watch(groupsProvider);
    ref.listen(groupsProvider, (_, next) {
      final groupId = _groupId;
      final items = next.asData?.value;
      if (groupId != null &&
          items != null &&
          !items.any((group) => group.id == groupId)) {
        _select(null);
      }
    });
    final unassigned = ref.watch(
      characterUnassignedCountProvider(widget.comicId),
    );
    final scanState = ref.watch(
      characterAnalysisProvider.select(
        (state) => (
          busy: state.busy,
          idle:
              state.comicId != comic.id ||
              state.phase == CharacterAnalysisPhase.idle,
        ),
      ),
    );
    final missing =
        ref
            .watch(missingComicSourcesProvider)
            .valueOrNull
            ?.contains(widget.comicId) ??
        false;
    return groups.when(
      skipLoadingOnReload: true,
      loading: () => _scaffold(const Center(child: UiLoading())),
      error: (_, _) =>
          _scaffold(_error('角色相册读取失败', () => ref.invalidate(groupsProvider))),
      data: (items) {
        final selected = items.where((g) => g.id == _groupId).firstOrNull;
        final busy = scanState.busy || _saving;
        final reviewCount = unassigned.valueOrNull ?? 0;
        final hasResults = items.isNotEmpty || reviewCount > 0;
        final firstUse =
            !missing &&
            !busy &&
            scanState.idle &&
            items.isEmpty &&
            unassigned.valueOrNull == 0;
        return LayoutBuilder(
          builder: (context, constraints) {
            final insets = MediaQuery.paddingOf(context);
            final width = math.max(
              0.0,
              constraints.maxWidth - insets.horizontal,
            );
            final short =
                constraints.maxHeight - insets.vertical - 48 < _shortBodyHeight;
            final compactGroup = short ? selected : null;
            final wide =
                width >= 820 && constraints.maxHeight - insets.vertical >= 500;
            final inlineProgress =
                wide && MediaQuery.textScalerOf(context).scale(14) <= 20;
            final canvas = Color.lerp(
              Theme.of(context).colorScheme.surface,
              context.theme.colors.card,
              .45,
            )!;
            // Blend out the shell tint before the artwork, including in dark mode.
            return DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, (208 / constraints.maxHeight).clamp(0.0, 1.0)],
                  colors: [canvas.withValues(alpha: 0), canvas],
                ),
              ),
              child: Scaffold(
                backgroundColor: Colors.transparent,
                appBar: characterAlbumBar(
                  context,
                  comic: comic,
                  width: width,
                  wide: wide,
                  short: short,
                  onBack: _back,
                  onLibrary: () {
                    ref.read(privacyFolderUnlockedProvider.notifier).lock();
                    context.go(AppRoutes.library);
                  },
                  onBook: () => context.go(AppRoutes.comicDetailPath(comic.id)),
                  compactGroupName: compactGroup?.name,
                  groupActions: compactGroup == null
                      ? const []
                      : _groupActions(
                          compactGroup,
                          items,
                          busy: busy,
                          showLabels: false,
                          size: UiControlSize.prominent,
                        ),
                  analysis: firstUse
                      ? null
                      : Consumer(
                          builder: (context, ref, _) {
                            final scan = ref.watch(characterAnalysisProvider);
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 18,
                              children: [
                                if (inlineProgress &&
                                    _compactStatus(scan, comic.id, missing))
                                  SizedBox(
                                    width: 224,
                                    child: scan.busy
                                        ? _progress(scan)
                                        : Text(
                                            scan.message,
                                            textAlign: TextAlign.end,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                  ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: math.min(180, width * .44),
                                  ),
                                  child: _analysisAction(
                                    scan,
                                    comicId: comic.id,
                                    missing: missing,
                                    hasResults: hasResults,
                                    wide: wide,
                                    size: short
                                        ? UiControlSize.prominent
                                        : UiControlSize.regular,
                                    iconOnly:
                                        short &&
                                        (compactGroup != null || width < 380),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                ),
                body: AppPageBody(
                  horizontalPadding: 0,
                  child: _albumBody(
                    comic,
                    items,
                    selected: selected,
                    busy: busy,
                    missing: missing,
                    reviewCount: reviewCount,
                    firstUse: firstUse,
                    short: short,
                    inlineProgress: inlineProgress,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _albumBody(
    Comic comic,
    List<CharacterGroup> items, {
    required CharacterGroup? selected,
    required bool busy,
    required bool missing,
    required int reviewCount,
    required bool firstUse,
    required bool short,
    required bool inlineProgress,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final gutter = math.min(
        appPageHorizontalGutter(context),
        constraints.maxWidth / 4,
      );
      final width = constraints.maxWidth - gutter * 2;
      Widget frame(Widget? actions, Widget content) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _albumHeader(
            comic.id,
            actions: actions,
            inlineProgress: inlineProgress,
            groupCount: items.length,
            reviewCount: reviewCount,
            missing: missing,
            firstUse: firstUse,
            maxStatusHeight: constraints.maxHeight * (short ? .2 : .28),
            gutter: gutter,
          ),
          Expanded(
            child: SizedBox.expand(
              key: const ValueKey('character-album-viewport'),
              child: content,
            ),
          ),
        ],
      );
      final Widget content;
      if (firstUse) {
        content = _firstUse(comic.id);
      } else if (selected == null && !_review) {
        content = PersistentThumbnailResizeRegion(
          storageKey: CharacterThumbnailGallery.overview.scaleKey,
          child: _gallery(
            comic.id,
            CharacterSearchField.filter(items, _query),
            width: width,
            gutter: gutter,
            hasUnassigned: reviewCount > 0,
          ),
        );
      } else {
        return CharacterAppearanceWorkspace(
          frame: frame,
          comicTitle: comic.displayTitle,
          key: ValueKey((comic.id, selected?.id)),
          comicId: comic.id,
          groupId: selected?.id,
          totalCount: selected?.appearanceCount ?? reviewCount,
          groupHeader: selected == null || short
              ? null
              : LayoutBuilder(
                  builder: (context, constraints) => _groupToolbar(
                    selected,
                    items,
                    busy: busy,
                    width: constraints.maxWidth,
                  ),
                ),
          groups: items.where((group) => group.id != selected?.id).toList(),
          enabled: !busy,
          canOpen: !_saving,
          horizontalPadding: gutter,
          onOpen: _openAppearance,
          onOpenGroup: (id) => _select(id, review: id == null),
          onPickRole: (ids) => _assign(ids, selected?.id, items),
          onMove: _moveAppearances,
        );
      }
      return frame(null, content);
    },
  );

  Widget _firstUse(int comicId) {
    final theme = Theme.of(context);
    final detailStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return CustomScrollView(
      key: const ValueKey('character-album-first-use'),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Align(
            alignment: const Alignment(0, -.24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.colorScheme.primaryContainer,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Icon(
                          AppIcons.contactRound,
                          size: 36,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                    Text('分析漫画角色', style: theme.textTheme.titleLarge),
                    Text(
                      '自动整理本书中的面孔，按角色查看出场页。',
                      textAlign: TextAlign.center,
                      style: detailStyle,
                    ),
                    const SizedBox(height: 4),
                    UiButton(
                      size: UiControlSize.prominent,
                      leading: const Icon(AppIcons.sparkles, size: 18),
                      onPressed: () => _analysis.start(comicId),
                      child: const Text('开始分析'),
                    ),
                    Text(
                      _modelHint,
                      textAlign: TextAlign.center,
                      style: detailStyle,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _albumHeader(
    int comicId, {
    required bool inlineProgress,
    required Widget? actions,
    required int groupCount,
    required int reviewCount,
    required bool missing,
    required bool firstUse,
    required double maxStatusHeight,
    required double gutter,
  }) {
    return Padding(
      key: const ValueKey('character-album-header'),
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _albumNavigation(
            groupCount,
            reviewCount,
            firstUse: firstUse,
            actions: actions,
          ),
          Consumer(
            builder: (context, ref, _) {
              final scan = ref.watch(
                characterAnalysisProvider.select((state) {
                  if (inlineProgress &&
                      _compactStatus(state, comicId, missing)) {
                    return null;
                  }
                  if (missing ||
                      state.busy ||
                      state.comicId == comicId &&
                          state.phase != CharacterAnalysisPhase.idle) {
                    return state;
                  }
                  return null;
                }),
              );
              if (scan == null) return const SizedBox.shrink();
              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: maxStatusHeight,
                  maxWidth: 640,
                ),
                child: SingleChildScrollView(
                  primary: false,
                  child: scan.busy && _compactStatus(scan, comicId, missing)
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _progress(scan),
                        )
                      : _analysisStatus(
                          scan,
                          ownScan: scan.comicId == comicId,
                          missing: missing,
                        ),
                ),
              );
            },
          ),
          if (MediaQuery.sizeOf(context).width > appCompactNavigationWidth)
            const Divider(height: 1),
        ],
      ),
    );
  }

  Widget _gallery(
    int comicId,
    List<CharacterGroup> groups, {
    required double width,
    required double gutter,
    required bool hasUnassigned,
  }) {
    const gallery = CharacterThumbnailGallery.overview;
    final list = gallery.usesList(ref);
    final scale = ref.watch(thumbnailScaleProvider(gallery.scaleKey));
    final mobile =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final covers = mobile && !list;
    final scaler = MediaQuery.textScalerOf(context);
    final (gap, minWidth) = switch (width) {
      _ when covers => (
        width >= 460 ? 18.0 : 12.0,
        scaler.scale(86).clamp(96.0, 138.0),
      ),
      >= 640 => (22.0, 130.0),
      _ => (12.0, 104.0),
    };
    final defaultColumns = math.max(
      1,
      ((width + gap) / (minWidth + gap)).floor(),
    );
    final (columns: columns, :tileWidth) = list
        ? (columns: 1, tileWidth: width)
        : scaleThumbnailGrid(
            width: width,
            defaultTileWidth:
                (width - gap * (defaultColumns - 1)) / defaultColumns,
            gap: gap,
            scale: scale,
            fitWidth: ref.watch(thumbnailFitWidthProvider(gallery.scaleKey)),
          );
    final trailingSpace = math.max(
      0.0,
      width - columns * tileWidth - (columns - 1) * gap,
    );
    final style = !covers
        ? CharacterGroupStyle.avatar
        : CharacterGroupStyle.forCover(tileWidth, scaler, groups);
    final captionHeight = CharacterGroupCard.captionExtent(scaler, style);
    final listImageExtent = math.min(width * .44, 72 * scale);
    final tileHeight = list
        ? math.max(listImageExtent, captionHeight)
        : tileWidth + captionHeight;
    return CustomScrollView(
      key: _query.trim().isEmpty
          ? PageStorageKey('characters-$comicId')
          : const ValueKey('filtered-characters'),
      slivers: [
        if (groups.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    const AppIconBadge(icon: AppIcons.contactRound, size: 44),
                    Text(
                      _query.trim().isNotEmpty
                          ? '没有匹配的角色'
                          : hasUnassigned
                          ? '待确认画面尚未归类'
                          : '暂无角色',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (hasUnassigned && _query.trim().isEmpty)
                      UiButton.secondary(
                        onPressed: () => _select(null, review: true),
                        child: const Text('整理待确认画面'),
                      ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsetsDirectional.fromSTEB(
              gutter,
              mobile ? 12 : 18,
              gutter + trailingSpace,
              24,
            ),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: tileHeight,
                mainAxisSpacing: list
                    ? 10
                    : covers
                    ? 20
                    : gap + 4,
                crossAxisSpacing: gap,
              ),
              itemCount: groups.length,
              itemBuilder: (_, index) {
                final group = groups[index];
                return CharacterGroupCard(
                  key: ValueKey('character-group-${group.id}'),
                  group: group,
                  style: style,
                  listImageExtent: list ? listImageExtent : null,
                  onPressed: () => _select(group.id),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _albumNavigation(
    int groupCount,
    int reviewCount, {
    required Widget? actions,
    required bool firstUse,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final compact =
          constraints.maxWidth < 580 ||
          MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
      final overview = !_review && _groupId == null;
      final searchable =
          groupCount >= CharacterSearchField.minGroups || _searchActive;
      final gallery = overview
          ? CharacterThumbnailGallery.overview
          : CharacterThumbnailGallery.appearances;
      final showZoom =
          constraints.maxWidth >= 980 &&
          MediaQuery.textScalerOf(context).scale(14) <= 18;
      final field = CharacterSearchField(
        autofocus: compact && _searchActive,
        controller: _search,
        onChanged: _filter,
      );
      return Padding(
        padding: EdgeInsets.only(bottom: compact ? 2 : 7),
        child: Row(
          spacing: 6,
          children: compact && _searchActive
              ? [
                  Expanded(child: field),
                  UiButton.ghost(
                    onPressed: () => setState(_resetSearch),
                    child: const Text('取消'),
                  ),
                ]
              : [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _albumTabs(groupCount, reviewCount),
                    ),
                  ),
                  ?actions,
                  if (searchable && compact)
                    SizedBox(
                      width: UiControlSize.prominent.extent,
                      child: !overview
                          ? null
                          : Tooltip(
                              message: '搜索角色名',
                              child: UiIconButton.ghost(
                                size: UiControlSize.prominent,
                                icon: const Icon(AppIcons.search),
                                onPressed: () =>
                                    setState(() => _searchOpen = true),
                              ),
                            ),
                    )
                  else if (searchable && overview)
                    SizedBox(width: 216, child: field),
                  if (!firstUse && showZoom) ...[
                    if (actions != null || searchable && overview)
                      const SizedBox(
                        height: 16,
                        child: VerticalDivider(width: 14),
                      ),
                    PersistentThumbnailSizeControl(
                      storageKey: gallery.scaleKey,
                    ),
                  ],
                  if (!firstUse)
                    CharacterThumbnailControls(
                      gallery: gallery,
                      showSize: !showZoom,
                    ),
                ],
        ),
      );
    },
  );

  Widget _albumTabs(int groupCount, int reviewCount) {
    final mobile =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    Widget tab(String label, int count, bool pending) {
      final button = AppSectionTab(
        label: label,
        count: count,
        selected: _review == pending,
        expanded: mobile,
        onPressed: () => _select(null, review: pending),
      );
      return mobile ? Expanded(child: button) : Flexible(child: button);
    }

    final tabs = Row(
      mainAxisSize: mobile ? MainAxisSize.max : MainAxisSize.min,
      spacing: mobile ? 6 : 12,
      children: [tab('全部角色', groupCount, false), tab('待确认', reviewCount, true)],
    );
    if (!mobile) return tabs;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.textScalerOf(context).scale(196),
      ),
      child: tabs,
    );
  }

  Widget _groupToolbar(
    CharacterGroup group,
    List<CharacterGroup> groups, {
    required bool busy,
    required double width,
  }) {
    final theme = Theme.of(context);
    final showLabels = width >= MediaQuery.textScalerOf(context).scale(310);
    return Row(
      spacing: 8,
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: 40,
            child: CharacterThumbnail(bytes: group.cover?.thumbnail),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Tooltip(
                message: group.name,
                excludeFromSemantics: true,
                child: Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Text(
                '${group.appearanceCount} 处出场',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ..._groupActions(
          group,
          groups,
          busy: busy,
          showLabels: showLabels,
          size: width <= appCompactNavigationWidth
              ? UiControlSize.prominent
              : UiControlSize.regular,
        ),
      ],
    );
  }

  List<Widget> _groupActions(
    CharacterGroup group,
    List<CharacterGroup> groups, {
    required bool busy,
    required bool showLabels,
    required UiControlSize size,
  }) {
    Widget action(String label, IconData icon, VoidCallback? onPressed) {
      final glyph = Icon(icon, size: 16);
      return Tooltip(
        message: label,
        excludeFromSemantics: showLabels,
        child: showLabels
            ? UiButton.ghost(
                size: size,
                onPressed: onPressed,
                leading: glyph,
                child: Text(label),
              )
            : UiIconButton.ghost(size: size, icon: glyph, onPressed: onPressed),
      );
    }

    return [
      action('改名', AppIcons.edit, busy ? null : () => _rename(group)),
      action(
        '合并角色',
        AppIcons.merge,
        busy || groups.length <= 1 ? null : () => _merge(group, groups),
      ),
    ];
  }

  Widget _analysisAction(
    CharacterAnalysisState scan, {
    required int comicId,
    required bool missing,
    required bool hasResults,
    required bool wide,
    required UiControlSize size,
    required bool iconOnly,
  }) {
    final ownScan = scan.comicId == comicId;
    final canStop = ownScan && scan.busy;
    final label = switch (scan.phase) {
      _ when canStop => scan.stopping ? '正在停止' : '停止分析',
      _ when scan.busy => '分析占用中',
      _
          when ownScan &&
              (scan.phase == CharacterAnalysisPhase.failed ||
                  scan.skippedPages > 0) =>
        '重试分析',
      _
          when hasResults ||
              ownScan && scan.phase == CharacterAnalysisPhase.cancelled =>
        '继续分析',
      _ => '开始分析',
    };
    final toned =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth &&
        !iconOnly;
    final colors = Theme.of(context).colorScheme;
    final showIcon =
        wide || (toned && MediaQuery.textScalerOf(context).scale(14) <= 16);
    final icon = Icon(
      canStop ? AppIcons.stopCircle : AppIcons.sparkles,
      size: 16,
    );
    return Tooltip(
      message: label,
      excludeFromSemantics: !iconOnly,
      child: UiButton.raw(
        size: size,
        width: iconOnly ? size.extent : null,
        leading: showIcon && !iconOnly ? icon : null,
        borderRadius: BorderRadius.circular(size.extent / 2),
        padding: iconOnly ? EdgeInsets.zero : null,
        variant: canStop || toned
            ? FButtonVariant.ghost
            : FButtonVariant.primary,
        foregroundColor: toned && !canStop ? colors.primary : null,
        backgroundColor: canStop
            ? colors.onSurface.withValues(alpha: .055)
            : toned
            ? colors.surface.withValues(alpha: .8)
            : null,
        enabled: canStop ? !scan.stopping : !scan.busy && !_saving && !missing,
        onPressed: canStop
            ? () => _analysis.cancel(comicId: comicId)
            : () => _analysis.start(comicId),
        child: iconOnly
            ? icon
            : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }

  bool _compactStatus(CharacterAnalysisState scan, int comicId, bool missing) =>
      scan.comicId == comicId &&
      (scan.phase == CharacterAnalysisPhase.analyzing ||
          scan.phase == CharacterAnalysisPhase.completed) &&
      scan.totalPages > 0 &&
      !missing &&
      !scan.stopping &&
      !scan.paused &&
      scan.skippedPages == 0;

  Widget _progress(CharacterAnalysisState scan) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Tooltip(
      message: scan.message,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          DefaultTextStyle.merge(
            style: style,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${scan.completedPages} / ${scan.totalPages} 页',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: Text(
                    '${scan.detectedFaces} 处面孔',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          _progressBar(scan),
        ],
      ),
    );
  }

  Widget _progressBar(CharacterAnalysisState scan) => LinearProgressIndicator(
    semanticsLabel: '识别进度',
    minHeight: 3,
    backgroundColor: Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: .09),
    borderRadius: const BorderRadius.all(Radius.circular(3)),
    value: scan.phase == CharacterAnalysisPhase.downloading
        ? scan.downloadProgress ?? (scan.paused ? 0 : null)
        : scan.totalPages > 0
        ? ((scan.completedPages + scan.skippedPages) / scan.totalPages).clamp(
            0.0,
            1.0,
          )
        : scan.paused
        ? 0
        : null,
  );

  Widget _analysisStatus(
    CharacterAnalysisState scan, {
    required bool ownScan,
    required bool missing,
  }) {
    final active = ownScan && scan.busy;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            missing
                ? '来源文件不可用，请恢复文件或授权后重试。'
                : !ownScan
                ? '另一漫画正在分析，结束后可分析本书。'
                : scan.paused
                ? '分析已暂停，回到应用后会继续'
                : scan.phase == CharacterAnalysisPhase.analyzing &&
                      !scan.stopping &&
                      scan.skippedPages > 0
                ? '正在识别角色'
                : scan.message,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          if (active) ...[
            const SizedBox(height: 6),
            _progressBar(scan),
            const SizedBox(height: 5),
            if (scan.phase == CharacterAnalysisPhase.analyzing)
              Text(
                '${scan.completedPages} / ${scan.totalPages} 页 · ${scan.detectedFaces} 处面孔',
                style: const TextStyle(fontSize: 12),
              ),
          ],
          if (active && scan.skippedPages > 0) ...[
            const SizedBox(height: 5),
            Text(
              '已跳过 ${scan.skippedPages} 页，可再次分析重试。',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _error(String message, VoidCallback retry) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message),
          const SizedBox(height: 12),
          UiButton.secondary(onPressed: retry, child: const Text('重试')),
        ],
      ),
    ),
  );

  Future<bool> _perform(Future<void> Function() action) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      await action();
      return true;
    } catch (error) {
      if (mounted) AppToast.error(context, '操作失败：$error');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _rename(CharacterGroup group) async {
    final name = await showCharacterNameDialog(
      context,
      initialName: group.name,
    );
    if (!mounted || name == null) return;
    await _perform(
      () => ref
          .read(characterRepositoryProvider)
          .renameGroup(widget.comicId, group.id, name),
    );
  }

  Future<void> _merge(CharacterGroup group, List<CharacterGroup> groups) async {
    final targetId = await showCharacterGroupPicker(
      context,
      groups: groups,
      title: '将「${group.name}」合并到',
      excludeGroupId: group.id,
    );
    if (!mounted || targetId == null) return;
    final target = groups.firstWhere((g) => g.id == targetId);
    final confirm = await AppDialog.confirm(
      context,
      title: '合并为「${target.name}」？',
      content: '「${group.name}」的出场画面将归入「${target.name}」。仍可逐张调整归属。',
      confirmText: '合并',
    );
    if (!mounted || !confirm) return;
    await _perform(() async {
      await ref
          .read(characterRepositoryProvider)
          .mergeGroups(widget.comicId, group.id, target.id);
      if (mounted) _select(target.id);
    });
  }

  Future<bool> _assign(
    List<int> ids,
    int? sourceGroupId,
    List<CharacterGroup> groups,
  ) async {
    final comicId = widget.comicId;
    final targetId = await showCharacterGroupPicker(
      context,
      groups: groups,
      title: '指定角色',
      excludeGroupId: sourceGroupId,
      allowCreate: true,
    );
    if (!mounted || !_canEditComic(comicId) || targetId == null) return false;
    if (targetId != -1) return _moveAppearances(ids, targetId);
    final name = await showCharacterNameDialog(context, creating: true);
    if (!_canEditComic(comicId) || name == null) return false;
    return _perform(() {
      _checkAccess();
      return ref
          .read(characterRepositoryProvider)
          .createGroupWithAppearances(comicId, name, ids);
    });
  }

  Future<bool> _moveAppearances(List<int> ids, int? groupId) async {
    final comicId = widget.comicId;
    if (!_canEditComic(comicId) || ids.isEmpty) return false;
    return _perform(() {
      _checkAccess();
      return ref
          .read(characterRepositoryProvider)
          .moveAppearances(comicId, ids, groupId);
    });
  }

  bool _canEditComic(int comicId) =>
      mounted &&
      comicId == widget.comicId &&
      !_saving &&
      !ref.read(characterAnalysisProvider).busy &&
      _hasAccess();

  Future<void> _openAppearance(CharacterAppearance appearance) async {
    await _perform(() async {
      _checkAccess();
      invalidateReaderSource(appearance.chapterPath);
      final source = ref
          .read(readerEngineProvider)
          .sourceFor(appearance.chapterPath);
      late int pageIndex;
      try {
        final pages = await source.getPages(appearance.chapterPath);
        final current = pages
            .where((p) => p.sourceKey == appearance.sourceKey)
            .firstOrNull;
        if (current == null) throw StateError('原页已移除，请重新分析');
        if (!mounted) return;
        _checkAccess();
        final bytes = await source.readPage(
          appearance.chapterPath,
          current.index,
        );
        if (await _pageDigest(bytes) != appearance.sourceRevision) {
          throw StateError('原页内容已变化，请重新分析');
        }
        pageIndex = current.index;
      } finally {
        await source.dispose();
      }
      if (!mounted) return;
      _checkAccess();
      await context.push(
        AppRoutes.readerPath(widget.comicId),
        extra: AppRoutes.readerLocation(
          chapterId: appearance.chapterId,
          page: pageIndex,
        ),
      );
    });
  }

  void _checkAccess() {
    if (!_hasAccess()) throw StateError('漫画不可访问');
  }

  bool _hasAccess() {
    final comic = ref.read(comicByIdProvider(widget.comicId)).valueOrNull;
    return comic != null &&
        (!comic.isPrivate || ref.read(privacyFolderUnlockedProvider));
  }
}

Future<String> _pageDigest(Uint8List bytes) =>
    Isolate.run(() => sha256.convert(bytes).toString());

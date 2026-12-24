import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/library/data/local/keys/library_storage_keys.dart';
import '../../features/library/presentation/providers/library_settings.dart';
import '../../features/library/presentation/providers/page_ocr_provider.dart';
import '../../platform/platform_providers.dart';
import '../../shared/shortcuts/app_shortcuts.dart';
import '../../shared/widgets/app_page_layout.dart';
import '../../shared/widgets/app_toast.dart';
import '../../shared/widgets/app_ui.dart';
import '../../shared/widgets/thumbnail_resize_region.dart';
import '../router/reader_navigation.dart';
import '../router/reader_route_page.dart';
import '../router/reader_search_cover.dart';
import '../router/route_names.dart';
import 'library_search_content.dart';

typedef _OpenSearch = bool Function(String query);

// 分支导航会保留后台页面；快捷键只交给当前可见的搜索框。
final _searchTargets = Provider((_) => <_OpenSearch>[]);

bool focusActiveLibrarySearch(WidgetRef ref, String query) =>
    ref.read(_searchTargets).reversed.any((open) => open(query));

class LibrarySearchPage extends _LibrarySearchSurface {
  const LibrarySearchPage({super.key, super.initialQuery});
}

class LibrarySearchAnchor extends _LibrarySearchSurface {
  const LibrarySearchAnchor({super.key});
}

sealed class _LibrarySearchSurface extends ConsumerStatefulWidget {
  const _LibrarySearchSurface({super.key, this.initialQuery = ''});

  final String initialQuery;

  @override
  ConsumerState<_LibrarySearchSurface> createState() => _LibrarySearchState();
}

class _LibrarySearchState extends ConsumerState<_LibrarySearchSurface> {
  AnimationController? _popover;
  bool get _isOpen => _popover?.status.isForwardOrCompleted ?? false;
  final _inputFocus = FocusNode();
  final _searchFocus = FocusNode(skipTraversal: true, canRequestFocus: false);
  final _tapGroup = Object();
  final _contentKey = GlobalKey<LibrarySearchContentState>();
  final _popupSize = ValueNotifier<Size?>(null);
  late final _input = TextEditingController(text: widget.initialQuery);
  late final _targets = ref.read(_searchTargets);
  bool get _isPage => widget is LibrarySearchPage;
  bool _checkingDialogue = false;
  int _searchSession = 0;

  @override
  void initState() {
    super.initState();
    _targets.add(_focusIfCurrent);
    _inputFocus.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _targets.remove(_focusIfCurrent);
    _inputFocus.dispose();
    _searchFocus.dispose();
    _input.dispose();
    _popupSize.dispose();
    super.dispose();
  }

  bool _focusIfCurrent(String query) {
    if (!TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) != true) {
      return false;
    }
    if (!_isPage &&
        (ref.read(platformCapabilitiesProvider).isMobile ||
            MediaQuery.sizeOf(context).width <= appCompactNavigationWidth)) {
      return false;
    }
    _open(query);
    return true;
  }

  void _open([String query = '']) {
    if (!_isPage) {
      // 快速重开会取消退场动画，此时还没有收到关闭完成通知。
      if (_popover?.status == AnimationStatus.reverse) _input.clear();
      if (!_isOpen) _popover?.forward();
    }
    if (query.isNotEmpty) _setQuery(query);
    _inputFocus.requestFocus();
  }

  void _onFocusChanged() {
    if (_inputFocus.hasFocus && !_isPage && !_isOpen) _open();
  }

  void _onPopoverChanged(bool shown) {
    if (!shown) _input.clear();
  }

  void _setQuery(String value) {
    _input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    _inputFocus.requestFocus();
  }

  void _closePopup() {
    if (!_isOpen) return;
    _searchSession++;
    _popover?.reverse();
    _searchFocus.unfocus();
  }

  void _back() {
    if (!_isPage) {
      _closePopup();
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.library);
    }
  }

  GoRouterState? get _readerSearchRoute {
    if (!_isPage) return null;
    final route = GoRouterState.of(context);
    return route.name == AppRoutes.readerSearchName ? route : null;
  }

  void _commitSearch() {
    _searchSession++;
    ref
        .read(librarySettingsProvider.notifier)
        .commitSearchToHistory(_input.text);
    if (_isPage) {
      _inputFocus.unfocus();
    } else {
      _closePopup();
    }
  }

  void _openComic(int id) {
    final searchLocation = _readerSearchRoute?.matchedLocation;
    _commitSearch();
    if (searchLocation == null) {
      openComicDetail(context, id);
    } else {
      context.push('$searchLocation${AppRoutes.comicDetailPath(id)}');
    }
  }

  Future<void> _openDialogue(
    PageOcrHit hit,
    ReaderSearchCoverCapture capture,
  ) async {
    if (_checkingDialogue) return;
    _checkingDialogue = true;
    final session = _searchSession;
    final query = _input.text;
    bool isCurrent() =>
        session == _searchSession &&
        query == _input.text &&
        (_isPage || _isOpen) &&
        ModalRoute.isCurrentOf(context) == true;
    try {
      final current = await ref.read(pageOcrHitCurrentProvider)(hit);
      if (!mounted || !isCurrent()) return;
      if (!current) {
        ref.invalidate(pageOcrSearchProvider);
        AppToast.error(context, '此页已移除或内容已变更');
        return;
      }
      final location = AppRoutes.readerLocation(
        chapterId: hit.chapterId,
        page: hit.page,
      );
      final fromReader = _readerSearchRoute != null;
      final router = GoRouter.of(context);
      final cover = capture();
      if (fromReader && cover != null) {
        ReaderSearchRoutePage.prepareOpening(context);
      }
      _commitSearch();
      await openReaderFromSearch(
        router,
        hit.comicId,
        location: location,
        cover: cover,
        replaceReader: fromReader,
      );
    } catch (_) {
      if (mounted && isCurrent()) AppToast.error(context, '无法打开原页，请重试');
    } finally {
      _checkingDialogue = false;
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final settings = AppShortcutScope.of(context);
    final platform = Theme.of(context).platform;
    final close = settings.matchesKey(AppShortcut.closeSearch, event, platform);
    final moveDown = settings.matchesKey(
      AppShortcut.searchMoveDown,
      event,
      platform,
    );
    final escape = event.logicalKey == LogicalKeyboardKey.escape;
    final composing = _input.value.composing;
    if (_inputFocus.hasFocus && composing.isValid && !composing.isCollapsed) {
      if (close ||
          moveDown ||
          escape ||
          event.logicalKey == LogicalKeyboardKey.arrowDown) {
        return KeyEventResult.skipRemainingHandlers;
      }
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && close && (_isPage || _isOpen)) {
      _back();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent && moveDown && _inputFocus.hasFocus) {
      _contentKey.currentState?.focusFirstResult();
      return KeyEventResult.handled;
    }
    if (escape && (_isPage || _isOpen)) {
      // The popover has a built-in Escape binding. The search setting owns
      // dismissal while focus is within this search surface.
      return KeyEventResult.skipRemainingHandlers;
    }
    return KeyEventResult.ignored;
  }

  Widget _contents() => ValueListenableBuilder(
    valueListenable: _input,
    builder: (context, value, _) => LibrarySearchContent(
      key: _contentKey,
      query: value.text,
      onQuerySelected: _setQuery,
      onOpenComic: _openComic,
      onOnline: _readerSearchRoute != null
          ? null
          : () {
              _inputFocus.unfocus();
              _closePopup();
              context.push(AppRoutes.online, extra: value.text.trim());
            },
      onOpenDialogue: _openDialogue,
      popoverGroupId: _isPage ? null : _tapGroup,
    ),
  );

  Widget _resizeRegion(Widget child, {bool wheelEnabled = true}) =>
      PersistentThumbnailResizeRegion(
        storageKey: LibraryStorageKeys.searchBookThumbnailScale,
        focusedOnly: !_isPage,
        wheelEnabled: wheelEnabled,
        child: child,
      );

  Widget _panel(BuildContext context, AnimationController _) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (_, constraints) {
        // 侧栏会随窗口宽度收合。按输入框的实际位置限制浮框尺寸。
        final trigger = this.context.findRenderObject();
        if (trigger is! RenderBox || !trigger.attached || !trigger.hasSize) {
          return const SizedBox.shrink();
        }
        final bottomLeft = trigger.localToGlobal(
          Offset(0, trigger.size.height),
        );
        const margin = 12.0;
        const gap = 8.0;
        final right = media.size.width - media.padding.right - margin;
        final bottom =
            media.size.height -
            math.max(media.padding.bottom, media.viewInsets.bottom) -
            margin;
        final maxWidth = (right - bottomLeft.dx).clamp(
          0.0,
          constraints.maxWidth,
        );
        final maxHeight = (bottom - bottomLeft.dy - gap).clamp(
          0.0,
          constraints.maxHeight,
        );
        final limits = BoxConstraints(
          minWidth: math.min(320, maxWidth),
          maxWidth: maxWidth,
          minHeight: math.min(88, maxHeight),
          maxHeight: maxHeight,
        );
        return ValueListenableBuilder<Size?>(
          valueListenable: _popupSize,
          child: _resizeRegion(
            Focus(
              canRequestFocus: false,
              onKeyEvent: _handleKey,
              child: _contents(),
            ),
          ),
          builder: (panelContext, requested, contents) {
            final size = requested == null ? null : limits.constrain(requested);
            final width = size?.width ?? math.min(704.0, maxWidth);
            final height = size?.height ?? math.min(520.0, maxHeight);
            return ConstrainedBox(
              key: const ValueKey('library-search-popup'),
              constraints: BoxConstraints(
                minWidth: width,
                maxWidth: width,
                minHeight: size?.height ?? 0,
                maxHeight: height,
              ),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: contents,
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.resizeUpLeftDownRight,
                      child: GestureDetector(
                        key: const ValueKey('library-search-resize-handle'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) {
                          final panel = panelContext.findRenderObject();
                          if (panel is RenderBox && panel.hasSize) {
                            _popupSize.value = panel.size;
                          }
                        },
                        onPanUpdate: (details) {
                          final current = _popupSize.value;
                          if (current == null) return;
                          final visible = limits.constrain(current);
                          _popupSize.value = limits.constrain(
                            Size(
                              visible.width + details.delta.dx,
                              visible.height + details.delta.dy,
                            ),
                          );
                        },
                        child: Semantics(
                          label: '拖动调整搜索浮框大小',
                          child: CustomPaint(
                            size: const Size.square(24),
                            painter: _SearchResizeGrip(
                              Theme.of(panelContext)
                                  .colorScheme
                                  .onSurfaceVariant
                                  .withValues(alpha: .7),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const hint = '搜索漫画或台词';
    const anchorKey = ValueKey('desktop-search-box');
    final isMobileAnchor =
        !_isPage && ref.watch(platformCapabilitiesProvider).isMobile;
    final field = UiSearchField(
      key: _isPage || isMobileAnchor ? null : anchorKey,
      hint: hint,
      size: _isPage ? UiControlSize.prominent : UiControlSize.regular,
      backgroundGradient: _isPage || isMobileAnchor
          ? null
          : switch (Theme.of(context).brightness) {
              Brightness.light => const LinearGradient(
                colors: [Color(0xFFE5E9F2), Color(0xFFF2E6EF)],
              ),
              Brightness.dark => const LinearGradient(
                colors: [Color(0xFF353845), Color(0xFF3C333F)],
              ),
            },
      control: FTextFieldControl.managed(controller: _input),
      groupId: _tapGroup,
      focusNode: _inputFocus,
      autofocus: _isPage,
      readOnly: isMobileAnchor,
      onTap: _isPage || isMobileAnchor ? null : _open,
      onEditingComplete: () {},
      onSubmitted: ref
          .read(librarySettingsProvider.notifier)
          .commitSearchToHistory,
    );
    if (_isPage) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: _resizeRegion(
                Focus(
                  canRequestFocus: false,
                  onKeyEvent: _handleKey,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 16, 8),
                        child: Row(
                          children: [
                            BackButton(onPressed: _back),
                            Expanded(child: field),
                          ],
                        ),
                      ),
                      Expanded(child: _contents()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (isMobileAnchor) {
      return Semantics(
        label: hint,
        button: true,
        child: InkWell(
          key: anchorKey,
          customBorder: const StadiumBorder(),
          onTap: () => AppPageActions.maybeOf(context)?.onSearch(''),
          child: ExcludeSemantics(child: IgnorePointer(child: field)),
        ),
      );
    }
    return Focus(
      focusNode: _searchFocus,
      canRequestFocus: false,
      onFocusChange: (focused) {
        if (!focused) _closePopup();
      },
      child: _resizeRegion(
        UiPanelPopover(
          popoverAnchor: Alignment.topLeft,
          childAnchor: Alignment.bottomLeft,
          spacing: const FPortalSpacing.spacing(8),
          groupId: _tapGroup,
          semanticsLabel: '搜索书架',
          // 先释放整个焦点组，退场后才清空输入，以免恢复输入焦点或改变退场内容。
          onTapHide: _searchFocus.unfocus,
          onChange: _onPopoverChanged,
          builder: (_, controller, _) {
            _popover = controller;
            return Focus(
              canRequestFocus: false,
              onKeyEvent: _handleKey,
              child: field,
            );
          },
          popoverBuilder: _panel,
        ),
        wheelEnabled: false,
      ),
    );
  }
}

class _SearchResizeGrip extends CustomPainter {
  const _SearchResizeGrip(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 5.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final length in [7.0, 13.0]) {
      canvas.drawLine(
        Offset(size.width - inset - length, size.height - inset),
        Offset(size.width - inset, size.height - inset - length),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SearchResizeGrip oldDelegate) =>
      color != oldDelegate.color;
}

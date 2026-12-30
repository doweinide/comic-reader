import 'dart:async' show Timer;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/reader_navigation.dart';
import '../../../app/router/reader_opening_motion.dart';
import '../../../app/router/route_names.dart';
import '../../../core/error/exceptions.dart';
import '../../../shared/widgets/app_artwork_button.dart';
import '../../../shared/widgets/app_page_layout.dart';
import '../../../shared/widgets/app_section_tab.dart';
import '../../../shared/widgets/app_content_row.dart';
import '../../../shared/widgets/app_switch_row.dart';
import '../../../shared/widgets/app_icons.dart';
import '../../../shared/widgets/app_dialog.dart';
import '../../../shared/widgets/app_toast.dart';
import '../../../shared/widgets/app_ui.dart';
import '../../files/presentation/providers/file_system_providers.dart';
import '../../library/presentation/providers/library_providers.dart';
import '../domain/online_source.dart';
import '../data/bt_catalog.dart';
import '../data/bt_image_reader.dart';
import '../data/bt_import.dart';
import '../data/qbittorrent.dart';
import '../data/offline_bookmarks.dart';
import '../data/offline_chapters.dart';
import '../data/online_http.dart';
import '../data/source_catalog.dart';
import '../data/remote_library.dart';
import '../data/online_shelf.dart';
import 'online_providers.dart';

part 'online_layout.dart';
part 'online_bt_page.dart';
part 'online_bt_index.dart';
part 'online_shelf_view.dart';
part 'online_title_page.dart';
part 'online_sources_page.dart';

class OnlinePage extends ConsumerStatefulWidget {
  const OnlinePage({super.key, this.initialQuery = ''});
  final String initialQuery;

  @override
  ConsumerState<OnlinePage> createState() => _OnlinePageState();
}

class _OnlinePageState extends ConsumerState<OnlinePage> {
  late final _input = TextEditingController(text: widget.initialQuery)
    ..addListener(_onInputChanged);
  final _focus = FocusNode();
  final _scroll = ScrollController();
  OnlineSite? _site;
  String _keyword = '';
  int _session = 0;
  _ShelfTab _tab = _ShelfTab.recent;

  void _onInputChanged() {
    // Both the shared clear button and deleting the last character end a search.
    // Typing alone must never send the local query to a site.
    if (_input.text.isNotEmpty || _keyword.isEmpty) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _keyword = '');
  }

  void _submit() {
    if (ref.read(onlineCatalogProvider).asData?.value.active.isNotEmpty !=
        true) {
      return;
    }
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _keyword = _input.text.trim();
      _session++;
    });
  }

  void _filter(OnlineSite? site) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _site = site);
  }

  @override
  void dispose() {
    _focus.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final history = _keyword.isEmpty && _tab == _ShelfTab.recent
        ? ref.watch(onlineHistoryProvider)
        : null;
    final colors = Theme.of(context).colorScheme;
    final catalog = ref.watch(onlineCatalogProvider);
    final active = catalog.asData?.value.active ?? const <OnlineSite>[];
    final libraries = active.where(
      (site) => catalog.requireValue.find(site)?.remote != null,
    );
    final remote = _tab == _ShelfTab.remote;
    final candidates = remote ? libraries : active;
    final sites = _site == null
        ? candidates
        : candidates.where((site) => site == _site);
    ref.listen(onlineCatalogProvider, (previous, next) {
      if (previous?.hasValue != true ||
          previous?.valueOrNull == next.valueOrNull) {
        return;
      }
      // Keep the input, but never replay a previous query to newly enabled sites.
      setState(() {
        _site = null;
        if (_tab == _ShelfTab.remote) _tab = _ShelfTab.recent;
        _keyword = '';
      });
    });
    final searching = _keyword.isNotEmpty;
    final narrow =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final all = remote ? '全部书库' : '全部来源';
    final options = <OnlineSite?>[null, ...candidates];
    return _OnlineFrame(
      title: '在线漫画',
      search: _OnlineSearch(
        controller: _input,
        focus: _focus,
        hint: remote ? '搜索远程书库' : '搜索在线漫画',
        onSearch: active.isEmpty ? null : _submit,
      ),
      action: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          UiButton.ghost(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            borderRadius: _pill,
            onPressed: () => context.push(AppRoutes.onlineBt),
            leading: narrow ? null : const Icon(AppIcons.download, size: 16),
            child: const Text('BT'),
          ),
          UiButton.ghost(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            borderRadius: _pill,
            backgroundColor: colors.primary.withValues(alpha: .08),
            foregroundColor: colors.primary,
            onPressed: () => context.push(AppRoutes.onlineSources),
            leading: narrow ? null : const Icon(AppIcons.settings, size: 16),
            child: const Text('漫画源'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PageInset(
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    key: ValueKey(searching),
                    child: Row(
                      spacing: searching
                          ? 6
                          : narrow
                          ? 8
                          : 20,
                      children: [
                        if (searching)
                          for (final site in options)
                            _Choice(
                              label: site?.name ?? all,
                              selected: site == _site,
                              onPressed: () => _filter(site),
                            )
                        else
                          for (final tab in _ShelfTab.values)
                            if (tab != _ShelfTab.remote || libraries.isNotEmpty)
                              AppSectionTab(
                                label: tab.title,
                                selected: tab == _tab,
                                onPressed: () {
                                  if (_scroll.hasClients) _scroll.jumpTo(0);
                                  setState(() {
                                    if (tab == _ShelfTab.remote &&
                                        !libraries.contains(_site)) {
                                      _site = null;
                                    }
                                    _tab = tab;
                                  });
                                },
                              ),
                      ],
                    ),
                  ),
                ),
                if (!searching && candidates.isNotEmpty)
                  UiMenu(
                    menuAnchor: Alignment.topRight,
                    childAnchor: Alignment.bottomRight,
                    maxHeight: 360,
                    items: [
                      for (final site in options)
                        UiMenuItem(
                          selected: site == _site,
                          onPressed: () => _filter(site),
                          child: Text(site?.name ?? all),
                        ),
                    ],
                    builder: (_, controller) => narrow
                        ? Tooltip(
                            message: _site?.name ?? all,
                            child: UiIconButton.ghost(
                              icon: Icon(
                                AppIcons.filter,
                                color: _site == null
                                    ? colors.onSurfaceVariant
                                    : colors.primary,
                              ),
                              onPressed: controller.toggle,
                            ),
                          )
                        : UiButton.ghost(
                            borderRadius: _pill,
                            onPressed: controller.toggle,
                            leading: const Icon(AppIcons.filter, size: 15),
                            trailing: const Icon(
                              AppIcons.chevronDown,
                              size: 12,
                            ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 150),
                              child: Text(
                                _site?.name ?? all,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const _TransferBar(),
          Expanded(
            child: _OnlineScroll(
              controller: _scroll,
              slivers: [
                if (catalog.isLoading)
                  const _Busy()
                else if (catalog.hasError)
                  _Retry(
                    '读取漫画源配置失败',
                    () => ref.invalidate(onlineCatalogProvider),
                  )
                else if (active.isEmpty && _tab == _ShelfTab.recent)
                  _EmptyShelf(
                    icon: AppIcons.cloud,
                    title: '暂无启用的来源',
                    message: '启用来源后即可搜索，已下载的章节仍可阅读。',
                    action: UiButton(
                      borderRadius: _pill,
                      onPressed: () => context.push(AppRoutes.onlineSources),
                      child: const Text('管理漫画源'),
                    ),
                  ),
                if (history != null && active.isNotEmpty) ...[
                  history.when(
                    loading: () => const _Busy(),
                    error: (_, _) => _Retry(
                      '读取记录失败',
                      () => ref.invalidate(onlineHistoryProvider),
                    ),
                    data: (rows) {
                      final recent = rows
                          .where((r) => sites.contains(r.book.site))
                          .toList();
                      if (recent.isEmpty) {
                        return _SourceChoices(
                          sites: active,
                          selected: _site,
                          onSelect: (site) {
                            _filter(site == _site ? null : site);
                            _focus.requestFocus();
                          },
                        );
                      }
                      return SliverMainAxisGroup(
                        slivers: [
                          const _ShelfHint(_searchNotice),
                          SliverList.builder(
                            itemCount: recent.length,
                            itemBuilder: (context, i) {
                              final item = recent[i];
                              final book = _currentBook(
                                item.book,
                                catalog.requireValue,
                              );
                              return _BookRow(
                                book,
                                caption: [
                                  book.site.name,
                                  if (book.subtitle.isNotEmpty) book.subtitle,
                                ].join(' · '),
                                progress:
                                    '${item.chapter} · 第 ${item.page + 1} 页',
                              );
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ] else if (!searching && _tab == _ShelfTab.following)
                  _FollowingList(
                    key: ValueKey((_site, catalog.valueOrNull)),
                    site: _site,
                  )
                else if (!searching && _tab == _ShelfTab.offline)
                  _OfflineList(site: _site)
                else if (remote && !searching && _site == null)
                  _SourceChoices(
                    sites: libraries.toList(),
                    remote: true,
                    onSelect: _filter,
                  )
                else if (searching || remote) ...[
                  for (final site in sites)
                    _OnlineGroup(
                      key: ValueKey((site, _session)),
                      query: (site: site, keyword: _keyword, session: _session),
                      expand: _site == null ? () => _filter(site) : null,
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OnlineGroup extends ConsumerWidget {
  const _OnlineGroup({super.key, required this.query, this.expand});
  final OnlineQuery query;
  final VoidCallback? expand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = onlineSearchProvider(query);
    final result = ref.watch(provider);
    final books = result.books;
    final preview = expand != null;

    final more = result.next != null;
    final append =
        more &&
        !preview &&
        !result.busy &&
        !result.paused &&
        result.failure == null;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final scaler = MediaQuery.textScalerOf(context);
        final gap = width < 600 ? 12.0 : 20.0;
        final minimum = width < 600 ? 104.0 : 145.0;
        final columns = ((width + gap) / (minimum + gap)).floor().clamp(1, 7);
        final coverWidth = (width - gap * (columns - 1)) / columns;

        final count = preview ? books.length.clamp(0, columns) : books.length;
        return SliverMainAxisGroup(
          slivers: [
            _Heading(
              query.site.name,
              action:
                  preview && (books.length > count || more && books.isNotEmpty)
                  ? UiButton.ghost(
                      size: UiControlSize.compact,
                      onPressed: expand,
                      trailing: const Icon(AppIcons.chevronRight, size: 12),
                      child: const Text('查看全部'),
                    )
                  : null,
            ),
            SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: gap,
                mainAxisSpacing: 18,
                mainAxisExtent:
                    coverWidth * 1.36 +
                    12 +
                    scaler.scale(14) * 1.4 +
                    scaler.scale(12) * 1.4,
              ),
              // Trigger paging inside the grid, only when its end enters the cache.
              itemCount: count + (append ? 1 : 0),
              itemBuilder: (context, index) {
                if (index < count) return _BookTile(books[index]);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) ref.read(provider.notifier).more();
                });
                return const Center(child: UiLoading());
              },
            ),
            if (result.failure case final failure?)
              _Retry(
                failure.displayMessage,
                () => ref.read(provider.notifier).more(),
              )
            else if (result.busy)
              const _Busy()
            else if (more && result.paused && (!preview || books.isEmpty))
              SliverToBoxAdapter(
                child: Center(
                  child: UiButton.ghost(
                    onPressed: () => ref.read(provider.notifier).more(),
                    child: const Text('本批没有新版本，继续查找'),
                  ),
                ),
              )
            else if (books.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('未找到匹配的漫画'),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
          ],
        );
      },
    );
  }
}

OnlineBook _currentBook(OnlineBook book, SourceCatalog catalog) => (
  site: catalog.find(book.site)?.site ?? book.site,
  id: book.id,
  title: book.title,
  subtitle: book.subtitle,
  cover: book.cover,
);

const _searchNotice = '提交后会向所选来源发送搜索词，静态目录仅在本机筛选。搜索中切换来源会重新查询。';

class _SourceChoices extends StatelessWidget {
  const _SourceChoices({
    required this.sites,
    required this.onSelect,
    this.selected,
    this.remote = false,
  });
  final List<OnlineSite> sites;
  final OnlineSite? selected;
  final ValueChanged<OnlineSite> onSelect;
  final bool remote;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      if (!remote)
        const _EmptyShelf(
          icon: AppIcons.history,
          title: '还没有阅读记录',
          message: '搜索并阅读漫画后，可以从这里继续上次的章节。',
        ),
      _Heading(remote ? '选择书库' : '选择搜索来源', count: sites.length),
      SliverLayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.crossAxisExtent >= 680 ? 2 : 1;
          return SliverList.builder(
            itemCount: (sites.length / columns).ceil(),
            itemBuilder: (context, row) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                spacing: 14,
                children: [
                  for (var i = row * columns; i < (row + 1) * columns; i++)
                    Expanded(
                      child: i < sites.length
                          ? _source(context, sites[i])
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          );
        },
      ),
      _ShelfHint(remote ? '点击书库浏览目录，或搜索全部已启用的远程书库。' : _searchNotice),
    ],
  );

  Widget _source(BuildContext context, OnlineSite site) {
    final theme = Theme.of(context);
    final active = selected == site;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: AppContentRow(
        borderRadius: BorderRadius.circular(14),
        minVerticalPadding: 16,
        selected: active,
        leading: _SourceIcon(site),
        title: Text(
          site.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
        subtitle: Text(
          site.description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Icon(
          active ? AppIcons.check : AppIcons.chevronRight,
          size: 16,
          color: active
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurfaceVariant,
        ),
        onTap: () => onSelect(site),
      ),
    );
  }
}

class _SourceIcon extends StatelessWidget {
  const _SourceIcon(this.site);
  final OnlineSite site;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final icon = site == OnlineSite.mangaDex
        ? AppIcons.bookOpen
        : site == OnlineSite.commons
        ? AppIcons.image
        : AppIcons.cloud;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 21, color: colors.primary),
    );
  }
}

class _BookTile extends StatelessWidget {
  const _BookTile(this.book);
  final OnlineBook book;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: [
        book.title,
        if (book.subtitle.isNotEmpty) book.subtitle,
      ].join(' · '),
      child: AppArtworkButton(
        label: '${book.title} ${book.subtitle}',
        radius: BorderRadius.circular(10),
        onPressed: () => context.push(AppRoutes.onlineTitle, extra: book),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _Cover(book)),
            const SizedBox(height: 8),
            Text(
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              book.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Cover extends ConsumerWidget {
  const _Cover(this.book);
  final OnlineBook book;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final bytes = book.cover == null
        ? null
        : ref.watch(onlineCoverProvider(book)).valueOrNull;
    final tint = book.site == OnlineSite.mangaDex
        ? Color.lerp(colors.onSurfaceVariant, colors.primary, .48)!
        : colors.onSurfaceVariant;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final placeholder = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tint.withValues(alpha: .09),
                tint.withValues(alpha: .20),
              ],
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: width * .08,
                top: 0,
                bottom: 0,
                child: ColoredBox(
                  color: tint.withValues(alpha: .18),
                  child: const SizedBox(width: 1),
                ),
              ),
              if (book.title.trim().isEmpty ||
                  bytes == null && book.cover != null)
                Icon(
                  AppIcons.bookOpen,
                  color: tint.withValues(alpha: .72),
                  size: width * .36,
                )
              else
                ExcludeSemantics(
                  child: Padding(
                    padding: EdgeInsets.all(width * .16),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          text: book.title
                              .trim()
                              .characters
                              .take(width < 65 ? 2 : 4)
                              .join('\n'),
                        ),
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: width * (width < 65 ? .29 : .19),
                          height: 1.28,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface.withValues(alpha: .74),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(width < 60 ? 6 : 10),
          child: bytes == null
              ? placeholder
              : Image.memory(
                  bytes,
                  cacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                      .ceil()
                      .clamp(1, 720),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => placeholder,
                ),
        );
      },
    );
  }
}

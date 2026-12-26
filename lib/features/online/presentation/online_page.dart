import 'dart:async' show Timer;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/route_names.dart';
import '../../../core/error/exceptions.dart';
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
    return _OnlineFrame(
      title: '在线漫画',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          UiButton.ghost(
            onPressed: () => context.push(AppRoutes.onlineBt),
            leading: const Icon(AppIcons.download, size: 16),
            child: const Text('BT'),
          ),
          UiButton.ghost(
            onPressed: () => context.push(AppRoutes.onlineSources),
            leading: const Icon(AppIcons.settings, size: 16),
            child: const Text('漫画源'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: UiSearchField(
                  hint: remote ? '搜索远程书库' : '搜索在线漫画',
                  control: FTextFieldControl.managed(controller: _input),
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(width: 10),
              UiButton(
                onPressed: active.isEmpty ? null : _submit,
                borderRadius: BorderRadius.circular(24),
                child: const Text('搜索'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final site in <OnlineSite?>[null, ...candidates])
                    UiButton.ghost(
                      size: UiControlSize.compact,
                      foregroundColor: site == _site
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      backgroundColor: site == _site
                          ? colors.primary.withValues(alpha: .09)
                          : null,
                      borderRadius: BorderRadius.circular(24),
                      onPressed: () => _filter(site),
                      child: Text(site?.name ?? (remote ? '全部书库' : '全部来源')),
                    ),
                ],
              ),
            ),
          ),
          if (_keyword.isEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 4,
                children: [
                  for (final tab in _ShelfTab.values)
                    if (tab != _ShelfTab.remote || libraries.isNotEmpty)
                      UiButton.ghost(
                        size: UiControlSize.compact,
                        foregroundColor: _tab == tab
                            ? colors.primary
                            : colors.onSurfaceVariant,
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
                        leading: Icon(tab.icon, size: 15),
                        child: Text(
                          tab.title,
                          style: TextStyle(
                            fontWeight: tab == _tab
                                ? FontWeight.w700
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                ],
              ),
            ),
          const _TransferBar(),
          Expanded(
            child: CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (catalog.isLoading)
                  const _Busy()
                else if (catalog.hasError)
                  _Retry(
                    '读取漫画源配置失败',
                    () => ref.invalidate(onlineCatalogProvider),
                  )
                else if (active.isEmpty && _tab != _ShelfTab.offline)
                  const _ShelfHint('暂无启用的来源。点右上角「漫画源」开启搜索，已下载章节仍可阅读。'),
                if (history != null && active.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 22),
                      child: Text(
                        '提交后会向所选在线接口发送搜索词，静态目录在本机筛选。切换来源会重新查询。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),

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
                        return SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.fromLTRB(4, 8, 4, 20),
                                child: Text('阅读后可在这里继续。'),
                              ),
                              for (final site in sites)
                                AppContentRow(
                                  leading: const Icon(AppIcons.cloud),
                                  title: Text(site.name),
                                  subtitle: Text(site.description),
                                  trailing: Icon(
                                    site == _site
                                        ? AppIcons.check
                                        : AppIcons.chevronRight,
                                    size: 16,
                                  ),
                                  onTap: () => _filter(site),
                                ),
                            ],
                          ),
                        );
                      }
                      return SliverList.builder(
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
                              if (item.book.subtitle.isNotEmpty)
                                item.book.subtitle,
                              item.chapter,
                              '第 ${item.page + 1} 页',
                            ].join(' · '),
                          );
                        },
                      );
                    },
                  ),
                ] else if (_keyword.isEmpty && _tab == _ShelfTab.following)
                  _FollowingList(
                    key: ValueKey((_site, catalog.valueOrNull)),
                    site: _site,
                  )
                else if (_keyword.isEmpty && _tab == _ShelfTab.offline)
                  _OfflineList(site: _site)
                else if (remote && _keyword.isEmpty && _site == null) ...[
                  const _ShelfHint('选择书库浏览目录，或输入书名搜索已启用的远程书库。'),
                  for (final site in libraries)
                    SliverToBoxAdapter(
                      child: AppContentRow(
                        title: Text(site.name),
                        subtitle: Text(site.description),
                        leading: const Icon(AppIcons.cloud),
                        trailing: const Icon(AppIcons.chevronRight, size: 16),
                        onTap: () => _filter(site),
                      ),
                    ),
                ] else if (_keyword.isNotEmpty || remote) ...[
                  for (final site in sites)
                    _OnlineGroup(
                      key: ValueKey((site, _session)),
                      query: (site: site, keyword: _keyword, session: _session),
                      expand: _site == null ? () => _filter(site) : null,
                    ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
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
    final count = preview ? books.length.clamp(0, 5) : books.length;
    final more = result.next != null;
    final append =
        more &&
        !preview &&
        !result.busy &&
        !result.paused &&
        result.failure == null;
    return SliverMainAxisGroup(
      slivers: [
        _Heading(
          query.site.name,
          action: preview && (books.length > count || more && books.isNotEmpty)
              ? UiButton.ghost(
                  size: UiControlSize.compact,
                  onPressed: expand,
                  trailing: const Icon(AppIcons.chevronRight, size: 12),
                  child: const Text('查看全部'),
                )
              : null,
        ),
        SliverList.builder(
          // Keep the paging trigger in the same delegate as the rows. A
          // separate sliver builds its first child even when far offscreen.
          itemCount: count + (append ? 1 : 0),
          itemBuilder: (context, index) {
            if (index < count) return _BookRow(books[index]);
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
  }
}

OnlineBook _currentBook(OnlineBook book, SourceCatalog catalog) => (
  site: catalog.find(book.site)?.site ?? book.site,
  id: book.id,
  title: book.title,
  subtitle: book.subtitle,
  cover: book.cover,
);

class _BookRow extends StatelessWidget {
  const _BookRow(this.book, {this.caption, this.offline = false, this.badge});
  final bool offline;
  final String? badge;
  final OnlineBook book;
  final String? caption;
  @override
  Widget build(BuildContext context) => AppContentRow(
    leading: _Cover(book),
    title: Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      caption ?? book.subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: badge == null
        ? const Icon(AppIcons.chevronRight, size: 15)
        : Text(
            badge!,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
    onTap: () => context.push(
      offline ? '${AppRoutes.onlineTitle}?offline=1' : AppRoutes.onlineTitle,
      extra: book,
    ),
  );
}

class _Cover extends ConsumerWidget {
  const _Cover(this.book, {this.width = 40});
  final OnlineBook book;
  final double width;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final uri = book.cover;
    final bytes = uri == null
        ? null
        : ref.watch(onlineCoverProvider(book)).valueOrNull;
    final icon = Icon(
      AppIcons.bookOpen,
      color: colors.primary,
      size: width * .48,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: width,
        height: width * 1.34,
        child: ColoredBox(
          color: colors.primary.withValues(alpha: .08),
          child: bytes == null
              ? icon
              : Image.memory(
                  bytes,
                  cacheWidth: (width * 3).ceil(),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => icon,
                ),
        ),
      ),
    );
  }
}

class _OnlineFrame extends StatelessWidget {
  const _OnlineFrame({required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    spacing: 10,
                    children: [
                      Tooltip(
                        message: '返回',
                        child: UiIconButton.ghost(
                          icon: const Icon(AppIcons.arrowLeft),
                          onPressed: () {
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go(AppRoutes.library);
                            }
                          },
                        ),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      ?action,
                    ],
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          Container(
            width: 3,
            height: 15,
            color: Theme.of(context).colorScheme.primary,
          ),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) => const SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: UiLoading()),
    ),
  );
}

class _Retry extends StatelessWidget {
  const _Retry(this.error, this.retry);
  final String error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(error)),
          UiButton.outline(onPressed: retry, child: const Text('重试')),
        ],
      ),
    ),
  );
}

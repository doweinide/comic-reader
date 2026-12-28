part of 'online_page.dart';

enum _ShelfTab {
  recent('最近在线阅读'),
  remote('远程书库'),
  following('我的追更'),
  offline('已下载');

  const _ShelfTab(this.title);
  final String title;
}

class _FollowingList extends ConsumerStatefulWidget {
  const _FollowingList({super.key, required this.site});
  final OnlineSite? site;
  @override
  ConsumerState<_FollowingList> createState() => _FollowingListState();
}

class _FollowingListState extends ConsumerState<_FollowingList> {
  OnlineSource? _client;
  final _failed = <String>{};
  String? _summary;
  int? _done;
  int _total = 0;
  bool _checkedOnEntry = false;
  bool _saving = false;

  Future<void> _setAutoCheck(bool enabled) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(onlineShelfProvider).setAutoCheck(enabled);
      if (!mounted) return;
      ref.invalidate(onlineAutoCheckProvider);
    } catch (_) {
      if (mounted) AppToast.error(context, '无法保存自动检查设置');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _onEntry(List<OnlineFollow> enabled, bool automatic) {
    if (_checkedOnEntry) return;
    _checkedOnEntry = true;
    if (!automatic) return;
    final now = DateTime.now();
    final due = enabled
        .where(
          (item) => now.difference(item.checked) >= const Duration(hours: 6),
        )
        .toList();
    if (due.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          ref.read(onlineAutoCheckProvider).asData?.value != true) {
        return;
      }
      _check(due);
    });
  }

  @override
  void dispose() {
    _client?.close();
    _client = null;
    super.dispose();
  }

  Future<void> _check(List<OnlineFollow> items) async {
    if (_done != null) return;
    setState(() {
      _done = 0;
      _total = items.length;
      _failed.clear();
      _summary = null;
    });
    var updates = 0;
    final shelf = ref.read(onlineShelfProvider);
    final source = ref.read(onlineSourceFactoryProvider);
    for (final item in items) {
      if (!mounted) return;
      final book = item.book;
      try {
        final client = _client = source(book.site);
        final chapters = await client.chapters(book.id);
        if (!mounted) return;
        updates += await shelf.check(item, chapters);
      } catch (_) {
        _failed.add(onlineBookPath(book));
      } finally {
        _client?.close();
        _client = null;
      }
      if (!mounted) return;
      setState(() => _done = _done! + 1);
      if (item != items.last) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }
    }
    if (!mounted) return;
    ref.invalidate(onlineFollowsProvider);
    setState(() {
      _done = null;
      _summary = [
        '已检查 ${items.length} 本',
        if (updates > 0) '新增 $updates 章',
        if (_failed.isNotEmpty) '${_failed.length} 本失败',
      ].join(' · ');
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(onlineFollowsProvider);
    final autoCheck = ref.watch(onlineAutoCheckProvider);
    final catalog = ref.watch(onlineCatalogProvider).valueOrNull;
    if (catalog == null) return const SliverToBoxAdapter();
    return result.when(
      loading: () => const _Busy(),
      error: (_, _) =>
          _Retry('读取追更列表失败', () => ref.invalidate(onlineFollowsProvider)),
      data: (rows) {
        final items = rows
            .where((r) => widget.site == null || r.book.site == widget.site)
            .toList();
        if (items.isEmpty) {
          return const _EmptyShelf(
            icon: AppIcons.heart,
            title: '还没有追更的漫画',
            message: '在漫画详情点「加入追更」，就能在这里检查新章节。',
          );
        }
        bool available(OnlineFollow item) =>
            catalog.find(item.book.site)?.enabled == true;
        final enabled = items.where(available).toList();
        if (autoCheck.asData case final pref?) _onEntry(enabled, pref.value);
        return SliverMainAxisGroup(
          slivers: [
            if (autoCheck.hasError)
              _Retry(
                '读取自动检查设置失败',
                () => ref.invalidate(onlineAutoCheckProvider),
              )
            else
              SliverToBoxAdapter(
                child: AppSwitchRow(
                  title: const Text('进入时自动检查更新'),
                  subtitle: const Text('仅检查当前列表中来源已启用、上次成功检查已满 6 小时的漫画'),
                  value: autoCheck.valueOrNull ?? false,
                  onChanged: _done != null || _saving || autoCheck.isLoading
                      ? null
                      : _setAutoCheck,
                ),
              ),
            _Heading(
              '追更',
              count: items.length,
              action: UiButton.ghost(
                size: UiControlSize.compact,
                leading: const Icon(AppIcons.refresh, size: 14),
                onPressed: _done == null && enabled.isNotEmpty
                    ? () => _check(enabled)
                    : null,
                child: Text(_done == null ? '检查更新' : '检查中 $_done/$_total'),
              ),
            ),
            if (_summary != null) _ShelfHint(_summary!),
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (context, i) {
                final row = items[i];
                final book = _currentBook(row.book, catalog);
                return _BookRow(
                  book,
                  caption: [
                    book.site.name,
                    if (!available(row)) '来源未启用',
                    if (_failed.contains(onlineBookPath(row.book))) '检查失败',
                    if (row.book.subtitle.isNotEmpty) row.book.subtitle,
                  ].join(' · '),
                  badge: row.updates.isEmpty
                      ? null
                      : '${row.updates.length} 个更新',
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _ShelfHint extends StatelessWidget {
  const _ShelfHint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          height: 1.6,
        ),
      ),
    ),
  );
}

String _size(int bytes) => switch (bytes) {
  < 1024 => '$bytes B',
  < 1024 * 1024 => '${(bytes / 1024).ceil()} KB',
  < 1024 * 1024 * 1024 => '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB',
  _ => '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB',
};

class _OfflineList extends ConsumerWidget {
  const _OfflineList({required this.site});
  final OnlineSite? site;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(offlineListProvider)
        .when(
          loading: () => const _Busy(),
          error: (_, _) =>
              _Retry('读取下载列表失败', () => ref.invalidate(offlineListProvider)),
          data: (rows) {
            final groups = <String, List<OfflineChapter>>{};
            int bytes = 0;
            for (final entry in rows.values) {
              if (site != null && entry.book.site != site) continue;
              (groups[onlineBookPath(entry.book)] ??= []).add(entry);
              bytes += entry.size + entry.partialBytes;
            }
            final items = groups.values.toList();
            if (items.isEmpty) {
              return const _EmptyShelf(
                icon: AppIcons.download,
                title: '还没有下载的漫画',
                message: '点章节旁的下载图标，保存后可断网阅读。',
              );
            }
            return SliverMainAxisGroup(
              slivers: [
                _Heading('离线漫画  ${items.length} · ${_size(bytes)}'),
                SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final group = items[i];
                    final book = group.first.book;
                    final complete = group
                        .where((item) => item.size > 0)
                        .length;
                    return _BookRow(
                      book,
                      offline: true,
                      caption: [
                        book.site.name,
                        '$complete 章',
                        if (complete != group.length) '有未完成下载',
                        if (book.subtitle.isNotEmpty) book.subtitle,
                      ].join(' · '),
                    );
                  },
                ),
              ],
            );
          },
        );
  }
}

class _TransferBar extends ConsumerWidget {
  const _TransferBar({this.limit = 1200});
  final double limit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(onlineDownloadProvider);
    if (task == null) return const SizedBox.shrink();
    return _PageInset(
      limit: limit,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (task.active)
                  Text(
                    task.total == 0
                        ? '正在读取页数…'
                        : '${task.done} / ${task.total}',
                  )
                else if (!task.paused)
                  const Text('下载完成'),
                if (task.active)
                  Tooltip(
                    message: '暂停下载',
                    child: UiIconButton.ghost(
                      icon: const Icon(AppIcons.pause, size: 16),
                      onPressed: ref
                          .read(onlineDownloadProvider.notifier)
                          .pause,
                    ),
                  )
                else if (task.paused)
                  UiButton.ghost(
                    size: UiControlSize.compact,
                    onPressed: ref.read(onlineDownloadProvider.notifier).resume,
                    child: Text(task.error == null ? '继续下载' : '重试'),
                  ),
                UiButton.ghost(
                  size: UiControlSize.compact,
                  onPressed: ref.read(onlineDownloadProvider.notifier).dismiss,
                  child: Text(task.active ? '取消下载' : '关闭'),
                ),
              ],
            ),
            if (task.active)
              LinearProgressIndicator(
                value: task.total > 0 ? task.done / task.total : 0,
              )
            else if (task.paused && task.error == null)
              Text(
                '已暂停 · 关闭会清空待下载列表，已保存的页面可从「已下载」续传',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else if (task.error != null)
              Text(
                task.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }
}

class _BookRow extends StatelessWidget {
  const _BookRow(
    this.book, {
    required this.caption,
    this.progress,
    this.offline = false,
    this.badge,
  });
  final bool offline;
  final String? badge, progress;
  final OnlineBook book;
  final String caption;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final narrow =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    final location = progress == null
        ? null
        : Text(
            progress!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
    return AppContentRow(
      contentPadding: EdgeInsets.symmetric(
        horizontal: narrow ? 4 : 12,
        vertical: 10,
      ),
      leading: SizedBox(width: 48, height: 64, child: _Cover(book)),
      title: Text(
        book.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (narrow && location != null) location,
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (!narrow && location != null)
            SizedBox(width: 210, child: location),
          if (badge != null)
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: .08),
                borderRadius: _pill,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  badge!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            )
          else
            const Icon(AppIcons.chevronRight, size: 15),
        ],
      ),
      onTap: () => context.push(
        offline ? '${AppRoutes.onlineTitle}?offline=1' : AppRoutes.onlineTitle,
        extra: book,
      ),
    );
  }
}

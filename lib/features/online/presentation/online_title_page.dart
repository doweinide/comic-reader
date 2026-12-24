part of 'online_page.dart';

class OnlineTitlePage extends ConsumerStatefulWidget {
  const OnlineTitlePage({super.key, required this.book, this.offline = false});
  final bool offline;
  final OnlineBook book;
  @override
  ConsumerState<OnlineTitlePage> createState() => _OnlineTitlePageState();
}

class _OnlineTitlePageState extends ConsumerState<OnlineTitlePage> {
  bool _opening = false;
  bool _descending = false;
  bool _saving = false;

  Future<void> _changeFollow(
    bool following,
    List<OnlineChapter> chapters, {
    bool seen = false,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final shelf = ref.read(onlineShelfProvider);
      if (seen) {
        await shelf.markSeen(widget.book, chapters);
      } else if (following) {
        await shelf.unfollow(widget.book);
      } else {
        await shelf.follow(widget.book, chapters);
      }
      if (mounted) ref.invalidate(onlineFollowsProvider);
    } catch (_) {
      if (mounted) AppToast.error(context, '更新追更记录失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _manage(
    OnlineChapter chapter,
    int index,
    OfflineChapter? saved,
  ) async {
    if (saved == null) {
      final confirmed = await AppDialog.confirm(
        context,
        title: '下载本章？',
        content:
            '「${chapter.title}」${chapter.pages == 0 ? "将先读取页数，再保存到当前书库" : "共 ${chapter.pages} 页，将保存在当前书库"}。请仅下载获准离线阅读的内容。',
        confirmText: '开始下载',
      );
      if (!mounted || !confirmed) return;
      await ref
          .read(onlineDownloadProvider.notifier)
          .start(widget.book, chapter, index);
    } else {
      final confirmed = await AppDialog.confirm(
        context,
        title: '移除离线副本？',
        content: '将移除「${chapter.title}」的本机下载。追更、阅读进度和书签都会保留。',
        confirmText: '移除副本',
        isDestructive: true,
      );
      if (!mounted || !confirmed) return;
      try {
        await ref.read(offlineChaptersProvider).remove(saved);
        if (mounted) {
          ref.invalidate(offlineListProvider);
          final task = ref.read(onlineDownloadProvider);
          if (task?.active == false &&
              task?.path == onlineChapterPath(widget.book, chapter)) {
            ref.read(onlineDownloadProvider.notifier).dismiss();
          }
        }
      } catch (_) {
        if (mounted) AppToast.error(context, '未能移除离线副本，请检查存储权限');
      }
    }
  }

  Future<void> _read(
    List<OnlineChapter> chapters,
    OnlineChapter selected, {
    bool resume = false,
  }) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final book = widget.book;
      final result = await ref
          .read(onlineLibraryProvider)
          .open(book, chapters, selected);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await context.push(
        AppRoutes.onlineReaderPath(
          book.site.key,
          result.comicId,
          resume ? null : result.chapterId,
          offline: widget.offline,
        ),
      );
      if (mounted) ref.invalidate(onlinePositionProvider(book));
    } catch (_) {
      if (mounted) AppToast.error(context, '未能打开漫画，请刷新目录后重试');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final theme = Theme.of(context);
    final source = onlineChaptersProvider(book);
    final saved = ref.watch(offlineListProvider);
    final downloads = saved.valueOrNull ?? const <String, OfflineChapter>{};
    final path = onlineBookPath(book);
    final local =
        downloads.values
            .where((item) => onlineBookPath(item.book) == path)
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
    final complete = local
        .where((item) => item.size > 0)
        .map((item) => item.chapter)
        .toList();
    final disabled =
        !widget.offline &&
        ref
                .watch(onlineCatalogProvider)
                .asData
                ?.value
                .find(book.site)
                ?.enabled !=
            true;
    final result = widget.offline
        ? saved.whenData((_) => complete)
        : disabled
        ? const AsyncData<List<OnlineChapter>>([])
        : ref.watch(source);
    final chapters = result.valueOrNull ?? const <OnlineChapter>[];
    final following = ref.watch(onlineFollowsProvider);
    final tracked = following.valueOrNull
        ?.where((f) => onlineBookPath(f.book) == path)
        .firstOrNull;
    final busy = ref.watch(
      onlineDownloadProvider.select(
        (task) => task?.active == true ? task!.path : null,
      ),
    );
    final progress = ref.watch(onlinePositionProvider(book));
    final position = progress.valueOrNull;
    final current = position == null
        ? null
        : chapters
              .where((c) => onlineChapterPath(book, c) == position.chapterPath)
              .firstOrNull;
    final ready =
        chapters.isNotEmpty &&
        !_opening &&
        !result.isLoading &&
        !result.hasError &&
        !progress.hasError &&
        !progress.isLoading;
    return _OnlineFrame(
      title: widget.offline ? '${book.site.name} · 离线阅读' : book.site.name,
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.offline && (!disabled || tracked != null))
            UiButton.ghost(
              size: UiControlSize.compact,
              leading: Icon(
                tracked == null ? AppIcons.heart : AppIcons.heartFill,
                size: 16,
              ),
              foregroundColor: tracked == null
                  ? null
                  : theme.colorScheme.primary,
              onPressed:
                  _saving ||
                      following.isLoading ||
                      following.hasError ||
                      tracked == null && !result.hasValue
                  ? null
                  : () => _changeFollow(tracked != null, chapters),
              child: Text(tracked == null ? '加入追更' : '已追更'),
            ),
          if (!widget.offline && !disabled)
            Tooltip(
              message: '刷新目录',
              child: UiIconButton.ghost(
                icon: const Icon(AppIcons.refresh),
                onPressed: result.isLoading || _opening
                    ? null
                    : () => ref.invalidate(source),
              ),
            ),
        ],
      ),
      child: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: _TransferBar()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 18,
                children: [
                  _Cover(
                    book,
                    width: MediaQuery.sizeOf(context).width <= 420 ? 76 : 104,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          book.title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (book.subtitle.isNotEmpty)
                          Text(book.subtitle, style: theme.textTheme.bodySmall),
                        if (position != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              current == null && result.hasValue && !disabled
                                  ? (widget.offline
                                        ? '上次阅读的章节尚未下载'
                                        : '上次阅读的版本已不在目录中，原记录已保留')
                                  : current != null
                                  ? '${current.title} · 第 ${position.page + 1} 页'
                                  : '',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        if (ready || _opening)
                          Padding(
                            padding: const EdgeInsets.only(top: 14),
                            child: UiButton(
                              borderRadius: BorderRadius.circular(24),
                              onPressed: ready
                                  ? () => _read(
                                      chapters,
                                      current ?? chapters.first,
                                      resume: current != null,
                                    )
                                  : null,
                              leading: const Icon(AppIcons.playFill, size: 14),
                              child: Text(current != null ? '继续阅读' : '开始阅读'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!widget.offline && following.hasError)
            _Retry('读取追更记录失败', () => ref.invalidate(onlineFollowsProvider)),
          if (saved.hasError)
            _Retry('读取下载记录失败', () => ref.invalidate(offlineListProvider)),
          if (!widget.offline && complete.isNotEmpty)
            SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: UiButton.ghost(
                  leading: const Icon(AppIcons.cloudCheck, size: 16),
                  onPressed: () => context.push(
                    '${AppRoutes.onlineTitle}?offline=1',
                    extra: local.first.book,
                  ),
                  child: Text('只看已下载 · ${complete.length} 章'),
                ),
              ),
            ),
          if (!widget.offline &&
              !disabled &&
              tracked != null &&
              tracked.updates.isNotEmpty &&
              result.hasValue)
            _Heading(
              '${tracked.updates.length} 个更新',
              action: UiButton.ghost(
                size: UiControlSize.compact,
                onPressed: _saving
                    ? null
                    : () => _changeFollow(true, chapters, seen: true),
                child: const Text('清除更新提示'),
              ),
            ),
          if (widget.offline)
            for (final partial in local.where((e) => e.size == 0))
              SliverToBoxAdapter(
                child: AppContentRow(
                  title: Text(
                    partial.chapter.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: const Text('下载未完成'),
                  trailing: UiButton.ghost(
                    onPressed: busy == null
                        ? () => _manage(partial.chapter, partial.order, partial)
                        : null,
                    child: const Text('移除'),
                  ),
                ),
              ),
          _Heading(
            chapters.isEmpty ? '章节目录' : '章节目录  ${chapters.length}',
            action: chapters.length < 2
                ? null
                : UiButton.ghost(
                    size: UiControlSize.compact,
                    onPressed: () => setState(() => _descending = !_descending),
                    child: Text(_descending ? '倒序' : '正序'),
                  ),
          ),
          if (progress.hasError)
            _Retry('读取进度失败', () => ref.invalidate(onlinePositionProvider(book)))
          else if (disabled)
            const _ShelfHint('来源已停用或移除。可从「已下载」阅读，或在「漫画源」中恢复来源。')
          else if (result.isLoading)
            const _Busy()
          else if (result.hasError && !widget.offline)
            _Retry(
              result.error is AppException
                  ? (result.error as AppException).toFailure().displayMessage
                  : '无法读取目录',
              () => ref.invalidate(source),
            )
          else if (chapters.isEmpty)
            _ShelfHint(widget.offline ? '暂无完整的离线章节' : '此版本暂无可直接阅读的章节')
          else
            SliverList.builder(
              itemCount: chapters.length,
              itemBuilder: (context, i) {
                final index = _descending ? chapters.length - i - 1 : i;
                final chapter = chapters[index];
                final key = onlineChapterPath(book, chapter);
                final copy = downloads[key];
                final newVersion =
                    !widget.offline &&
                    (tracked?.updates.contains(chapter.id) ?? false);
                return AppContentRow(
                  title: Text(
                    chapter.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  ordinal: index + 1,
                  selected: current == chapter,
                  enabled: ready,
                  subtitle: Text(
                    [
                      if (newVersion) '新',
                      if (chapter.pages > 0 || copy != null)
                        '${copy?.chapter.pages ?? chapter.pages} 页'
                      else
                        '打开时读取页数',
                      if (copy != null)
                        copy.size == 0 ? '未完成' : '已下载 · ${_size(copy.size)}',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: newVersion ? theme.colorScheme.primary : null,
                    ),
                  ),
                  trailing: Tooltip(
                    message: copy == null
                        ? '下载 ${chapter.title}'
                        : '移除下载 ${chapter.title}',
                    child: UiIconButton.ghost(
                      icon: Icon(
                        copy == null
                            ? AppIcons.download
                            : widget.offline || copy.size == 0
                            ? AppIcons.trash
                            : AppIcons.cloudCheck,
                        size: 17,
                      ),
                      onPressed: busy != null || !ready || !saved.hasValue
                          ? null
                          : () => _manage(chapter, index, copy),
                    ),
                  ),
                  onTap: ready ? () => _read(chapters, chapter) : null,
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}

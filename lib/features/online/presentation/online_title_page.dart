part of 'online_page.dart';

class OnlineTitlePage extends ConsumerStatefulWidget {
  const OnlineTitlePage({super.key, required this.book, this.offline = false});
  final bool offline;
  final OnlineBook book;
  @override
  ConsumerState<OnlineTitlePage> createState() => _OnlineTitlePageState();
}

class _OnlineTitlePageState extends ConsumerState<OnlineTitlePage> {
  final _coverKey = GlobalKey();
  final _chapterTag = Object();
  ({int index, Size coverSize})? _chapterAnchor;
  bool _opening = false;
  bool _descending = false;
  bool _saving = false;
  Set<String>? _selected;
  String? _matching;

  Future<void> _match(OfflineChapter target) async {
    if (_matching != null) return;
    setState(() => _matching = target.token);
    try {
      final matcher = OfflineBookmarks(ref.read(offlineChaptersProvider));
      final options = await matcher.find(target);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (options.isEmpty) {
        await AppDialog.show(
          context,
          title: '未找到匹配的书签',
          content: '只查找当前书库中其他来源的完整下载，要求每一页的内容和顺序都一致。',
        );
        return;
      }
      final match = options.length == 1
          ? options.single
          : await showUiDialog<BookmarkMatch>(
              context: context,
              builder: (ctx) => UiDialog(
                title: const Text('选择书签来源'),
                actions: [
                  UiButton.outline(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('取消'),
                  ),
                ],
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final option in options)
                      AppContentRow(
                        title: Text(
                          '${option.source.book.title} · ${option.source.chapter.title}',
                        ),
                        subtitle: Text(
                          '${option.source.book.site.name} · ${option.count} 条书签',
                        ),
                        onTap: () => Navigator.pop(ctx, option),
                      ),
                  ],
                ),
              ),
            );
      if (!mounted || match == null) return;
      final from = match.source;
      final confirmed = await AppDialog.confirm(
        context,
        title: '复制 ${match.count} 条跨源书签？',
        content:
            '从「${from.book.site.name} · ${from.book.title} · ${from.chapter.title}」复制到「${target.book.site.name} · ${target.chapter.title}」。包含选区与笔记，跳过已有书签。原书签和阅读进度都会保留。',
        confirmText: '复制书签',
      );
      if (!mounted || !confirmed) return;
      final count = await matcher.copy(match);
      if (mounted) {
        AppToast.success(context, count == 0 ? '这些书签已存在' : '已复制 $count 条书签');
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(
          context,
          e is AppException ? e.toFailure().displayMessage : '无法匹配书签，请检查离线副本',
        );
      }
    } finally {
      if (mounted) setState(() => _matching = null);
    }
  }

  Future<void> _downloadSelected(List<(int, OnlineChapter)> selected) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '下载选中的 ${selected.length} 章？',
      content: '按目录顺序逐章下载，未完成的章节将先校验再续传。请确认有足够空间，且已获准离线阅读这些内容。',
      confirmText: '开始下载',
    );
    if (!mounted || !confirmed) return;
    setState(() => _selected = null);
    await ref
        .read(onlineDownloadProvider.notifier)
        .startBatch(widget.book, selected);
  }

  Future<void> _resume(OfflineChapter item) async {
    final confirmed = await AppDialog.confirm(
      context,
      title: '继续下载「${item.chapter.title}」？',
      content: '将连接「${item.book.site.name}」，校验已保存的 ${item.done} 页后继续下载。',
      confirmText: '继续下载',
    );
    if (!mounted || !confirmed) return;
    await ref
        .read(onlineDownloadProvider.notifier)
        .start(item.book, item.chapter, item.order);
  }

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

  ({int index, Size coverSize})? _anchorFor(int? chapterIndex) {
    final source = _coverKey.currentContext;
    if (chapterIndex == null ||
        source == null ||
        !canPlayReaderOpening(source)) {
      return null;
    }
    final cover = source.findRenderObject() as RenderBox;
    final viewport =
        Scrollable.of(source).context.findRenderObject() as RenderBox;
    final origin = cover.localToGlobal(Offset.zero, ancestor: viewport);
    if ((origin & cover.size).overlaps(Offset.zero & viewport.size)) {
      return null;
    }
    return (index: chapterIndex, coverSize: cover.size);
  }

  Future<void> _read(
    List<OnlineChapter> chapters,
    OnlineChapter selected, {
    bool resume = false,
    int? chapterIndex,
  }) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _chapterAnchor = _anchorFor(chapterIndex);
    });
    try {
      final book = widget.book;
      final result = await ref
          .read(onlineLibraryProvider)
          .open(book, chapters, selected);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final ReaderCoverEntry entry = (
        coverTag: _chapterAnchor == null ? _coverKey : _chapterTag,
        bookmark: null,
      );
      await context.push(
        AppRoutes.onlineReaderPath(
          book.site.key,
          result.comicId,
          resume ? null : result.chapterId,
          offline: widget.offline,
        ),
        extra: entry,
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
    final otherCopies = {
      if (widget.offline)
        for (final item in downloads.values)
          if (item.size > 0 && item.book.site != book.site)
            (item.size, item.chapter.pages),
    };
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
    final enabled =
        ref
            .watch(onlineCatalogProvider)
            .asData
            ?.value
            .find(book.site)
            ?.enabled ==
        true;
    final disabled = !widget.offline && !enabled;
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
        (task) =>
            task?.active == true || task?.paused == true ? task!.path : null,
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
    final selecting =
        _selected != null && !widget.offline && ready && busy == null;
    final available = [
      if (selecting)
        for (final pair in chapters.indexed)
          if ((downloads[onlineChapterPath(book, pair.$2)]?.size ?? 0) == 0)
            pair,
    ];
    final selection = available
        .where((e) => _selected!.contains(e.$2.id))
        .toList();
    final controls = Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        if (ready || _opening)
          UiButton(
            borderRadius: _pill,
            padding: const EdgeInsets.symmetric(horizontal: 18),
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
        if (!widget.offline && (!disabled || tracked != null))
          UiButton.ghost(
            borderRadius: _pill,
            backgroundColor: theme.colorScheme.onSurface.withValues(
              alpha: .055,
            ),
            leading: Icon(
              tracked == null ? AppIcons.heart : AppIcons.heartFill,
              size: 16,
            ),
            foregroundColor: tracked == null ? null : theme.colorScheme.primary,
            onPressed:
                _saving ||
                    following.isLoading ||
                    following.hasError ||
                    tracked == null && !result.hasValue
                ? null
                : () => _changeFollow(tracked != null, chapters),
            child: Text(tracked == null ? '加入追更' : '已追更'),
          ),
        if (!widget.offline && complete.isNotEmpty)
          UiButton.ghost(
            borderRadius: _pill,
            leading: const Icon(AppIcons.cloudCheck, size: 16),
            onPressed: () => context.push(
              '${AppRoutes.onlineTitle}?offline=1',
              extra: local.first.book,
            ),
            child: Text('只看已下载 · ${complete.length} 章'),
          ),
      ],
    );
    final content = _OnlineScroll(
      limit: 980,
      slivers: [
        SliverToBoxAdapter(
          child: _Panel(
            backdrop: book.cover == null || widget.offline
                ? null
                : _CoverFade(book),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 530;
                final width = compact ? 84.0 : 132.0;
                final muted = theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Row(
                      spacing: compact ? 16 : 26,
                      children: [
                        SizedBox(
                          width: width,
                          height: width * 1.36,
                          key: _coverKey,
                          child: Hero(tag: _coverKey, child: _Cover(book)),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 8,
                            children: [
                              Tooltip(
                                message: book.title,
                                child: Text(
                                  book.title,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontSize: compact ? 18 : 25,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (book.subtitle.isNotEmpty)
                                Text(
                                  book.subtitle,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: muted,
                                ),
                              if (position != null &&
                                  (current != null ||
                                      result.hasValue && !disabled))
                                Text(
                                  current != null
                                      ? '${current.title} · 第 ${position.page + 1} 页'
                                      : widget.offline
                                      ? '上次阅读的章节尚未下载'
                                      : '上次阅读的版本已不在目录中，原记录已保留',
                                  style: muted,
                                ),
                              if (!compact && controls.children.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: controls,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (compact && controls.children.isNotEmpty) controls,
                  ],
                );
              },
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 10)),
        if (!widget.offline && following.hasError)
          _Retry('读取追更记录失败', () => ref.invalidate(onlineFollowsProvider)),
        if (saved.hasError)
          _Retry('读取下载记录失败', () => ref.invalidate(offlineListProvider)),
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
                subtitle: Text(
                  [
                    '未完成 ${partial.done}/${partial.chapter.pages} 页',
                    if (partial.partialBytes > 0) _size(partial.partialBytes),
                    if (!enabled) '来源未启用',
                  ].join(' · '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (enabled && partial.signature != null)
                      UiButton.ghost(
                        size: UiControlSize.compact,
                        onPressed: busy == null ? () => _resume(partial) : null,
                        child: const Text('续传'),
                      ),
                    UiButton.ghost(
                      size: UiControlSize.compact,
                      onPressed: busy == null
                          ? () =>
                                _manage(partial.chapter, partial.order, partial)
                          : null,
                      child: const Text('移除'),
                    ),
                  ],
                ),
              ),
            ),
        _Heading(
          '章节目录',
          count: chapters.isEmpty ? null : chapters.length,
          action: chapters.length < 2
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.offline &&
                        !selecting &&
                        chapters.any(
                          (c) =>
                              (downloads[onlineChapterPath(book, c)]?.size ??
                                  0) ==
                              0,
                        ))
                      UiButton.ghost(
                        size: UiControlSize.compact,
                        onPressed: busy != null || !ready || !saved.hasValue
                            ? null
                            : () => setState(() => _selected = <String>{}),
                        child: const Text('批量下载'),
                      ),
                    UiButton.ghost(
                      size: UiControlSize.compact,
                      onPressed: () =>
                          setState(() => _descending = !_descending),
                      leading: Icon(
                        _descending
                            ? AppIcons.sortDescending
                            : AppIcons.sortAscending,
                        size: 14,
                      ),
                      child: Text(_descending ? '倒序' : '正序'),
                    ),
                  ],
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
              final canSelect = copy == null || copy.size == 0;
              final checked = _selected?.contains(chapter.id) == true;
              void toggle() => setState(() {
                if (!_selected!.remove(chapter.id)) {
                  _selected!.add(chapter.id);
                }
              });
              final resume =
                  copy != null && copy.size == 0 && copy.signature != null;
              final newVersion =
                  !widget.offline &&
                  (tracked?.updates.contains(chapter.id) ?? false);
              final row = AppContentRow(
                title: Text(
                  chapter.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                ordinal: index + 1,
                primaryActionIcon: selecting ? null : AppIcons.playFill,
                selected: selecting ? checked : current == chapter,
                enabled: ready,
                subtitle: Text(
                  [
                    if (newVersion) '新',
                    if (chapter.pages > 0 || copy != null)
                      '${copy?.chapter.pages ?? chapter.pages} 页'
                    else
                      '打开时读取页数',
                    if (copy != null)
                      copy.size == 0
                          ? '未完成 ${copy.done}/${copy.chapter.pages}'
                          : '已下载 · ${_size(copy.size)}',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: newVersion ? theme.colorScheme.primary : null,
                  ),
                ),
                trailing: selecting
                    ? FCheckbox(
                        value: checked,
                        onChange: canSelect ? (_) => toggle() : null,
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (copy != null &&
                              otherCopies.contains((
                                copy.size,
                                copy.chapter.pages,
                              )))
                            Tooltip(
                              message: '匹配跨源书签 ${chapter.title}',
                              child: UiIconButton.ghost(
                                icon: _matching == copy.token
                                    ? const SizedBox.square(
                                        dimension: 16,
                                        child: UiLoading(),
                                      )
                                    : const Icon(AppIcons.bookMarked, size: 17),
                                onPressed: ready && _matching == null
                                    ? () => _match(copy)
                                    : null,
                              ),
                            ),
                          Tooltip(
                            message: resume
                                ? '续传 ${chapter.title}'
                                : copy == null
                                ? '下载 ${chapter.title}'
                                : '移除下载 ${chapter.title}',
                            child: UiIconButton.ghost(
                              icon: Icon(
                                copy == null || resume
                                    ? AppIcons.download
                                    : widget.offline || copy.size == 0
                                    ? AppIcons.trash
                                    : AppIcons.cloudCheck,
                                size: 17,
                              ),
                              onPressed:
                                  busy != null || !ready || !saved.hasValue
                                  ? null
                                  : resume
                                  ? () => _resume(copy)
                                  : () => _manage(chapter, index, copy),
                            ),
                          ),
                        ],
                      ),
                onTap: selecting
                    ? (canSelect ? toggle : null)
                    : ready
                    ? () => _read(chapters, chapter, chapterIndex: index)
                    : null,
              );
              final anchor = _chapterAnchor;
              if (anchor == null || index != anchor.index) return row;
              // 长目录的封面已滚出视口。仅为选中的行提供一个开合锚点，
              // Hero 在浮层绘制封面，目录内仍显示原序号，返回时无需滚动。
              return Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  row,
                  PositionedDirectional(
                    start: AppContentRow.horizontalInset,
                    width: AppContentRow.ordinalWidth,
                    height:
                        AppContentRow.ordinalWidth /
                        anchor.coverSize.aspectRatio,
                    child: Offstage(
                      child: FittedBox(
                        // 保持详情封面的解码尺寸，避免为序号大小重解一次。
                        child: SizedBox.fromSize(
                          size: anchor.coverSize,
                          child: Hero(tag: _chapterTag, child: _Cover(book)),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
    return _OnlineFrame(
      title: widget.offline ? '${book.site.name} · 离线阅读' : book.site.name,
      limit: 980,
      action: widget.offline || disabled
          ? null
          : Tooltip(
              message: '刷新目录',
              child: UiIconButton.ghost(
                icon: const Icon(AppIcons.refresh),
                onPressed: result.isLoading || _opening
                    ? null
                    : () => ref.invalidate(source),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _TransferBar(limit: 980),
          if (selecting)
            _PageInset(
              limit: 980,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                children: [
                  UiButton.ghost(
                    onPressed: () => setState(() => _selected = null),
                    child: const Text('取消'),
                  ),
                  UiButton.ghost(
                    onPressed: () => setState(
                      () => _selected = selection.length == available.length
                          ? <String>{}
                          : available.map((e) => e.$2.id).toSet(),
                    ),
                    child: Text(
                      selection.length == available.length ? '取消全选' : '全选',
                    ),
                  ),
                  UiButton(
                    onPressed: selection.isEmpty
                        ? null
                        : () => _downloadSelected(selection),
                    child: Text('下载 ${selection.length} 章'),
                  ),
                ],
              ),
            ),
          Expanded(child: content),
        ],
      ),
    );
  }
}

// Reuse the visible cover's provider. Saved shelf labels have no image URL.
class _CoverFade extends ConsumerWidget {
  const _CoverFade(this.book);
  final OnlineBook book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(onlineCoverProvider(book)).valueOrNull;
    if (bytes == null) return const SizedBox.shrink();
    final compact =
        MediaQuery.sizeOf(context).width <= appCompactNavigationWidth;
    return Align(
      alignment: Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: compact ? 1 : .55,
        heightFactor: 1,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: LinearGradient(
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: compact ? .10 : .24),
            ],
          ).createShader,
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -.25),
            cacheWidth: compact ? 64 : 400,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

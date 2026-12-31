part of 'online_page.dart';

class OnlineBtPage extends ConsumerWidget {
  const OnlineBtPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connect = ref.watch(btClientProvider);
    return _BtSession(key: ObjectKey(connect), create: connect);
  }
}

class _BtSession extends ConsumerStatefulWidget {
  const _BtSession({super.key, required this.create});
  final QBittorrent Function(String) create;
  @override
  ConsumerState<_BtSession> createState() => _BtSessionState();
}

class _BtSessionState extends ConsumerState<_BtSession> {
  final _address = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _link = TextEditingController();
  final _keyword = TextEditingController();
  bool _indexOpen = false;
  List<BtSearchHit>? _hits;
  Future<void>? _activeSearch;
  final _selected = <int>{};
  QBittorrent? _client;
  bool _connected = false;
  List<BtTask> _tasks = [];
  BtCatalog? _draft, _detail;
  Future<int?>? _capacity;
  Timer? _poll;
  int _revision = 0;
  bool _polling = false;
  String? _error, _operation;
  CancelToken? _token;
  double? _progress;
  bool get _busy => _operation != null;

  void _disconnect() {
    _revision++;
    _poll?.cancel();
    _token?.cancel();
    _client?.close();
    _client = null;
    _connected = false;
    _link.clear();
    _password.clear();
    _closeIndex();
    _error = null;
    _tasks = [];
    _detail = _draft = null;
    _capacity = null;
    _selected.clear();
  }

  @override
  void dispose() {
    _disconnect();
    _address.dispose();
    _user.dispose();
    _password.dispose();
    _link.dispose();
    _keyword.dispose();
    super.dispose();
  }

  void _failed(Object error) {
    if (error is UnauthorizedException) _disconnect();
    if (error is BtSpaceShortage) {
      final missing = _size(error.requiredBytes - error.freeBytes);
      _error =
          '下载器空间不足，还差 $missing。'
          '${error.added ? "任务已暂停，清理后可恢复。" : "请清理空间或减少选卷后重试。"}';
      return;
    }
    _error = error is AppException ? error.message : '操作失败，请检查下载器连接和文件后重试';
  }

  Future<void> _run(
    String operation,
    Future<void> Function() action, {
    bool cancelable = false,
  }) async {
    if (_busy) return;
    _revision++;
    setState(() {
      _error = null;
      _operation = operation;
      if (cancelable) _token = CancelToken();
    });
    try {
      await action();
    } catch (e) {
      if (mounted && _token?.isCancelled != true) _failed(e);
    } finally {
      if (mounted) {
        setState(() {
          _token = null;
          _operation = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _connect() => _run('连接下载器', () async {
    final QBittorrent client;
    try {
      client = widget.create(_address.text);
    } on ParseException {
      throw const ParseException(
        message: '请填写完整的 WebUI 根地址，不含账号、参数或片段。公网需使用 HTTPS',
      );
    }
    _client = client;
    try {
      if (client.base.scheme == 'http') {
        final ok = await AppDialog.confirm(
          context,
          title: '通过 HTTP 连接下载器？',
          content:
              '账号、密码和文件会以明文传输。请仅在可信网络中连接 ${client.base.authority}，建议使用 HTTPS。',
          confirmText: '继续连接',
        );
        if (!mounted || !ok) return;
      }
      await client.connect(_user.text, _password.text);
      if (!mounted) return;
      _connected = true;
      _password.clear();
      _poll = Timer.periodic(
        const Duration(seconds: 4),
        (_) => _refreshVisible(),
      );
      await _load();
    } finally {
      if (!_connected) client.close();
    }
  });

  Future<void> _refreshVisible() async {
    if (!mounted ||
        _busy ||
        _polling ||
        _draft != null ||
        _indexOpen ||
        _error != null ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _polling = true;
    final revision = _revision;
    try {
      await _load();
    } catch (e) {
      if (mounted && revision == _revision) setState(() => _failed(e));
    } finally {
      _polling = false;
    }
  }

  Future<void> _load({String? expand}) async {
    final revision = _revision;
    final client = _client!;
    final tasks = await client.tasks();
    if (!mounted || revision != _revision) return;
    final task = tasks
        .where((t) => t.id == (expand ?? _detail?.id))
        .firstOrNull;
    final detail = task == null ? null : await client.files(task);
    if (!mounted || revision != _revision) return;
    setState(() {
      _tasks = tasks;
      _detail = detail;
    });
  }

  void _closeIndex() {
    _indexOpen = false;
    _keyword.clear();
    _hits = null;
  }

  Future<void> _search() async {
    if (_busy) return;
    final search = _run('正在搜索 BT 索引', () async {
      final token = _token!;
      _hits = null;
      await for (final page in _client!.search(_keyword.text, token)) {
        if (!mounted || token.isCancelled) return;
        setState(() => _hits = page);
      }
      if (!token.isCancelled) _hits ??= const [];
    }, cancelable: true);
    _activeSearch = search;
    try {
      await search;
    } finally {
      _activeSearch = null;
    }
  }

  Future<void> _chooseHit(String magnet) async {
    // Results arrive incrementally. Let the user choose a hit without waiting
    // for the slowest plugin, and finish cleaning up before fetching metadata.
    final search = _activeSearch;
    if (search != null) {
      if (_token?.isCancelled == true) return;
      _token?.cancel();
      await search;
      if (!mounted || !_indexOpen) return;
    }
    await _preview(true, result: magnet);
  }

  Future<void> _preview(bool magnet, {String? result}) =>
      _run(magnet ? '等待磁力链接的文件列表' : '读取种子文件', () async {
        final client = _client!;
        final BtCatalog catalog;
        if (magnet) {
          catalog = await client.magnet(result ?? _link.text, _token!);
        } else {
          final bytes = await pickBtTorrent();
          if (bytes == null || !mounted) return;
          catalog = await client.torrent(bytes);
        }
        if (!mounted || _token?.isCancelled == true) return;
        if (result == null) _link.clear();
        _select(catalog);
        if (catalog.volumes.length == 1) {
          _selected.add(catalog.volumes.single.key);
        }
      }, cancelable: magnet);

  void _select(BtCatalog catalog) {
    _draft = catalog;
    _selected.clear();
    _error = null;
    _capacity = catalog.available.isEmpty
        ? null
        : _client!.freeBytes(catalog.task).onError<Exception>((_, _) => null);
  }

  Future<void> _add() => _run('正在核对选卷', () async {
    final draft = _draft!;
    try {
      await _client!.add(draft, _selected);
    } on BtSpaceShortage catch (error) {
      if (!mounted) return;
      if (error.added) {
        // The server already accepted the stopped task. Show it instead of
        // letting the user submit the same torrent a second time.
        _draft = null;
        _closeIndex();
        await _load(expand: draft.id);
      } else {
        _capacity = Future.value(error.freeBytes);
      }
      rethrow;
    }
    if (!mounted) return;
    _draft = null;
    _closeIndex();
    await _load(expand: draft.id);
  });

  Future<void> _remove(BtTask task) => _run('移除任务', () async {
    final ok = await AppDialog.confirm(
      context,
      title: '移除下载任务？',
      content: '将从 qBittorrent 移除「${task.name}」，保留下载文件和已导入的漫画。',
      confirmText: '移除任务',
    );
    if (!ok || !mounted) return;
    await _client!.remove(task);
    if (mounted) await _load();
  });

  Future<void> _readImages(BtTask task, BtVolume volume) =>
      _run('核对下载页面', () async {
        final reader = await BtImageReader.open(
          _client!,
          task,
          volume,
          ref.read(onlineLibraryProvider),
        );
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
          await reader.dispose();
          return;
        }
        await context.push(AppRoutes.onlineBtRead, extra: reader);
        if (mounted) await _load();
      });

  Future<void> _open(BtTask task, BtVolume volume) async {
    final client = _client!;
    final ok = await AppDialog.confirm(
      context,
      title: '导入到本地书架？',
      content: [
        '「${volume.path}」将加入公开书架，沿用本地书籍的同步设置。',
        if (!client.direct) volume.images ? '请选择已下载的图片目录。' : '请选择已下载的同名漫画文件。',
        '原文件会保留，请预留 ${_size(volume.size)} 及临时文件所需空间。',
      ].join('\n\n'),
      confirmText: '导入并阅读',
    );
    if (!mounted || !ok) return;
    await _run('准备导入', () async {
      final token = _token!;
      final importer = BtImport(
        client,
        ref.read(fileSystemServiceProvider),
        ref.read(archiveImportServiceProvider),
      );
      final id = await importer.open(
        task,
        volume,
        token: token,
        progress: (value) {
          if (mounted) {
            setState(() {
              _operation = '正在取回文件';
              _progress = value;
            });
          }
        },
        import: (path) async {
          if (!mounted || token.isCancelled) throw invalidBtData;
          setState(() {
            _operation = '正在导入书架';
            _progress = null;
            _token = null;
          });
          final result = await ref.read(openComicFileProvider)(
            path,
            managedImport: true,
          );
          final comic = result.dataOrNull;
          if (comic == null || comic.isPrivate) {
            throw const ParseException(message: '导入失败，请检查漫画格式、隐私状态和剩余空间');
          }
          if (mounted) ref.invalidate(comicThumbnailProvider(comic.id));
          return comic.id;
        },
      );
      if (mounted && id != null) context.push(AppRoutes.readerPath(id));
    }, cancelable: true);
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final limit = _connected ? 880.0 : 540.0;
    return _OnlineFrame(
      limit: limit,
      title: draft != null
          ? '选择下载卷'
          : _indexOpen
          ? 'BT 索引'
          : 'BT 漫画',
      action: !_connected
          ? null
          : UiButton.ghost(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      if (draft != null) {
                        _draft = null;
                        _error = null;
                      } else if (_indexOpen) {
                        _error = null;
                        _closeIndex();
                      } else {
                        _disconnect();
                      }
                    }),
              child: Text(
                draft != null
                    ? '取消选卷'
                    : _indexOpen
                    ? '返回下载'
                    : '断开连接',
              ),
            ),
      child: Column(
        children: [
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_operation case final operation?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                spacing: 10,
                children: [
                  const UiLoading(),
                  Expanded(child: Text(operation)),
                  if (_progress case final value?)
                    Text('${(value * 100).floor()}%'),
                  if (_token != null)
                    UiButton.ghost(
                      onPressed: () => _token?.cancel(),
                      child: const Text('取消'),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _OnlineScroll(
              limit: limit,
              key: PageStorageKey(
                draft?.id ??
                    (_indexOpen
                        ? 'bt-index'
                        : _connected
                        ? 'list'
                        : 'connect'),
              ),
              slivers: [
                if (!_connected)
                  ..._login()
                else if (draft != null)
                  ..._selection(draft)
                else if (_indexOpen)
                  _BtIndex(
                    keyword: _keyword,
                    hits: _hits,
                    onSearch: _busy ? null : _search,
                    onPreview: _busy && _activeSearch == null
                        ? null
                        : _chooseHit,
                  )
                else
                  ..._downloads(_client!),
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ],
            ),
          ),
          if (draft != null && draft.available.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: UiButton(
                onPressed: _busy || _selected.isEmpty ? null : _add,
                child: Text(
                  '下载所选 ${_selected.length} 卷 · ${_size(draft.available.where((v) => _selected.contains(v.key)).fold<int>(0, (sum, v) => sum + v.size))}',
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _login() => [
    SliverToBoxAdapter(
      child: _Panel(
        child: Column(
          spacing: 12,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              spacing: 10,
              children: [
                Icon(
                  AppIcons.download,
                  size: 22,
                  color: Theme.of(context).colorScheme.primary,
                ),
                Expanded(
                  child: Text(
                    '连接 qBittorrent',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              '填写下载器的 WebUI 根地址。支持 HTTPS，可信局域网也可用 HTTP 和私有 IP。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            UiInput(
              controller: _address,
              placeholder: const Text('如 http://192.168.1.10:8080'),
              keyboardType: TextInputType.url,
            ),
            UiInput(controller: _user, placeholder: const Text('WebUI 用户名')),
            UiInput(
              controller: _password,
              obscureText: true,
              placeholder: const Text('WebUI 密码'),
              onSubmitted: (_) => _connect(),
            ),
            UiButton(
              expands: true,
              borderRadius: _pill,
              onPressed: _busy ? null : _connect,
              child: const Text('连接下载器'),
            ),
          ],
        ),
      ),
    ),
    const SliverToBoxAdapter(child: SizedBox(height: 12)),
    const _ShelfHint(
      '按卷下载需要 Web API 2.11.9+，直接取回文件需要 2.16.0+。密码和会话仅在本页使用。退出页面后，下载器仍会按自身设置下载和做种。',
    ),
  ];

  List<Widget> _selection(BtCatalog draft) => [
    _Heading(draft.name),
    if (draft.available.isEmpty)
      const _ShelfHint(
        '没有可下载的漫画。支持 PDF、EPUB、ZIP/CBZ、RAR/CBR、7Z/CB7、TAR/CBT、压缩 TAR 和按目录分组的图片，已跳过空文件、隐藏文件和无效路径。',
      )
    else ...[
      if (draft.task != null)
        const _ShelfHint('这里仅列未选的卷。补选会保留原有进度和暂停状态。')
      else
        _ShelfHint(
          '仅下载勾选的卷。下载位置和做种规则由 qBittorrent 决定。${draft.skipped > 0 ? "已跳过 ${draft.skipped} 个不支持的文件。" : ""}',
        ),
      SliverToBoxAdapter(
        child: FutureBuilder<int?>(
          future: _capacity,
          builder: (context, snapshot) {
            final free = snapshot.data;
            final need = draft.remainingBytes(
              extraFiles: draft.fileIndexes(_selected),
            );
            final low = free != null && need > free;
            final space = snapshot.connectionState == ConnectionState.waiting
                ? '正在检查下载器空间…'
                : free == null
                ? '无法查询空间，请在下载器中确认'
                : '下载器可用 ${_size(free)}';
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                '${low ? "空间不足 · " : ""}$space · 预计还需 ${_size(need)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: low ? Theme.of(context).colorScheme.error : null,
                ),
              ),
            );
          },
        ),
      ),
      _Heading(
        '共 ${draft.available.length} 卷',
        action: UiButton.ghost(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _error = null;
                  if (_selected.length == draft.available.length) {
                    _selected.clear();
                  } else {
                    _selected.addAll(draft.available.map((v) => v.key));
                  }
                }),
          child: Text(
            _selected.length == draft.available.length ? '取消全选' : '全选',
          ),
        ),
      ),
      SliverList.builder(
        itemCount: draft.available.length,
        itemBuilder: (_, i) {
          final volume = draft.available[i];
          final selected = _selected.contains(volume.key);
          void toggle() => setState(() {
            _error = null;
            if (!_selected.remove(volume.key)) _selected.add(volume.key);
          });
          return AppContentRow(
            title: _path(volume.path),
            subtitle: Text(_description(volume)),
            onTap: _busy ? null : toggle,
            selected: selected,
            leading: FCheckbox(
              value: selected,
              onChange: _busy ? null : (_) => toggle(),
            ),
          );
        },
      ),
    ],
  ];

  Widget _path(String path) => Tooltip(
    message: path,
    child: Text(path, maxLines: 2, overflow: TextOverflow.ellipsis),
  );
  String _description(BtVolume volume) => volume.images
      ? '${volume.files.length} 页 · ${_size(volume.size)}'
      : _size(volume.size);

  List<Widget> _downloads(QBittorrent client) {
    final detail = _detail;
    final expanded = _tasks.where((t) => t.id == detail?.id).firstOrNull;
    final volumes = detail?.volumes.where((v) => v.selected).toList() ?? [];
    final at = expanded == null ? -1 : _tasks.indexOf(expanded);
    return [
      _Heading(
        '${client.base.authority} · API ${client.version}',
        action: UiButton.ghost(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _revision++;
                  _error = null;
                  _indexOpen = true;
                }),
          child: const Text('搜索索引'),
        ),
      ),
      if (!client.direct) const _ShelfHint('当前版本需要手动选择本机或挂载目录中的已下载文件。'),
      SliverToBoxAdapter(
        child: _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              UiInput(
                controller: _link,
                placeholder: const Text('粘贴磁力链接'),
                onSubmitted: (_) => _preview(true),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 6,
                children: [
                  UiButton.ghost(
                    onPressed: _busy ? null : () => _preview(false),
                    child: const Text('选择种子文件'),
                  ),
                  UiButton(
                    borderRadius: _pill,
                    onPressed: _busy ? null : () => _preview(true),
                    child: const Text('解析磁力链接'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const _ShelfHint('解析磁力链接会由下载器联系节点。确认选卷后才添加下载任务。'),
      _Heading(
        '本书库的下载 · ${_tasks.length}',
        action: UiButton.ghost(
          onPressed: _busy ? null : () => _run('刷新下载', _load),
          child: const Text('刷新'),
        ),
      ),
      if (_tasks.isEmpty)
        const _ShelfHint('还没有下载任务。添加磁力链接或 .torrent 文件后可以按卷下载。'),
      SliverList.builder(
        itemCount: _tasks.length + volumes.length,
        itemBuilder: (_, i) {
          if (expanded != null && i > at && i <= at + volumes.length) {
            final volume = volumes[i - at - 1];
            final ready = expanded.canRead && volume.ready;
            final readable =
                client.direct && expanded.canRead && volume.canStream;
            return AppContentRow(
              title: _path(volume.path),
              leading: const Icon(AppIcons.bookOpen, size: 17),
              subtitle: Text(
                '${_description(volume)} · ${(volume.progress * 100).floor()}%',
              ),
              trailing: ready || readable
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (readable)
                          UiButton.ghost(
                            size: UiControlSize.compact,
                            onPressed: _busy
                                ? null
                                : () => _readImages(expanded, volume),
                            child: Text(ready ? '直接阅读' : '边下边读'),
                          ),
                        if (ready)
                          UiButton.ghost(
                            size: UiControlSize.compact,
                            onPressed: _busy
                                ? null
                                : () => _open(expanded, volume),
                            child: Text(
                              client.direct
                                  ? '导入并阅读'
                                  : volume.images
                                  ? '选择目录'
                                  : '选择文件',
                            ),
                          ),
                      ],
                    )
                  : null,
            );
          }
          final task = _tasks[at >= 0 && i > at ? i - volumes.length : i];
          final open = task == expanded;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppContentRow(
                selected: open,
                title: _path(task.name),
                subtitle: Text(
                  '${task.status} · ${(task.progress * 100).floor()}% · ${task.seeds} 个种子${task.speed > 0 ? " · ${_size(task.speed)}/s" : ""}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Icon(
                  open ? AppIcons.chevronUp : AppIcons.chevronDown,
                  size: 17,
                ),
                onTap: _busy
                    ? null
                    : () => open
                          ? setState(() {
                              _revision++;
                              _detail = null;
                            })
                          : _run('读取分卷', () => _load(expand: task.id)),
              ),
              if (task.progress < 1)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: LinearProgressIndicator(
                    value: task.progress,
                    minHeight: 2,
                    semanticsLabel: '${task.name} 下载进度',
                  ),
                ),
              if (open && task.advice != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Text(
                    task.advice!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (open)
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    if (detail != null && detail.available.isNotEmpty)
                      UiButton.ghost(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _revision++;
                                _select(detail);
                              }),
                        child: const Text('补选卷'),
                      ),
                    UiButton.ghost(
                      onPressed: _busy ? null : () => _remove(task),
                      child: const Text('移除任务'),
                    ),
                    UiButton.ghost(
                      onPressed: _busy
                          ? null
                          : () => _run('更新任务', () async {
                              await client.setStopped(task, !task.stopped);
                              if (mounted) await _load();
                            }),
                      child: Text(task.stopped ? '恢复' : '暂停'),
                    ),
                  ],
                ),
              if (open && volumes.isEmpty) const Text('未找到已选择的漫画卷，请在下载器中核对。'),
            ],
          );
        },
      ),
    ];
  }
}

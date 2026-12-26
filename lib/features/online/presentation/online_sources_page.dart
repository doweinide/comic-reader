part of 'online_page.dart';

enum _InputMode {
  subscription('订阅或配置'),
  catalog('静态目录'),
  api('漫画 API'),
  komga('Komga', RemoteKind.komga),
  kavita('Kavita', RemoteKind.kavita),
  webdav('WebDAV', RemoteKind.webdav);

  const _InputMode(this.label, [this.kind]);
  final RemoteKind? kind;
  final String label;
}

class OnlineSourcesPage extends ConsumerStatefulWidget {
  const OnlineSourcesPage({super.key});
  @override
  ConsumerState<OnlineSourcesPage> createState() => _OnlineSourcesPageState();
}

class _OnlineSourcesPageState extends ConsumerState<OnlineSourcesPage> {
  final _input = TextEditingController();
  final _name = TextEditingController();
  final _user = TextEditingController();
  final _secret = TextEditingController();
  final _scroll = ScrollController();
  _InputMode _mode = _InputMode.subscription;
  bool _editing = false;
  bool _busy = false;
  String? _error;
  OnlineHttp? _request;

  @override
  void dispose() {
    _request?.close();
    _scroll.dispose();
    _input.dispose();
    _name.dispose();
    _user.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _change(
    SourceCatalog catalog,
    Future<SourceCatalog?> Function() prepare, {
    String? credential,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await prepare();
      if (next == null || !mounted) return;
      await ref
          .read(onlineCatalogProvider.notifier)
          .save(catalog, next, credential: credential);
      if (mounted && _editing) {
        _input.clear();
        _name.clear();
        _user.clear();
        _secret.clear();
        setState(() => _editing = false);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is AppException
              ? e.message ?? '无法读取漫画源'
              : '未能保存漫画源，请检查配置和存储空间',
        );
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _editLibrary(RemoteLibrary library) {
    if (_busy || _editing) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _mode = _InputMode.values.firstWhere((mode) => mode.kind == library.kind);
      _name.text = library.site.name;
      _input.text = library.base.toString();
      _user.clear();
      _secret.clear();
      _error = null;
      _editing = true;
    });
  }

  Future<void> _connect(SourceCatalog catalog) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    try {
      final library = RemoteLibrary.create(
        kind: _mode.kind!,
        name: _name.text,
        address: _input.text,
        username: _user.text,
      );
      final secret = library.credential(_user.text, _secret.text);
      final next = catalog.connect(library);
      final existing = catalog.find(library.site);
      await _change(catalog, () async {
        if (library.base.scheme == 'http' || existing != null) {
          final ok = await AppDialog.confirm(
            context,
            title: '连接「${library.site.name}」？',
            content: [
              library.base.toString(),
              if (library.base.scheme == 'http')
                '此地址使用明文 HTTP，网络中的其他人可能看到凭据和书籍内容。仅在可信网络中继续，建议使用 HTTPS。',
              if (existing != null)
                '连接成功后将替换「${existing.site.name}」的凭据并启用书库，现有下载任务会停止。',
            ].join('\n\n'),
            confirmText: '继续连接',
          );
          if (!mounted || !ok) return null;
        }
        final client = _request = ref.read(remoteClientProvider)(
          library,
          credential: secret,
        );
        final source = remoteSource(library, client);
        try {
          await source.search('', 0);
        } finally {
          _request = null;
          source.close();
        }
        return next;
      }, credential: secret);
    } on AppException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
    }
  }

  Future<SourceCatalog?> _preview(SourceCatalog catalog, {Uri? refresh}) async {
    FocusScope.of(context).unfocus();
    final text = _input.text.trim();
    final SourceCatalog next;
    Uri? subscription = refresh;
    if (refresh == null && _mode != _InputMode.subscription) {
      next = catalog.merge({
        'version': 1,
        'sources': [
          {
            'name': _name.text,
            (_mode == _InputMode.catalog ? 'catalogUrl' : 'baseUrl'): text,
          },
        ],
      });
    } else if (refresh == null && text.startsWith('{')) {
      next = catalog.paste(text);
    } else {
      subscription ??= sourceAddress(text);
      final client = _request = OnlineHttp.restricted({subscription.host});
      try {
        next = await catalog.subscribe(subscription, client);
      } finally {
        _request = null;
        client.close();
      }
    }
    if (!mounted) return null;
    final changes = [
      for (final row in next.entries)
        if (!identical(row, catalog.find(row.site)))
          '${row.site.name} · ${row.enabled ? "保持启用" : "已关闭"}\n${row.endpoint}'
              '${row.imageHosts.length > 1 ? "\n图片域名  ${row.imageHosts.skip(1).join("、")}" : ""}',
      for (final row in catalog.entries)
        if (next.find(row.site) == null) '将移除「${row.site.name}」',
    ];
    final update =
        subscription != null && catalog.subscriptions.contains(subscription);
    final confirm = await AppDialog.confirm(
      context,
      title: update ? '确认更新订阅？' : '确认导入漫画源？',
      content: [
        if (subscription != null) '订阅地址\n$subscription',
        ...changes,
        '请核对地址。启用后，在线搜索和阅读会访问对应服务。新增来源或增加图片域名后需手动启用。移除来源会保留阅读记录和下载。',
      ].join('\n\n'),
      confirmText: update ? '更新订阅' : '确认导入',
    );
    return confirm ? next : null;
  }

  Future<SourceCatalog?> _remove(
    SourceCatalog catalog,
    SourceEntry entry,
  ) async {
    final feed = entry.subscription;
    final confirmed = await AppDialog.confirm(
      context,
      title: feed == null ? '移除「${entry.site.name}」？' : '取消订阅？',
      content: [
        if (feed != null)
          '将移除此订阅下的 ${catalog.entries.where((e) => e.subscription == feed).length} 个来源。',
        '该来源的下载任务会停止。保留追更、阅读记录、书签和已下载章节。',
      ].join('\n'),
      confirmText: feed == null ? '移除' : '取消订阅',
      isDestructive: true,
    );
    return confirmed ? catalog.remove(entry) : null;
  }

  Widget _editor(SourceCatalog catalog) {
    final importing = _mode == _InputMode.subscription;
    final remote = _mode.kind;
    final instructions = switch (remote) {
      RemoteKind.komga => '填写 Komga 服务根地址，支持按系列浏览。',
      RemoteKind.kavita =>
        '填写 Kavita 服务根地址，并在用户设置中创建 Auth Key。支持图片、归档与 PDF 系列。',
      RemoteKind.webdav => '填写 WebDAV 书库目录，支持图片文件夹和可分段读取的 CBZ、ZIP。',
      null => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Wrap(
          spacing: 4,
          children: [
            for (final mode in _InputMode.values)
              UiButton.ghost(
                size: UiControlSize.compact,
                backgroundColor: mode == _mode
                    ? Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: .09)
                    : null,
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        if (_mode != mode) {
                          _secret.clear();
                          _user.clear();
                          _input.clear();
                        }
                        _mode = mode;
                        _error = null;
                      }),
                child: Text(mode.label),
              ),
          ],
        ),
        if (!importing)
          FTextField(
            control: FTextFieldControl.managed(controller: _name),
            hint: '漫画源名称',
          ),
        FTextField(
          key: const ValueKey('source-input'),
          control: FTextFieldControl.managed(controller: _input),
          hint: switch (_mode) {
            _InputMode.komga => '服务地址，如 https://nas.example.org/komga/',
            _InputMode.kavita => '服务地址，如 https://nas.example.org/kavita/',
            _InputMode.webdav => '目录地址，如 https://nas.example.org/dav/漫画/',
            _InputMode.subscription => '粘贴 HTTPS 订阅地址或 JSON 配置',
            _InputMode.catalog => 'https://example.org/catalog.json',
            _InputMode.api => 'https://example.org/api/',
          },
          minLines: importing ? 3 : 1,
          maxLines: importing ? 6 : 2,
        ),
        if (remote == RemoteKind.webdav)
          UiInput(controller: _user, placeholder: const Text('WebDAV 用户名')),
        if (remote != null)
          UiInput(
            controller: _secret,
            obscureText: true,
            placeholder: Text(switch (remote) {
              RemoteKind.komga => 'Komga API 密钥',
              RemoteKind.kavita => 'Kavita Auth Key',
              RemoteKind.webdav => 'WebDAV 密码或应用专用密码',
            }),
          ),
        Text(
          remote != null
              ? '$instructions连接后加入「远程书库」和「全部来源」搜索。凭据保存在本机系统安全存储中。'
              : importing
              ? '预览订阅时会访问该地址。仅支持以下格式，不执行脚本。\n{"version":1,"sources":[{"name":"示例","catalogUrl":"https://example.org/catalog.json"}]}'
              : _mode == _InputMode.catalog
              ? '目录文件需包含 books、chapters 和 pages。搜索会在本机筛选目录。'
              : '服务需实现版本 1 的搜索、章节及页面接口。普通漫画网站首页无法直接使用。',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: UiButton(
            onPressed: _busy
                ? null
                : remote != null
                ? () => _connect(catalog)
                : () => _change(catalog, () => _preview(catalog)),
            child: Text(
              _busy
                  ? '正在读取…'
                  : remote != null
                  ? '测试连接并启用'
                  : '预览导入',
            ),
          ),
        ),
      ],
    );
  }

  Widget _action(String label, IconData icon, VoidCallback? action) => Tooltip(
    message: label,
    child: UiIconButton.ghost(
      icon: Icon(icon, size: 16),
      onPressed: _busy || _editing ? null : action,
    ),
  );

  Widget _row(SourceCatalog catalog, int i) {
    final entry = catalog.entries[i];
    final name = entry.site.name;
    final endpoint = entry.endpoint;
    final remote = entry.remote;
    void move(int to) => _change(catalog, () async => catalog.move(i, to));
    return AppContentRow(
      key: ValueKey(entry.site.key),
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        endpoint == null
            ? '内置 · ${entry.site.description}'
            : remote != null
            ? entry.site.description
            : '${entry.subscription == null ? "自定义" : "订阅"} · ${endpoint.host}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: endpoint == null || _editing || _busy
          ? null
          : remote != null
          ? () => _editLibrary(remote)
          : () => AppDialog.show(
              context,
              title: name,
              content: [
                '${entry.isStatic ? "静态目录" : "漫画 API"}\n$endpoint',
                '图片域名\n${entry.imageHosts.join("\n")}',
                if (entry.subscription != null) '订阅地址\n${entry.subscription}',
              ].join('\n\n'),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (endpoint != null && entry.subscription == null)
            _action(
              '移除$name',
              AppIcons.trash,
              () => _change(catalog, () => _remove(catalog, entry)),
            ),
          _action(
            '上移$name',
            AppIcons.arrowUp,
            i == 0 ? null : () => move(i - 1),
          ),
          _action(
            '下移$name',
            AppIcons.arrowDown,
            i == catalog.entries.length - 1 ? null : () => move(i + 1),
          ),
          Semantics(
            label: name,
            child: UiSwitch(
              value: entry.enabled,
              onChange: _busy || _editing
                  ? null
                  : (enabled) => _change(
                      catalog,
                      () async => catalog.toggle(entry.site, enabled),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(onlineCatalogProvider);
    final catalog = data.valueOrNull;
    return _OnlineFrame(
      title: '漫画源管理',
      action: UiButton.ghost(
        leading: Icon(_editing ? AppIcons.close : AppIcons.plus, size: 16),
        onPressed: _busy || catalog == null
            ? null
            : () {
                if (_scroll.hasClients) _scroll.jumpTo(0);
                setState(() {
                  _secret.clear();
                  _user.clear();
                  _editing = !_editing;
                  _error = null;
                });
              },
        child: Text(_editing ? '收起' : '添加来源'),
      ),
      child: CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (data.isLoading)
            const _Busy()
          else if (catalog == null)
            _Retry('无法读取漫画源配置', () => ref.invalidate(onlineCatalogProvider))
          else ...[
            if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (_editing)
              SliverToBoxAdapter(
                child: AbsorbPointer(absorbing: _busy, child: _editor(catalog)),
              )
            else if (_busy && _request != null)
              const _ShelfHint('正在获取订阅…'),
            _Heading(
              '已启用  ${catalog.active.length} / ${catalog.entries.length}',
            ),
            const _ShelfHint('上下移动可调整搜索结果顺序。停用会停止该来源的下载，已下载章节仍可阅读。'),
            SliverList.builder(
              itemCount: catalog.entries.length,
              itemBuilder: (context, i) => _row(catalog, i),
            ),
            if (catalog.subscriptions.isNotEmpty) ...[
              const _Heading('我的订阅'),
              for (final feed in catalog.subscriptions)
                SliverToBoxAdapter(
                  child: AppContentRow(
                    title: Text(
                      feed.host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      feed.path,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _action(
                          '更新订阅',
                          AppIcons.refresh,
                          () => _change(
                            catalog,
                            () => _preview(catalog, refresh: feed),
                          ),
                        ),
                        _action(
                          '取消订阅',
                          AppIcons.trash,
                          () => _change(
                            catalog,
                            () => _remove(
                              catalog,
                              catalog.entries.firstWhere(
                                (e) => e.subscription == feed,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        ],
      ),
    );
  }
}

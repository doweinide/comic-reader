import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/router/route_names.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../shared/widgets/app_dialog.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_switch_row.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/settings_layout.dart';
import '../../domain/ai_organization.dart';
import '../../domain/entities/comic.dart';
import '../providers/ai_organization_providers.dart';

class AiOrganizationPage extends ConsumerStatefulWidget {
  const AiOrganizationPage({super.key});

  @override
  ConsumerState<AiOrganizationPage> createState() => _AiOrganizationPageState();
}

class _AiOrganizationPageState extends ConsumerState<AiOrganizationPage> {
  final _endpoint = TextEditingController();
  final _model = TextEditingController();
  final _apiKey = TextEditingController();
  AiApiConfig? _saved;
  AiOrganizationClient? _client;
  bool _editing = true;
  bool _includeTags = true;
  bool _cancelling = false;
  AiOrganizationMode _mode = AiOrganizationMode.ungrouped;
  String? _activity, _notice, _error;
  int _completed = 0, _total = 0;
  List<AiOrganizationChange> _preview = const [];

  bool get _busy => _activity != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _client?.cancel();
    _endpoint.dispose();
    _model.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _run(String activity, Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _activity = activity;
      _notice = _error = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted) _error = error.message;
    } on AppException catch (error) {
      if (mounted && !_cancelling) _error = error.message ?? '操作失败，请重试';
    } catch (_) {
      if (mounted && !_cancelling) _error = '操作失败，请重试';
    } finally {
      if (mounted) {
        setState(() {
          if (_cancelling) _notice = '已取消生成';
          _activity = null;
          _cancelling = false;
          _completed = _total = 0;
        });
      }
    }
  }

  Future<void> _load() => _run('正在读取配置…', () async {
    final config = await ref.read(aiApiSettingsStoreProvider).load();
    if (!mounted || config == null) return;
    _setForm(config);
    _saved = config;
    _editing = false;
  });

  void _setForm(AiApiConfig config) {
    _endpoint.text = config.endpoint.toString();
    _model.text = config.model;
    _apiKey.text = config.apiKey;
  }

  AiApiConfig _readForm() =>
      AiApiConfig.fromInput(_endpoint.text, _model.text, _apiKey.text);

  Future<void> _useClient(
    AiApiConfig config,
    Future<void> Function(AiOrganizationClient client) action,
  ) async {
    final client = ref.read(aiOrganizationClientFactoryProvider)(config);
    _client = client;
    try {
      await action(client);
    } finally {
      client.cancel();
      _client = null;
    }
  }

  Future<void> _test() => _run('正在测试连接…', () async {
    await _useClient(_readForm(), (client) => client.testConnection());
    if (mounted) _notice = '连接成功，模型已返回文本';
  });

  Future<void> _save() => _run('正在保存配置…', () async {
    final config = _readForm();
    await ref.read(aiApiSettingsStoreProvider).save(config);
    if (!mounted) return;
    _setForm(config);
    _saved = config;
    _editing = false;
    _preview = const [];
    _notice = 'AI 接口配置已保存';
  });

  Future<void> _generate() => _run('正在生成整理建议…', () async {
    final config = _saved;
    if (config == null || _editing) return;
    _preview = const [];
    final service = ref.read(aiOrganizationServiceProvider);
    await _useClient(config, (client) async {
      final suggestions = await service.preview(
        client: client,
        mode: _mode,
        includeTags: _includeTags,
        onProgress: (completed, total) {
          if (!mounted || _cancelling) return;
          setState(() {
            _completed = completed;
            _total = total;
          });
        },
      );
      if (!mounted || _cancelling) return;
      _preview = suggestions;
      if (_total == 0) {
        _notice = '当前范围内没有可整理的公开漫画';
      } else if (suggestions.isEmpty) {
        _notice = 'AI 未生成可应用的建议';
      }
    });
  });

  Future<void> _apply() async {
    final preview = _preview;
    final mode = _mode;
    if (mode == AiOrganizationMode.regroup &&
        preview.any((entry) => entry.suggestion.group != null)) {
      final confirmed = await AppDialog.confirm(
        context,
        title: '应用重新分组？',
        content: '有新分组建议的漫画将改归到建议的收藏夹，替换这些漫画原有的收藏夹归属。',
        confirmText: '应用',
      );
      if (!mounted || !confirmed || !identical(preview, _preview)) return;
    }
    await _run('正在应用整理建议…', () async {
      final result = await ref
          .read(aiOrganizationServiceProvider)
          .apply(mode, preview);
      if (!mounted) return;
      _preview = const [];
      _notice =
          '已更新 ${result.grouped} 本漫画的分组，'
          '为 ${result.tagged} 本漫画新增标签。'
          '${result.skipped == 0 ? '' : '已跳过 ${result.skipped} 本资料或归属有变动的漫画。'}';
    });
  }

  void _resetPreview() {
    _preview = const [];
    _notice = _error = null;
  }

  String _modeLabel(AiOrganizationMode mode) => switch (mode) {
    AiOrganizationMode.ungrouped => '仅整理未分组',
    AiOrganizationMode.regroup => '重新分组全部',
    AiOrganizationMode.tagsOnly => '仅生成标签',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canGenerate = !_busy && _saved != null && !_editing;
    return SettingsScaffold(
      title: 'AI 整理',
      backRoute: AppRoutes.settings,
      body: AppPageList(
        topPadding: 8,
        maxContentWidth: 680,
        children: [
          SettingsGroup(
            title: 'AI 接口配置',
            child: _editing
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: AbsorbPointer(
                      absorbing: _busy,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Text(
                            '使用兼容 OpenAI Chat Completions 的接口。',
                            style: theme.textTheme.bodySmall,
                          ),
                          UiInput(
                            label: const Text('API 地址'),
                            placeholder: const Text(
                              'https://api.openai.com/v1',
                            ),
                            keyboardType: TextInputType.url,
                            controller: _endpoint,
                          ),
                          UiInput(
                            label: const Text('模型名称'),
                            controller: _model,
                          ),
                          UiInput(
                            label: const Text('API Key'),
                            placeholder: const Text('接口无需认证时可留空'),
                            controller: _apiKey,
                            obscureText: true,
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              UiButton(
                                onPressed: _busy ? null : _save,
                                child: const Text('保存配置'),
                              ),
                              UiButton.outline(
                                onPressed: _busy ? null : _test,
                                child: const Text('测试连接'),
                              ),
                              if (_saved case final config?)
                                UiButton.ghost(
                                  onPressed: _busy
                                      ? null
                                      : () => setState(() {
                                          _setForm(config);
                                          _editing = false;
                                          _resetPreview();
                                        }),
                                  child: const Text('取消编辑'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : SettingsLink(
                    '编辑接口配置',
                    subtitle: _saved!.endpoint.host,
                    value: _saved!.model,
                    onTap: _busy
                        ? null
                        : () => setState(() {
                            _editing = true;
                            _resetPreview();
                          }),
                  ),
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            title: '整理书库',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsChoice<AiOrganizationMode>(
                  '整理方式',
                  value: _mode,
                  values: AiOrganizationMode.values,
                  labelOf: _modeLabel,
                  onChanged: _busy
                      ? null
                      : (mode) => setState(() {
                          _mode = mode;
                          _resetPreview();
                        }),
                ),
                if (_mode != AiOrganizationMode.tagsOnly)
                  AppSwitchRow(
                    title: const Text('同时生成标签'),
                    value: _includeTags,
                    enabled: !_busy,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _includeTags = value;
                            _resetPreview();
                          }),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Text(
                        '生成时会将当前范围的公开漫画书名发送到配置的接口。',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (_mode == AiOrganizationMode.regroup)
                        Text(
                          '应用后，有新建议的漫画会改归到一个收藏夹。',
                          style: theme.textTheme.bodySmall,
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          UiButton(
                            onPressed: canGenerate ? _generate : null,
                            child: const Text('生成预览'),
                          ),
                          if (_activity == '正在生成整理建议…')
                            UiButton.outline(
                              onPressed: _cancelling
                                  ? null
                                  : () => setState(() {
                                      _cancelling = true;
                                      _client?.cancel();
                                    }),
                              child: const Text('取消生成'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_activity case final activity?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                spacing: 8,
                children: [
                  const UiLoading(size: UiLoadingSize.small),
                  Expanded(
                    child: Text(
                      _cancelling
                          ? '正在取消…'
                          : _total == 0
                          ? activity
                          : '$activity $_completed / $_total',
                    ),
                  ),
                ],
              ),
            ),
          if ((_error ?? _notice) case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: TextStyle(
                    color: _error == null ? null : theme.colorScheme.error,
                  ),
                ),
              ),
            ),
          if (_preview.isNotEmpty) ...[
            const SizedBox(height: 16),
            SettingsGroup(
              title: '整理预览 · ${_preview.length} 本漫画',
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  UiButton(
                    onPressed: _busy ? null : _apply,
                    child: const Text('应用建议'),
                  ),
                  UiButton.outline(
                    onPressed: _busy ? null : () => setState(_resetPreview),
                    child: const Text('丢弃预览'),
                  ),
                ],
              ),
            ),
            for (final entry in _preview)
              Padding(
                key: ValueKey(entry.book.id),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      Comic.displayName(entry.book.title),
                      style: theme.textTheme.titleSmall,
                    ),
                    if (entry.suggestion.group case final group?)
                      Text(
                        '${entry.book.groups.isEmpty ? '未分组' : entry.book.groups.values.join('、')} → $group',
                      ),
                    if (entry.suggestion.tags.isNotEmpty)
                      Text(
                        '建议标签 · ${entry.suggestion.tags.join('、')}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

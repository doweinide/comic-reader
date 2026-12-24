import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/utils/natural_sort.dart';
import '../../../../shared/widgets/app_content_row.dart';
import '../../../../shared/widgets/app_icons.dart';
import '../../../../shared/widgets/app_page_layout.dart';
import '../../../../shared/widgets/app_ui.dart';
import '../../domain/entities/file_entry.dart';
import '../../domain/utils/path_display_utils.dart';
import '../providers/file_system_providers.dart';

/// Read-only browsing starts at a granted root and follows directory entries.
/// The composition page owns library/privacy policy and actual comic import.
class FileBrowserDialog extends ConsumerStatefulWidget {
  const FileBrowserDialog({
    super.key,
    required this.rootPath,
    required this.title,
    this.hiddenPaths = const {},
  });
  final String rootPath;
  final String title;
  final Set<String> hiddenPaths;

  @override
  ConsumerState<FileBrowserDialog> createState() => _FileBrowserDialogState();
}

class _FileBrowserDialogState extends ConsumerState<FileBrowserDialog> {
  late final List<String> _paths = [widget.rootPath];
  List<FileEntry>? _entries;
  String? _error;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  static String _normalize(String path) {
    try {
      path = Uri.decodeComponent(path);
    } on FormatException catch (_) {}
    return path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  }

  bool _hidden(FileEntry entry) {
    final path = _normalize(entry.path);
    for (final raw in widget.hiddenPaths) {
      final hidden = _normalize(raw);
      if (path == hidden ||
          path.startsWith('$hidden/') ||
          (entry.type == FileEntryType.directory &&
              hidden.startsWith('$path/'))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _load() async {
    final revision = ++_revision;
    setState(() {
      _entries = null;
      _error = null;
    });
    try {
      final entries = await ref
          .read(fileSystemServiceProvider)
          .listDirectory(_paths.last);
      if (!mounted || revision != _revision) return;
      final visible =
          entries.where((e) => !e.name.startsWith('.') && !_hidden(e)).toList()
            ..sort((a, b) {
              final ad = a.type == FileEntryType.directory;
              final bd = b.type == FileEntryType.directory;
              return ad == bd ? naturalCompare(a.name, b.name) : (ad ? -1 : 1);
            });
      setState(() => _entries = visible);
    } catch (error) {
      if (mounted && revision == _revision) setState(() => _error = '$error');
    }
  }

  void _back() {
    if (_paths.length <= 1) return;
    _paths.removeLast();
    _load();
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: UiDialog(
      title: Text('浏览文件 · ${widget.title}'),
      constraints: const BoxConstraints(maxWidth: 760),
      actions: [
        UiButton.outline(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height * 0.6).clamp(160.0, 600.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSurface(
              color: context.theme.colors.secondary,
              child: Row(
                children: [
                  Tooltip(
                    message: '上一级',
                    child: UiIconButton.ghost(
                      key: const ValueKey('file-browser-back'),
                      icon: const Icon(AppIcons.arrowLeft, size: 16),
                      onPressed: _paths.length > 1 ? _back : null,
                    ),
                  ),
                  Icon(
                    AppIcons.folderOpen,
                    color: context.theme.colors.primary,
                    size: 15,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      PathDisplayUtils.displayPath(_paths.last),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  Tooltip(
                    message: '刷新目录',
                    child: UiIconButton.ghost(
                      icon: const Icon(AppIcons.refresh, size: 16),
                      onPressed: _load,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '打开 ZIP / CBZ / TAR / CBT 将导入副本；其他文件仅供查看。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.theme.colors.mutedForeground,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('目录不可用，请重试或重新授权'),
                          UiButton.outline(
                            onPressed: _load,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    )
                  : _entries == null
                  ? const Center(child: UiLoading())
                  : _entries!.isEmpty
                  ? const Center(child: Text('没有可显示的文件'))
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemCount: _entries!.length,
                      itemBuilder: (context, index) {
                        final entry = _entries![index];
                        final directory = entry.type == FileEntryType.directory;
                        final archive =
                            entry.type == FileEntryType.archive ||
                            RegExp(
                              r'\.(zip|cbz|tar|cbt)$',
                              caseSensitive: false,
                            ).hasMatch(entry.name);
                        return AppContentRow(
                          key: ValueKey('file-browser-${entry.path}'),
                          ordinal: index + 1,
                          primaryActionIcon: directory
                              ? AppIcons.folderOpen
                              : AppIcons.bookOpen,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          leading: AppIconBadge(
                            icon: directory
                                ? AppIcons.folder
                                : archive
                                ? AppIcons.bookOpen
                                : AppIcons.image,
                            size: 32,
                            inverted: directory,
                          ),
                          title: Text(
                            entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            directory
                                ? '文件夹'
                                : '${_size(entry.size)}${archive ? ' · 打开阅读' : ''}',
                          ),
                          onTap: directory
                              ? () {
                                  _paths.add(entry.path);
                                  _load();
                                }
                              : archive
                              ? () => Navigator.pop(context, entry.path)
                              : null,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    ),
  );

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_starter/core/utils/logger.dart';
import 'package:flutter_starter/features/sync/domain/entities/device.dart';
import 'package:flutter_starter/features/sync/domain/entities/manifest.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_activity.dart';
import 'package:flutter_starter/features/sync/domain/entities/sync_round.dart';
import 'package:flutter_starter/features/sync/domain/sync_cancellation.dart';
import 'package:flutter_starter/features/sync/presentation/models/sync_views.dart';
import 'package:flutter_starter/features/sync/presentation/providers/device_providers.dart';
import 'package:flutter_starter/features/sync/presentation/providers/sync_providers.dart';
import 'package:flutter_starter/features/sync/transfer/domain/file_sync_service.dart';
import 'package:flutter_starter/shared/extensions/context_extension.dart';
import 'package:flutter_starter/shared/widgets/app_content_row.dart';
import 'package:flutter_starter/shared/widgets/app_icons.dart';
import 'package:flutter_starter/shared/widgets/app_page_layout.dart';
import 'package:flutter_starter/shared/widgets/app_toast.dart';
import 'package:flutter_starter/shared/widgets/app_ui.dart';
import 'package:flutter_starter/shared/widgets/settings_layout.dart';

import '../widgets/sync_action_buttons.dart';
import '../widgets/sync_status_badge.dart';

/// 对端漫画库多选页面
///
/// 顶部显示设备与选择数，底部确认后按整本创建后台下载任务。
class RemoteLibraryPickerPage extends ConsumerStatefulWidget {
  const RemoteLibraryPickerPage({
    super.key,
    required this.device,
    required this.comics,
    this.privacyPassword,
  });

  final Device device;
  final List<RemoteComicEntry> comics;

  /// 隐私密码（隐私范围拉取时携带；同步隐私漫画时透传给 planSync）
  final String? privacyPassword;

  @override
  ConsumerState<RemoteLibraryPickerPage> createState() =>
      _RemoteLibraryPickerPageState();
}

class _RemoteLibraryPickerPageState
    extends ConsumerState<RemoteLibraryPickerPage> {
  final _selected = <String>{};
  bool _pulling = false;

  late Set<String> _availableKeys = _selectableKeys();

  Set<String> _selectableKeys() => {
    for (final comic in widget.comics)
      if (!comic.ambiguous) comic.syncKey,
  };

  @override
  void didUpdateWidget(covariant RemoteLibraryPickerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.device.deviceId != widget.device.deviceId ||
        oldWidget.privacyPassword != widget.privacyPassword) {
      _selected.clear();
    }
    if (!identical(oldWidget.comics, widget.comics)) {
      _availableKeys = _selectableKeys();
      _selected.retainAll(_availableKeys);
    }
  }

  void _selectAll() {
    setState(() {
      _selected
        ..clear()
        ..addAll(_availableKeys);
    });
  }

  void _clearSelection() {
    setState(_selected.clear);
  }

  Future<void> _pullSelected() async {
    if (_selected.isEmpty ||
        _pulling ||
        ref.read(syncCancellationInProgressProvider) ||
        !ref.read(syncSelectionProvider).comicFiles) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    bool filesAllowed() => container.read(syncSelectionProvider).comicFiles;
    final selected = _selected.toList(growable: false);
    setState(() => _pulling = true);
    final fileSync = ref.read(fileSyncServiceProvider);
    ref.read(syncSchedulerProvider).resumeSync(widget.device.deviceId);
    final peer = widget.device;
    final password = widget.privacyPassword;
    final history = ref.read(syncActivityStoreProvider);
    final rounds = ref.read(syncRoundCoordinatorProvider);
    var created = 0;
    var canceled = false;
    final failed = <String>[];
    try {
      await rounds.run([peer.deviceId], SyncRoundPhase.files, (round) async {
        final activity = history.start(
          kind: SyncActivityKind.filePlanning,
          phase: SyncActivityPhase.planningFiles,
          userInitiated: true,
          deviceId: peer.deviceId,
          deviceName: peer.name,
          detail: '正在检查所选漫画文件',
        );
        Object? firstError;
        for (final syncKey in selected) {
          if (!filesAllowed()) break;
          try {
            round.checkCancellation();
            created += await fileSync.planSync(
              peer: peer,
              strategy: FileSyncStrategy.wholeComic,
              comicSyncKey: syncKey,
              privacyPassword: password,
            );
          } on SyncCancelledException {
            canceled = true;
            break;
          } catch (error) {
            firstError ??= error;
            failed.add(syncKey);
            AppLogger.w('拉取漫画规划失败', error);
          }
        }
        history.update(activity, fileCount: created);
        if (canceled || !filesAllowed()) {
          history.cancel(activity);
          round.set(peer.deviceId, SyncRoundPhase.canceled, files: created);
        } else if (firstError != null) {
          history.fail(activity, firstError);
          round.set(
            peer.deviceId,
            SyncRoundPhase.filesFailed,
            files: created,
            error: firstError,
          );
        } else {
          history.complete(activity, fileCount: created, detail: '已检查所选漫画文件');
          round.set(peer.deviceId, SyncRoundPhase.completed, files: created);
        }
      });
    } catch (error) {
      if (mounted) AppToast.error(context, '接收漫画失败：$error');
      return;
    } finally {
      if (mounted) setState(() => _pulling = false);
    }

    // 离开选择页不丢失已规划任务；撤销文件同步时保留队列且不启动。
    final stopped = canceled || !filesAllowed();
    if (created > 0 && !stopped) {
      unawaited(_runPendingQuietly(fileSync));
    }
    if (!mounted) return;
    final message = canceled
        ? '已取消接收，已创建的任务和已完成的数据保留'
        : stopped
        ? '漫画文件同步已停止，已创建的任务保留'
        : failed.isNotEmpty
        ? '已创建 $created 个下载任务，${failed.length} 本未能接收（${failed.first}）'
        : created > 0
        ? '已创建 $created 个下载任务，开始传输'
        : '本地已是最新，无需下载';
    context.showSnackBar(message);
    if (!canceled) Navigator.of(context).pop();
  }

  Future<void> _runPendingQuietly(FileSyncService fileSync) async {
    try {
      await fileSync.runPending();
    } catch (e) {
      AppLogger.w('拉取传输执行失败', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final availableCount = _availableKeys.length;
    final online = ref.watch(
      devicesControllerProvider.select(
        (state) => state.isOnline(widget.device.deviceId),
      ),
    );
    return SettingsScaffold(
      title: widget.privacyPassword == null ? '接收漫画' : '接收隐私漫画',
      onBack: _pulling ? null : () => Navigator.of(context).pop(),
      body: AppPageBody(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 520;
                  final summary = Row(
                    children: [
                      AppIconBadge(
                        icon: widget.privacyPassword == null
                            ? syncPeerIcon(widget.device.platform)
                            : AppIcons.lock,
                        size: 34,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    widget.device.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                SyncStatusBadge(
                                  online ? '在线' : '离线',
                                  tone: online
                                      ? SyncStatusTone.positive
                                      : SyncStatusTone.neutral,
                                ),
                              ],
                            ),
                            Text(
                              '已选 ${_selected.length} / $availableCount 本',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                  final actions = Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      FTooltip(
                        tipBuilder: (_, _) => const Text('全选'),
                        child: UiButton.secondary(
                          leading: const Icon(AppIcons.selectAll, size: 16),
                          onPressed: _pulling || availableCount == 0
                              ? null
                              : _selectAll,
                          child: const Text('全选'),
                        ),
                      ),
                      FTooltip(
                        tipBuilder: (_, _) => const Text('清空所选'),
                        child: UiButton.secondary(
                          leading: const Icon(AppIcons.deselect, size: 16),
                          onPressed: _pulling || _selected.isEmpty
                              ? null
                              : _clearSelection,
                          child: const Text('清空所选'),
                        ),
                      ),
                    ],
                  );
                  return Flex(
                    direction: compact ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: compact
                        ? CrossAxisAlignment.stretch
                        : CrossAxisAlignment.center,
                    children: [
                      if (compact) summary else Expanded(child: summary),
                      SizedBox(
                        width: compact ? 0 : 12,
                        height: compact ? 8 : 0,
                      ),
                      actions,
                    ],
                  );
                },
              ),
            ),
            Expanded(
              child: SettingsGroup(
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: widget.comics.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 14, endIndent: 14),
                  itemBuilder: (context, index) {
                    final comic = widget.comics[index];
                    final checked = _selected.contains(comic.syncKey);
                    final enabled = !_pulling && !comic.ambiguous;
                    void toggle() => setState(() {
                      checked
                          ? _selected.remove(comic.syncKey)
                          : _selected.add(comic.syncKey);
                    });
                    return Semantics(
                      checked: checked,
                      child: AppContentRow(
                        key: ValueKey(comic.syncKey),
                        selected: checked,
                        enabled: enabled,
                        onTap: enabled ? toggle : null,
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ExcludeSemantics(
                              child: ExcludeFocus(
                                child: IgnorePointer(
                                  child: FCheckbox(
                                    value: checked,
                                    enabled: enabled,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            AppIconBadge(
                              icon: comic.private
                                  ? AppIcons.lock
                                  : AppIcons.bookOpen,
                              size: 30,
                            ),
                          ],
                        ),
                        title: Text(
                          comic.title.isEmpty ? comic.syncKey : comic.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          comic.ambiguous
                              ? '对端有多个同名来源，请先区分目录或压缩包名称'
                              : '${comic.chapterCount} 章${comic.private ? ' · 隐私' : ''}',
                        ),
                        trailing: comic.ambiguous
                            ? null
                            : Text(
                                formatSyncBytes(comic.totalBytes),
                                style: theme.textTheme.bodySmall,
                              ),
                      ),
                    );
                  },
                ),
              ),
            ),
            SettingsGroup(
              margin: const EdgeInsets.only(top: 10, bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 510;
                  final note = Text(
                    '内容一致的已有文件自动跳过',
                    style: theme.textTheme.bodySmall,
                  );
                  final actions = Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (_pulling)
                        CancelSyncButton(deviceId: widget.device.deviceId),
                      UiButton.ghost(
                        onPressed: _pulling
                            ? null
                            : () => Navigator.of(context).pop(),
                        child: const Text('返回'),
                      ),
                      UiButton(
                        onPressed: _selected.isEmpty || _pulling
                            ? null
                            : _pullSelected,
                        leading: _pulling
                            ? const UiLoading(
                                size: UiLoadingSize.small,
                                semanticsLabel: null,
                              )
                            : const Icon(AppIcons.download, size: 16),
                        child: Text(
                          _pulling ? '创建任务中…' : '接收所选（${_selected.length} 本）',
                        ),
                      ),
                    ],
                  );
                  return Flex(
                    direction: compact ? Axis.vertical : Axis.horizontal,
                    crossAxisAlignment: compact
                        ? CrossAxisAlignment.stretch
                        : CrossAxisAlignment.center,
                    children: [
                      if (compact) note else Expanded(child: note),
                      SizedBox(
                        width: compact ? 0 : 10,
                        height: compact ? 6 : 0,
                      ),
                      actions,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

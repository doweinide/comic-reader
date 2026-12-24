part of 'sync_page.dart';

class _MobileSyncPage extends ConsumerWidget {
  const _MobileSyncPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(devicesControllerProvider);
    return SettingsScaffold(
      title: '同步中心',
      backRoute: AppRoutes.profile,
      actions: [
        IconButton(
          key: const ValueKey('sync-mobile-options'),
          tooltip: '同步配置',
          icon: const Icon(AppIcons.sliders, size: 20),
          onPressed: () => _showMobileOptions(context),
        ),
        const _ManageDevicesButton(),
      ],
      body: AppPageList(
        maxContentWidth: 720,
        topPadding: 8,
        scrollKey: const ValueKey('sync-page-scroll'),
        children: [
          SettingsGroup(
            key: const ValueKey('sync-overview'),
            padding: const EdgeInsets.fromLTRB(18, 26, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MobileSyncStatus(devices),
                const SizedBox(height: 20),
                const StartSyncButton(mobile: true),
              ],
            ),
          ),
          _MobileSyncHistory(
            deviceNames: {
              for (final peer in devices.paired) peer.deviceId: peer.name,
            },
          ),
        ],
      ),
    );
  }
}

Future<void> _showMobileOptions(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  return showUiDialog<void>(
    context: context,
    builder: (dialogContext) => UncontrolledProviderScope(
      container: container,
      child: UiDialog.custom(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: MediaQuery.sizeOf(dialogContext).height * .85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '同步配置',
                    style: Theme.of(dialogContext).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  key: const ValueKey('sync-mobile-options-close'),
                  tooltip: '关闭',
                  icon: const Icon(AppIcons.close, size: 19),
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ],
            ),
            const Divider(height: 14),
            const Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SyncSelectionCard(embedded: true),
                    Divider(height: 28),
                    PrivacyReceiveRow(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _MobileSyncStatus extends ConsumerWidget {
  const _MobileSyncStatus(this.devices);
  final DevicesState devices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(syncCenterProgressProvider);
    final online = devices.paired
        .where((d) => devices.isOnline(d.deviceId))
        .toList();
    final target =
        devices.paired
            .where((d) => d.deviceId == progress?.deviceId)
            .firstOrNull ??
        (online.length == 1 ? online.first : null);
    final running = progress?.phase == 'running';
    final noneSelected = ref.watch(
      syncSelectionProvider.select((value) => value.isEmpty),
    );
    final idleTitle = noneSelected
        ? '未选择同步内容'
        : online.isEmpty
        ? '等待设备连接'
        : '可以同步';
    final idleDetail = noneSelected
        ? '在同步配置中勾选要交换的内容'
        : online.isEmpty
        ? '在设备管理中连接同一局域网的设备'
        : '与在线设备交换已勾选的内容';
    final peerLabel =
        target?.name ??
        (online.isEmpty
            ? (devices.paired.length == 1 ? devices.paired.first.name : '配对设备')
            : '${online.length} 台在线设备');
    final detail = progress?.detail ?? idleDetail;
    final colors = Theme.of(context).colorScheme;
    final styles = Theme.of(context).textTheme;
    Widget endpoint(IconData icon, String name, {required bool connected}) =>
        Expanded(
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: (connected ? colors.primary : colors.onSurfaceVariant)
                      .withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(15),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 25,
                  color: connected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              _SyncSummaryText(
                name,
                lines: 1,
                textAlign: TextAlign.center,
                style: styles.bodySmall!,
              ),
            ],
          ),
        );

    final total = progress?.totalBytes ?? 0;
    final transferred = progress?.transferredBytes ?? 0;
    final eventCounts =
        progress == null || progress.receivedCount + progress.sentCount == 0
        ? null
        : '接收 ${progress.receivedCount} 条 · 发送 ${progress.sentCount} 条';
    final metrics = [
      if (transferred > 0 || total > 0) _transferByteLabel(progress!),
      if (eventCounts != null && eventCounts != detail) eventCounts,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            endpoint(
              syncPeerIcon(devices.self?.platform ?? DevicePlatform.android),
              devices.self?.name ?? '本机',
              connected: true,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
              child: running
                  ? const SizedBox.square(
                      dimension: 22,
                      child: UiLoading(semanticsLabel: null),
                    )
                  : Icon(
                      AppIcons.arrowLeftRight,
                      size: 22,
                      color: colors.onSurfaceVariant,
                    ),
            ),
            endpoint(
              target == null ? AppIcons.devices : syncPeerIcon(target.platform),
              peerLabel,
              connected:
                  running ||
                  (target == null
                      ? online.isNotEmpty
                      : devices.isOnline(target.deviceId)),
            ),
          ],
        ),
        const SizedBox(height: 22),
        LayoutBuilder(
          builder: (context, constraints) => _SyncSummaryText(
            progress?.title ?? idleTitle,
            lines:
                constraints.maxWidth <
                    MediaQuery.textScalerOf(context).scale(290)
                ? 2
                : 1,
            textAlign: TextAlign.center,
            style: styles.titleLarge!.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 4),
        _SyncSummaryText(
          detail,
          lines: metrics.isEmpty ? 2 : 1,
          textAlign: TextAlign.center,
          style: styles.bodySmall!,
        ),
        if (metrics.isNotEmpty)
          _SyncSummaryText(
            metrics,
            lines: 1,
            textAlign: TextAlign.center,
            style: styles.bodySmall!,
          ),
        const SizedBox(height: 12),
        if (running || total > 0)
          _SyncProgressBar(
            key: const ValueKey('sync-mobile-progress'),
            progress: progress!,
          )
        else
          const SizedBox(height: 4),
      ],
    );
  }
}

class _MobileSyncHistory extends ConsumerWidget {
  const _MobileSyncHistory({required this.deviceNames});
  final Map<String, String> deviceNames;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasActivities = ref.watch(
      syncActivityRowsProvider.select((rows) => rows.isNotEmpty),
    );
    final hasFiles = ref.watch(
      transferTasksProvider.select(
        (rows) => rows.hasError || (rows.valueOrNull?.isNotEmpty ?? false),
      ),
    );
    final hasStream = ref.watch(
      syncProgressProvider.select((progress) => progress != null),
    );
    if (!hasActivities && !hasFiles && !hasStream) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SyncTransferQueue(compact: true, deviceNames: deviceNames),
    );
  }
}

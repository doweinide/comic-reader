import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/device.dart';
import '../../domain/sync_diagnostic_error.dart';
import '../../protocol/sync_protocol.dart';
import 'device_providers.dart';
import 'sync_center_progress_provider.dart';
import 'sync_providers.dart';

/// Capture the displayed round when the user presses the action. Later
/// transfers or a round change while the system picker is open cannot alter it.
final syncReportProvider = Provider<SyncReportActions>((ref) {
  return SyncReportActions(() {
    final devices = ref.read(devicesControllerProvider);
    final history = ref.read(syncActivityStoreProvider);
    final rounds = history.roundByDevice;
    final activities = ref.read(syncActivityRowsProvider).toList()
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final files = ref.read(transferTasksProvider);
    final tasks = files.valueOrNull ?? const [];
    final mirrors = ref.read(peerTransferSnapshotsProvider);
    final overview = ref.read(syncCenterProgressProvider);
    final peers = {
      ...history.displayedRounds.keys,
      if (overview?.deviceId case final String peer) peer,
      for (final activity in activities)
        if (activity.deviceId case final String peer) peer,
      for (final task in tasks) task.deviceId,
    };
    final paired = {for (final peer in devices.paired) peer.deviceId: peer};

    return {
      'format': 'comic-reader-sync-report/1',
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
      'protocol': SyncProtocol.version,
      'localDevice': _device(devices.self),
      'localSelection': ref.read(syncSelectionProvider).toJson(),
      if (overview != null)
        'overview': {
          'phase': overview.phase,
          'title': overview.title,
          'transferredBytes': overview.transferredBytes,
          'totalBytes': overview.totalBytes,
        },
      'peers': [
        for (final id in peers)
          {
            'id': id,
            ..._device(paired[id]),
            'roundId': rounds[id],
            'reachable': devices.isOnline(id),
            'transferSnapshot': mirrors[id]?.status ?? 'unavailable',
            if (mirrors[id]?.receivedAt case final DateTime at)
              'snapshotReceivedAt': at.toUtc().toIso8601String(),
          },
      ],
      'activities': [
        for (final activity in activities)
          {
            'id': activity.id,
            if (activity.roundId != null) 'roundId': activity.roundId,
            'peer': activity.deviceId,
            'stage': activity.kind.name,
            'phase': activity.phase.name,
            if (activity.failedDuring != null)
              'failedDuring': activity.failedDuring!.name,
            'startedAt': activity.startedAt.toUtc().toIso8601String(),
            'updatedAt': activity.updatedAt.toUtc().toIso8601String(),
            'receivedEvents': activity.pulledCount,
            'sentEvents': activity.pushedCount,
            'eventTypes': activity.entityCounts,
            'plannedFiles': activity.fileCount,
            if (activity.error case final String error)
              'error': syncDiagnosticError(error),
          },
      ],
      'taskListStatus': files.hasError
          ? 'error'
          : files.isLoading
          ? 'loading'
          : 'available',
      if (files.hasError)
        'taskListError': syncDiagnosticError('${files.error}'),
      'files': [
        for (final task in tasks)
          {
            'taskId': task.ownerTaskId,
            'peer': task.deviceId,
            'direction': task.sending ? 'send' : 'receive',
            'stateSource': task.isRemote ? 'peer' : 'local',
            'state': task.state,
            'transferredBytes': task.transferredBytes,
            'totalBytes': task.totalBytes,
            'attempts': task.attempts,
            if (task.updatedAt case final DateTime at)
              'updatedAt': at.toUtc().toIso8601String(),
            if (task.error case final String error)
              'error': syncDiagnosticError(error),
          },
      ],
    };
  });
});

Map<String, Object?> _device(Device? device) => device == null
    ? {}
    : {
        'id': device.deviceId,
        'name': device.name,
        'platform': device.platform.name,
        if (device.appVersion != null) 'version': device.appVersion,
      };

class SyncReportActions {
  const SyncReportActions(this._capture);

  final Map<String, Object?> Function() _capture;
  static const _encoder = JsonEncoder.withIndent('  ');

  Future<void> copy() =>
      Clipboard.setData(ClipboardData(text: _encoder.convert(_capture())));

  Future<bool> export() async {
    final report = _capture();
    final timestamp = (report['capturedAt'] as String).replaceAll(':', '-');
    final path = await FilePicker.saveFile(
      dialogTitle: '导出同步报告',
      fileName: 'comic-sync-$timestamp.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: Uint8List.fromList(utf8.encode(_encoder.convert(report))),
    );
    return path != null;
  }
}

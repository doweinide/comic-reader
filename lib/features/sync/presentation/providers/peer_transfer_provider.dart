import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../files/domain/utils/comic_file_rules.dart';
import '../../domain/entities/device.dart';
import '../../domain/sync_cancellation.dart';
import '../../domain/sync_exception.dart';
import '../../protocol/transfer_status_protocol.dart';
import '../models/sync_views.dart';
import 'device_providers.dart';
import 'sync_providers.dart';

class PeerTransferSnapshot {
  const PeerTransferSnapshot({
    required this.status,
    this.receivedAt,
    this.tasks = const [],
  });

  final String status;
  final DateTime? receivedAt;
  final List<TransferTaskView> tasks;
}

typedef _PeerRound = ({String peer, String? round});

/// Preserve the latest successful snapshot while leaving/re-entering the
/// center. Retain one round per paired peer. Never persist remote task rows
/// into the local worker queue.
final _snapshotCache =
    Provider<Map<String, (_PeerRound, PeerTransferSnapshot)>>((ref) => {});

final _peerTransferProvider = StreamProvider.autoDispose
    .family<PeerTransferSnapshot, _PeerRound>((ref, key) {
      final cache = ref.watch(_snapshotCache);
      final previous = cache[key.peer];
      final output = StreamController<PeerTransferSnapshot>();
      final scope = SyncCancellationScope();
      final repository = ref.watch(deviceRepositoryProvider);
      final connectivity = ref.watch(deviceConnectivityProvider);
      final labels = ref.watch(transferTaskStoreProvider);
      // Coming back online (or losing the peer) starts a fresh observation.
      final online = ref.watch(
        devicesControllerProvider.select(
          (devices) => devices.isOnline(key.peer),
        ),
      );
      final serving = ref.watch(
        syncServerTransferringWithDeviceProvider(key.peer),
      );
      final history = ref.watch(syncActivityStoreProvider);
      final client = ref.watch(syncClientProvider);
      final identity = ref.watch(deviceIdentityStoreProvider);
      final tokens = ref.watch(syncTokenStoreProvider);
      Timer? timer;
      final cached = previous?.$1 == key ? previous!.$2 : null;
      // Serving a file can restart this observer even while the paired peer
      // stays online. Keep its current snapshot visible across that refresh.
      var latest = cached == null
          ? const PeerTransferSnapshot(status: 'loading')
          : online || serving
          ? cached
          : PeerTransferSnapshot(
              status: 'offline',
              tasks: cached.tasks,
              receivedAt: cached.receivedAt,
            );

      void publish(PeerTransferSnapshot value) {
        if (scope.isCancelled || history.roundByDevice[key.peer] != key.round) {
          return;
        }
        cache[key.peer] = (key, value);
        latest = value;
        output.add(value);
      }

      void unavailable(String status) {
        if (scope.isCancelled || latest.status == status) return;
        final keep =
            status == 'offline' ||
            status == 'unavailable' ||
            status == 'serving';
        publish(
          PeerTransferSnapshot(
            status: status,
            receivedAt: keep ? latest.receivedAt : null,
            tasks: keep ? latest.tasks : const [],
          ),
        );
      }

      var idlePolls = 0;
      Future<void> refresh() async {
        final elapsed = Stopwatch()..start();
        var canPoll = false;
        try {
          final device = await repository.getDevice(key.peer);
          if (device?.pairStatus != PairStatus.paired) {
            publish(const PeerTransferSnapshot(status: 'offline'));
            return;
          }
          final token = await tokens.read(key.peer);
          if (token == null || token.isEmpty) {
            publish(const PeerTransferSnapshot(status: 'unavailable'));
            return;
          }
          var address = connectivity.of(key.peer)?.confirmedAddress;
          if (!connectivity.onlineIds.contains(key.peer)) {
            final state = connectivity.of(key.peer);
            address = state == null && (online || key.round != null || serving)
                ? await connectivity.probe(
                    key.peer,
                    candidateAddress: device?.address,
                  )
                : serving
                ? await connectivity.resolveAddress(key.peer)
                : null;
          }
          if (address == null) {
            // An authenticated file stream can survive a failed outbound probe.
            // Keep retrying its task snapshot while the stream is still active.
            canPoll = serving;
            unavailable(serving ? 'serving' : 'offline');
            return;
          }
          canPoll = true;
          final peerAddress = address;
          final self = await identity.load();
          final entries = await client.withCancellation(
            scope,
            () => client.fetchTransferStatus(
              address: peerAddress,
              token: token,
              selfDeviceId: self.deviceId,
              roundId: key.round,
            ),
          );
          if (entries == null) {
            unavailable('unsupported');
            return;
          }
          final names = await labels.publicSourceLabels(
            entries.map((entry) => entry.sourceChapterId).nonNulls,
          );
          publish(
            PeerTransferSnapshot(
              status: 'live',
              receivedAt: DateTime.now(),
              tasks: [
                for (final entry in entries)
                  TransferTaskView(
                    id: 'peer/${key.peer}/${entry.id}',
                    ownerTaskId: entry.id,
                    deviceId: key.peer,
                    isRemote: true,
                    sending: !entry.ownerSending,
                    fileName: _localFileLabel(
                      names[entry.sourceChapterId],
                      entry.id,
                    ),
                    comicTitle: names[entry.sourceChapterId]?.comic ?? '',
                    chapterTitle: names[entry.sourceChapterId]?.chapter ?? '',
                    state: entry.state.name,
                    progress: entry.total > 0 ? entry.bytes / entry.total : 0,
                    transferredBytes: entry.bytes,
                    totalBytes: entry.total,
                    attempts: entry.attempts,
                    error: entry.error,
                    updatedAt: entry.updatedAt,
                  ),
              ],
            ),
          );
        } on SyncHttpException catch (error) {
          // A newer round or revoked pairing invalidates all previous rows.
          if (error.statusCode == 403 || error.statusCode == 401) {
            canPoll = false;
          }
          if (error.statusCode == 409 ||
              error.statusCode == 403 ||
              error.statusCode == 401) {
            publish(const PeerTransferSnapshot(status: 'unavailable'));
          } else {
            unavailable('unavailable');
          }
        } catch (_) {
          unavailable(serving ? 'serving' : 'unavailable');
        } finally {
          if (canPoll && !scope.isCancelled && latest.status != 'unsupported') {
            final active = latest.tasks.any(
              (task) => task.isBusy || task.state == 'pending',
            );
            final planning = history.activities.any(
              (row) => row.deviceId == key.peer && row.isActive,
            );
            final pages = (latest.tasks.length / PeerTransferEntry.pageSize)
                .ceil();
            // Give active large snapshots and slow networks a proportional
            // rest. Idle rounds progressively back off while the view is open.
            idlePolls = active || planning || serving
                ? 0
                : (idlePolls + 1).clamp(0, 5);
            final baseline = idlePolls == 0 ? 1 : 2 << idlePolls;
            final delay = [
              baseline,
              (pages / 4).ceil(),
              elapsed.elapsed.inSeconds * 2,
            ].reduce((a, b) => a > b ? a : b).clamp(1, 90);
            if (key.round != null ||
                planning ||
                serving ||
                latest.tasks.any((task) => task.isUnfinished) ||
                latest.status == 'unavailable') {
              timer = Timer(Duration(seconds: delay), refresh);
            }
          }
        }
      }

      output.onListen = () {
        publish(latest);
        unawaited(refresh());
      };
      void stop() {
        scope.cancel();
        timer?.cancel();
      }

      ref.onCancel(stop);
      ref.onResume(() {
        if (scope.isCancelled) ref.invalidateSelf();
      });
      ref.onDispose(() {
        stop();
        unawaited(output.close());
      });
      return output.stream;
    });

final _digestFilename = RegExp(r'^[a-f0-9]{64}$', caseSensitive: false);

String _localFileLabel(
  ({String comic, String chapter, String? archive})? label,
  String id,
) {
  if (label?.archive case final String archive) {
    return _digestFilename.hasMatch(
              ComicFileRules.stripArchiveExtension(archive),
            ) &&
            label!.comic.isNotEmpty
        ? label.comic
        : archive;
  }
  final title = label?.comic;
  final shortId = id.substring(0, id.length.clamp(0, 8));
  return '${title == null || title.isEmpty ? '漫画文件' : title} · $shortId';
}

final _lastFilePeerProvider = StreamProvider.autoDispose<String?>((ref) async* {
  final files = ref.watch(syncFileProgressStoreProvider);
  yield files.latest?.phase == 'running' ? files.latest?.deviceId : null;
  yield* files.changes
      .map((snapshot) => snapshot.phase == 'running' ? snapshot.deviceId : null)
      .distinct();
});

/// Every peer endpoint is scoped to the caller's pairing. Round IDs also key
/// the client subscription, so an old response cannot repopulate a new round.
final peerTransferSnapshotsProvider =
    Provider.autoDispose<Map<String, PeerTransferSnapshot>>((ref) {
      final devices = ref.watch(devicesControllerProvider);
      final activities = ref.watch(syncActivityRowsProvider);
      final filePeer = ref.watch(_lastFilePeerProvider).valueOrNull;
      final serving = ref.watch(syncServerRequestsByPeerProvider).valueOrNull;
      final history = ref.read(syncActivityStoreProvider);
      final rounds = history.roundByDevice;
      final displayed = history.displayedRounds;
      final cache = ref.watch(_snapshotCache);
      final peers = {
        for (final device in devices.paired)
          if (device.pairStatus == PairStatus.paired &&
              (devices.isOnline(device.deviceId) ||
                  filePeer == device.deviceId ||
                  serving?.containsKey(device.deviceId) == true ||
                  activities.any(
                    (row) =>
                        row.deviceId == device.deviceId &&
                        (row.isActive ||
                            row.userInitiated ||
                            row.fileCount > 0),
                  ) ||
                  cache[device.deviceId]?.$2.tasks.any(
                        (task) => task.isUnfinished,
                      ) ==
                      true))
            device.deviceId,
        ...displayed.keys,
      };
      return {
        for (final peer in peers)
          peer:
              ref
                  .watch(
                    _peerTransferProvider((peer: peer, round: rounds[peer])),
                  )
                  .valueOrNull ??
              const PeerTransferSnapshot(status: 'loading'),
      };
    });

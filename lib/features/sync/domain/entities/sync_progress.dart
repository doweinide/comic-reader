/// Current work on this device. Zero totalBytes denotes indeterminate progress.
typedef SyncProgressSnapshot = ({
  String id,
  String phase,
  String title,
  String detail,
  String? deviceId,
  bool userInitiated,
  int transferredBytes,
  int totalBytes,
  int receivedCount,
  int sentCount,
});

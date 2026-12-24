class AutomaticBackupOptions {
  const AutomaticBackupOptions({
    this.enabled = false,
    this.intervalMinutes = 30,
    this.maxCount = 5,
    this.maxMiB = 128,
    this.includePrivate = false,
  });
  final bool enabled;
  final int intervalMinutes;
  final int maxCount;
  final int maxMiB;
  final bool includePrivate;

  AutomaticBackupOptions copyWith({
    bool? enabled,
    int? intervalMinutes,
    int? maxCount,
    int? maxMiB,
    bool? includePrivate,
  }) => AutomaticBackupOptions(
    enabled: enabled ?? this.enabled,
    intervalMinutes: intervalMinutes ?? this.intervalMinutes,
    maxCount: maxCount ?? this.maxCount,
    maxMiB: maxMiB ?? this.maxMiB,
    includePrivate: includePrivate ?? this.includePrivate,
  );

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'intervalMinutes': intervalMinutes,
    'maxCount': maxCount,
    'maxMiB': maxMiB,
    'includePrivate': includePrivate,
  };
  factory AutomaticBackupOptions.fromJson(Map<String, dynamic> json) =>
      AutomaticBackupOptions(
        enabled: json['enabled'] == true,
        intervalMinutes: ((json['intervalMinutes'] as num?)?.toInt() ?? 30)
            .clamp(5, 1440),
        maxCount: ((json['maxCount'] as num?)?.toInt() ?? 5).clamp(1, 50),
        maxMiB: ((json['maxMiB'] as num?)?.toInt() ?? 128).clamp(32, 1024),
        includePrivate: json['includePrivate'] == true,
      );
}

class AutomaticBackupEntry {
  const AutomaticBackupEntry({
    required this.name,
    required this.createdAt,
    required this.bytes,
  });
  final String name;
  final DateTime createdAt;
  final int bytes;
}

class AutomaticBackupState {
  const AutomaticBackupState({
    this.options = const AutomaticBackupOptions(),
    this.entries = const [],
    this.lastSuccess,
    this.error,
    this.busy = false,
  });
  final AutomaticBackupOptions options;
  final List<AutomaticBackupEntry> entries;
  final DateTime? lastSuccess;
  final String? error;
  final bool busy;
}

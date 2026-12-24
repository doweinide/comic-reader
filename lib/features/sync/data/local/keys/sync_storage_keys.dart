/// 同步相关本地存储 Key（SharedPreferences / AppSettings）
///
/// 不属于 domain：Domain 不感知存储介质。
class SyncStorageKeys {
  const SyncStorageKeys._();

  static const eventPageGeneration = 'sync_event_page_generation_v1';
  // Replay once on upgrade so already acknowledged bookmarks can acquire
  // the archive identity required to attach them to a differently named copy.
  static const eventPagePublicKeys = 'sync_event_page_public_keys_v2';
  static const archiveProgressReplay = 'sync_archive_progress_replay_v1';
  static const collectionReplay = 'sync_collection_replay_v1';
  static const pendingArchiveEvent = 'sync_event_page_pending_archive:';
  static const privacyPendingPrefix = 'sync_privacy_pending_v1_';
  static String privacyPending(int comicId) => '$privacyPendingPrefix$comicId';
  static const eventPagePrefix = 'sync_event_page_';
  // Restart acknowledgment under the current contract. Old positions remain
  // untouched; replay deduplicates events instead of trusting old cursors.
  static String eventPageCursor(
    String peerId, {
    required bool outgoing,
    String? scope,
  }) =>
      'sync_event_page_${outgoing ? 'push' : 'pull'}_v3_${Uri.encodeComponent(peerId)}:${Uri.encodeComponent(scope ?? 'all')}';

  static const contentSelection = 'sync_content_selection_v1';

  /// 本机设备 ID（首次生成后持久化）
  static const String deviceId = 'device_id';

  /// 本机设备名称（用户可改，默认取主机名）
  static const String deviceName = 'device_name';

  /// Authenticated Android pairing identity → most recent installation ID.
  static String pairedInstallation(String fingerprint) =>
      'sync_paired_installation_v1:$fingerprint';

  /// 配对令牌本地备份键前缀（完整键 = 前缀 + deviceId）
  ///
  /// macOS Keychain 可能因签名/属主问题无法删除（-25244），
  /// SharedPreferences 作为可写的权威副本。
  static const String deviceTokenPrefix = 'device_token:';

  /// Scoped libraries have separate pairing and incremental sync history.
  static String libraryPrefix(String? libraryId) => libraryId == null
      ? ''
      : 'managed_library:${Uri.encodeComponent(libraryId)}:';

  /// 外部章节切换到同步副本前的原路径/索引信息，清缓存时恢复。
  static const chapterOriginPrefix = 'sync_chapter_origin_v1_';

  static String chapterOrigin(int chapterId) =>
      '$chapterOriginPrefix$chapterId';
}

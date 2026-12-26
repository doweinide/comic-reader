abstract final class OnlineKeys {
  static String remoteCredential(String site, String slot) =>
      'online_remote_v1_${site}_$slot';
  static String btTag(String server) => 'online_bt_tag_v1_$server';
  static String btSelection(String tag, String id) =>
      'online_bt_selection_v1_${tag}_$id';
  static const sources = 'online_sources_v1';
  static String manifest(String path) => 'online_manifest_v1_$path';
  static const autoCheck = 'online_auto_check_v1';
  static const following = 'online_follow_v1_';
  static const offline = 'online_offline_v1_';
  static String partialPages(String token) => 'online_partial_v1_${token}_';
  static String pageIndex(String path) => 'online_pages_v1_$path';
}

/// A device-local OpenAI-compatible connection for book organization.
class AiApiConfig {
  const AiApiConfig._({
    required this.endpoint,
    required this.model,
    required this.apiKey,
  });

  final Uri endpoint;
  final String model;
  final String apiKey;

  factory AiApiConfig.fromInput(String url, String model, String apiKey) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw const FormatException('请输入有效的 API 地址');
    }
    const localHosts = {'localhost', '127.0.0.1', '::1'};
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' && localHosts.contains(uri.host))) {
      throw const FormatException('请使用 HTTPS 地址，当前设备的本机服务可使用 HTTP');
    }
    final modelId = model.trim();
    final key = apiKey.trim();
    if (modelId.isEmpty) throw const FormatException('请输入模型名称');
    if (key.contains('\r') || key.contains('\n')) {
      throw const FormatException('API Key 必须填写在同一行');
    }
    final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    return AiApiConfig._(
      endpoint: uri.replace(
        path: path.endsWith('/chat/completions')
            ? path
            : '${path.isEmpty ? '/v1' : path}/chat/completions',
      ),
      model: modelId,
      apiKey: key,
    );
  }
}

enum AiOrganizationMode { ungrouped, regroup, tagsOnly }

class AiOrganizationBook {
  const AiOrganizationBook(this.id, this.title, this.groups);

  final int id;
  final String title;
  final Map<int, String> groups;

  bool matches(AiOrganizationBook other) =>
      id == other.id &&
      title == other.title &&
      groups.length == other.groups.length &&
      groups.entries.every((group) => other.groups[group.key] == group.value);
}

typedef AiSuggestion = ({String? group, List<String> tags});
typedef AiOrganizationChange = ({
  AiOrganizationBook book,
  AiSuggestion suggestion,
});
typedef AiOrganizationResult = ({int grouped, int tagged, int skipped});

abstract interface class AiOrganizationClient {
  Future<void> testConnection();

  /// Suggestions are aligned with the supplied titles. Comic IDs stay local.
  Future<List<AiSuggestion>> suggest(
    List<String> titles, {
    required bool group,
    required bool tag,
    required Set<String> suggestedGroups,
  });

  bool get isCancelled;
  void cancel();
}

abstract interface class AiOrganizationCatalog {
  Future<List<AiOrganizationBook>> loadBooks(
    AiOrganizationMode mode, {
    List<int>? ids,
  });

  Future<AiOrganizationResult> apply(
    AiOrganizationMode mode,
    List<AiOrganizationChange> changes,
  );
}

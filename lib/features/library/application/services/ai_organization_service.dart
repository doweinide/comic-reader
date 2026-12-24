import '../../../../core/error/exceptions.dart';
import '../../domain/ai_organization.dart';
import '../../domain/entities/comic.dart';

class AiOrganizationService {
  const AiOrganizationService(this._catalog);

  final AiOrganizationCatalog _catalog;
  static const _batchSize = 20;

  Future<List<AiOrganizationChange>> preview({
    required AiOrganizationClient client,
    required AiOrganizationMode mode,
    required bool includeTags,
    required void Function(int completed, int total) onProgress,
  }) async {
    final books = await _catalog.loadBooks(mode);
    final changes = <AiOrganizationChange>[];
    final suggestedGroups = <String>{};
    onProgress(0, books.length);
    for (var offset = 0; offset < books.length; offset += _batchSize) {
      final batch = books.skip(offset).take(_batchSize).toList();
      // A book can be renamed, removed or moved to privacy during earlier calls.
      final current = {
        for (final book in await _catalog.loadBooks(
          mode,
          ids: batch.map((book) => book.id).toList(),
        ))
          book.id: book,
      };
      if (client.isCancelled) break;
      final eligible = batch.where((book) {
        final latest = current[book.id];
        return latest != null && book.matches(latest);
      }).toList();
      if (eligible.isNotEmpty) {
        final suggestions = await client.suggest(
          eligible.map((book) => Comic.displayName(book.title)).toList(),
          group: mode != AiOrganizationMode.tagsOnly,
          tag: includeTags || mode == AiOrganizationMode.tagsOnly,
          suggestedGroups: suggestedGroups,
        );
        for (var index = 0; index < eligible.length; index++) {
          final book = eligible[index];
          final suggestion = suggestions[index];
          final group = suggestion.group;
          if (group != null && suggestedGroups.length < 48) {
            suggestedGroups.add(group);
          }
          final keepGroup =
              group == null ||
              (book.groups.length == 1 && book.groups.values.single == group);
          if (!keepGroup || suggestion.tags.isNotEmpty) {
            changes.add((
              book: book,
              suggestion: (
                group: keepGroup ? null : group,
                tags: suggestion.tags,
              ),
            ));
          }
        }
      }
      onProgress(offset + batch.length, books.length);
    }
    if (client.isCancelled) throw const ServerException(message: '已取消 AI 整理');
    return changes;
  }

  Future<AiOrganizationResult> apply(
    AiOrganizationMode mode,
    List<AiOrganizationChange> changes,
  ) => _catalog.apply(mode, changes);
}

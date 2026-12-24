import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../files/presentation/providers/privacy_providers.dart';
import '../../../library/presentation/providers/library_providers.dart';
import '../../../reader/presentation/providers/reader_controller.dart';
import '../../../reader/presentation/providers/reader_cache_providers.dart';
import '../../application/character_analysis_controller.dart';
import '../../data/character_inference_loader.dart';
import '../../data/character_model_store.dart';
import '../../data/character_repository_impl.dart';
import '../../domain/character_inference.dart';
import '../../domain/character_models.dart';
import '../../domain/character_repository.dart';

final characterRepositoryProvider = Provider<CharacterRepository>((ref) {
  return CharacterRepositoryImpl(
    ref.watch(appDatabaseProvider),
    allowPrivate: ref.watch(privacyFolderUnlockedProvider),
  );
});

final characterGroupsProvider = StreamProvider.autoDispose
    .family<List<CharacterGroup>, int>(
      (ref, comicId) =>
          ref.watch(characterRepositoryProvider).watchGroups(comicId),
    );

typedef CharacterAppearanceQuery = ({
  int comicId,
  int? groupId,
  bool unassignedOnly,
  int limit,
  int offset,
});

final characterAppearancesProvider = StreamProvider.autoDispose
    .family<List<CharacterAppearance>, CharacterAppearanceQuery>(
      (ref, query) => ref
          .watch(characterRepositoryProvider)
          .watchAppearances(
            query.comicId,
            groupId: query.groupId,
            unassignedOnly: query.unassignedOnly,
            limit: query.limit,
            offset: query.offset,
            includeThumbnails: false,
          ),
    );

// An appearance ID keeps the same crop until deletion. Drift can emit new
// metadata lists for unaffected batches after another page is edited.
@immutable
class CharacterThumbnailBatch {
  CharacterThumbnailBatch(List<CharacterAppearance> items)
    : comicId = items.first.comicId,
      ids = List.unmodifiable(items.map((item) => item.id));

  final int comicId;
  final List<int> ids;

  @override
  late final int hashCode = Object.hash(comicId, Object.hashAll(ids));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CharacterThumbnailBatch &&
          comicId == other.comicId &&
          listEquals(ids, other.ids);
}

final characterAppearanceThumbnailsProvider = FutureProvider.autoDispose
    .family<Map<int, Uint8List>, CharacterThumbnailBatch>((ref, batch) {
      return ref
          .watch(characterRepositoryProvider)
          .readAppearanceThumbnails(batch.comicId, batch.ids);
    });

final characterUnassignedCountProvider = StreamProvider.autoDispose
    .family<int, int>(
      (ref, comicId) =>
          ref.watch(characterRepositoryProvider).watchUnassignedCount(comicId),
    );

final characterInferenceLoaderProvider = Provider<CharacterInferenceLoader>(
  (ref) => LocalCharacterInferenceLoader(
    CharacterModelStore(
      Directory(
        '${ref.watch(builtInLibraryStorageDirProvider).path}/character_models/'
        '${CharacterModelStore.modelVersion}',
      ),
    ),
  ),
);

final characterAnalysisProvider =
    StateNotifierProvider<CharacterAnalysisController, CharacterAnalysisState>((
      ref,
    ) {
      // Do not rebuild an active controller when the privacy session changes.
      // Every read/write boundary independently rechecks the current session.
      final controller = CharacterAnalysisController(
        characterRepository: () => ref.read(characterRepositoryProvider),
        comics: ref.watch(comicRepositoryProvider),
        chapters: ref.watch(chapterRepositoryProvider),
        reader: ref.watch(readerEngineProvider),
        loader: ref.watch(characterInferenceLoaderProvider),
        prepareSource: invalidateReaderSource,
        privacyUnlocked: () => ref.read(privacyFolderUnlockedProvider),
        initiallySuspended: _isSuspended(
          WidgetsBinding.instance.lifecycleState,
        ),
      );
      final lifecycle = _CharacterLifecycle(controller);
      WidgetsBinding.instance.addObserver(lifecycle);
      ref.onDispose(() => WidgetsBinding.instance.removeObserver(lifecycle));
      ref.listen(privacyFolderUnlockedProvider, (previous, next) {
        if (previous == true && !next) controller.privacyLocked();
      });
      return controller;
    });

class _CharacterLifecycle extends WidgetsBindingObserver {
  _CharacterLifecycle(this.controller);
  final CharacterAnalysisController controller;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      controller.setSuspended(_isSuspended(state));
}

bool _isSuspended(AppLifecycleState? state) => switch (state) {
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => true,
  _ => false,
};

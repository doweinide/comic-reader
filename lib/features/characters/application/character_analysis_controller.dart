import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/domain/repositories/chapter_repository.dart';
import '../../library/domain/repositories/comic_repository.dart';
import '../../reader/domain/contracts/comic_source.dart';
import '../../reader/domain/contracts/reader_engine.dart';
import '../domain/character_inference.dart';
import '../domain/character_models.dart';
import '../domain/character_repository.dart';

const _minimumMatchingConfidence = 0.4;

enum CharacterAnalysisPhase {
  idle,
  downloading,
  analyzing,
  completed,
  cancelled,
  failed,
}

class CharacterAnalysisState {
  const CharacterAnalysisState({
    this.comicId,
    this.phase = CharacterAnalysisPhase.idle,
    this.message = '',
    this.completedPages = 0,
    this.skippedPages = 0,
    this.totalPages = 0,
    this.detectedFaces = 0,
    this.downloadProgress,
    this.stopping = false,
    this.paused = false,
  });
  final int? comicId;
  final CharacterAnalysisPhase phase;
  final String message;
  final int completedPages;
  final int skippedPages;
  final int totalPages;
  final int detectedFaces;
  final double? downloadProgress;
  final bool stopping;
  final bool paused;
  bool get busy =>
      phase == CharacterAnalysisPhase.downloading ||
      phase == CharacterAnalysisPhase.analyzing;

  CharacterAnalysisState _withPaused(bool value) => CharacterAnalysisState(
    comicId: comicId,
    phase: phase,
    message: message,
    completedPages: completedPages,
    skippedPages: skippedPages,
    totalPages: totalPages,
    detectedFaces: detectedFaces,
    downloadProgress: downloadProgress,
    stopping: stopping,
    paused: value,
  );
}

/// One analysis task at a time. Each complete physical page is a checkpoint.
/// Presentation injects repositories and the local inference implementation.
class CharacterAnalysisController
    extends StateNotifier<CharacterAnalysisState> {
  CharacterAnalysisController({
    required this.characterRepository,
    required this.comics,
    required this.chapters,
    required this.reader,
    required this.loader,
    required this.privacyUnlocked,
    bool initiallySuspended = false,
    this.prepareSource,
  }) : _resume = initiallySuspended ? Completer<void>() : null,
       super(const CharacterAnalysisState());

  final CharacterRepository Function() characterRepository;
  CharacterRepository get characters => characterRepository();
  final ComicRepository comics;
  final ChapterRepository chapters;
  final ReaderEngine reader;
  final CharacterInferenceLoader loader;
  final bool Function() privacyUnlocked;
  final void Function(String path)? prepareSource;
  CharacterCancellation? _cancellation;
  Completer<void>? _resume;
  bool _privateComic = false;
  bool _privacyRevoked = false;

  void setSuspended(bool suspended) {
    if (suspended == (_resume != null)) return;
    if (suspended) {
      _resume = Completer<void>();
    } else {
      final resume = _resume!;
      _resume = null;
      resume.complete();
    }
    if (mounted && state.busy && !state.stopping) {
      state = state._withPaused(suspended);
    }
  }

  void privacyLocked() {
    if (!_privateComic) return;
    _privacyRevoked = true;
    cancel();
  }

  void cancel({int? comicId}) {
    if (!mounted ||
        !state.busy ||
        (comicId != null && state.comicId != comicId)) {
      return;
    }
    _cancellation?.cancel();
    state = CharacterAnalysisState(
      comicId: state.comicId,
      phase: state.phase,
      message: '正在停止，已完成页面会保留',
      completedPages: state.completedPages,
      skippedPages: state.skippedPages,
      totalPages: state.totalPages,
      detectedFaces: state.detectedFaces,
      downloadProgress: state.downloadProgress,
      stopping: true,
    );
  }

  Future<void> _waitForResume(CharacterCancellation token) async {
    token.check();
    while (_resume != null) {
      await Future.any([_resume!.future, token.whenCancelled]);
      token.check();
    }
  }

  Future<void> _checkAccess(int comicId, CharacterCancellation token) async {
    await _waitForResume(token);
    final result = await comics.getComic(comicId);
    token.check();
    if (result.isFailure) throw StateError('漫画读取失败，请重试');
    final comic = result.dataOrNull;
    if (comic == null) throw StateError('漫画已移除');
    _privateComic = comic.isPrivate;
    if (_privateComic && !privacyUnlocked()) {
      throw StateError('隐私文件夹已锁定，请重新解锁');
    }
    await _waitForResume(token);
  }

  Future<Uint8List> _readPage(ComicSource source, String path, int page) async {
    try {
      return await source.readPage(path, page);
    } on Exception {
      throw const CharacterPageException('原图读取失败');
    } on RangeError {
      throw const CharacterPageException('原页位置已变化');
    } on StateError {
      throw const CharacterPageException('原图读取失败');
    }
  }

  Future<void> start(int comicId) async {
    if (!mounted || state.busy) return;
    final token = CharacterCancellation();
    _cancellation = token;
    var completed = 0;
    var skipped = 0;
    String? lastSkippedPage;
    var total = 0;
    var detected = 0;
    CharacterInference? inference;
    var terminal = CharacterAnalysisPhase.completed;
    var message = '分析完成';
    state = CharacterAnalysisState(
      comicId: comicId,
      phase: CharacterAnalysisPhase.analyzing,
      message: '检查已分析页面…',
      paused: _resume != null,
    );
    try {
      await _checkAccess(comicId, token);
      final chapterResult = await chapters.getChapters(comicId);
      if (chapterResult.isFailure) throw StateError('章节读取失败，请重试');
      final entries = chapterResult.dataOrNull!;
      if (entries.isEmpty) throw StateError('还没有可分析的章节');
      total = entries.fold(0, (sum, chapter) => sum + chapter.pageCount);
      await _waitForResume(token);
      var lastDownloadUpdate = DateTime.fromMillisecondsSinceEpoch(0);
      final featureVersion = loader.modelVersion;
      final groupingVersion = '$featureVersion/groups-3';
      final compatible = compatibleDetectionVersions(featureVersion);
      final recent = _RecentDetections();
      var references = const <CharacterReference>[];
      Future<CharacterInference> loadInference() => loader.load(
        cancellation: token,
        onDownload: (received, size) {
          if (!mounted || token.isCancelled) return;
          final now = DateTime.now();
          if (received != size &&
              now.difference(lastDownloadUpdate).inMilliseconds < 150) {
            return;
          }
          lastDownloadUpdate = now;
          state = CharacterAnalysisState(
            comicId: comicId,
            phase: CharacterAnalysisPhase.downloading,
            message: received == size
                ? '模型准备完成，正在加载…'
                : '下载识别模型 ${(received / 1048576).toStringAsFixed(1)} / ${(size / 1048576).toStringAsFixed(1)} MiB',
            downloadProgress: size == 0 ? null : received / size,
            completedPages: completed,
            skippedPages: skipped,
            detectedFaces: detected,
            totalPages: total,
            paused: _resume != null,
          );
        },
      );
      await _checkAccess(comicId, token);
      await characters.prepareAnalysis(comicId, groupingVersion);
      for (final chapter in entries) {
        await _checkAccess(comicId, token);
        prepareSource?.call(chapter.path);
        final source = reader.sourceFor(chapter.path);
        try {
          final pages = await source.getPages(chapter.path);
          await _checkAccess(comicId, token);
          total += pages.length - chapter.pageCount;
          await characters.reconcileChapter(
            comicId: comicId,
            chapterId: chapter.id,
            pagesBySourceKey: {
              for (final page in pages) page.sourceKey: page.index,
            },
          );
          for (final page in pages) {
            await _checkAccess(comicId, token);
            final pageLabel = '${chapter.title} · 第 ${page.index + 1} 页';
            final pageState = CharacterAnalysisState(
              comicId: comicId,
              phase: CharacterAnalysisPhase.analyzing,
              message: pageLabel,
              completedPages: completed,
              skippedPages: skipped,
              totalPages: total,
              detectedFaces: detected,
              paused: _resume != null,
            );
            state = pageState;
            try {
              final bytes = await _readPage(source, chapter.path, page.index);
              token.check();
              final revision = await characterPageRevision(bytes);
              token.check();
              // Grouping revisions share detector boxes, thumbnails and feature
              // vectors. They have a separate checkpoint from the model files.
              final previousVersion = await characters.analyzedVersion(
                comicId: comicId,
                chapterId: chapter.id,
                page: page.index,
                sourceKey: page.sourceKey,
                sourceRevision: revision,
              );
              if (previousVersion != groupingVersion) {
                await _waitForResume(token);
                final cached = compatible.contains(previousVersion)
                    ? await characters.readDetections(
                        comicId: comicId,
                        chapterId: chapter.id,
                        page: page.index,
                        sourceKey: page.sourceKey,
                        sourceRevision: revision,
                        modelVersion: previousVersion!,
                      )
                    : recent.lookup(revision);
                if (inference == null &&
                    (cached == null || cached.isNotEmpty)) {
                  inference = await loadInference();
                  await _checkAccess(comicId, token);
                  state = pageState;
                }
                final faces = cached ?? await inference!.detect(bytes);
                await _checkAccess(comicId, token);
                recent.remember(revision, faces);
                final needsReferences = faces.any(
                  (face) => face.confidence >= _minimumMatchingConfidence,
                );
                if (needsReferences) {
                  references = await characters.getReferences(
                    comicId,
                    groupingVersion,
                    compatibleFeatureVersion: featureVersion,
                    previous: references,
                  );
                }
                final assignments = faces.isEmpty
                    ? const <CharacterDetectionAssignment>[]
                    : await assignCharacters(
                        faces,
                        needsReferences ? references : const [],
                        inference!,
                        token,
                      );
                await _checkAccess(comicId, token);
                token.check();
                await characters.savePage(
                  comicId: comicId,
                  chapterId: chapter.id,
                  page: page.index,
                  sourceKey: page.sourceKey,
                  sourceRevision: revision,
                  modelVersion: groupingVersion,
                  detections: assignments,
                );
                detected += faces.length;
              }
              completed++;
            } on CharacterPageException catch (error) {
              token.check();
              skipped++;
              lastSkippedPage = '$pageLabel（${error.message}）';
            }
            // Yield input/layout between pages; native inference has its own isolate.
            await Future<void>.delayed(Duration.zero);
          }
        } finally {
          await source.dispose();
        }
      }
      message = total == 0 ? '没有找到可分析的图片' : '分析完成，已检查 $completed 页';
      if (skipped > 0) {
        if (completed == 0) {
          terminal = CharacterAnalysisPhase.failed;
          message = '没有页面完成分析';
        }
        message = '$message，跳过 $skipped 页。最近跳过 $lastSkippedPage';
      }
    } on CharacterAnalysisCancelled {
      terminal = CharacterAnalysisPhase.cancelled;
      message = '已停止，已完成页面会保留，下次分析会跳过未变化页面';
    } catch (error) {
      terminal = token.isCancelled
          ? CharacterAnalysisPhase.cancelled
          : CharacterAnalysisPhase.failed;
      message = token.isCancelled
          ? '已停止，已完成页面会保留'
          : '分析未完成：${_errorMessage(error)}。已完成页面已保存，可重试';
    } finally {
      try {
        await inference?.close();
      } catch (_) {
        if (terminal == CharacterAnalysisPhase.completed) {
          terminal = CharacterAnalysisPhase.failed;
          message = '识别引擎关闭异常，已保存分析结果，请重试';
        }
      }
      if (token.isCancelled) {
        terminal = CharacterAnalysisPhase.cancelled;
        message = _privacyRevoked ? '隐私文件夹已锁定，解锁后可继续分析' : '已停止，已完成页面会保留';
      }
      _cancellation = null;
      _privateComic = false;
      _privacyRevoked = false;
      if (mounted) {
        state = CharacterAnalysisState(
          comicId: comicId,
          phase: terminal,
          message: message,
          completedPages: completed,
          skippedPages: skipped,
          totalPages: total,
          detectedFaces: detected,
        );
      }
    }
  }

  static String _errorMessage(Object error) {
    if (error is StateError) return error.message;
    if (error is FormatException) return error.message;
    // IO/network diagnostics can contain source paths or signed download URLs.
    return '模型下载或图片读取失败，请检查网络、可用空间和目录权限';
  }

  @override
  void dispose() {
    _cancellation?.cancel();
    super.dispose();
  }
}

Future<String> characterPageRevision(Uint8List bytes) =>
    Isolate.run(() => sha256.convert(bytes).toString());

/// Same bytes can occur in multiple chapters. Cache only model output within
/// this scan. Each physical page still gets its own decisions and transaction.
class _RecentDetections {
  final _pages = <String, List<DetectedCharacter>>{};
  int _bytes = 0;

  List<DetectedCharacter>? lookup(String revision) => _pages[revision];

  int _size(List<DetectedCharacter> faces) => faces.fold<int>(
    0,
    (sum, face) =>
        sum + face.embedding.lengthInBytes + (face.thumbnail?.length ?? 0),
  );

  void remember(String revision, List<DetectedCharacter> faces) {
    if (_pages.containsKey(revision)) return;
    const budget = 8 * 1024 * 1024;
    final size = _size(faces);
    if (size > budget) return;
    while (_pages.length >= 128 || _bytes + size > budget) {
      _bytes -= _size(_pages.remove(_pages.keys.first)!);
    }
    _bytes += size;
    _pages[revision] = faces;
  }
}

Future<List<CharacterDetectionAssignment>> assignCharacters(
  List<DetectedCharacter> faces,
  List<CharacterReference> references,
  CharacterInference inference,
  CharacterCancellation token,
) async {
  token.check();
  final confirmed = {
    for (final ref in references)
      if (ref.manuallyAssigned) ref.groupId,
  };
  final candidates = [
    for (var i = 0; i < faces.length; i++)
      if (faces[i].confidence >= _minimumMatchingConfidence) i,
  ];
  final selected = List<int?>.filled(faces.length, null);
  // Sample indices point into the distance matrix. A new group's examples
  // become eligible only after their own decision, never from a later row.
  final samples = [
    for (var i = 0; i < references.length; i++)
      (
        group: references[i].groupId,
        column: i,
        manual: references[i].manuallyAssigned,
      ),
  ];
  final vectors = [for (final ref in references) ref.embedding];
  var nextTemporaryId = -1;
  for (
    var start = 0;
    start < candidates.length;
    start += characterQueryBatchSize
  ) {
    token.check();
    final indices = candidates.sublist(
      start,
      math.min(start + characterQueryBatchSize, candidates.length),
    );
    final queries = [for (final i in indices) faces[i].embedding];
    final offset = vectors.length;
    // Only earlier faces can seed a temporary group for a subsequent face.
    final isLastBatch = start + indices.length == candidates.length;
    vectors.addAll(isLastBatch ? queries.take(queries.length - 1) : queries);
    final rows = await inference.distanceRows(queries, vectors);
    token.check();
    if (rows.length != indices.length) throw const FormatException('角色相似度结果异常');
    for (var row = 0; row < indices.length; row++) {
      final index = indices[row];
      final distances = rows[row];
      if (distances.length != vectors.length ||
          distances.any((v) => !v.isFinite)) {
        throw const FormatException('角色相似度结果异常');
      }
      final strong = faces[index].confidence >= characterReferenceConfidence;
      final differences = <int, List<double>>{};
      var nearest = double.infinity;
      for (final sample in samples) {
        final value = math.max(0.0, distances[sample.column]);
        nearest = math.min(nearest, value);
        if (sample.manual || !confirmed.contains(sample.group)) {
          (differences[sample.group] ??= []).add(value);
        }
      }
      final threshold = inference.matchThreshold;
      var group = _matchEvidence(
        differences,
        confirmed,
        strong: strong,
        threshold: threshold,
      );
      if (strong && group == null && nearest > threshold + 0.025) {
        group = nextTemporaryId--;
      }
      selected[index] = group;
      if (strong &&
          group != null &&
          group < 0 &&
          (differences[group]?.length ?? 0) < 3) {
        samples.add((group: group, column: offset + row, manual: false));
      }
    }
  }
  return [
    for (var i = 0; i < faces.length; i++)
      CharacterDetectionAssignment(
        box: faces[i].box,
        embedding: faces[i].embedding,
        confidence: faces[i].confidence,
        thumbnail: faces[i].thumbnail,
        groupId: (selected[i] ?? 0) > 0 ? selected[i] : null,
        newGroupKey: (selected[i] ?? 0) < 0 ? 'new-${selected[i]}' : null,
      ),
  ];
}

int? _matchEvidence(
  Map<int, List<double>> differences,
  Set<int> confirmed, {
  required bool strong,
  required double threshold,
}) {
  final scores = <int, double>{};
  for (final entry in differences.entries) {
    final ranked = entry.value..sort();
    scores[entry.key] = ranked.length == 1 || confirmed.contains(entry.key)
        ? ranked.first
        : (ranked[0] + ranked[1]) / 2;
  }
  var group = matchCharacterGroup(
    scores,
    threshold: strong ? threshold : threshold * 0.8,
    ambiguityMargin: strong ? 0.025 : 0.05,
  );
  // Tiny CCIP distances on similar line art may both fall inside a
  // fixed margin. Only a close, clearly separated manual anchor may win.
  if (group == null && confirmed.isNotEmpty) {
    final close = matchCharacterGroup(
      scores,
      threshold: threshold / 4,
      ambiguityMargin: 0.015,
    );
    if (close != null &&
        confirmed.contains(close) &&
        scores.entries.every(
          (other) => other.key == close || scores[close]! <= 0.6 * other.value,
        )) {
      group = close;
    }
  }
  // A weak detection can rejoin an established identity with a very
  // close manual match or two corroborating samples. It cannot seed one.
  if (!strong && group != null && !confirmed.contains(group)) {
    final evidence = differences[group]!;
    if (evidence.length < 2 || evidence[1] > threshold) group = null;
  }
  return group;
}

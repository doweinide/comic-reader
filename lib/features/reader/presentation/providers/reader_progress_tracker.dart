import 'dart:async';

import '../../../library/domain/entities/reading_progress.dart';
import '../reader_viewport_position.dart';
import 'reader_session.dart';

/// 每帧只记录草稿。定时保存与退出共用同一份已提交位置，预览不覆盖它。
class ReaderProgressTracker {
  ReaderProgressTracker(this._session, this._write);

  final ReaderSession Function() _session;
  final Future<void> Function(ReadingProgress) _write;
  Timer? _timer;
  ({int chapterId, int revision, ReaderViewportPosition position})? _draft;

  void stage(ReaderViewportPosition position, {required int chapterId}) {
    final session = _session();
    if (session.isPreviewing ||
        !session.config.isVerticalScroll ||
        session.currentChapter?.id != chapterId ||
        position.pageIndex < 0 ||
        position.pageIndex >= session.pages.length) {
      return;
    }
    _draft = (
      chapterId: chapterId,
      revision: session.positionRevision,
      position: position,
    );
  }

  ReaderViewportPosition? get viewport {
    final session = _session();
    final draft = _draft;
    if (draft != null &&
        draft.chapterId == session.currentChapter?.id &&
        draft.revision == session.positionRevision) {
      return draft.position;
    }
    final fraction = ReadingProgress.normalizeFraction(session.pageFraction);
    if (fraction == null || session.pageIndex < 0) return null;
    return (
      pageIndex: session.pageIndex,
      pageFraction: fraction,
      viewportFraction:
          ReadingProgress.normalizeFraction(session.viewportFraction) ?? 0,
    );
  }

  void retainForPreview() {
    final draft = _draft;
    if (draft != null) {
      _draft = (
        chapterId: draft.chapterId,
        revision: _session().positionRevision,
        position: draft.position,
      );
    }
  }

  void clearDraft({int? keepPage}) {
    if (keepPage == null || _draft?.position.pageIndex != keepPage) {
      _draft = null;
    }
  }

  void schedule() {
    final session = _session();
    if (session.comic == null || session.currentChapter == null) return;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 1), flush);
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final progress = _session().progressAt(viewport, DateTime.now());
    if (progress != null) await _write(progress);
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    clearDraft();
  }
}

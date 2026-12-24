import 'dart:collection';
import 'dart:math' as math;

/// Selection for a single appearance grid. The range anchor stays fixed while
/// Shift selection is extended or shortened.
class CharacterAppearanceSelection {
  final _ids = <int>{};
  late final Set<int> ids = UnmodifiableSetView(_ids);
  int? _anchorId;

  bool get isEmpty => _ids.isEmpty;

  void clear() {
    _ids.clear();
    _anchorId = null;
  }

  void selectOnly(int id) {
    _ids
      ..clear()
      ..add(id);
    _anchorId = id;
  }

  void toggle(int id) {
    if (!_ids.remove(id)) _ids.add(id);
    _anchorId = id;
  }

  void selectRange(int id, List<int> orderedIds, {bool additive = false}) {
    final end = orderedIds.indexOf(id);
    if (end == -1) return;

    final anchorId = _anchorId;
    final anchor = anchorId == null ? -1 : orderedIds.indexOf(anchorId);
    final start = anchor == -1 ? end : anchor;
    _anchorId = orderedIds[start];
    if (!additive) _ids.clear();
    _ids.addAll(
      orderedIds.getRange(math.min(start, end), math.max(start, end) + 1),
    );
  }

  void selectAll(Iterable<int> orderedIds) => replace(orderedIds.toSet());

  void replace(Set<int> ids) {
    _ids
      ..retainAll(ids)
      ..addAll(ids);
    _anchorId = null;
  }

  void retain(Iterable<int> allowedIds) {
    _ids.retainAll(allowedIds);
    if (!allowedIds.contains(_anchorId)) _anchorId = null;
  }
}

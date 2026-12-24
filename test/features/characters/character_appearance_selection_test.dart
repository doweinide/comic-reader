import 'package:flutter_starter/features/characters/presentation/widgets/character_appearance_selection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const order = [8, 2, 7, 4, 1];

  test('Shift selects by display order and keeps the original anchor', () {
    final selection = CharacterAppearanceSelection()..selectOnly(7);

    selection.selectRange(1, order);
    expect(selection.ids, {7, 4, 1});
    selection.selectRange(4, order);
    expect(selection.ids, {7, 4});
    selection.selectRange(8, order);
    expect(selection.ids, {8, 2, 7});
  });

  test('modifier toggles individual items and can add a range', () {
    final selection = CharacterAppearanceSelection()
      ..selectOnly(8)
      ..toggle(4)
      ..selectRange(1, order, additive: true);
    expect(selection.ids, {8, 4, 1});

    selection.toggle(4);
    expect(selection.ids, {8, 1});
  });

  test('all, box replacement, clearing, and removal prune the anchor', () {
    final selection = CharacterAppearanceSelection()..selectAll(order);
    expect(selection.ids, order.toSet());
    expect(() => selection.ids.add(3), throwsUnsupportedError);

    selection.replace({4, 1});
    expect(selection.ids, {4, 1});
    selection.selectRange(2, order);
    expect(selection.ids, {2});

    selection.retain([8, 7, 4, 1]);
    expect(selection.isEmpty, isTrue);
    selection.selectRange(1, [8, 7, 4, 1]);
    expect(selection.ids, {1});
    selection.clear();
    expect(selection.isEmpty, isTrue);
  });
}

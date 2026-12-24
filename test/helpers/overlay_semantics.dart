import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks that each visible overlay has an anchor in the platform semantics tree.
void expectOverlaySemanticsConnected(WidgetTester tester) {
  final view = tester.binding.renderViews.single;
  final root = view.owner!.semanticsOwner!.rootSemanticsNode!;
  final anchors = <Object>{};
  final children = <int, Object>{};
  void visit(SemanticsNode node) {
    if (node.isMergedIntoParent) return;
    if (node.traversalParentIdentifier case final anchor?) anchors.add(anchor);
    if (node.getSemanticsData().traversalChildIdentifier case final anchor?) {
      children[node.id] = anchor;
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  for (final child in children.entries) {
    expect(
      anchors,
      contains(child.value),
      reason: 'Overlay semantics node ${child.key} has no traversal anchor.',
    );
  }
}

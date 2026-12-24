import 'package:flutter/material.dart';

TextSpan searchMatchSpan(
  BuildContext context,
  String text,
  Iterable<({int start, int end})> matches,
) {
  final colors = Theme.of(context).colorScheme;
  final highlight = TextStyle(
    color: colors.error,
    backgroundColor: Color.alphaBlend(
      colors.error.withValues(alpha: .08),
      colors.surface,
    ),
  );
  final children = <TextSpan>[];
  var offset = 0;
  for (final match in matches) {
    children.add(TextSpan(text: text.substring(offset, match.start)));
    children.add(
      TextSpan(text: text.substring(match.start, match.end), style: highlight),
    );
    offset = match.end;
  }
  if (children.isEmpty) return TextSpan(text: text);
  children.add(TextSpan(text: text.substring(offset)));
  return TextSpan(children: children);
}

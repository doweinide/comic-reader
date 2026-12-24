import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_ui.dart';
import '../../../../shared/widgets/search_match_span.dart';
import '../providers/page_ocr_provider.dart';

/// The preview reads the complete page only while its tooltip is visible.
class PageOcrResultHover extends StatelessWidget {
  const PageOcrResultHover({
    super.key,
    required this.comicId,
    required this.chapterId,
    required this.page,
    required this.source,
    required this.snippet,
    required this.match,
    required this.child,
  });

  final int comicId, chapterId, page;
  final String source, snippet;
  final RegExp match;
  final Widget child;

  @override
  Widget build(BuildContext context) => FTooltip(
    longPress: false,
    childAnchor: AlignmentDirectional.bottomStart,
    tipAnchor: AlignmentDirectional.topStart,
    style: const FTooltipStyleDelta.delta(
      constraints: BoxConstraints(maxWidth: 420, maxHeight: 320),
    ),
    tipBuilder: (context, _) => Consumer(
      builder: (context, ref, _) {
        final pageText = ref
            .watch(
              pageOcrPageTextProvider((
                comicId: comicId,
                chapterId: chapterId,
                page: page,
              )),
            )
            .valueOrNull
            ?.text;
        final text = pageText == null || pageText.trim().isEmpty
            ? snippet
            : pageText;
        final theme = Theme.of(context);
        return SingleChildScrollView(
          key: const ValueKey('page-ocr-full-text'),
          primary: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(source, style: theme.textTheme.bodySmall),
              Text.rich(
                searchMatchSpan(context, text, findPageOcrMatches(text, match)),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        );
      },
    ),
    child: child,
  );
}

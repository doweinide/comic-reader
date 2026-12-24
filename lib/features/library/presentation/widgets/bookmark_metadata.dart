import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_icons.dart';

class BookmarkMetadataLabel extends StatelessWidget {
  const BookmarkMetadataLabel({super.key, required this.category});

  final String category;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: category,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Icon(
          AppIcons.tag,
          size: 12,
          color: DefaultTextStyle.of(context).style.color,
        ),
        Flexible(
          child: Text(category, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
  );
}

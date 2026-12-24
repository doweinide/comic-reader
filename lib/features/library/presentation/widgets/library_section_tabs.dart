import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/widgets/app_layout_breakpoints.dart';
import '../../../../shared/widgets/app_section_tab.dart';

final collectionSectionStorageProvider = Provider<PageStorageBucket>(
  (_) => PageStorageBucket(),
);

class LibrarySectionTabs extends StatelessWidget {
  const LibrarySectionTabs({
    super.key,
    required this.sections,
    required this.selected,
    required this.onSelected,
    required this.keyPrefix,
  });

  final Map<String, String> sections;
  final String selected;
  final ValueChanged<String> onSelected;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: switch (MediaQuery.sizeOf(context).width) {
          < 350 => 4,
          <= appCompactNavigationWidth => 10,
          _ => 18,
        },
        children: [
          for (final MapEntry(key: section, value: label) in sections.entries)
            AppSectionTab(
              buttonKey: ValueKey('$keyPrefix-$section'),
              label: label,
              selected: selected == section,
              onPressed: () => onSelected(section),
            ),
        ],
      ),
    );
  }
}

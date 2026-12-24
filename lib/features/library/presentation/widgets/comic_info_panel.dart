import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../files/presentation/providers/file_system_providers.dart';
import '../../../files/presentation/providers/privacy_providers.dart';
import '../../data/services/comic_info_reader.dart';
import '../../domain/entities/comic.dart';
import '../../domain/entities/comic_info.dart';

final comicInfoProvider = FutureProvider.autoDispose
    .family<ComicInfo?, (String, String?, bool)>((ref, key) async {
      if (key.$3 && !ref.watch(privacyFolderUnlockedProvider)) return null;
      return ComicInfoReader(
        ref.watch(fileSystemServiceProvider),
      ).read(key.$1, firstChapter: key.$2);
    });

class ComicInfoPanel extends ConsumerWidget {
  const ComicInfoPanel({
    super.key,
    required this.comic,
    required this.firstChapter,
  });

  final Comic comic;
  final String? firstChapter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref
        .watch(
          comicInfoProvider((comic.sourcePath, firstChapter, comic.isPrivate)),
        )
        .valueOrNull;
    if (info == null) return const SizedBox.shrink();
    const labels = {
      'Title': '原始标题',
      'Series': '系列',
      'Volume': '卷',
      'Number': '编号',
      'Count': '系列册数',
      'Writer': '作者',
      'Penciller': '画师',
      'Inker': '墨线',
      'Colorist': '上色',
      'Letterer': '文字',
      'CoverArtist': '封面作者',
      'Editor': '编辑',
      'Publisher': '出版社',
      'Imprint': '出版品牌',
      'Year': '出版年份',
      'Month': '月份',
      'Day': '日期',
      'LanguageISO': '语言',
      'Genre': '题材',
      'Tags': '标签',
      'Format': '形式',
      'Manga': '漫画方向标记',
      'BlackAndWhite': '黑白',
      'AgeRating': '年龄分级',
      'Characters': '角色',
      'Teams': '团体',
      'Locations': '地点',
      'StoryArc': '故事篇章',
      'SeriesGroup': '系列组',
      'PageCount': '标注页数',
      'ISBN': 'ISBN',
      'Web': '来源链接',
    };
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        title: const Text('漫画信息'),
        subtitle: Text(
          [
            ?info['Series'],
            ?info['Writer'],
            if (info['Number'] case final number?) '#$number',
            if (info['Series'] == null &&
                info['Writer'] == null &&
                info['Number'] == null)
              'ComicInfo.xml',
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        children: [
          for (final entry in labels.entries)
            if (info[entry.key] case final value?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 94,
                      child: Text(
                        entry.value,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Expanded(child: Text(value)),
                  ],
                ),
              ),
          if (info['Summary'] case final summary?) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('简介', style: theme.textTheme.titleSmall),
            ),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerLeft, child: Text(summary)),
          ],
        ],
      ),
    );
  }
}

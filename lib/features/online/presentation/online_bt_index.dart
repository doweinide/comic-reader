part of 'online_page.dart';

class _BtIndex extends StatelessWidget {
  const _BtIndex({
    required this.keyword,
    required this.hits,
    required this.onSearch,
    required this.onPreview,
  });

  final TextEditingController keyword;
  final List<BtSearchHit>? hits;
  final VoidCallback? onSearch;
  final ValueChanged<String>? onPreview;

  @override
  Widget build(BuildContext context) {
    final results = hits;
    final preview = onPreview;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: UiInput(
                  controller: keyword,
                  placeholder: const Text('输入漫画名称'),
                  onSubmitted: (_) => onSearch?.call(),
                ),
              ),
              UiButton(onPressed: onSearch, child: const Text('搜索')),
            ],
          ),
        ),
        const _ShelfHint(
          '搜索词会发送给下载器已启用的搜索插件。只显示磁力结果，选卷时会联系节点获取目录。请仅下载有权使用的内容。',
        ),
        if (results != null && results.isEmpty)
          const _ShelfHint('没有可用的磁力结果，请换个关键词或检查已启用的搜索插件。'),
        if (results != null && results.isNotEmpty) ...[
          _Heading('磁力结果 · ${results.length}'),
          SliverList.builder(
            itemCount: results.length,
            itemBuilder: (context, index) {
              final hit = results[index];
              return AppContentRow(
                title: Text(
                  hit.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if (hit.engine.isNotEmpty) hit.engine,
                    if (hit.size case final bytes?) _size(bytes),
                    if (hit.seeds case final seeds?) '$seeds 个做种者',
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: UiButton.ghost(
                  onPressed: preview == null ? null : () => preview(hit.magnet),
                  child: const Text('选卷'),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

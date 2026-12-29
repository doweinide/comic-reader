import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_starter/features/library/domain/ai_organization.dart';
import 'package:flutter_starter/features/characters/domain/character_models.dart';
import 'package:flutter_starter/features/online/data/bt_catalog.dart';
import 'package:flutter_starter/features/online/data/qbittorrent.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';

// No remote accounts, trackers, WebUI calls or third-party comic pages.
class ShowcaseSource implements OnlineSource {
  ShowcaseSource(this.site);
  @override
  final OnlineSite site;

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    final books = site == OnlineSite.mangaDex
        ? {1: '海风来信', 4: '鲸落之城', 5: '雨停之前', 3: '弯道之外'}
        : {8: '轨道以外', 6: '午后书店', 2: '枫夜祭', 7: '雪岭行'};
    return (
      books: [
        for (final item in books.entries)
          (
            site: site,
            id: '${item.key}',
            title: item.value,
            subtitle: '旅行短篇',
            cover: Uri.https('demo.invalid', '/${item.key}'),
          ),
      ],
      next: null,
    );
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async => [
    for (final (i, title) in [
      '海边的车站',
      '写给夏天的信',
      '迟到的列车',
      '风从南方来',
      '最后一站',
    ].indexed)
      (id: 'c$i', title: '第 ${i + 1} 话　$title', pages: 24),
  ];

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async =>
      OnlinePages(
        keys: List.generate(24, (i) => '$chapterId/$i'),
        read: (i) async => File(
          'test/fixtures/showcase/${i == 14 ? 'page' : bookId}.jpg',
        ).readAsBytesSync(),
      );

  @override
  void close() {}
}

class ShowcaseDownloader extends QBittorrent {
  ShowcaseDownloader(super.address, super.db);
  static const id = '0123456789abcdef0123456789abcdef01234567';
  static const name = '海风来信 · 旅行短篇集';
  @override
  String get version => '2.16.0';
  @override
  bool get direct => true;
  @override
  Future<void> connect(String username, String password) async {}
  @override
  Future<int?> freeBytes(BtTask? task) async => 16 << 30;
  @override
  Stream<List<BtSearchHit>> search(String keyword, CancelToken token) async* {
    yield [
      BtSearchHit.tryParse({
        'fileName': name,
        'engineName': '演示索引',
        'fileUrl': 'magnet:?xt=urn:btih:$id',
        'fileSize': 128 << 20,
        'nbSeeders': 12,
      })!,
    ];
  }

  static String path(int i) => '第 0${i ~/ 32 + 1} 卷/${i % 32 + 1}.jpg';
  @override
  Future<BtCatalog> magnet(String input, CancelToken token) async =>
      BtCatalog.metadata({
        'hash': id,
        'info': {
          'name': name,
          'files': [
            for (var i = 0; i < 128; i++) {'path': path(i), 'length': 1 << 20},
          ],
        },
      });
  final selected = <int>{};
  @override
  Future<void> add(BtCatalog catalog, Set<int> selection) async {
    selected.addAll(catalog.fileIndexes(selection));
  }

  @override
  Future<List<BtTask>> tasks() async => [
    if (selected.isNotEmpty)
      BtTask.parse({
        'hash': id,
        'name': name,
        'state': 'downloading',
        'progress': .625,
        'dlspeed': 3 << 20,
        'num_seeds': 12,
      }),
  ];
  @override
  Future<BtCatalog> files(BtTask task) async => BtCatalog.live(task, [
    for (var i = 0; i < 128; i++)
      {
        'index': i,
        'name': path(i),
        'size': 1 << 20,
        'progress': selected.contains(i) && i < 20 ? 1 : 0,
        'priority': selected.contains(i) ? 1 : 0,
      },
  ]);
}

class ShowcaseSuggestions implements AiOrganizationClient {
  @override
  bool isCancelled = false;
  @override
  void cancel() => isCancelled = true;
  @override
  Future<void> testConnection() async {}
  @override
  Future<List<AiSuggestion>> suggest(
    List<String> titles, {
    required bool group,
    required bool tag,
    required Set<String> suggestedGroups,
  }) async => [
    for (final title in titles)
      switch (title) {
        '轨道以外' => (group: '星际旅行', tags: ['太空', '科幻']),
        '雨停之前' => (group: '日常短篇', tags: ['雨夜', '城市']),
        '弯道之外' => (group: '热血竞技', tags: ['赛车', '运动']),
        '雪岭行' => (group: '山海游记', tags: ['剑客', '雪山']),
        _ => (group: '奇幻冒险', tags: ['民俗', '幻想']),
      },
  ];
}

List<CharacterGroup> showcaseCharacters(int comicId) => [
  for (final (id, name) in [
    (1, '夏川'),
    (5, '小雨'),
    (3, '阿拓'),
    (8, '航天员'),
    (7, '旅人'),
    (6, '阿橘'),
  ])
    CharacterGroup(
      id: id,
      comicId: comicId,
      name: name,
      appearanceCount: 16 - id,
      cover: CharacterAppearance(
        id: id,
        comicId: comicId,
        chapterId: comicId,
        chapterTitle: '第一话',
        chapterPath: '/demo/$comicId.cbz',
        page: id,
        sourceKey: '$id.jpg',
        sourceRevision: 'demo',
        modelVersion: 'demo',
        box: const CharacterBox(left: 0, top: 0, width: 1, height: 1),
        confidence: 1,
        manuallyAssigned: true,
        groupId: id,
        thumbnail: File('test/fixtures/showcase/$id.jpg').readAsBytesSync(),
      ),
    ),
];

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_starter/features/library/domain/ai_organization.dart';
import 'package:flutter_starter/features/characters/domain/character_models.dart';
import 'package:flutter_starter/features/online/data/bt_catalog.dart';
import 'package:flutter_starter/features/online/data/qbittorrent.dart';
import 'package:flutter_starter/features/online/domain/online_source.dart';

// One-based fixture filenames match the local shelf and both simulated sources.
// Cover credits and original editions are listed in docs/development.md.
const showcaseTitles = [
  '海风来信',
  '04 · 万物皆变',
  'Manga Rider 5',
  '02 · 混沌女巫',
  '01 · 飞行药水',
  'The Manga Man',
  '03 · 蝴蝶效应',
  '少女倶楽部',
];

// No remote accounts, trackers, WebUI calls or third-party comic interiors.
class ShowcaseSource implements OnlineSource {
  ShowcaseSource(this.site);
  @override
  final OnlineSite site;

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    final ids = site == OnlineSite.mangaDex ? [1, 4, 3, 5] : [8, 7, 6, 2];
    return (
      books: [
        for (final id in ids)
          (
            site: site,
            id: '$id',
            title: showcaseTitles[id - 1],
            subtitle: '演示书目',
            cover: Uri.https('demo.invalid', '/$id'),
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
  Future<OnlinePages> pages(
    String bookId,
    String chapterId,
  ) async => OnlinePages(
    keys: List.generate(24, (i) => '$chapterId/$i'),
    read: (i) async => File(
      'test/fixtures/showcase/${bookId == '1' && i == 14 ? 'page' : bookId}.jpg',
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
        '海风来信' => (group: '夏日旅行', tags: ['海边', '列车']),
        'Manga Rider 5' => (group: '漫画杂志', tags: ['黑白', '同人']),
        'The Manga Man' || '少女倶楽部' => (group: '经典刊物', tags: ['日本', '复古']),
        _ => (group: '奇幻冒险', tags: ['魔法', '女巫']),
      },
  ];
}

List<CharacterGroup> showcaseCharacters(int comicId) => [
  for (final (id, name) in [
    (1, '夏川'),
    (5, 'Pepper'),
    (3, '黑发少女'),
    (8, '和服少女'),
    (2, '巨龙'),
    (6, '飞行员'),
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

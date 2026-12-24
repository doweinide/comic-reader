import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_starter/core/database/app_database.dart';
import 'package:flutter_starter/core/error/exceptions.dart';
import 'package:flutter_starter/core/storage/local_storage.dart';
import 'package:flutter_starter/features/library/application/services/ai_organization_service.dart';
import 'package:flutter_starter/features/library/data/datasources/library_local_data_source.dart';
import 'package:flutter_starter/features/library/data/repositories/ai_organization_store.dart';
import 'package:flutter_starter/features/library/data/services/ai_api_client.dart';
import 'package:flutter_starter/features/library/domain/ai_organization.dart';
import 'package:flutter_starter/features/library/presentation/pages/ai_organization_page.dart';
import 'package:flutter_starter/features/library/presentation/providers/ai_organization_providers.dart';
import 'package:flutter_starter/features/sync/identity/data/device_identity_store.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_local_data_source.dart';
import 'package:flutter_starter/features/sync/metadata/data/sync_event_sink_impl.dart';

import '../../helpers/forui_test_app.dart';

void main() {
  testWidgets('窄屏配置接口，测试连接，预览后应用整理结果', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    final catalog = _Catalog();
    final clients = <_Client>[];
    final container = ProviderContainer(
      overrides: [
        aiOrganizationServiceProvider.overrideWithValue(
          AiOrganizationService(catalog),
        ),
        aiOrganizationClientFactoryProvider.overrideWithValue((_) {
          final client = _Client();
          clients.add(client);
          return client;
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: withForuiTheme,
          home: const AiOrganizationPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(EditableText);
    expect(tester.widget<EditableText>(fields.at(2)).obscureText, isTrue);
    await tester.enterText(fields.at(0), 'https://models.example/v1');
    await tester.enterText(fields.at(1), 'test-model');
    await tester.enterText(fields.at(2), 'test-key');
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.text('连接成功，模型已返回文本'), findsOneWidget);
    expect(clients.single.titles, isEmpty);
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();
    final config = await container.read(aiApiSettingsStoreProvider).load();
    expect(config?.apiKey, 'test-key');
    expect(config?.model, 'test-model');
    await tester.tap(find.text('生成预览'));
    await tester.pumpAndSettle();
    expect(find.text('未分组 → 冒险'), findsOneWidget);
    expect(catalog.writes, 0);
    await tester.tap(find.text('应用建议'));
    await tester.pumpAndSettle();
    expect(catalog.writes, 1);
    expect(find.text('已更新 1 本漫画的分组，为 1 本漫画新增标签。'), findsOneWidget);
  });
  test('自定义地址、认证和模型用于 Chat Completions，本地 ID 不出站', () async {
    final config = AiApiConfig.fromInput(
      'https://models.example/api/v3/',
      ' manga ',
      ' secret ',
    );
    expect(
      config.endpoint.toString(),
      'https://models.example/api/v3/chat/completions',
    );
    expect(
      AiApiConfig.fromInput(
        'http://localhost:11434/v1/chat/completions',
        'local',
        '',
      ).endpoint.path,
      '/v1/chat/completions',
    );
    expect(
      () => AiApiConfig.fromInput('http://models.example/v1', 'manga', ''),
      throwsFormatException,
    );
    final adapter = _Adapter('''```json
{"items":[{"id":2,"group":null,"tags":[]},{"id":1,"group":" 冒险 ","tags":["RPG","rpg","奇幻"]}]}
```''');
    final client = OpenAiOrganizationClient(config, adapter: adapter);
    addTearDown(client.cancel);
    final result = await client.suggest(
      ['迷宫', '未知书'],
      group: true,
      tag: true,
      suggestedGroups: {},
    );
    expect(result.map((entry) => entry.group), ['冒险', null]);
    expect(result.map((entry) => entry.tags), [
      ['RPG', '奇幻'],
      <String>[],
    ]);
    final request = adapter.request;
    expect(request.method, 'POST');
    expect(request.uri, config.endpoint);
    expect(request.followRedirects, isFalse);
    expect(request.headers['Authorization'], 'Bearer secret');
    final payload = request.data as Map;
    expect(payload['model'], 'manga');
    final input =
        jsonDecode((payload['messages'] as List).last['content'] as String)
            as Map;
    expect(input['books'], [
      {'id': 1, 'title': '迷宫'},
      {'id': 2, 'title': '未知书'},
    ]);
  });

  test('拒绝重复或缺失的建议，测试连接只发送测试文本', () async {
    final adapter = _Adapter(
      '{"items":[{"id":1,"group":"冒险","tags":[]},{"id":1,"group":null,"tags":[]}]}',
    );
    final client = OpenAiOrganizationClient(
      AiApiConfig.fromInput('http://127.0.0.1:11434', 'local', ''),
      adapter: adapter,
    );
    addTearDown(client.cancel);
    await expectLater(
      client.suggest(
        ['第一本', '第二本'],
        group: true,
        tag: false,
        suggestedGroups: {},
      ),
      throwsA(isA<ParseException>()),
    );
    adapter.content = 'OK';
    await client.testConnection();
    expect(adapter.request.headers.containsKey('Authorization'), isFalse);
    expect((adapter.request.data as Map)['messages'], [
      {'role': 'user', 'content': '请回复 OK。'},
    ]);
  });

  group('AI 整理书库', () {
    late AppDatabase db;
    late LibraryLocalDataSource local;
    late AiOrganizationService service;
    late SyncEventLocalDataSource events;
    late SyncEventSinkImpl sink;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting(NativeDatabase.memory());
      events = SyncEventLocalDataSource(db);
      sink = SyncEventSinkImpl(
        db,
        events,
        DeviceIdentityStore(
          LocalStorage(await SharedPreferences.getInstance()),
        ),
      );
      local = LibraryLocalDataSource(db, sink);
      service = AiOrganizationService(AiOrganizationStore(db, local));
    });

    tearDown(() async {
      await sink.dispose();
      await db.close();
    });

    Future<int> book(String title, {bool hidden = false}) => db
        .into(db.comics)
        .insert(
          ComicsCompanion.insert(
            title: title,
            sortKey: title,
            sourcePath: '/books/$title',
            isPrivate: Value(hidden),
            favorite: const Value(true),
          ),
        );

    Future<Set<int>> groupsOf(int id) async =>
        (await local.watchCollectionMemberships().first)[id] ?? {};

    Future<List<AiOrganizationChange>> preview(
      AiOrganizationMode mode,
      _Client client, {
      bool includeTags = true,
    }) => service.preview(
      client: client,
      mode: mode,
      includeTags: includeTags,
      onProgress: (_, _) {},
    );

    test('仅整理未分组及仅生成标签使用不同范围，隐私漫画始终排除', () async {
      final loose = await book('未归类');
      final grouped = await book('已归类');
      final hidden = await book('隐藏漫画', hidden: true);
      final folder = await local.insertCollection('原分类');
      final target = await local.insertCollection('冒险');
      await local.addComicToCollection(folder.id, grouped);
      final groupClient = _Client();
      final groupPreview = await preview(
        AiOrganizationMode.ungrouped,
        groupClient,
        includeTags: false,
      );
      expect(groupClient.titles, ['未归类']);
      expect(await groupsOf(loose), isEmpty);
      expect(await service.apply(AiOrganizationMode.ungrouped, groupPreview), (
        grouped: 1,
        tagged: 0,
        skipped: 0,
      ));
      expect(await groupsOf(loose), {target.id});
      expect(await groupsOf(grouped), {folder.id});
      expect(await groupsOf(hidden), isEmpty);
      final tagClient = _Client();
      final tagPreview = await preview(AiOrganizationMode.tagsOnly, tagClient);
      expect(tagClient.titles, unorderedEquals(['未归类', '已归类']));
      expect(await service.apply(AiOrganizationMode.tagsOnly, tagPreview), (
        grouped: 0,
        tagged: 2,
        skipped: 0,
      ));
      expect(await groupsOf(grouped), {folder.id});
      expect((await local.getComicTags(grouped)).single.name, '奇幻');
      expect(await local.getComicTags(hidden), isEmpty);
    });

    test('重新分组原子写入并保留收藏和已有标签，跳过归属或隐私有变动的漫画', () async {
      final first = await book('保留数据');
      final moved = await book('手动改分组');
      final hidden = await book('改为隐私');
      final folder = await local.insertCollection('原分类');
      final other = await local.insertCollection('第二个分类');
      final existing = await local.insertTag('已有标签');
      await local.setComicTags(first, [existing.id]);
      for (final id in [first, moved, hidden]) {
        await local.addComicToCollection(folder.id, id);
      }
      await local.addComicToCollection(other.id, first);
      final suggestions = await preview(AiOrganizationMode.regroup, _Client());
      await local.addComicToCollection(other.id, moved);
      await (db.update(db.comics)..where((t) => t.id.equals(hidden))).write(
        const ComicsCompanion(isPrivate: Value(true)),
      );
      await events.clearEvents();
      await db.customStatement('''
        CREATE TRIGGER reject_ai_tag BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'comic_tag'
        BEGIN SELECT RAISE(ABORT, 'failed AI tag event'); END
      ''');
      await expectLater(
        service.apply(AiOrganizationMode.regroup, suggestions),
        throwsA(anything),
      );
      expect(await db.collectionDao.getByName('冒险'), isNull);
      expect(await groupsOf(first), {folder.id, other.id});
      expect(await events.countAll(), 0);
      await db.customStatement('DROP TRIGGER reject_ai_tag');
      final result = await service.apply(
        AiOrganizationMode.regroup,
        suggestions,
      );
      expect(result, (grouped: 1, tagged: 1, skipped: 2));
      expect(await groupsOf(first), {
        (await db.collectionDao.getByName('冒险'))!.id,
      });
      expect(await groupsOf(moved), {folder.id, other.id});
      expect(await groupsOf(hidden), {folder.id});
      expect((await db.comicDao.getById(first))!.favorite, isTrue);
      expect(
        (await local.getComicTags(first)).map((tag) => tag.name),
        unorderedEquals(['已有标签', '奇幻']),
      );
      final changes = await events.eventsSince(null);
      expect(
        changes
            .where((e) => e.entityType == 'collection_comic')
            .map((e) => (e.payload['collectionName'], e.payload['member'])),
        unorderedEquals([('冒险', true), ('原分类', false), ('第二个分类', false)]),
      );
    });
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.content);

  String content;
  late RequestOptions request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    return ResponseBody.fromString(
      jsonEncode({
        'choices': [
          {
            'message': {'content': content},
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Client implements AiOrganizationClient {
  final titles = <String>[];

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
  }) async {
    this.titles.addAll(titles);
    return [
      for (final _ in titles)
        (group: group ? '冒险' : null, tags: tag ? ['奇幻'] : <String>[]),
    ];
  }
}

class _Catalog implements AiOrganizationCatalog {
  int writes = 0;

  @override
  Future<List<AiOrganizationBook>> loadBooks(
    AiOrganizationMode mode, {
    List<int>? ids,
  }) async => [const AiOrganizationBook(120, '漫画一', {})];

  @override
  Future<AiOrganizationResult> apply(
    AiOrganizationMode mode,
    List<AiOrganizationChange> changes,
  ) async {
    expect(changes.single.book.id, 120);
    writes++;
    return (grouped: 1, tagged: 1, skipped: 0);
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_starter/app/router/app_router.dart';
import 'package:flutter_starter/app/router/route_names.dart';
import 'package:flutter_starter/core/storage/secure_storage.dart';
import 'package:flutter_starter/core/storage/storage_providers.dart';
import 'package:flutter_starter/features/files/presentation/providers/file_system_providers.dart';
import 'package:flutter_starter/features/online/data/online_http.dart';
import 'package:flutter_starter/features/online/data/online_library.dart';
import 'package:flutter_starter/features/online/data/remote_library.dart';
import 'package:flutter_starter/features/online/data/source_catalog.dart';
import 'package:flutter_starter/features/online/presentation/online_providers.dart';

import '../../helpers/forui_test_app.dart';

class _Storage extends SecureStorage {
  String? value;
  @override
  Future<String?> read(String key) async => value;
  @override
  Future<void> write(String key, String value) async {
    this.value = value;
  }
}

class _Server implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool reject = true;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (reject) return ResponseBody.fromString('denied', 401);
    if (options.method == 'PROPFIND') {
      return ResponseBody.fromString(
        '<multistatus xmlns="DAV:"><response><href>/books/Album/</href><propstat>'
        '<prop><resourcetype><collection/></resourcetype></prop><status>HTTP/1.1 200 OK</status></propstat></response></multistatus>',
        207,
      );
    }
    if (options.uri.path.endsWith('Series/all-v2')) {
      return ResponseBody.fromString(
        jsonEncode([
          {'id': 1, 'name': 'Album', 'format': 1, 'hasCoverImage': false},
        ]),
        200,
      );
    }
    if (options.uri.path.endsWith('thumbnail')) {
      return ResponseBody.fromString('missing', 404);
    }
    return ResponseBody.fromString(
      jsonEncode({
        'content': [
          {'id': 'series1', 'name': 'Album'},
        ],
        'last': true,
      }),
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  for (final kind in RemoteKind.values) {
    testWidgets('${kind.label} 连接失败不保存，成功后只按用户选择浏览和搜索远程书库', (tester) async {
      final dav = kind == RemoteKind.webdav;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(dav ? 360 : 1000, 820);
      addTearDown(tester.view.reset);
      final db = OnlineDatabase.inMemory();
      final storage = _Storage();
      final server = _Server();
      final container = ProviderContainer(
        overrides: [
          secureStorageProvider.overrideWithValue(storage),
          onlineLibraryProvider.overrideWithValue(OnlineLibrary(db)),
          managedStorageBaseDirProvider.overrideWithValue(Directory.systemTemp),
          remoteClientProvider.overrideWithValue(
            (library, {credential}) => OnlineHttp.remote(
              library,
              () async => credential == null
                  ? library.readHeaders(storage)
                  : library.headers(credential),
              client: Dio()..httpClientAdapter = server,
            ),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });
      final router = container.read(goRouterProvider)..go(AppRoutes.online);
      Future<void> pump() async {
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 70));
        }
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await pump();
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            builder: withForuiTheme,
          ),
        ),
      );
      await pump();
      await tap(find.text('漫画源'));
      await tap(find.text('添加来源'));
      await tap(find.text(kind.label));
      final fields = find.byType(EditableText);
      expect(fields, findsNWidgets(dav ? 4 : 3));
      expect(tester.widget<EditableText>(fields.last).obscureText, isTrue);
      await tester.enterText(fields.first, '私有书库');
      await tester.enterText(
        fields.at(1),
        dav ? 'http://192.168.1.2/books/' : 'https://example.org/${kind.name}',
      );
      if (dav) await tester.enterText(fields.at(2), 'reader');
      await tester.enterText(fields.last, 'test-key');
      await pump();
      expect(server.requests, isEmpty);
      await tap(find.text('测试连接并启用'));
      if (dav) {
        expect(server.requests, isEmpty);
        await tap(find.text('取消'));
        expect(server.requests, isEmpty);
        await tap(find.text('测试连接并启用'));
        await tap(find.text('继续连接'));
      }
      expect(find.textContaining('书库拒绝访问'), findsOneWidget);
      expect(storage.value, isNull);
      expect((await SourceCatalog.load(db)).entries, hasLength(2));
      server.reject = false;
      await tap(find.text('测试连接并启用'));
      if (dav) await tap(find.text('继续连接'));
      expect(storage.value, isNotNull);
      expect((await SourceCatalog.load(db)).active.last.name, '私有书库');
      await tap(find.byTooltip('返回'));
      await tap(find.text('远程书库'));
      expect(server.requests, hasLength(2));
      expect(find.text('MangaDex'), findsNothing);
      await tap(find.text('私有书库').last);
      expect(find.text('Album'), findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'Alb');
      await tap(find.text('搜索'));
      expect(find.text('Album'), findsOneWidget);
      final listings = server.requests.where((q) => q.method != 'GET');
      expect(listings.length, 4);
      expect(
        listings.last.headers[dav ? 'Authorization' : 'X-API-Key'],
        isNotNull,
      );
      if (kind == RemoteKind.kavita) {
        expect(listings.last.uri.path, '/kavita/api/Series/all-v2');
        expect(listings.last.data['statements'], [
          {'field': 1, 'comparison': 5, 'value': 'Alb'},
        ]);
      } else if (!dav) {
        expect(listings.last.data, {'fullTextSearch': 'Alb'});
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await pump();
    });
  }
}

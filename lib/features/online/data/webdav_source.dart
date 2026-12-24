import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import '../../../core/error/exceptions.dart';
import '../../../shared/utils/natural_sort.dart';
import '../../files/domain/utils/comic_file_rules.dart';
import '../domain/online_source.dart';
import 'online_http.dart';
import 'remote_library.dart';
import 'webdav_zip.dart';

const _invalid = ParseException(message: '无法读取 WebDAV 目录，请核对地址及列目录权限');
const _changed = ParseException(message: '书库目录或文件发生变化，请刷新后重试');

String _digest(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();
XmlElement? _child(XmlElement node, String name) =>
    node.childElements.where((e) => e.name.local == name).firstOrNull;

class _Member {
  _Member(this.uri, this.name, this.folder, this.size, this.tag, this.modified);
  final Uri uri;
  final String name;
  final bool folder;
  final int size;
  final String? tag;
  final String? modified;
  String? get strongTag =>
      tag != null && RegExp(r'^"[^"\r\n]*"$').hasMatch(tag!) ? tag : null;
  bool get image => !folder && ComicFileRules.isImageName(name);
  bool get archive =>
      !folder && RegExp(r'\.(zip|cbz)$', caseSensitive: false).hasMatch(name);
  String get version => _digest([name, tag, modified, size]);
  String get bookId => folder ? 'dir:$name' : 'zip:$name';
}

typedef _Chapter = ({
  OnlineChapter chapter,
  _Member? member,
  List<_Member> images,
});

class WebDavSource implements OnlineSource {
  WebDavSource(this.library, this.http);
  final RemoteLibrary library;
  final OnlineHttp http;
  @override
  OnlineSite get site => library.site;
  Future<List<_Member>>? _searchIndex;

  Future<List<_Member>> _list(Uri directory) async {
    final bytes = await http.propfind(directory);
    return _parse(library, directory, bytes);
  }

  // Keep the client, credential callback and Riverpod container out of the isolate.
  static Future<List<_Member>> _parse(
    RemoteLibrary library,
    Uri directory,
    Uint8List bytes,
  ) async {
    if (bytes.length < 128 << 10) return _members(library, directory, bytes);
    return Isolate.run(() => _members(library, directory, bytes));
  }

  static List<_Member> _members(
    RemoteLibrary library,
    Uri directory,
    Uint8List bytes,
  ) {
    try {
      final text = utf8.decode(bytes);
      if (text.contains('<!DOCTYPE') || text.contains('<!ENTITY')) {
        throw _invalid;
      }
      final root = XmlDocument.parse(text).rootElement;
      if (root.name.local != 'multistatus') throw _invalid;
      final prefix = directory.pathSegments.where((s) => s.isNotEmpty).toList();
      final entries = <String, _Member>{};
      final ok = RegExp(r"\s200(?:\s|$)");
      for (final row in root.childElements.where(
        (e) => e.name.local == 'response',
      )) {
        final href = _child(row, 'href')?.innerText.trim();
        if (href == null || href.isEmpty || href.contains('\\')) continue;
        final uri = directory.resolve(href);
        if (uri.hasQuery || !library.allows(uri)) continue;
        final path = uri.pathSegments.toList();
        if (path.isNotEmpty && path.last.isEmpty) path.removeLast();
        if (path.length != prefix.length + 1 ||
            !uri.path.startsWith(directory.path)) {
          continue;
        }
        final name = path.last;
        if (!validRemoteSegment(name) || ComicFileRules.isIgnoredEntry(name)) {
          continue;
        }
        final props = <String, XmlElement>{};
        for (final stat in row.childElements.where(
          (e) => e.name.local == 'propstat',
        )) {
          if (!ok.hasMatch(_child(stat, 'status')?.innerText ?? '')) {
            continue;
          }
          final prop = _child(stat, 'prop');
          if (prop != null) {
            for (final e in prop.childElements) {
              props[e.name.local] = e;
            }
          }
        }
        if (props.isEmpty) continue;
        final type = props['resourcetype'];
        final folder = type != null && _child(type, 'collection') != null;
        final child = directory.replace(
          pathSegments: [...prefix, name, if (folder) ''],
        );
        final entry = _Member(
          child,
          name,
          folder,
          int.tryParse(props['getcontentlength']?.innerText ?? '') ?? -1,
          props['getetag']?.innerText.trim(),
          props['getlastmodified']?.innerText.trim(),
        );
        if (folder || entry.image || entry.archive) entries[name] = entry;
      }
      return entries.values.toList()
        ..sort((a, b) => naturalCompare(a.name, b.name));
    } catch (_) {
      throw _invalid;
    }
  }

  @override
  Future<OnlineResults> search(String keyword, int offset) async {
    if (offset == 0) _searchIndex = null;
    final entries = await (_searchIndex ??= _list(library.base));
    final images = entries.where((e) => e.image).toList();
    final books = <OnlineBook>[
      if (images.isNotEmpty)
        (
          site: site,
          id: 'root',
          title: site.name,
          subtitle: '根目录 · ${images.length} 页',
          cover: images.first.uri,
        ),
      for (final e in entries)
        if (e.folder || e.archive)
          (
            site: site,
            id: e.bookId,
            title: e.name,
            subtitle: e.folder ? 'WebDAV · 文件夹' : 'WebDAV · 压缩包',
            cover: null,
          ),
    ];
    final query = keyword.toLowerCase();
    final matches = books
        .where((b) => b.title.toLowerCase().contains(query))
        .skip(offset)
        .take(31)
        .toList();
    return (
      books: matches.take(30).toList(),
      next: matches.length > 30 ? offset + 30 : null,
    );
  }

  Future<List<_Chapter>> _contents(String id) async {
    final folder = id.startsWith('dir:');
    if (id != 'root' &&
        (!folder && !id.startsWith('zip:') ||
            !validRemoteSegment(id.substring(4)))) {
      throw _invalid;
    }
    final base = library.base;
    final dir = folder
        ? base.replace(pathSegments: [...library.segments, id.substring(4), ''])
        : base;
    final entries = await _list(dir);
    final images = entries.where((e) => e.image).toList();
    final result = <_Chapter>[
      if ((folder || id == 'root') && images.isNotEmpty)
        (
          chapter: (
            id: 'images-${_digest(images.map((e) => e.version).toList())}',
            title: '正文',
            pages: images.length,
          ),
          member: null,
          images: images,
        ),
      for (final e in entries)
        if (folder && (e.folder || e.archive) || id == e.bookId && e.archive)
          (
            chapter: (
              id: '${e.folder ? "dir" : "zip"}-${e.version}',
              title: e.name,
              pages: 0,
            ),
            member: e,
            images: const <_Member>[],
          ),
    ];
    if (result.length > 10000) throw _invalid;
    return result;
  }

  @override
  Future<List<OnlineChapter>> chapters(String bookId) async =>
      (await _contents(bookId)).map((entry) => entry.chapter).toList();

  @override
  Future<OnlinePages> pages(String bookId, String chapterId) async {
    final selected = (await _contents(
      bookId,
    )).where((e) => e.chapter.id == chapterId).firstOrNull;
    if (selected == null) throw _changed;
    final entry = selected.member;
    if (entry != null && entry.archive) {
      return webDavZip(http, entry.uri, entry.size, entry.strongTag);
    }
    final images = entry == null
        ? selected.images
        : (await _list(entry.uri)).where((e) => e.image).toList();
    if (images.isEmpty) throw const ParseException(message: '此文件夹没有可阅读的图片');
    if (images.any(
      (e) => (e.tag ?? '').isEmpty && (e.modified ?? '').isEmpty,
    )) {
      throw const ParseException(message: 'WebDAV 未提供图片版本或修改时间，无法核对阅读记录');
    }
    return OnlinePages(
      keys: images.map((e) => e.version),
      read: (i) => http.image(images[i].uri, etag: images[i].strongTag),
    );
  }

  @override
  void close() => http.close();
}

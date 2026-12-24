import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/error/exceptions.dart';
import '../../../shared/utils/natural_sort.dart';
import '../../files/domain/utils/comic_file_rules.dart';
import 'remote_library.dart';

const invalidBtData = ParseException(message: '下载器返回的种子或文件信息不完整');
final _hash = RegExp(r'^[0-9a-fA-F]{40}$');

String _id(Object? value) {
  if (value is! String || !_hash.hasMatch(value)) throw invalidBtData;
  return value.toLowerCase();
}

String _label(Object? value) {
  if (value is! String || value.trim().isEmpty || value.length > 4096) {
    throw invalidBtData;
  }
  return value;
}

double _progress(Object? value) {
  if (value is! num || !(value >= 0 && value <= 1)) throw invalidBtData;
  return value.toDouble();
}

class BtTask {
  BtTask._(
    this.id,
    this.name,
    this.state,
    this.progress,
    this.speed,
    this.seeds,
  );
  final String id, name, state;
  final double progress;
  final int speed, seeds;
  bool get stopped =>
      const {'stoppedDL', 'stoppedUP', 'pausedDL', 'pausedUP'}.contains(state);
  bool get canRead =>
      !state.startsWith('checking') &&
      !const {
        'moving',
        'error',
        'missingFiles',
        'unknown',
        'allocating',
        'metaDL',
      }.contains(state);
  String get status => switch (state) {
    'error' => '下载异常',
    'missingFiles' => '文件缺失',
    'moving' => '正在移动文件',
    'checkingDL' || 'checkingUP' || 'checkingResumeData' => '正在校验',
    'stalledDL' => '等待节点',
    'queuedDL' => '等待下载',
    'uploading' || 'forcedUP' || 'stalledUP' => '做种中',
    'queuedUP' => '等待做种',
    'downloading' || 'forcedDL' => '下载中',
    _ => stopped ? '已暂停' : '准备中',
  };

  factory BtTask.parse(Map row) => BtTask._(
    _id(row['hash']),
    _label(row['name']),
    _label(row['state']),
    _progress(row['progress']),
    row['dlspeed'] is int ? row['dlspeed'] : 0,
    row['num_seeds'] is int ? row['num_seeds'] : 0,
  );
}

class BtFile {
  BtFile._(this.index, this.path, this.size, this.selected, this.progress);
  final int index, size;
  final String path;
  final bool selected;
  final double progress;
  late final String name = path.split('/').last;
  late final String sortKey = naturalSortKey(name);
}

class BtVolume {
  BtVolume._(this.path, this.files, this.images);
  final String path;
  final List<BtFile> files;
  final bool images;
  int get key => files.first.index;
  late final int size = files.fold<int>(0, (sum, f) => sum + f.size);
  late final String sortKey = naturalSortKey(path);
  late final bool selected = files.any((f) => f.selected);
  bool get ready => files.every((f) => f.selected && f.progress == 1);
  double get progress =>
      files.fold<double>(0, (sum, f) => sum + f.size * f.progress) / size;
}

/// Keep the API order for filePriorities. Only the visible groups are sorted.
class BtCatalog {
  BtCatalog._(this.id, this.source, this.name, this.files, [this.task]);
  final BtTask? task;
  final String id, source, name;
  final List<BtFile> files;
  late final List<BtVolume> volumes = _group();
  late final List<BtVolume> available = volumes
      .where((v) => !v.selected)
      .toList(growable: false);
  late final int skipped =
      files.length - volumes.fold<int>(0, (sum, v) => sum + v.files.length);

  factory BtCatalog.metadata(Object? response) {
    // Older APIs key uploads by filename, newer ones return an array.
    if (response is List && response.length == 1) response = response.single;
    if (response is Map &&
        response.length == 1 &&
        !response.containsKey('info')) {
      response = response.values.single;
    }
    if (response is! Map) throw invalidBtData;
    final info = response['info'];
    if (info is! Map) throw invalidBtData;
    final id = _id(response['hash']);
    final v2 = response['infohash_v2'];
    final source =
        v2 is String &&
            RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(v2) &&
            v2.toLowerCase().startsWith(id)
        ? v2
        : id;
    return BtCatalog._(
      id,
      source,
      _label(info['name']),
      _parse(info['files'], false),
    );
  }

  factory BtCatalog.live(BtTask task, Object? rows) =>
      BtCatalog._(task.id, task.id, task.name, _parse(rows, true), task);

  static List<BtFile> _parse(Object? rows, bool live) {
    if (rows is! List || rows.isEmpty || rows.length > 50000) {
      throw invalidBtData;
    }
    final files = <BtFile>[];
    for (final row in rows) {
      if (row is! Map) throw invalidBtData;
      final path = _label(row[live ? 'name' : 'path']).replaceAll('\\', '/');
      final size = row[live ? 'size' : 'length'];
      final priority = row['priority'];
      if (size is! int ||
          size < 0 ||
          size > 1 << 50 ||
          live &&
              (row['index'] != files.length ||
                  priority is! int ||
                  priority < 0)) {
        throw invalidBtData;
      }
      files.add(
        BtFile._(
          files.length,
          path,
          size,
          live && priority != 0,
          live ? _progress(row['progress']) : 0,
        ),
      );
    }
    return List.unmodifiable(files);
  }

  List<BtVolume> _group() {
    final result = <BtVolume>[];
    final folders = <String, List<BtFile>>{};
    for (final file in files) {
      final parts = file.path.split('/');
      if (file.size == 0 ||
          parts.any(
            (part) =>
                !validRemoteSegment(part) ||
                part.contains(':') ||
                ComicFileRules.isIgnoredEntry(part),
          )) {
        continue;
      }
      if (ComicFileRules.isArchivePath(file.name)) {
        result.add(BtVolume._(file.path, [file], false));
      } else if (ComicFileRules.isImageName(file.name)) {
        parts.removeLast();
        folders.putIfAbsent(parts.join('/'), () => []).add(file);
      }
    }
    for (final entry in folders.entries) {
      entry.value.sort((a, b) {
        final order = a.sortKey.compareTo(b.sortKey);
        return order != 0 ? order : a.index.compareTo(b.index);
      });
      result.add(
        BtVolume._(
          entry.key.isEmpty ? name : entry.key,
          List.unmodifiable(entry.value),
          true,
        ),
      );
    }
    result.sort((a, b) => a.sortKey.compareTo(b.sortKey));
    return List.unmodifiable(result);
  }

  String priorities(Set<int> selected) {
    final values = List.filled(files.length, 0);
    for (final volume in volumes.where((v) => selected.contains(v.key))) {
      for (final file in volume.files) {
        values[file.index] = 1;
      }
    }
    if (!values.contains(1)) throw const ParseException(message: '请至少选择一卷');
    return values.join(',');
  }

  String signature([String? priorities]) {
    final flags = priorities ?? files.map((f) => f.selected ? 1 : 0).join(',');
    final sizes = files.map((f) => f.size).join(',');
    return sha256.convert(utf8.encode('$id/$flags/$sizes')).toString();
  }
}

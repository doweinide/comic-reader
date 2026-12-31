import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// A bounded cache for complete encoded physical pages. Half pages share the
/// same key. Disk keys must include a trustworthy content revision supplied by
/// the library; a path/size/mtime tuple alone is insufficient for disk reuse.
class ReaderPageCache {
  ReaderPageCache({
    required this.directory,
    required int memoryBytes,
    required int diskBytes,
  }) : _memoryLimit = memoryBytes,
       _diskLimit = diskBytes;

  final Directory directory;
  final _memory = <String, Uint8List>{};
  final _pending = <String, Future<Uint8List>>{};
  final _sourceReadWaiters = Queue<Completer<void>>();
  static const _maxSourceReads = 2;
  int _activeSourceReads = 0;
  final _diskEntries = <String, ({File file, int size})>{};
  final _queuedWrites = <String, ({Uint8List bytes, int generation})>{};
  // Optional disk caching must not retain an unbounded tail of evicted pages.
  // The currently writing page is included in both limits.
  static const _maxWritePages = 2;
  static const _maxWriteBytes = 8 * 1024 * 1024;
  int _queuedWriteBytes = 0;
  int _activeWriteBytes = 0;
  bool _writing = false;
  bool _writeScheduled = false;
  bool _diskIndexReady = false;
  int _diskSize = 0;
  int _memoryLimit;
  int _diskLimit;
  int _memorySize = 0;
  int _generation = 0;
  bool _disposed = false;
  Future<void> _diskTail = Future<void>.value();
  late final String _instanceToken =
      '${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}';
  int _writeCounter = 0;

  int get memorySizeBytes => _memorySize;
  int get memoryEntryCount => _memory.length;
  int get generation => _generation;
  int get pendingWriteBytes => _queuedWriteBytes + _activeWriteBytes;
  int get pendingWriteCount => _queuedWrites.length + (_writing ? 1 : 0);

  Future<T> _disk<T>(Future<T> Function() action) {
    final result = _diskTail.then((_) => action());
    _diskTail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> configure({required int memoryBytes, required int diskBytes}) {
    _memoryLimit = memoryBytes.clamp(0, 1 << 40);
    _diskLimit = diskBytes.clamp(0, 1 << 40);
    _trimMemory();
    return _disk(_pruneDisk);
  }

  Future<Uint8List> read(
    String key, {
    required Future<Uint8List> Function() load,
    bool persist = true,
    // Preview callers already hold a thumbnail slot. They must not queue
    // behind full-page renders, even on a disk miss.
    bool isPreview = false,
    bool Function()? isCancelled,
    int? expectedGeneration,
  }) {
    if (_disposed) return Future.error(StateError('页面缓存已关闭'));
    Future<Uint8List> readSource() => isPreview ? load() : _loadSource(load);
    if (expectedGeneration != null && expectedGeneration != _generation) {
      // The old caller still receives its result, without publishing it into
      // this lifetime or bypassing the source concurrency limit.
      return readSource();
    }
    final cached = lookupMemory(key);
    if (cached != null) return Future.value(cached);
    final existing = _pending[key];
    if (existing != null) return existing;
    final generation = _generation;
    late Future<Uint8List> result;
    result =
        _read(
          key,
          load: readSource,
          persist: persist,
          generation: generation,
          isCancelled: isCancelled,
        ).whenComplete(() {
          if (identical(_pending[key], result)) _pending.remove(key);
        });
    _pending[key] = result;
    return result;
  }

  Future<Uint8List> _read(
    String key, {
    required Future<Uint8List> Function() load,
    required bool persist,
    required int generation,
    bool Function()? isCancelled,
  }) async {
    bool sessionValid() => !_disposed && generation == _generation;
    bool valid() => sessionValid() && !(isCancelled?.call() ?? false);
    final disk = persist && _diskLimit > 0
        ? await _disk(
            () => valid() ? _readDisk(key) : Future<Uint8List?>.value(),
          )
        : null;
    final bytes = disk ?? await load();
    if (!valid()) return bytes;
    rememberInMemory(key, bytes, generation: generation);
    if (disk == null && persist && bytes.length + 8 <= _diskLimit) {
      _queueWrite(key, bytes, generation);
    }
    return bytes;
  }

  Future<Uint8List> _loadSource(Future<Uint8List> Function() load) async {
    // Dimension prefetch can request an entire nearby window at once. Keep
    // unread pages as lightweight waiters instead of allocating all of their
    // encoded buffers concurrently. A handed-off slot remains reserved so a
    // new caller cannot overtake an already waiting page.
    if (_activeSourceReads >= _maxSourceReads) {
      final waiter = Completer<void>();
      _sourceReadWaiters.addLast(waiter);
      await waiter.future;
    } else {
      _activeSourceReads++;
    }
    try {
      return await load();
    } finally {
      if (_sourceReadWaiters.isNotEmpty) {
        _sourceReadWaiters.removeFirst().complete();
      } else {
        _activeSourceReads--;
      }
    }
  }

  void _queueWrite(String key, Uint8List bytes, int generation) {
    if (bytes.length > _maxWriteBytes) return;
    final replaced = _queuedWrites.remove(key);
    if (replaced != null) _queuedWriteBytes -= replaced.bytes.length;
    while (_queuedWrites.isNotEmpty &&
        (pendingWriteCount >= _maxWritePages ||
            pendingWriteBytes + bytes.length > _maxWriteBytes)) {
      _queuedWriteBytes -= _queuedWrites
          .remove(_queuedWrites.keys.first)!
          .bytes
          .length;
    }
    if (pendingWriteCount >= _maxWritePages ||
        pendingWriteBytes + bytes.length > _maxWriteBytes) {
      return;
    }
    _queuedWrites[key] = (bytes: bytes, generation: generation);
    _queuedWriteBytes += bytes.length;
    _scheduleWrite();
  }

  void _scheduleWrite() {
    if (_writeScheduled || _queuedWrites.isEmpty || _disposed) return;
    _writeScheduled = true;
    unawaited(
      _disk(() async {
        try {
          if (_queuedWrites.isEmpty) return;
          final key = _queuedWrites.keys.first;
          final write = _queuedWrites.remove(key)!;
          _queuedWriteBytes -= write.bytes.length;
          _activeWriteBytes = write.bytes.length;
          _writing = true;
          bool valid() => !_disposed && write.generation == _generation;
          if (!valid() || write.bytes.length + 8 > _diskLimit) return;
          await _ensureDiskIndex();
          if (!valid()) return;
          await _writeDisk(key, write.bytes, valid);
          await _pruneDisk();
        } on FileSystemException {
          // Source content remains readable when optional caching fails.
        } finally {
          _activeWriteBytes = 0;
          _writing = false;
          _writeScheduled = false;
          // Enqueue one page at a time so waiting reads run before later writes.
          _scheduleWrite();
        }
      }).catchError((Object _, StackTrace _) {
        // Background cache failures must never become unhandled page errors.
      }),
    );
  }

  /// The thumbnail viewport shares this LRU without writing original pages to disk.
  Uint8List? lookupMemory(String key) {
    final cached = _memory.remove(key);
    if (cached != null) _memory[key] = cached;
    return cached;
  }

  void rememberInMemory(
    String key,
    Uint8List bytes, {
    required int generation,
  }) {
    if (_disposed || generation != _generation) return;
    final previous = _memory.remove(key);
    if (previous != null) _memorySize -= previous.length;
    if (bytes.length > _memoryLimit) return;
    _memory[key] = bytes;
    _memorySize += bytes.length;
    _trimMemory();
  }

  void _trimMemory() {
    while (_memorySize > _memoryLimit && _memory.isNotEmpty) {
      _memorySize -= _memory.remove(_memory.keys.first)!.length;
    }
  }

  File _file(String key) =>
      File('${directory.path}/${sha256.convert(utf8.encode(key))}.page');

  Future<Uint8List?> _readDisk(String key) async {
    final file = _file(key);
    try {
      await _ensureDiskIndex();
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        _forgetDisk(file);
        return null;
      }
      // Avoid allocating oversized or half-written cache files.
      if (stat.size < 8 || stat.size > _diskLimit) {
        await file.delete();
        _forgetDisk(file);
        return null;
      }
      final bytes = await file.readAsBytes();
      // The file may have been truncated or replaced after stat completed.
      if (bytes.length < 8 || bytes.length > _diskLimit) {
        await file.delete();
        _forgetDisk(file);
        return null;
      }
      final size = ByteData.sublistView(bytes).getUint64(0);
      if (size != bytes.length - 8) {
        await file.delete();
        _forgetDisk(file);
        return null;
      }
      await file.setLastModified(DateTime.now());
      _rememberDisk(file, bytes.length);
      return Uint8List.sublistView(bytes, 8);
    } on FileSystemException {
      _forgetDisk(file);
      return null;
    }
  }

  Future<void> _writeDisk(
    String key,
    Uint8List bytes,
    bool Function() valid,
  ) async {
    await directory.create(recursive: true);
    final target = _file(key);
    final temp = File('${target.path}.$_instanceToken.${_writeCounter++}.part');
    final header = Uint8List(8);
    ByteData.sublistView(header).setUint64(0, bytes.length);
    var published = false;
    try {
      final sink = temp.openWrite();
      sink.done.ignore();
      sink.add(header);
      sink.add(bytes);
      await sink.close();
      if (!valid()) return;
      // Rename replaces an existing file. Keep it available until the new
      // complete page is ready, and avoid probing both paths on success.
      await temp.rename(target.path);
      published = true;
      if (!valid()) {
        await target.delete();
        _forgetDisk(target);
        return;
      }
      _rememberDisk(target, bytes.length + 8);
    } finally {
      if (!published && await temp.exists()) await temp.delete();
    }
  }

  void _forgetDisk(File file) {
    final old = _diskEntries.remove(file.path);
    if (old != null) _diskSize -= old.size;
  }

  void _rememberDisk(File file, int size) {
    _forgetDisk(file);
    _diskEntries[file.path] = (file: file, size: size);
    _diskSize += size;
  }

  Future<void> _ensureDiskIndex() async {
    if (_diskIndexReady) return;
    _diskEntries.clear();
    _diskSize = 0;
    if (!await directory.exists()) {
      _diskIndexReady = true;
      return;
    }
    final pages = <(File, FileStat)>[];
    await for (final entry in directory.list()) {
      if (entry is! File) continue;
      if (entry.path.endsWith('.part')) {
        // Another cache lifetime may still be finishing its own unique temp.
        // Only old crash leftovers are eligible for eager cleanup.
        final stat = await entry.stat();
        if (stat.modified.isBefore(
          DateTime.now().subtract(const Duration(hours: 1)),
        )) {
          await entry.delete();
        }
      } else if (entry.path.endsWith('.page')) {
        final stat = await entry.stat();
        if (stat.type == FileSystemEntityType.file) pages.add((entry, stat));
      }
    }
    pages.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    for (final page in pages) {
      _rememberDisk(page.$1, page.$2.size);
    }
    _diskIndexReady = true;
  }

  Future<void> _pruneDisk() async {
    await _ensureDiskIndex();
    while (_diskSize > _diskLimit && _diskEntries.isNotEmpty) {
      final oldest = _diskEntries.values.first;
      if (await oldest.file.exists()) await oldest.file.delete();
      _forgetDisk(oldest.file);
    }
  }

  /// Starts a new reading lifetime without destroying reusable disk pages.
  void releaseSession() {
    _generation++;
    _pending.clear();
    _memory.clear();
    _memorySize = 0;
    _queuedWrites.clear();
    _queuedWriteBytes = 0;
  }

  Future<void> remove(String key) {
    // Other pending pages may have observed the same broken source revision.
    // A new generation prevents any of those old reads from repopulating cache.
    releaseSession();
    return _disk(() async {
      final file = _file(key);
      if (await file.exists()) await file.delete();
      _forgetDisk(file);
    });
  }

  Future<void> clear() {
    releaseSession();
    return _disk(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
      _diskEntries.clear();
      _diskSize = 0;
      _diskIndexReady = true;
    });
  }

  Future<void> flush() async {
    // Each completed write may schedule the next bounded pending page.
    while (true) {
      final tail = _diskTail;
      await tail;
      if (identical(tail, _diskTail)) return;
    }
  }

  void dispose() {
    releaseSession();
    _disposed = true;
  }
}

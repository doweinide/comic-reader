part of 'comic_archive.dart';

String? _nativeFormat(Uint8List bytes) => switch (bytes) {
  [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07, 0, ...] => 'rar',
  [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07, 1, 0, ...] => 'rar5',
  [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c, ...] => '7zip',
  [0x1f, 0x8b, 8, ...] => 'gzip',
  [0x42, 0x5a, 0x68, ...] => 'bzip2',
  [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0, ...] => 'xz',
  _ => null,
};

typedef _Handle = Pointer<Void>;

/// Only enable the detected decoder. Never use external helper programs,
/// extract to disk, follow links or pass a native handle out of the isolate.
class _ArchiveLibrary {
  static final instance = _ArchiveLibrary();
  final DynamicLibrary lib = DynamicLibrary.open(
    Platform.isMacOS || Platform.isIOS
        ? '/usr/lib/libarchive.2.dylib'
        : Platform.isAndroid
        ? 'libarchive-jni.so'
        : Platform.isWindows
        ? '${File(Platform.resolvedExecutable).parent.path}\\archive.dll'
        : 'libarchive.so.13',
  );

  late final create = lib
      .lookupFunction<_Handle Function(), _Handle Function()>(
        'archive_read_new',
      );
  int Function(_Handle) unary(String name) =>
      lib.lookupFunction<Int32 Function(_Handle), int Function(_Handle)>(name);
  late final release = unary('archive_read_free');
  late final encrypted = unary('archive_entry_is_encrypted');
  late final fileType = unary('archive_entry_filetype');
  late final sparseCount = unary('archive_entry_sparse_count');
  late final name = lib
      .lookupFunction<
        Pointer<Utf8> Function(_Handle),
        Pointer<Utf8> Function(_Handle)
      >('archive_entry_pathname_utf8');
  late final hardlink = lib
      .lookupFunction<_Handle Function(_Handle), _Handle Function(_Handle)>(
        'archive_entry_hardlink',
      );
  late final size = lib
      .lookupFunction<Int64 Function(_Handle), int Function(_Handle)>(
        'archive_entry_size',
      );
  late final open = lib
      .lookupFunction<
        Int32 Function(_Handle, _Handle, Size),
        int Function(_Handle, _Handle, int)
      >(
        Platform.isWindows
            ? 'archive_read_open_filename_w'
            : 'archive_read_open_filename',
      );
  late final next = lib
      .lookupFunction<
        Int32 Function(_Handle, Pointer<_Handle>),
        int Function(_Handle, Pointer<_Handle>)
      >('archive_read_next_header');
  late final read = lib
      .lookupFunction<
        IntPtr Function(_Handle, Pointer<Uint8>, Size),
        int Function(_Handle, Pointer<Uint8>, int)
      >('archive_read_data');
}

// Sequential formats use the physical header ordinal, independent of sort
// order and duplicate names. Full validation makes just one pass.
List<ComicArchiveEntry> _nativeEntries(
  String path,
  String format, {
  bool verify = false,
  ComicArchiveEntry? target,
  void Function(Uint8List)? onRead,
}) {
  try {
    final api = _ArchiveLibrary.instance;
    final release = api.release;
    final reader = api.create();
    if (reader == nullptr) throw const FormatException('无法分配漫画解码器');
    try {
      return using((arena) {
        final tar = const {'gzip', 'bzip2', 'xz'}.contains(format);
        if (!tar && !const {'rar', 'rar5', '7zip'}.contains(format)) {
          throw const FormatException('无法识别漫画归档格式');
        }
        if ((tar &&
                api.unary('archive_read_support_filter_$format')(reader) !=
                    0) ||
            api.unary('archive_read_support_format_${tar ? 'tar' : format}')(
                  reader,
                ) !=
                0) {
          throw const FormatException('当前系统不支持此压缩方式');
        }
        final _Handle fileName = Platform.isWindows
            ? path.toNativeUtf16(allocator: arena).cast()
            : path.toNativeUtf8(allocator: arena).cast();
        if (api.open(reader, fileName, 65536) != 0) {
          throw const FormatException('无法打开归档，请检查文件是否损坏、加密或分卷');
        }
        final slot = arena<_Handle>();
        final entries = <ComicArchiveEntry>[];
        final buffer = arena<Uint8>(65536);
        var total = 0;
        var checkedPage = false;
        for (var ordinal = 0; ; ordinal++) {
          final status = api.next(reader, slot);
          if (status == 1) break; // ARCHIVE_EOF
          if (status != 0 || slot.value == nullptr) {
            throw const FormatException('漫画目录损坏、加密或压缩方式不受支持');
          }
          if (ordinal >= _maxEntries) throw const FormatException('漫画条目过多');
          final item = slot.value;
          if (api.encrypted(item) != 0) {
            throw const FormatException('暂不支持加密的漫画压缩包');
          }
          if ((api.fileType(item) & 0xf000) != 0x8000 ||
              api.hardlink(item) != nullptr) {
            continue;
          }
          final size = api.size(item);
          if (size < 0 ||
              size > 32 * 1024 * 1024 * 1024 - total ||
              api.sparseCount(item) != 0) {
            throw const FormatException('漫画归档过大或含稀疏文件');
          }
          total += size;
          if (target != null && ordinal != target.offset) continue;
          final raw = api.name(item);
          if (raw == nullptr) throw const FormatException('无法识别漫画文件名');
          final name = raw.toDartString();
          if (!_wanted(name)) continue;
          final entry = ComicArchiveEntry(
            name: name,
            size: size,
            offset: ordinal,
            nativeFormat: format,
          );
          if (target != null && (name != target.name || size != target.size)) {
            throw const FormatException('漫画文件已变化，请重新打开');
          }
          if (entry.isPage && (size <= 0 || size > _maxPageBytes)) {
            throw const FormatException('漫画页大小无效或超过限制');
          }
          entries.add(entry);
          if (target == null && (!entry.isPage || (checkedPage && !verify))) {
            continue;
          }
          // Read through EOF to check the decoder's size and checksum status.
          final bytes = target == null ? null : Uint8List(size);
          var offset = 0;
          while (true) {
            final length = api.read(reader, buffer, 65536);
            if (length == 0) break;
            if (length < 0 || length > 65536 || offset + length > size) {
              throw const FormatException('漫画页解压或校验失败');
            }
            bytes?.setRange(
              offset,
              offset + length,
              buffer.asTypedList(length),
            );
            offset += length;
          }
          if (offset != size) throw const FormatException('漫画页数据不完整');
          if (bytes != null) {
            onRead!(bytes);
            break;
          }
          checkedPage = true;
        }
        return entries;
      });
    } finally {
      release(reader);
    }
  } on ArgumentError {
    throw const FormatException('缺少可用的 libarchive，无法读取此漫画格式');
  }
}

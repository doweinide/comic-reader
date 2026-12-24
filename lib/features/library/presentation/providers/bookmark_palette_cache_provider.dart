import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../files/presentation/providers/file_system_providers.dart';
import '../../data/local/bookmark_palette_cache.dart';

final bookmarkPaletteCacheProvider = Provider<BookmarkPaletteCache?>((ref) {
  final base = ref.watch(managedStorageBaseDirProvider);
  return BookmarkPaletteCache(
    File('${base.path}/${BookmarkPaletteCache.fileName}'),
    createParent: false,
  );
});

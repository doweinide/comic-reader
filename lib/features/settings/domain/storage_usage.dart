enum StorageCategory {
  localComics,
  libraryIndex,
  pageColorIndex,
  bookmarks,
  readingData,
  characters,
  backups,
  syncData,
  cache,
  settings,
  other,
}

class StorageUsage {
  StorageUsage({
    required Map<StorageCategory, int> bytesByCategory,
    Set<StorageCategory> incompleteCategories = const {},
    this.databaseBreakdownEstimated = false,
  }) : bytesByCategory = Map.unmodifiable(bytesByCategory),
       incompleteCategories = Set.unmodifiable(incompleteCategories),
       totalBytes = bytesByCategory.values.fold(0, (sum, size) => sum + size);

  final Map<StorageCategory, int> bytesByCategory;
  final Set<StorageCategory> incompleteCategories;
  final bool databaseBreakdownEstimated;
  final int totalBytes;
}

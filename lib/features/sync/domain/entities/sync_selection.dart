/// User-selected synchronization categories. File contents are independent of
/// metadata events, and legacy favorite-page events belong to bookmarks.
class SyncSelection {
  const SyncSelection({
    this.readingProgress = true,
    this.readerSettings = true,
    this.favorites = true,
    this.bookmarks = true,
    this.tags = true,
    this.collections = true,
    this.comicFiles = true,
    this.pageColorIndex = true,
    this.pageOcrIndex = true,
  });

  static const all = SyncSelection();
  static const _originalEntityTypes = <String>{
    'reading_progress',
    'favorite',
    'bookmark',
    'bookmark_entry',
    'favorite_page',
    'tag',
    'comic_tag',
    'collection',
    'collection_comic',
    'privacy_placement',
  };
  static const readerSettingTypes = {'reader_config', 'reader_pairing'};
  static const allEntityTypes = {
    ..._originalEntityTypes,
    ...readerSettingTypes,
  };
  // Negotiated with the content types, but never used as an event identity.
  static const bookmarkRangeCapability = 'bookmark_range';
  static const supportedContent = {...allEntityTypes, bookmarkRangeCapability};

  final bool readingProgress;
  final bool readerSettings;
  final bool favorites;
  final bool bookmarks;
  final bool tags;
  final bool collections;
  final bool comicFiles;
  final bool pageColorIndex;
  final bool pageOcrIndex;

  bool get hasMetadata =>
      readingProgress ||
      readerSettings ||
      favorites ||
      bookmarks ||
      tags ||
      collections ||
      pageColorIndex ||
      pageOcrIndex;
  bool get isEmpty => !hasMetadata && !comicFiles;

  bool allows(String entityType) => switch (entityType) {
    'reading_progress' => readingProgress,
    'reader_config' || 'reader_pairing' => readerSettings,
    'favorite' => favorites,
    'bookmark' || 'bookmark_entry' || 'favorite_page' => bookmarks,
    'tag' || 'comic_tag' => tags,
    'collection' || 'collection_comic' || 'privacy_placement' => collections,
    _ => false,
  };

  Set<String> get entityTypes => Set.unmodifiable(allEntityTypes.where(allows));

  Set<String> get negotiatedEntityTypes => {
    ...entityTypes,
    if (bookmarks) bookmarkRangeCapability,
  };

  /// The original all-content set keeps its cursor namespace with older peers.
  /// Expanded sets get their own scope so earlier settings are not skipped.
  static String? scopeForEntityTypes(Set<String>? entityTypes) {
    if (entityTypes == null ||
        entityTypes.containsAll(_originalEntityTypes) &&
            !entityTypes.any(readerSettingTypes.contains)) {
      return null;
    }
    final supported = entityTypes.intersection(allEntityTypes).toList()..sort();
    return supported.join(',');
  }

  String? get metadataScope => scopeForEntityTypes(entityTypes);

  static String? negotiatedScope(Set<String> types) {
    final scope = scopeForEntityTypes(types);
    if (!types.contains(bookmarkRangeCapability) &&
        (types.contains('bookmark') || types.contains('bookmark_entry'))) {
      return '${scope ?? 'all'}:legacy-bookmark-covers';
    }
    return scope;
  }

  SyncSelection copyWith({
    bool? readingProgress,
    bool? readerSettings,
    bool? favorites,
    bool? bookmarks,
    bool? tags,
    bool? collections,
    bool? comicFiles,
    bool? pageColorIndex,
    bool? pageOcrIndex,
  }) => SyncSelection(
    readingProgress: readingProgress ?? this.readingProgress,
    readerSettings: readerSettings ?? this.readerSettings,
    favorites: favorites ?? this.favorites,
    bookmarks: bookmarks ?? this.bookmarks,
    tags: tags ?? this.tags,
    collections: collections ?? this.collections,
    comicFiles: comicFiles ?? this.comicFiles,
    pageColorIndex: pageColorIndex ?? this.pageColorIndex,
    pageOcrIndex: pageOcrIndex ?? this.pageOcrIndex,
  );

  Map<String, dynamic> toJson() => {
    'readingProgress': readingProgress,
    'readerSettings': readerSettings,
    'favorites': favorites,
    'bookmarks': bookmarks,
    'tags': tags,
    'collections': collections,
    'comicFiles': comicFiles,
    'pageColorIndex': pageColorIndex,
    'pageOcrIndex': pageOcrIndex,
  };

  factory SyncSelection.fromJson(Map<String, dynamic> value) {
    bool enabled(String key) => value[key] is bool ? value[key] as bool : true;
    final legacy = SyncSelection(
      readingProgress: enabled('readingProgress'),
      readerSettings: false,
      favorites: enabled('favorites'),
      bookmarks: enabled('bookmarks'),
      tags: enabled('tags'),
      collections: enabled('collections'),
      comicFiles: enabled('comicFiles'),
      pageColorIndex: false,
      pageOcrIndex: false,
    );
    final colors = value.containsKey('pageColorIndex')
        ? value['pageColorIndex'] == true
        : !legacy.isEmpty;
    // Existing choices that only selected comics retain their metadata opt-out.
    final previouslySelectedMetadata =
        legacy.hasMetadata ||
        value['pageColorIndex'] == true ||
        value['pageOcrIndex'] == true;
    final previous = legacy.copyWith(
      pageColorIndex: colors,
      // Older preferences only had a single page-index choice.
      pageOcrIndex: value.containsKey('pageOcrIndex')
          ? value['pageOcrIndex'] == true
          : colors,
    );
    return previous.copyWith(
      readerSettings: value.containsKey('readerSettings')
          ? value['readerSettings'] == true
          : previouslySelectedMetadata,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SyncSelection &&
      readingProgress == other.readingProgress &&
      readerSettings == other.readerSettings &&
      favorites == other.favorites &&
      bookmarks == other.bookmarks &&
      tags == other.tags &&
      collections == other.collections &&
      comicFiles == other.comicFiles &&
      pageColorIndex == other.pageColorIndex &&
      pageOcrIndex == other.pageOcrIndex;

  @override
  int get hashCode => Object.hash(
    readingProgress,
    readerSettings,
    favorites,
    bookmarks,
    tags,
    collections,
    comicFiles,
    pageColorIndex,
    pageOcrIndex,
  );
}

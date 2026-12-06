import 'package:sqlite3/sqlite3.dart';

import 'fulltext_search_storage.dart';
export 'fulltext_search_storage.dart' show FulltextSortOrder;

/// 全文搜索配置。
class FulltextSearchConfig {
  const FulltextSearchConfig({
    this.defaultPageSize = 20,
    this.maxPageSize = 100,
  });

  final int defaultPageSize;
  final int maxPageSize;
}

/// 全文搜索服务。
///
/// 封装 FulltextSearchStorage，提供索引更新和分页搜索。
class FulltextSearchService {
  FulltextSearchService.authoring({
    required Database db,
    FulltextSearchConfig config = const FulltextSearchConfig(),
  }) : _storage = FulltextSearchStorage.authoring(db: db),
       _config = config;

  final FulltextSearchStorage _storage;
  final FulltextSearchConfig _config;

  /// 搜索结果（带分页）。
  Future<FulltextSearchResultSet> search({
    required String projectId,
    required String query,
    String? characterFilter,
    int? chapterRangeStart,
    int? chapterRangeEnd,
    int page = 0,
    int? pageSize,
    FulltextSortOrder sortOrder = FulltextSortOrder.relevance,
  }) {
    final effectivePageSize = (pageSize ?? _config.defaultPageSize).clamp(
      1,
      _config.maxPageSize,
    );
    final offset = page * effectivePageSize;

    return _storage.search(
      projectId: projectId,
      query: query,
      characterFilter: characterFilter,
      chapterRangeStart: chapterRangeStart,
      chapterRangeEnd: chapterRangeEnd,
      offset: offset,
      limit: effectivePageSize,
      sortOrder: sortOrder,
    );
  }

  /// 获取已索引的章节范围。
  Future<(int, int)?> indexedChapterRange(String projectId) {
    return _storage.indexedChapterRange(projectId);
  }

  /// 获取已索引的角色名列表。
  Future<List<String>> indexedCharacterNames(String projectId) {
    return _storage.indexedCharacterNames(projectId);
  }
}

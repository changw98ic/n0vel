import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import '../../domain/scene_location_parts.dart';
import 'authoring_legacy_migrations.dart' show legacyScopeKey;
import 'sqlite_write_coordinator.dart';
import 'storage_transaction.dart';

enum FulltextSortOrder { relevance, chapterAsc, chapterDesc }

/// 全文搜索结果行。
class FulltextResultRow {
  const FulltextResultRow({
    required this.projectId,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.sceneId,
    required this.sceneTitle,
    required this.characterNames,
    required this.snippet,
    required this.score,
  });

  final String projectId;
  final int chapterIndex;
  final String chapterTitle;
  final String sceneId;
  final String sceneTitle;
  final String characterNames;
  final String snippet;
  final double score;
}

/// 全文搜索分页结果集。
class FulltextSearchResultSet {
  const FulltextSearchResultSet({
    required this.rows,
    required this.totalCount,
    required this.page,
    required this.pageSize,
  });

  final List<FulltextResultRow> rows;
  final int totalCount;
  final int page;
  final int pageSize;

  int get totalPages => pageSize > 0 ? (totalCount / pageSize).ceil() : 0;
  bool get hasNextPage => page < totalPages - 1;
  bool get hasPreviousPage => page > 0;
}

/// 同步创建全文搜索表（供 migration 调用）。
void createFulltextSearchTables(Database db) {
  db.execute('''
    CREATE TABLE IF NOT EXISTS fulltext_chapter_contents (
      id TEXT PRIMARY KEY,
      project_id TEXT NOT NULL,
      chapter_index INTEGER NOT NULL,
      chapter_title TEXT NOT NULL,
      scene_id TEXT NOT NULL,
      scene_title TEXT NOT NULL,
      character_names TEXT NOT NULL DEFAULT '',
      content TEXT NOT NULL
    )
  ''');

  db.execute('''
    CREATE INDEX IF NOT EXISTS idx_ftcontents_project
    ON fulltext_chapter_contents (project_id)
  ''');

  db.execute('''
    CREATE INDEX IF NOT EXISTS idx_ftcontents_chapter
    ON fulltext_chapter_contents (project_id, chapter_index)
  ''');

  db.execute('''
    CREATE VIRTUAL TABLE IF NOT EXISTS fulltext_chapters USING fts5(
      chapter_title, scene_title, character_names, content,
      content='fulltext_chapter_contents',
      content_rowid='rowid'
    )
  ''');

  _ensureFtsTriggersSync(db);
}

/// 同步创建 FTS5 触发器（供 migration 调用）。
void _ensureFtsTriggersSync(Database db) {
  db.execute('''
    CREATE TRIGGER IF NOT EXISTS ftcontents_ai
    AFTER INSERT ON fulltext_chapter_contents BEGIN
      INSERT INTO fulltext_chapters(rowid, chapter_title, scene_title, character_names, content)
      VALUES (new.rowid, new.chapter_title, new.scene_title, new.character_names, new.content);
    END
  ''');
  db.execute('''
    CREATE TRIGGER IF NOT EXISTS ftcontents_ad
    AFTER DELETE ON fulltext_chapter_contents BEGIN
      INSERT INTO fulltext_chapters(fulltext_chapters, rowid, chapter_title, scene_title, character_names, content)
      VALUES('delete', old.rowid, old.chapter_title, old.scene_title, old.character_names, old.content);
    END
  ''');
  db.execute('''
    CREATE TRIGGER IF NOT EXISTS ftcontents_au
    AFTER UPDATE ON fulltext_chapter_contents BEGIN
      INSERT INTO fulltext_chapters(fulltext_chapters, rowid, chapter_title, scene_title, character_names, content)
      VALUES('delete', old.rowid, old.chapter_title, old.scene_title, old.character_names, old.content);
      INSERT INTO fulltext_chapters(rowid, chapter_title, scene_title, character_names, content)
      VALUES (new.rowid, new.chapter_title, new.scene_title, new.character_names, new.content);
    END
  ''');
}

/// SQLite FTS5 全文搜索存储层。
///
/// 管理 `fulltext_chapter_contents` 内容表和 `fulltext_chapters` FTS5 虚拟表。
/// 通过触发器自动同步索引，支持增量更新。
class FulltextSearchStorage {
  FulltextSearchStorage.authoring({required this.db});

  final Database db;
  late final _writeCoordinator = SqliteWriteCoordinator.forDatabase(db);
  bool _migrated = false;

  static const _insertScene = '''
      INSERT INTO fulltext_chapter_contents
        (id, project_id, chapter_index, chapter_title, scene_id, scene_title,
         character_names, content)
  ''';
  static const _updateScene = '''
      ON CONFLICT(id) DO UPDATE SET
        project_id = excluded.project_id, chapter_index = excluded.chapter_index,
        chapter_title = excluded.chapter_title, scene_id = excluded.scene_id,
        scene_title = excluded.scene_title,
        character_names = excluded.character_names, content = excluded.content
      WHERE project_id != excluded.project_id
        OR chapter_index != excluded.chapter_index
        OR chapter_title != excluded.chapter_title
        OR scene_id != excluded.scene_id
        OR scene_title != excluded.scene_title
        OR character_names != excluded.character_names
        OR content != excluded.content
  ''';

  void _ensureTables() {
    if (_migrated) return;

    createFulltextSearchTables(db);
    // 首次创建时重建索引（防漏）
    db.execute(
      "INSERT INTO fulltext_chapters(fulltext_chapters) VALUES('rebuild')",
    );

    _migrated = true;
  }

  static String _sceneIndexId(String projectId, String sceneId) =>
      '${projectId}_scene_$sceneId';

  static String _foreshadowIndexId(String projectId, String foreshadowId) =>
      '${projectId}_foreshadow_$foreshadowId';

  static void syncAuthoringDraftRow(
    Database db,
    String scopedProjectId,
    String textBody,
  ) {
    final separator = scopedProjectId.indexOf('::');
    if (separator <= 0) return;
    final projectId = scopedProjectId.substring(0, separator);
    final sceneId = scopedProjectId.substring(separator + 2);
    if (projectId.isEmpty || sceneId.isEmpty) return;

    final tables = db.select('''
      SELECT name FROM sqlite_master
      WHERE type = 'table' AND name IN (
        'fulltext_chapter_contents',
        'workspace_scenes',
        'workspace_characters'
      )
      ''');
    final tableNames = {for (final row in tables) row['name'] as String};
    if (!tableNames.contains('fulltext_chapter_contents') ||
        !tableNames.contains('workspace_scenes')) {
      return;
    }

    final sceneRows = db.select(
      '''
      SELECT position_no, chapter_label, title
      FROM workspace_scenes
      WHERE scope_key = ? AND project_id = ? AND id = ?
      LIMIT 1
      ''',
      [legacyScopeKey, projectId, sceneId],
    );
    if (sceneRows.isEmpty) return;

    final scene = sceneRows.first;
    final location = SceneLocationParts.fromLabel(
      scene['chapter_label'] as String,
    );
    final chapterIndex =
        location.chapterNumber ?? ((scene['position_no'] as int) + 1);

    final characterNames = <String>[];
    if (tableNames.contains('workspace_characters') &&
        _tableHasColumn(db, 'workspace_characters', 'linked_scene_ids')) {
      final characters = db.select(
        '''
        SELECT name, linked_scene_ids FROM workspace_characters
        WHERE scope_key = ? AND project_id = ?
        ORDER BY position_no
        ''',
        [legacyScopeKey, projectId],
      );
      for (final character in characters) {
        final rawLinks = jsonDecode(character['linked_scene_ids'] as String);
        if (rawLinks is List && rawLinks.contains(sceneId)) {
          characterNames.add(character['name'] as String);
        }
      }
    }

    db.execute('$_insertScene VALUES (?, ?, ?, ?, ?, ?, ?, ?) $_updateScene', [
      _sceneIndexId(projectId, sceneId),
      projectId,
      chapterIndex,
      location.chapterLabel,
      sceneId,
      scene['title'] as String,
      characterNames.join(','),
      textBody,
    ]);
  }

  /// 全文搜索（BM25 排序）。
  ///
  /// [characterFilter] 按角色名过滤（LIKE 匹配）。
  /// [chapterRange] 限定章节范围 [start, end]（闭区间）。
  /// [offset] / [limit] 分页。
  Future<FulltextSearchResultSet> search({
    required String projectId,
    required String query,
    String? characterFilter,
    int? chapterRangeStart,
    int? chapterRangeEnd,
    int offset = 0,
    int limit = 20,
    FulltextSortOrder sortOrder = FulltextSortOrder.relevance,
  }) => _writeCoordinator.synchronized((_) {
    _ensureTables();

    final matchExpr = _buildMatchExpression(query);
    if (matchExpr.isEmpty) {
      return FulltextSearchResultSet(
        rows: const [],
        totalCount: 0,
        page: offset ~/ limit,
        pageSize: limit,
      );
    }

    runInTransaction(db, () => _refreshAuthoringProject(projectId));

    final whereClauses = <String>['project_id = ?'];
    final params = <Object?>[projectId];

    if (characterFilter != null && characterFilter.isNotEmpty) {
      whereClauses.add('character_names LIKE ?');
      params.add('%$characterFilter%');
    }
    if (chapterRangeStart != null) {
      whereClauses.add('chapter_index >= ?');
      params.add(chapterRangeStart);
    }
    if (chapterRangeEnd != null) {
      whereClauses.add('chapter_index <= ?');
      params.add(chapterRangeEnd);
    }

    final whereSql = whereClauses.join(' AND ');
    final needles = _buildCjkNeedles(query);
    const relevance = 'hit.fts_rank IS NULL, hit.fts_rank, hit.cjk_weight DESC';
    final orderBy = switch (sortOrder) {
      FulltextSortOrder.relevance => '$relevance, hit.chapter_index',
      FulltextSortOrder.chapterAsc => 'hit.chapter_index, $relevance',
      FulltextSortOrder.chapterDesc => 'hit.chapter_index DESC, $relevance',
    };
    final rows = db.select(
      '''
      WITH scoped AS (
        SELECT rowid AS document_id, chapter_index
        FROM fulltext_chapter_contents
        WHERE $whereSql
      ),
      fts_hits AS (
        SELECT scoped.document_id, fts.rank AS fts_rank,
               snippet(fulltext_chapters, 3, '<mark>', '</mark>', '...', 32) AS snippet
        FROM fulltext_chapters AS fts
        JOIN scoped ON fts.rowid = scoped.document_id
        WHERE fts.fulltext_chapters MATCH ?
      ),
      cjk_terms AS (
        SELECT value AS term, CASE WHEN length(value) > 1 THEN 2.0 ELSE 0.5 END AS weight
        FROM json_each(?)
      ),
      cjk_hits AS (
        SELECT scoped.document_id, SUM(
          CASE
            WHEN instr(fc.content, cjk_terms.term) > 0
              OR instr(fc.scene_title, cjk_terms.term) > 0
              OR instr(fc.chapter_title, cjk_terms.term) > 0
              OR instr(fc.character_names, cjk_terms.term) > 0
            THEN cjk_terms.weight
            ELSE 0.0
          END
        ) AS cjk_weight
        FROM scoped
        JOIN fulltext_chapter_contents AS fc ON fc.rowid = scoped.document_id
        JOIN cjk_terms ON instr(fc.content, cjk_terms.term) > 0
          OR instr(fc.scene_title, cjk_terms.term) > 0
          OR instr(fc.chapter_title, cjk_terms.term) > 0
          OR instr(fc.character_names, cjk_terms.term) > 0
        GROUP BY scoped.document_id
      ),
      candidates AS (
        SELECT scoped.document_id, scoped.chapter_index,
               fts_hits.fts_rank, fts_hits.snippet, cjk_hits.cjk_weight
        FROM scoped
        LEFT JOIN fts_hits ON fts_hits.document_id = scoped.document_id
        LEFT JOIN cjk_hits ON cjk_hits.document_id = scoped.document_id
        WHERE fts_hits.document_id IS NOT NULL OR cjk_hits.document_id IS NOT NULL
      ),
      page AS (
        SELECT * FROM candidates AS hit
        ORDER BY $orderBy, hit.document_id
        LIMIT ? OFFSET ?
      )
      SELECT
        totals.total_count, hit.document_id, hit.fts_rank, hit.snippet,
        fc.project_id, fc.chapter_index, fc.chapter_title, fc.scene_id,
        fc.scene_title, fc.character_names,
        CASE WHEN hit.fts_rank IS NULL THEN fc.content END AS cjk_content,
        CASE WHEN hit.cjk_weight > 0
             THEN 0.35 + 0.65 * hit.cjk_weight / (SELECT SUM(weight) FROM cjk_terms)
             ELSE 0.0 END AS cjk_score
      FROM (SELECT COUNT(*) AS total_count FROM candidates) AS totals
      LEFT JOIN page AS hit ON TRUE
      LEFT JOIN fulltext_chapter_contents AS fc ON fc.rowid = hit.document_id
      ORDER BY $orderBy, hit.document_id
    ''',
      [...params, matchExpr, jsonEncode(needles), limit, offset],
    );

    final results = <FulltextResultRow>[
      for (final row in rows)
        if (row['document_id'] != null)
          FulltextResultRow(
            projectId: row['project_id'] as String,
            chapterIndex: row['chapter_index'] as int,
            chapterTitle: row['chapter_title'] as String,
            sceneId: row['scene_id'] as String,
            sceneTitle: row['scene_title'] as String,
            characterNames: row['character_names'] as String,
            snippet: row['fts_rank'] == null
                ? _buildCjkSnippet(
                    (row['cjk_content'] as String).isNotEmpty
                        ? row['cjk_content'] as String
                        : row['scene_title'] as String,
                    needles,
                  )
                : row['snippet'] as String,
            score: row['fts_rank'] == null
                ? row['cjk_score'] as double
                : _bm25ToScore(row['fts_rank'] as double),
          ),
    ];

    return FulltextSearchResultSet(
      rows: results,
      totalCount: rows.first['total_count'] as int,
      page: offset ~/ limit,
      pageSize: limit,
    );
  });

  void _refreshAuthoringProject(String projectId) {
    db.execute(
      '''
      DELETE FROM fulltext_chapter_contents
      WHERE project_id = ?
        AND id LIKE ?
        AND NOT EXISTS (
          SELECT 1 FROM workspace_scenes AS s
          WHERE s.scope_key = ? AND s.project_id = fulltext_chapter_contents.project_id
            AND s.id = fulltext_chapter_contents.scene_id
        )
      ''',
      [projectId, '${projectId}_scene_%', legacyScopeKey],
    );

    final sceneCharacterNames = <String, List<String>>{};
    final allCharacterNames = <String>[];
    final hasLinkedScenesColumn = _tableHasColumn(
      db,
      'workspace_characters',
      'linked_scene_ids',
    );
    final characters = db.select(
      hasLinkedScenesColumn
          ? '''
            SELECT name, linked_scene_ids FROM workspace_characters
            WHERE scope_key = ? AND project_id = ?
            ORDER BY position_no
            '''
          : '''
            SELECT name FROM workspace_characters
            WHERE scope_key = ? AND project_id = ?
            ORDER BY position_no
            ''',
      [legacyScopeKey, projectId],
    );
    for (final character in characters) {
      final name = character['name'] as String;
      if (name.isNotEmpty) {
        allCharacterNames.add(name);
      }
      if (!hasLinkedScenesColumn) continue;
      final linkedSceneIds = jsonDecode(
        character['linked_scene_ids'] as String,
      );
      for (final sceneId in (linkedSceneIds as List<Object?>).cast<String>()) {
        (sceneCharacterNames[sceneId] ??= []).add(name);
      }
    }

    final scenes = db.select(
      '''
      SELECT id, position_no, chapter_label, title
      FROM workspace_scenes
      WHERE scope_key = ? AND project_id = ?
      ORDER BY position_no
      ''',
      [legacyScopeKey, projectId],
    );
    final chapterPositions = <String, int>{};
    final sceneMetaById =
        <String, ({int chapterIndex, SceneLocationParts location})>{};
    final statement = db.prepare('''
      $_insertScene
      VALUES (?, ?, ?, ?, ?, ?, ?,
        COALESCE((SELECT text_body FROM draft_documents WHERE project_id = ?), '')
      )
      $_updateScene
    ''');
    try {
      for (final scene in scenes) {
        final sceneId = scene['id'] as String;
        final location = SceneLocationParts.fromLabel(
          scene['chapter_label'] as String,
        );
        final chapterIndex =
            location.chapterNumber ??
            chapterPositions.putIfAbsent(
              location.chapterLabel,
              () => (scene['position_no'] as int) + 1,
            );
        sceneMetaById[sceneId] = (
          chapterIndex: chapterIndex,
          location: location,
        );
        statement.execute([
          _sceneIndexId(projectId, sceneId),
          projectId,
          chapterIndex,
          location.chapterLabel,
          sceneId,
          scene['title'] as String,
          sceneCharacterNames[sceneId]?.join(',') ?? '',
          '$projectId::$sceneId',
        ]);
      }
    } finally {
      statement.dispose();
    }

    _refreshAuthoringForeshadowing(
      projectId: projectId,
      sceneMetaById: sceneMetaById,
      allCharacterNames: allCharacterNames,
    );
  }

  void _refreshAuthoringForeshadowing({
    required String projectId,
    required Map<String, ({int chapterIndex, SceneLocationParts location})>
    sceneMetaById,
    required List<String> allCharacterNames,
  }) {
    final hasArcTable = db.select('''
      SELECT 1 FROM sqlite_master
      WHERE type = 'table' AND name = 'story_arc_states'
      LIMIT 1
      ''');
    if (hasArcTable.isEmpty) {
      db.execute(
        'DELETE FROM fulltext_chapter_contents WHERE project_id = ? AND id LIKE ?',
        [projectId, '${projectId}_foreshadow_%'],
      );
      return;
    }

    final arcRows = db.select(
      'SELECT state_json FROM story_arc_states WHERE project_id = ? LIMIT 1',
      [projectId],
    );
    final activeIds = <String>{};
    if (arcRows.isNotEmpty) {
      final decoded = jsonDecode(arcRows.first['state_json'] as String);
      if (decoded is Map) {
        final arcState = decoded['narrativeArcState'];
        final rawList = arcState is Map
            ? arcState['pendingForeshadowing']
            : null;
        if (rawList is List) {
          final statement = db.prepare(
            '$_insertScene VALUES (?, ?, ?, ?, ?, ?, ?, ?) $_updateScene',
          );
          try {
            for (final rawItem in rawList) {
              if (rawItem is! Map) continue;
              final itemId = rawItem['id']?.toString().trim() ?? '';
              final hint = rawItem['hint']?.toString().trim() ?? '';
              if (itemId.isEmpty || hint.isEmpty) continue;
              final plannedPayoff =
                  rawItem['plannedPayoff']?.toString().trim() ?? '';
              final plantedInScene =
                  rawItem['plantedInScene']?.toString().trim() ?? '';
              final resolvedInScene =
                  rawItem['resolvedInScene']?.toString().trim() ?? '';

              final matchedSceneId = _matchSceneId(
                plantedInScene,
                sceneMetaById,
              );
              final sceneMeta = matchedSceneId == null
                  ? null
                  : sceneMetaById[matchedSceneId];
              final payoffSceneId = _matchSceneId(plannedPayoff, sceneMetaById);
              final payoffLabel =
                  sceneMetaById[payoffSceneId]?.location.fullLabel ??
                  plannedPayoff;
              final statusText = resolvedInScene.isNotEmpty
                  ? '状态：已回收'
                  : '状态：未回收';
              final contentParts = <String>[
                hint,
                if (payoffLabel.isNotEmpty) '回收计划：$payoffLabel',
                statusText,
              ];
              final mentionedCharacters = <String>[
                for (final name in allCharacterNames)
                  if (hint.contains(name) || plannedPayoff.contains(name)) name,
              ];
              final rowId = _foreshadowIndexId(projectId, itemId);
              activeIds.add(rowId);
              statement.execute([
                rowId,
                projectId,
                sceneMeta?.chapterIndex ?? 0,
                sceneMeta?.location.chapterLabel ?? '伏笔追踪',
                matchedSceneId ?? '',
                '伏笔：$hint',
                mentionedCharacters.join(','),
                contentParts.join(' '),
              ]);
            }
          } finally {
            statement.dispose();
          }
        }
      }
    }

    if (activeIds.isEmpty) {
      db.execute(
        'DELETE FROM fulltext_chapter_contents WHERE project_id = ? AND id LIKE ?',
        [projectId, '${projectId}_foreshadow_%'],
      );
      return;
    }

    final existingRows = db.select(
      'SELECT id FROM fulltext_chapter_contents WHERE project_id = ? AND id LIKE ?',
      [projectId, '${projectId}_foreshadow_%'],
    );
    for (final row in existingRows) {
      final id = row['id'] as String;
      if (!activeIds.contains(id)) {
        db.execute('DELETE FROM fulltext_chapter_contents WHERE id = ?', [id]);
      }
    }
  }

  static bool _tableHasColumn(
    Database db,
    String tableName,
    String columnName,
  ) {
    final columns = db.select('PRAGMA table_info($tableName)');
    return columns.any((col) => col['name'] == columnName);
  }

  String? _matchSceneId(
    String rawSceneRef,
    Map<String, ({int chapterIndex, SceneLocationParts location})>
    sceneMetaById,
  ) {
    if (rawSceneRef.isEmpty) return null;
    if (sceneMetaById.containsKey(rawSceneRef)) return rawSceneRef;
    final slash = rawSceneRef.lastIndexOf('/');
    if (slash >= 0 && slash + 1 < rawSceneRef.length) {
      final tail = rawSceneRef.substring(slash + 1);
      if (sceneMetaById.containsKey(tail)) return tail;
    }
    return null;
  }

  /// 返回项目中已索引的章节范围 [min, max]，若无数据返回 null。
  Future<(int, int)?> indexedChapterRange(String projectId) =>
      _writeCoordinator.synchronized((_) {
        _ensureTables();
        runInTransaction(db, () => _refreshAuthoringProject(projectId));
        final rows = db.select(
          '''
          SELECT MIN(chapter_index) AS min_ch, MAX(chapter_index) AS max_ch
          FROM fulltext_chapter_contents
          WHERE project_id = ? AND id LIKE ?
        ''',
          [projectId, '${projectId}_scene_%'],
        );
        if (rows.isEmpty) return null;
        final minCh = rows.first['min_ch'] as int?;
        final maxCh = rows.first['max_ch'] as int?;
        if (minCh == null || maxCh == null) return null;
        return (minCh, maxCh);
      });

  /// 返回项目中已索引的不同角色名列表。
  Future<List<String>> indexedCharacterNames(String projectId) =>
      _writeCoordinator.synchronized((_) {
        _ensureTables();
        runInTransaction(db, () => _refreshAuthoringProject(projectId));
        final rows = db.select(
          '''
          SELECT DISTINCT character_names
          FROM fulltext_chapter_contents
          WHERE project_id = ? AND character_names != ''
        ''',
          [projectId],
        );

        final names = <String>{};
        for (final row in rows) {
          for (final name in (row['character_names'] as String).split(',')) {
            final trimmed = name.trim();
            if (trimmed.isNotEmpty) names.add(trimmed);
          }
        }
        return names.toList()..sort();
      });

  // ── 内部方法 ──────────────────────────────────────────────────────────────

  /// BM25 rank（负值）转 0-1 分数。
  double _bm25ToScore(double rank) {
    if (rank >= 0) return 0.0;
    return (1.0 / (1.0 - rank)).clamp(0.0, 1.0);
  }

  /// 构建 FTS5 MATCH 表达式。CJK 字符逐字拆分 + AND 连接。
  String _buildMatchExpression(String query) {
    final terms = RegExp(r'[\p{L}\p{N}_-]+', unicode: true)
        .allMatches(query)
        .map((m) => m.group(0)!.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (terms.isEmpty) return '';
    return terms.map(_expandTermForFts).join(' OR ');
  }

  /// 将单个 term 展开为 FTS5 表达式。CJK 字符拆为逐字 AND。
  String _expandTermForFts(String term) {
    final cjkChars = <String>[];
    final nonCjk = StringBuffer();
    for (final rune in term.runes) {
      if (_isCjk(rune)) {
        cjkChars.add(String.fromCharCode(rune));
      } else {
        nonCjk.writeCharCode(rune);
      }
    }

    final parts = <String>[];
    if (nonCjk.isNotEmpty) {
      parts.add('"${nonCjk.toString().replaceAll('"', '""')}"');
    }
    for (final ch in cjkChars) {
      parts.add('"$ch"');
    }

    if (parts.length == 1) return parts.first;
    return '(${parts.join(' AND ')})';
  }

  /// 构建 CJK 搜索用的 needle 列表（bigram 拆分）。
  List<String> _buildCjkNeedles(String query) {
    final needles = <String>{};
    final runes = query.runes.toList();
    for (var i = 0; i < runes.length; i++) {
      if (!_isCjk(runes[i])) continue;
      final start = i;
      while (i + 1 < runes.length && _isCjk(runes[i + 1])) {
        i++;
      }
      final cjkRun = String.fromCharCodes(runes.sublist(start, i + 1));
      if (cjkRun.runes.length <= 2) {
        needles.add(cjkRun);
      } else {
        final cjkRunes = cjkRun.runes.toList();
        for (var j = 0; j < cjkRunes.length - 1; j++) {
          needles.add(String.fromCharCodes(cjkRunes.sublist(j, j + 2)));
        }
      }
    }
    return needles.toList();
  }

  /// 为 CJK 回退结果生成带高标的摘要。
  String _buildCjkSnippet(String content, List<String> needles) {
    if (needles.isEmpty || content.isEmpty) return content;
    // 找到第一个 needle 出现的位置，截取周围文本
    for (final needle in needles) {
      final idx = content.indexOf(needle);
      if (idx >= 0) {
        final start = (idx - 40).clamp(0, content.length);
        final end = (idx + needle.length + 80).clamp(0, content.length);
        var snippet = content.substring(start, end);
        // 高亮所有 needle
        for (final n in needles) {
          snippet = snippet.replaceAll(n, '<mark>$n</mark>');
        }
        final prefix = start > 0 ? '...' : '';
        final suffix = end < content.length ? '...' : '';
        return '$prefix$snippet$suffix';
      }
    }
    // 没找到位置，返回前 120 字符
    final truncated = content.length > 120
        ? '${content.substring(0, 117)}...'
        : content;
    return truncated;
  }

  static bool _isCjk(int codeUnit) {
    return (codeUnit >= 0x4E00 && codeUnit <= 0x9FFF) ||
        (codeUnit >= 0x3400 && codeUnit <= 0x4DBF) ||
        (codeUnit >= 0x3040 && codeUnit <= 0x309F) ||
        (codeUnit >= 0x30A0 && codeUnit <= 0x30FF) ||
        (codeUnit >= 0xAC00 && codeUnit <= 0xD7AF);
  }
}

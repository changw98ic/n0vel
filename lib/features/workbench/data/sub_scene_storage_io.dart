import 'dart:convert';

import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:sqlite3/sqlite3.dart';

import '../domain/chapter_sub_scene_models.dart';
import '../domain/review_anchor.dart';
import 'sub_scene_storage.dart';

class SqliteSubSceneStorage implements SubSceneStorage {
  SqliteSubSceneStorage({String? dbPath})
    : _dbPath = dbPath ?? resolveAuthoringDbPath();

  final String _dbPath;

  static const _subScenesTable = 'workbench_sub_scenes';
  static const _reviewsTable = 'workbench_sub_scene_reviews';

  void _ensureTables(Database db) {
    db.execute('''
      CREATE TABLE IF NOT EXISTS $_subScenesTable (
        id TEXT PRIMARY KEY,
        scene_scope_id TEXT NOT NULL,
        title TEXT NOT NULL,
        anchor_json TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    ''');
    db.execute('''
      CREATE INDEX IF NOT EXISTS idx_${_subScenesTable}_scope
      ON $_subScenesTable(scene_scope_id)
    ''');
    db.execute('''
      CREATE TABLE IF NOT EXISTS $_reviewsTable (
        id TEXT PRIMARY KEY,
        sub_scene_id TEXT NOT NULL,
        scene_scope_id TEXT NOT NULL,
        category TEXT NOT NULL,
        reviewer TEXT NOT NULL,
        content TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    ''');
    db.execute('''
      CREATE INDEX IF NOT EXISTS idx_${_reviewsTable}_scope
      ON $_reviewsTable(scene_scope_id)
    ''');
    db.execute('''
      CREATE INDEX IF NOT EXISTS idx_${_reviewsTable}_sub_scene
      ON $_reviewsTable(sub_scene_id)
    ''');
  }

  @override
  List<ChapterSubScene> loadSubScenes(String sceneScopeId) =>
      withAuthoringDb(_dbPath, (db) {
        _ensureTables(db);
        final rows = db.select(
          '''
          SELECT id, scene_scope_id, title, anchor_json, created_at_ms, updated_at_ms
          FROM $_subScenesTable
          WHERE scene_scope_id = ?
          ORDER BY created_at_ms ASC, id ASC
          ''',
          [sceneScopeId],
        );
        return [
          for (final row in rows)
            ChapterSubScene(
              id: row['id'] as String,
              sceneScopeId: row['scene_scope_id'] as String,
              title: row['title'] as String,
              anchor: _decodeAnchor(row['anchor_json'] as String),
              createdAtMs: row['created_at_ms'] as int,
              updatedAtMs: row['updated_at_ms'] as int,
            ),
        ];
      });

  @override
  List<SubSceneReviewEntry> loadReviews(String sceneScopeId) =>
      withAuthoringDb(_dbPath, (db) {
        _ensureTables(db);
        final rows = db.select(
          '''
          SELECT id, sub_scene_id, scene_scope_id, category, reviewer,
                 content, created_at_ms, updated_at_ms
          FROM $_reviewsTable
          WHERE scene_scope_id = ?
          ORDER BY created_at_ms ASC, id ASC
          ''',
          [sceneScopeId],
        );
        return [
          for (final row in rows)
            SubSceneReviewEntry.fromJson({
              'id': row['id'],
              'subSceneId': row['sub_scene_id'],
              'sceneScopeId': row['scene_scope_id'],
              'category': row['category'],
              'reviewer': row['reviewer'],
              'content': row['content'],
              'createdAtMs': row['created_at_ms'],
              'updatedAtMs': row['updated_at_ms'],
            }),
        ];
      });

  @override
  void upsertSubScene(ChapterSubScene subScene) =>
      withAuthoringDb(_dbPath, (db) {
        _ensureTables(db);
        final payload = jsonEncode(subScene.anchor.toJson());
        db.execute(
          '''
        INSERT INTO $_subScenesTable (
          id, scene_scope_id, title, anchor_json, created_at_ms, updated_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          title = excluded.title,
          anchor_json = excluded.anchor_json,
          updated_at_ms = excluded.updated_at_ms
        WHERE $_subScenesTable.scene_scope_id = excluded.scene_scope_id
        ''',
          [
            subScene.id,
            subScene.sceneScopeId,
            subScene.title,
            payload,
            subScene.createdAtMs,
            subScene.updatedAtMs,
          ],
        );
        if (db.updatedRows == 0) {
          throw StateError('Sub-scene not found in scene: ${subScene.id}');
        }
      });

  @override
  void removeSubScene(
    String sceneScopeId,
    String id,
  ) => withAuthoringDb(_dbPath, (db) {
    _ensureTables(db);
    runInTransaction(db, () {
      db.execute(
        'DELETE FROM $_reviewsTable WHERE scene_scope_id = ? AND sub_scene_id = ?',
        [sceneScopeId, id],
      );
      db.execute(
        'DELETE FROM $_subScenesTable WHERE scene_scope_id = ? AND id = ?',
        [sceneScopeId, id],
      );
    });
  });

  @override
  void upsertReview(SubSceneReviewEntry entry) =>
      withAuthoringDb(_dbPath, (db) {
        _ensureTables(db);
        db.execute(
          '''
        INSERT INTO $_reviewsTable (
          id, sub_scene_id, scene_scope_id, category, reviewer, content,
          created_at_ms, updated_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          category = excluded.category,
          reviewer = excluded.reviewer,
          content = excluded.content,
          updated_at_ms = excluded.updated_at_ms
        WHERE $_reviewsTable.scene_scope_id = excluded.scene_scope_id
        ''',
          [
            entry.id,
            entry.subSceneId,
            entry.sceneScopeId,
            entry.category.name,
            entry.reviewer,
            entry.content,
            entry.createdAtMs,
            entry.updatedAtMs,
          ],
        );
        if (db.updatedRows == 0) {
          throw StateError('Review entry not found in scene: ${entry.id}');
        }
      });

  @override
  void removeReview(String sceneScopeId, String id) =>
      withAuthoringDb(_dbPath, (db) {
        _ensureTables(db);
        db.execute(
          'DELETE FROM $_reviewsTable WHERE scene_scope_id = ? AND id = ?',
          [sceneScopeId, id],
        );
      });

  @override
  void clearProject(String projectId) => withAuthoringDb(_dbPath, (db) {
    _ensureTables(db);
    runInTransaction(db, () {
      db.execute(
        'DELETE FROM $_reviewsTable WHERE scene_scope_id >= ? AND scene_scope_id < ?',
        ['$projectId::', '$projectId:;'],
      );
      db.execute(
        'DELETE FROM $_subScenesTable WHERE scene_scope_id >= ? AND scene_scope_id < ?',
        ['$projectId::', '$projectId:;'],
      );
    });
  });

  static ReviewAnchor _decodeAnchor(String raw) =>
      ReviewAnchor.fromJson(jsonDecode(raw) as Map<String, Object?>);
}

SubSceneStorage createSubSceneStorage() => SqliteSubSceneStorage();

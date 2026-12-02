import 'dart:convert';

import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';

import '../domain/quick_mark_models.dart';
import 'quick_mark_storage.dart';

class SqliteQuickMarkStorage implements QuickMarkStorage {
  SqliteQuickMarkStorage({String? dbPath})
    : _dbPath = dbPath ?? resolveAuthoringDbPath();

  final String _dbPath;

  @override
  List<QuickMarkAnnotation> load(String sceneScopeId) =>
      withAuthoringDb(_dbPath, (db) {
        final rows = db.select(
          '''
          SELECT * FROM workbench_annotations WHERE scene_scope_id = ?
          ORDER BY created_at_ms ASC, id ASC
          ''',
          [sceneScopeId],
        );
        return [
          for (final row in rows)
            QuickMarkAnnotation.fromJson({
              'id': row['id'],
              'sceneScopeId': row['scene_scope_id'],
              'category': row['category'],
              'note': row['note'],
              'status': row['status'],
              'anchor': jsonDecode(row['anchor_json'] as String),
              'createdAtMs': row['created_at_ms'],
              'updatedAtMs': row['updated_at_ms'],
            }),
        ];
      });

  @override
  void insert(QuickMarkAnnotation annotation) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      '''
      INSERT INTO workbench_annotations (
        id, scene_scope_id, category, note, status, anchor_json,
        created_at_ms, updated_at_ms
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        annotation.id,
        annotation.sceneScopeId,
        annotation.category.name,
        annotation.note,
        annotation.status.name,
        jsonEncode(annotation.anchor.toJson()),
        annotation.createdAtMs,
        annotation.updatedAtMs,
      ],
    ),
  );

  @override
  void update(QuickMarkAnnotation annotation) => withAuthoringDb(_dbPath, (db) {
    db.execute(
      '''
      UPDATE workbench_annotations
      SET category = ?, note = ?, status = ?, anchor_json = ?, updated_at_ms = ?
      WHERE scene_scope_id = ? AND id = ?
      ''',
      [
        annotation.category.name,
        annotation.note,
        annotation.status.name,
        jsonEncode(annotation.anchor.toJson()),
        annotation.updatedAtMs,
        annotation.sceneScopeId,
        annotation.id,
      ],
    );
    if (db.updatedRows == 0) {
      throw StateError('Annotation not found in scene: ${annotation.id}');
    }
  });

  @override
  void remove(String sceneScopeId, String id) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      'DELETE FROM workbench_annotations WHERE scene_scope_id = ? AND id = ?',
      [sceneScopeId, id],
    ),
  );

  @override
  void clearProject(String projectId) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      'DELETE FROM workbench_annotations WHERE scene_scope_id >= ? AND scene_scope_id < ?',
      ['$projectId::', '$projectId:;'],
    ),
  );
}

QuickMarkStorage createQuickMarkStorage() => SqliteQuickMarkStorage();

import 'dart:convert';

import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/authoring_legacy_migrations.dart';
import 'package:novel_writer/app/state/workspace_storage_schema.dart';
import 'package:sqlite3/sqlite3.dart';

Database openSearchFixtureDatabase() {
  final db = openAuthoringDatabase(':memory:');
  WorkspaceSchema.ensureSchema(db);
  return db;
}

void seedSearchScene(
  Database db,
  String projectId,
  int chapterIndex,
  String content, {
  String? sceneId,
  String? sceneTitle,
  String? chapterLabel,
  List<String> characterNames = const [],
}) {
  final id = sceneId ?? 'scene-$chapterIndex';
  db.execute(
    '''
    INSERT INTO workspace_scenes
      (scope_key, project_id, position_no, id, chapter_label, title, summary)
    SELECT ?, ?, COALESCE(MAX(position_no) + 1, 0), ?, ?, ?, ''
    FROM workspace_scenes WHERE scope_key = ? AND project_id = ?
    ''',
    [
      legacyScopeKey,
      projectId,
      id,
      chapterLabel ?? '第$chapterIndex章',
      sceneTitle ?? '场景$chapterIndex',
      legacyScopeKey,
      projectId,
    ],
  );
  db.execute(
    'INSERT INTO draft_documents (project_id, text_body, updated_at_ms) VALUES (?, ?, 1)',
    ['$projectId::$id', content],
  );

  for (final name in characterNames) {
    db.execute(
      '''
      INSERT INTO workspace_characters
        (scope_key, project_id, position_no, name, role, note, need_text,
         summary, linked_scene_ids)
      SELECT ?, ?, COALESCE(MAX(position_no) + 1, 0), ?, '', '', '', '', ?
      FROM workspace_characters WHERE scope_key = ? AND project_id = ?
      ''',
      [
        legacyScopeKey,
        projectId,
        name,
        jsonEncode([id]),
        legacyScopeKey,
        projectId,
      ],
    );
  }
}

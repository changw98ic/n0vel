import 'package:sqlite3/sqlite3.dart' as sqlite3;

class WorkspaceSchema {
  static void ensureSchema(sqlite3.Database database) {
    _ensureColumn(
      database,
      tableName: 'workspace_scenes',
      columnName: 'volume_title',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_characters',
      columnName: 'linked_scene_ids',
      definition: "TEXT NOT NULL DEFAULT '[]'",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_characters',
      columnName: 'id',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_characters',
      columnName: 'reference_summary',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_world_nodes',
      columnName: 'linked_scene_ids',
      definition: "TEXT NOT NULL DEFAULT '[]'",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_world_nodes',
      columnName: 'id',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_world_nodes',
      columnName: 'rule_summary',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_world_nodes',
      columnName: 'reference_summary',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_audit_issues',
      columnName: 'id',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_audit_issues',
      columnName: 'status',
      definition: "TEXT NOT NULL DEFAULT 'open'",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_audit_issues',
      columnName: 'ignore_reason',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureColumn(
      database,
      tableName: 'workspace_audit_issues',
      columnName: 'last_action',
      definition: "TEXT NOT NULL DEFAULT ''",
    );
    _ensureIndexes(database);
  }

  static void _ensureColumn(
    sqlite3.Database database, {
    required String tableName,
    required String columnName,
    required String definition,
  }) {
    final columns = database.select('PRAGMA table_info($tableName)');
    final columnNames = columns.map((row) => row['name'] as String).toSet();
    if (columnNames.contains(columnName)) {
      return;
    }
    database.execute(
      'ALTER TABLE $tableName ADD COLUMN $columnName $definition',
    );
  }

  static void _ensureIndexes(sqlite3.Database database) {
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_workspace_characters_scope_project '
      'ON workspace_characters (scope_key, project_id)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_workspace_scenes_scope_project '
      'ON workspace_scenes (scope_key, project_id)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_workspace_world_nodes_scope_project '
      'ON workspace_world_nodes (scope_key, project_id)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_workspace_audit_issues_scope_project '
      'ON workspace_audit_issues (scope_key, project_id)',
    );
    database.execute(
      'CREATE INDEX IF NOT EXISTS idx_workspace_project_preferences_scope_project '
      'ON workspace_project_preferences (scope_key, project_id)',
    );
  }
}

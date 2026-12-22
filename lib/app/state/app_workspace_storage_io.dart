import 'dart:convert';

import 'package:sqlite3/sqlite3.dart' as sqlite3;

import '../../domain/workspace_models.dart';
import '../../features/story_generation/data/generation_material_manifest_repository.dart';
import '../logging/app_log.dart';
import '../rag/vector_store_schema.dart';

import 'app_authoring_storage_io_support.dart';
import 'app_workspace_storage.dart';
import 'storage_lock.dart';
import 'workspace_storage_io_helpers.dart';
import 'workspace_storage_schema.dart';

List<String> _decodeLinkedSceneIds(String? raw) {
  if (raw == null || raw.trim().isEmpty) {
    return const <String>[];
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const <String>[];
  }
  if (decoded is! List) {
    return const <String>[];
  }
  return [
    for (final value in decoded)
      if (value != null && value.toString().trim().isNotEmpty) value.toString(),
  ];
}

String _encodeLinkedSceneIds(Object? raw) {
  if (raw is Iterable) {
    return jsonEncode([
      for (final value in raw)
        if (value != null && value.toString().trim().isNotEmpty)
          value.toString(),
    ]);
  }
  if (raw is String && raw.trim().isNotEmpty) {
    return jsonEncode([raw]);
  }
  return '[]';
}

class SqliteAppWorkspaceStorage implements AppWorkspaceStorage {
  SqliteAppWorkspaceStorage({String? dbPath})
    : _dbPath = dbPath ?? resolveAuthoringDbPath();

  final String _dbPath;
  String? _lastPersistedFingerprint;

  @override
  Future<Map<String, Object?>?> load() =>
      StorageLock().synchronized(_dbPath, _loadLocked);

  Future<Map<String, Object?>?> _loadLocked() async {
    final database = _openDatabase();
    try {
      final projects = database.select(
        '''
        SELECT id, scene_id, title, genre, summary, recent_location, last_opened_at_ms
        FROM workspace_projects
        WHERE scope_key = ?
        ORDER BY position_no ASC
        ''',
        [_scopeKey],
      );
      final characters = database.select(
        '''
        SELECT project_id, id, name, role, note, need_text, summary, reference_summary, linked_scene_ids
        FROM workspace_characters
        WHERE scope_key = ?
        ORDER BY project_id ASC, position_no ASC
        ''',
        [_scopeKey],
      );
      final worldNodes = database.select(
        '''
        SELECT project_id, id, title, location, type, detail, summary, rule_summary, reference_summary, linked_scene_ids
        FROM workspace_world_nodes
        WHERE scope_key = ?
        ORDER BY project_id ASC, position_no ASC
        ''',
        [_scopeKey],
      );
      final auditIssues = database.select(
        '''
        SELECT project_id, id, title, evidence, target, status, ignore_reason, last_action
        FROM workspace_audit_issues
        WHERE scope_key = ?
        ORDER BY project_id ASC, position_no ASC
        ''',
        [_scopeKey],
      );
      final scenes = database.select(
        '''
        SELECT project_id, position_no, id, chapter_label, title, summary,
          writing_status, volume_title
        FROM workspace_scenes
        WHERE scope_key = ?
        ORDER BY project_id ASC, position_no ASC
        ''',
        [_scopeKey],
      );
      final preferences = database.select(
        '''
        SELECT preference_key, preference_value
        FROM workspace_preferences
        WHERE scope_key = ?
        ''',
        [_scopeKey],
      );
      final projectPreferences = database.select(
        '''
        SELECT project_id, preference_key, preference_value
        FROM workspace_project_preferences
        WHERE scope_key = ?
        ORDER BY project_id ASC
        ''',
        [_scopeKey],
      );

      if (projects.isEmpty &&
          characters.isEmpty &&
          scenes.isEmpty &&
          worldNodes.isEmpty &&
          auditIssues.isEmpty &&
          preferences.isEmpty &&
          projectPreferences.isEmpty) {
        _lastPersistedFingerprint = null;
        return null;
      }

      final preferenceMap = <String, String>{
        for (final row in preferences)
          row['preference_key'] as String: row['preference_value'] as String,
      };
      Object? deletionTombstones;
      final rawTombstones = preferenceMap['project_deletion_tombstones'];
      if (rawTombstones != null && rawTombstones.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawTombstones);
          if (decoded is Map) {
            deletionTombstones = decoded.map(
              (key, value) => MapEntry(key.toString(), value),
            );
          }
        } on FormatException {
          // A malformed optional journal must not hide the workspace itself.
        }
      }

      final projectWorkbenchUi = _decodeProjectWorkbenchUi(projectPreferences);
      final result = <String, Object?>{
        'projects': [
          for (final row in projects)
            {
              'id': row['id'] as String,
              'sceneId': row['scene_id'] as String,
              'title': row['title'] as String,
              'genre': row['genre'] as String,
              'summary': row['summary'] as String,
              'recentLocation': row['recent_location'] as String,
              'lastOpenedAtMs': row['last_opened_at_ms'] as int,
            },
        ],
        'charactersByProject': WorkspaceStorageHelpers.groupRowsByProject(
          rows: characters,
          rowMapper: (row) => {
            'id': row['id'] as String,
            'name': row['name'] as String,
            'role': row['role'] as String,
            'note': row['note'] as String,
            'need': row['need_text'] as String,
            'summary': row['summary'] as String,
            'referenceSummary': row['reference_summary'] as String,
            'linkedSceneIds': _decodeLinkedSceneIds(
              row['linked_scene_ids'] as String?,
            ),
          },
        ),
        'scenesByProject': WorkspaceStorageHelpers.groupRowsByProject(
          rows: scenes,
          rowMapper: (row) {
            final volumeTitle = row['volume_title'] as String;
            return {
              'id': row['id'] as String,
              'chapterLabel': row['chapter_label'] as String,
              'title': row['title'] as String,
              'summary': row['summary'] as String,
              'writingStatus': row['writing_status'] as String,
              if (volumeTitle.isNotEmpty) 'volumeTitle': volumeTitle,
            };
          },
        ),
        'worldNodesByProject': WorkspaceStorageHelpers.groupRowsByProject(
          rows: worldNodes,
          rowMapper: (row) => {
            'id': row['id'] as String,
            'title': row['title'] as String,
            'location': row['location'] as String,
            'type': row['type'] as String,
            'detail': row['detail'] as String,
            'summary': row['summary'] as String,
            'ruleSummary': row['rule_summary'] as String,
            'referenceSummary': row['reference_summary'] as String,
            'linkedSceneIds': _decodeLinkedSceneIds(
              row['linked_scene_ids'] as String?,
            ),
          },
        ),
        'auditIssuesByProject': WorkspaceStorageHelpers.groupRowsByProject(
          rows: auditIssues,
          rowMapper: (row) => {
            'id': row['id'] as String,
            'title': row['title'] as String,
            'evidence': row['evidence'] as String,
            'target': row['target'] as String,
            'status': row['status'] as String,
            'ignoreReason': row['ignore_reason'] as String,
            'lastAction': row['last_action'] as String,
          },
        ),
        'projectStyles': WorkspaceStorageHelpers.groupProjectPreferences(
          rows: projectPreferences,
          keys: const {
            'style_input_mode',
            'style_intensity',
            'style_binding_feedback',
          },
          rename: const {
            'style_input_mode': 'styleInputMode',
            'style_intensity': 'styleIntensity',
            'style_binding_feedback': 'styleBindingFeedback',
          },
        ),
        'projectAuditStates': WorkspaceStorageHelpers.groupProjectPreferences(
          rows: projectPreferences,
          keys: const {'selected_audit_issue_index', 'audit_action_feedback'},
          rename: const {
            'selected_audit_issue_index': 'selectedAuditIssueIndex',
            'audit_action_feedback': 'auditActionFeedback',
          },
        ),
        if (projectWorkbenchUi.isNotEmpty)
          'projectWorkbenchUi': projectWorkbenchUi,
        'projectDeletionTombstones': deletionTombstones ?? const {},
        'projectTransferState': preferenceMap['project_transfer_state'],
        'currentProjectId': preferenceMap['current_project_id'],
      };
      _lastPersistedFingerprint = _fingerprint(result);
      return result;
    } finally {
      database.dispose();
    }
  }

  @override
  Future<void> save(Map<String, Object?> data) =>
      StorageLock().synchronized(_dbPath, () => _writeToDatabase(data));

  @override
  Future<void> deleteProject(
    String projectId,
    Map<String, Object?> workspace,
  ) => StorageLock().synchronized(
    _dbPath,
    () => _writeToDatabase(workspace, deletedProjectId: projectId),
  );

  Future<void> _writeToDatabase(
    Map<String, Object?> data, {
    String? deletedProjectId,
  }) async {
    final fingerprint = _fingerprint(data);
    if (deletedProjectId == null && _lastPersistedFingerprint == fingerprint) {
      return;
    }
    final database = _openDatabase();
    try {
      final projects = (data['projects'] as List<Object?>?) ?? const [];
      final charactersByProject =
          (data['charactersByProject'] as Map<Object?, Object?>?) ?? const {};
      final worldNodesByProject =
          (data['worldNodesByProject'] as Map<Object?, Object?>?) ?? const {};
      final scenesByProject =
          (data['scenesByProject'] as Map<Object?, Object?>?) ?? const {};
      final auditIssuesByProject =
          (data['auditIssuesByProject'] as Map<Object?, Object?>?) ?? const {};
      final projectStyles =
          (data['projectStyles'] as Map<Object?, Object?>?) ?? const {};
      final projectAuditStates =
          (data['projectAuditStates'] as Map<Object?, Object?>?) ?? const {};
      final projectWorkbenchUi =
          (data['projectWorkbenchUi'] as Map<Object?, Object?>?) ?? const {};
      final preferences = <String, String>{
        'project_transfer_state':
            data['projectTransferState']?.toString() ?? '',
        'current_project_id': data['currentProjectId']?.toString() ?? '',
        'project_deletion_tombstones': jsonEncode(
          data['projectDeletionTombstones'] ?? const {},
        ),
      };

      runInTransaction(database, () {
        if (deletedProjectId != null) {
          _deleteProjectArtifacts(database, deletedProjectId);
        }
        database.execute('DELETE FROM workspace_projects WHERE scope_key = ?', [
          _scopeKey,
        ]);
        database.execute(
          'DELETE FROM workspace_characters WHERE scope_key = ?',
          [_scopeKey],
        );
        database.execute(
          'DELETE FROM workspace_world_nodes WHERE scope_key = ?',
          [_scopeKey],
        );
        database.execute('DELETE FROM workspace_scenes WHERE scope_key = ?', [
          _scopeKey,
        ]);
        database.execute(
          'DELETE FROM workspace_audit_issues WHERE scope_key = ?',
          [_scopeKey],
        );
        database.execute(
          'DELETE FROM workspace_preferences WHERE scope_key = ?',
          [_scopeKey],
        );
        database.execute(
          'DELETE FROM workspace_project_preferences WHERE scope_key = ?',
          [_scopeKey],
        );

        WorkspaceStorageHelpers.insertProjectRows(
          database,
          _scopeKey,
          projects,
        );
        WorkspaceStorageHelpers.insertProjectScopedRows(
          database: database,
          scopeKey: _scopeKey,
          tableName: 'workspace_characters',
          rowsByProject: charactersByProject,
          columnNames: const [
            'id',
            'name',
            'role',
            'note',
            'need_text',
            'summary',
            'reference_summary',
            'linked_scene_ids',
          ],
          valuesBuilder: (row) => [
            row['id']?.toString() ?? '',
            row['name']?.toString() ?? '',
            row['role']?.toString() ?? '',
            row['note']?.toString() ?? '',
            row['need']?.toString() ?? '',
            row['summary']?.toString() ?? '',
            row['referenceSummary']?.toString() ?? '',
            _encodeLinkedSceneIds(row['linkedSceneIds']),
          ],
        );
        WorkspaceStorageHelpers.insertProjectScopedRows(
          database: database,
          scopeKey: _scopeKey,
          tableName: 'workspace_scenes',
          rowsByProject: scenesByProject,
          columnNames: const [
            'id',
            'chapter_label',
            'title',
            'summary',
            'writing_status',
            'volume_title',
          ],
          valuesBuilder: (row) => [
            row['id']?.toString() ?? '',
            row['chapterLabel']?.toString() ?? '',
            row['title']?.toString() ?? '',
            row['summary']?.toString() ?? '',
            SceneWritingStatus.fromWireValue(row['writingStatus']).wireValue,
            row['volumeTitle']?.toString() ?? '',
          ],
        );
        WorkspaceStorageHelpers.insertProjectScopedRows(
          database: database,
          scopeKey: _scopeKey,
          tableName: 'workspace_world_nodes',
          rowsByProject: worldNodesByProject,
          columnNames: const [
            'id',
            'title',
            'location',
            'type',
            'detail',
            'summary',
            'rule_summary',
            'reference_summary',
            'linked_scene_ids',
          ],
          valuesBuilder: (row) => [
            row['id']?.toString() ?? '',
            row['title']?.toString() ?? '',
            row['location']?.toString() ?? '',
            row['type']?.toString() ?? '',
            row['detail']?.toString() ?? '',
            row['summary']?.toString() ?? '',
            row['ruleSummary']?.toString() ?? '',
            row['referenceSummary']?.toString() ?? '',
            _encodeLinkedSceneIds(row['linkedSceneIds']),
          ],
        );
        WorkspaceStorageHelpers.insertProjectScopedRows(
          database: database,
          scopeKey: _scopeKey,
          tableName: 'workspace_audit_issues',
          rowsByProject: auditIssuesByProject,
          columnNames: const [
            'id',
            'title',
            'evidence',
            'target',
            'status',
            'ignore_reason',
            'last_action',
          ],
          valuesBuilder: (row) => [
            row['id']?.toString() ?? '',
            row['title']?.toString() ?? '',
            row['evidence']?.toString() ?? '',
            row['target']?.toString() ?? '',
            row['status']?.toString() ?? 'open',
            row['ignoreReason']?.toString() ?? '',
            row['lastAction']?.toString() ?? '',
          ],
        );

        final prefStmt = database.prepare('''
          INSERT INTO workspace_preferences (
            scope_key, preference_key, preference_value
          ) VALUES (?, ?, ?)
          ''');
        try {
          for (final entry in preferences.entries) {
            prefStmt.execute([_scopeKey, entry.key, entry.value]);
          }
        } finally {
          prefStmt.dispose();
        }

        WorkspaceStorageHelpers.insertProjectPreferences(
          database: database,
          scopeKey: _scopeKey,
          preferencesByProject: projectStyles,
          rename: const {
            'styleInputMode': 'style_input_mode',
            'styleIntensity': 'style_intensity',
            'styleBindingFeedback': 'style_binding_feedback',
          },
        );
        WorkspaceStorageHelpers.insertProjectPreferences(
          database: database,
          scopeKey: _scopeKey,
          preferencesByProject: projectAuditStates,
          rename: const {
            'selectedAuditIssueIndex': 'selected_audit_issue_index',
            'auditActionFeedback': 'audit_action_feedback',
          },
        );
        final workbenchPrefStmt = database.prepare('''
          INSERT INTO workspace_project_preferences (
            scope_key, project_id, preference_key, preference_value
          ) VALUES (?, ?, ?, ?)
          ''');
        try {
          for (final entry in projectWorkbenchUi.entries) {
            final value = entry.value;
            if (value is! Map || value.isEmpty) continue;
            workbenchPrefStmt.execute([
              _scopeKey,
              entry.key.toString(),
              'workbench_ui',
              jsonEncode(value),
            ]);
          }
        } finally {
          workbenchPrefStmt.dispose();
        }
        final journal = GenerationMaterialManifestRepository(db: database);
        final projectIds = <String>{
          for (final entry in charactersByProject.entries) entry.key.toString(),
          for (final entry in worldNodesByProject.entries) entry.key.toString(),
          for (final entry in scenesByProject.entries) entry.key.toString(),
        }..removeWhere((id) => id.trim().isEmpty);
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        for (final projectId in projectIds) {
          journal.deleteSource(
            projectId: projectId,
            sceneId: '*',
            sourceKind: 'workspace',
            sourceId: projectId,
          );
          journal.replaceCanonicalSource(
            projectId: projectId,
            sceneId: '*',
            sourceKind: 'workspace',
            sourceId: projectId,
            canonicalContent: {
              'world': worldNodesByProject[projectId] ?? const [],
              'profiles': charactersByProject[projectId] ?? const [],
              'scenes': scenesByProject[projectId] ?? const [],
            },
            updatedAtMs: nowMs,
          );
        }
      });
      _lastPersistedFingerprint = fingerprint;
    } finally {
      database.dispose();
    }
  }

  static void _deleteProjectArtifacts(
    sqlite3.Database database,
    String projectId,
  ) {
    final scopeStart = '$projectId::';
    final scopeEnd = '$projectId:;';
    for (final table in const [
      'workbench_annotations',
      'workbench_dialogue_speakers',
    ]) {
      database.execute(
        'DELETE FROM $table WHERE scene_scope_id >= ? AND scene_scope_id < ?',
        [scopeStart, scopeEnd],
      );
    }
    for (final table in const [
      'draft_documents',
      'version_entries',
      'ai_history_entries',
      'scene_context_snapshots',
      'story_outline_snapshots',
      'story_generation_state',
      'story_arc_states',
    ]) {
      database.execute(
        'DELETE FROM $table WHERE project_id = ? OR (project_id >= ? AND project_id < ?)',
        [projectId, scopeStart, scopeEnd],
      );
    }
    for (final table in const [
      'roleplay_committed_facts',
      'roleplay_arbitrations',
      'roleplay_turns',
      'roleplay_rounds',
    ]) {
      database.execute(
        'DELETE FROM $table WHERE session_id IN '
        '(SELECT id FROM roleplay_sessions WHERE project_id = ?)',
        [projectId],
      );
    }
    for (final table in const [
      'workbench_quality_reports',
      'roleplay_sessions',
      'character_memories',
      'story_memory_sources',
      'story_memory_chunks',
      'story_thought_atoms',
      'vector_embedding_tags',
      vectorLshBucketsTable,
      vectorEmbeddingsTable,
      'fulltext_chapter_contents',
    ]) {
      database.execute('DELETE FROM $table WHERE project_id = ?', [projectId]);
    }
    database.execute(
      'DELETE FROM story_generation_material_sources WHERE project_id = ? '
      "AND source_kind IN ('workspace', 'sceneContext')",
      [projectId],
    );
    final optionalTables = database
        .select(
          "SELECT name FROM sqlite_schema WHERE type = 'table' "
          "AND name IN ('rag_document_tags', 'rag_documents', "
          "'author_feedback_projects', 'review_task_projects', 'story_generation_run_state', "
          "'writing_daily_stats', 'writing_project_stats', 'writing_goals')",
        )
        .map((row) => row['name'])
        .toSet();
    for (final table in const [
      'rag_document_tags',
      'rag_documents',
      'writing_daily_stats',
      'writing_project_stats',
      'writing_goals',
    ]) {
      if (optionalTables.contains(table)) {
        database.execute('DELETE FROM $table WHERE project_id = ?', [
          projectId,
        ]);
      }
    }
    for (final table in const [
      'author_feedback_projects',
      'review_task_projects',
    ]) {
      if (optionalTables.contains(table)) {
        database.execute(
          'DELETE FROM $table WHERE project_id = ? OR (project_id >= ? AND project_id < ?)',
          [projectId, scopeStart, scopeEnd],
        );
      }
    }
    if (optionalTables.contains('story_generation_run_state')) {
      database.execute(
        'DELETE FROM story_generation_run_state WHERE scene_scope_id = ? '
        'OR (scene_scope_id >= ? AND scene_scope_id < ?)',
        [projectId, scopeStart, scopeEnd],
      );
    }
  }

  @override
  Future<void> clear() async {
    _lastPersistedFingerprint = null;
    final database = _openDatabase();
    try {
      database.execute('DELETE FROM workspace_projects WHERE scope_key = ?', [
        _scopeKey,
      ]);
      database.execute('DELETE FROM workspace_characters WHERE scope_key = ?', [
        _scopeKey,
      ]);
      database.execute(
        'DELETE FROM workspace_world_nodes WHERE scope_key = ?',
        [_scopeKey],
      );
      database.execute('DELETE FROM workspace_scenes WHERE scope_key = ?', [
        _scopeKey,
      ]);
      database.execute(
        'DELETE FROM workspace_audit_issues WHERE scope_key = ?',
        [_scopeKey],
      );
      database.execute(
        'DELETE FROM workspace_preferences WHERE scope_key = ?',
        [_scopeKey],
      );
      database.execute(
        'DELETE FROM workspace_project_preferences WHERE scope_key = ?',
        [_scopeKey],
      );
    } finally {
      database.dispose();
    }
  }

  sqlite3.Database _openDatabase() {
    final database = openAuthoringDatabase(_dbPath, verifyIntegrity: false);
    WorkspaceSchema.ensureSchema(database);
    return database;
  }

  static Map<String, Map<String, Object?>> _decodeProjectWorkbenchUi(
    List<sqlite3.Row> rows,
  ) {
    final result = <String, Map<String, Object?>>{};
    for (final row in rows) {
      if (row['preference_key'] != 'workbench_ui') continue;
      final raw = row['preference_value'] as String;
      final Object? decoded;
      try {
        decoded = jsonDecode(raw);
      } on FormatException catch (error) {
        AppLog.w(
          '忽略损坏的工作台界面状态（projectId=${row['project_id']}）：$error',
          tag: 'WorkspaceStorage',
        );
        continue;
      }
      if (decoded is! Map) continue;
      result[row['project_id'] as String] = decoded.map(
        (key, value) => MapEntry(key.toString(), value),
      );
    }
    return result;
  }

  String _fingerprint(Map<String, Object?> data) => jsonEncode(data);

  static const String _scopeKey = 'workspace-default';
}

AppWorkspaceStorage createAppWorkspaceStorage() => SqliteAppWorkspaceStorage();

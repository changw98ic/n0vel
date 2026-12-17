import 'dart:convert';

import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';

import '../domain/dialogue_parser.dart';
import '../domain/review_anchor.dart';
import 'dialogue_speaker_storage.dart';

class SqliteDialogueSpeakerStorage implements DialogueSpeakerStorage {
  SqliteDialogueSpeakerStorage({String? dbPath})
    : _dbPath = dbPath ?? resolveAuthoringDbPath();

  final String _dbPath;

  @override
  List<DialogueSpeakerOverride> load(String sceneScopeId) => withAuthoringDb(
    _dbPath,
    (db) {
      final rows = db.select(
        '''
          SELECT id, scene_scope_id, speaker_name, anchor_json, updated_at_ms
          FROM workbench_dialogue_speakers WHERE scene_scope_id = ? AND is_manual = 1
          ''',
        [sceneScopeId],
      );
      return [
        for (final row in rows) _decodeOverride(row),
      ];
    },
  );

  @override
  void save(DialogueSpeakerOverride override) => withAuthoringDb(_dbPath, (db) {
    db.execute(
      '''
      INSERT INTO workbench_dialogue_speakers (
        id, scene_scope_id, speaker_name, is_manual, anchor_json, updated_at_ms
      ) VALUES (?, ?, ?, 1, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        speaker_name = excluded.speaker_name,
        is_manual = excluded.is_manual,
        anchor_json = excluded.anchor_json,
        updated_at_ms = excluded.updated_at_ms
      WHERE workbench_dialogue_speakers.scene_scope_id = excluded.scene_scope_id
      ''',
      [
        override.id,
        override.sceneScopeId,
        override.speakerName,
        jsonEncode({
          ...override.anchor.toJson(),
          'classification': override.classification.name,
        }),
        override.updatedAtMs,
      ],
    );
    if (db.updatedRows == 0) {
      throw StateError(
        'Speaker override belongs to another scene: ${override.id}',
      );
    }
  });

  @override
  void remove(String sceneScopeId, String id) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      'DELETE FROM workbench_dialogue_speakers WHERE scene_scope_id = ? AND id = ? AND is_manual = 1',
      [sceneScopeId, id],
    ),
  );

  @override
  void clearProject(String projectId) => withAuthoringDb(
    _dbPath,
    (db) => db.execute(
      'DELETE FROM workbench_dialogue_speakers WHERE scene_scope_id >= ? AND scene_scope_id < ?',
      ['$projectId::', '$projectId:;'],
    ),
  );
}

DialogueSpeakerOverride _decodeOverride(Map<String, Object?> row) {
  final anchorJson =
      jsonDecode(row['anchor_json'] as String) as Map<String, Object?>;
  final rawClassification = anchorJson['classification'];
  final classification = DialogueClassification.values.firstWhere(
    (value) => value.name == rawClassification,
    orElse: () => DialogueClassification.spoken,
  );
  return DialogueSpeakerOverride(
    id: row['id'] as String,
    sceneScopeId: row['scene_scope_id'] as String,
    speakerName: row['speaker_name'] as String,
    anchor: ReviewAnchor.fromJson(anchorJson),
    updatedAtMs: row['updated_at_ms'] as int,
    classification: classification,
  );
}

DialogueSpeakerStorage createDialogueSpeakerStorage() =>
    SqliteDialogueSpeakerStorage();

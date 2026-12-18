import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/events/app_domain_events.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/app_workspace_storage_io.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/authoring_db_schema.dart';
import 'package:novel_writer/app/state/db_schema_manager.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory tempDir;
  late String dbPath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'novel_writer_integrity_test',
    );
    dbPath = '${tempDir.path}/authoring.db';
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('openAuthoringDatabase', () {
    test(
      'creates a fresh V33 database with its workbench tables and indexes',
      () {
        final db = openAuthoringDatabase(dbPath);
        addTearDown(db.dispose);
        expect(db.select('PRAGMA user_version').single['user_version'], 33);
        expect(
          db.select('PRAGMA integrity_check').single['integrity_check'],
          'ok',
        );
        expect(db.select('PRAGMA foreign_key_check'), isEmpty);
        expect(
          db
              .select('''
          SELECT name FROM sqlite_master
          WHERE type IN ('table', 'index') AND tbl_name IN (
            'workbench_annotations', 'workbench_dialogue_speakers',
            'workbench_quality_reports'
          ) AND name NOT LIKE 'sqlite_autoindex_%'
        ''')
              .map((row) => row['name']),
          unorderedEquals([
            'workbench_annotations',
            'workbench_dialogue_speakers',
            'workbench_quality_reports',
            'idx_workbench_annotations_scope',
            'idx_workbench_dialogue_speakers_scope',
            'idx_workbench_quality_reports_scope',
            'idx_workbench_quality_reports_dedup',
            'idx_workbench_quality_reports_project',
          ]),
        );
        expect(
          db
              .select('PRAGMA index_info(idx_workbench_quality_reports_dedup)')
              .map((row) => row['name']),
          ['scene_scope_id', 'content_hash', 'evaluator_version'],
        );
        expect(
          db
              .select(
                'PRAGMA index_info(idx_workbench_quality_reports_project)',
              )
              .map((row) => row['name']),
          ['project_id'],
        );
      },
    );

    test('throws DatabaseCorruptedException for corrupted file', () {
      // Write garbage bytes to simulate corruption.
      File(dbPath)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([0xFF, 0xFE, 0xFD, 0xFC, 0xFB, 0xFA]);

      expect(
        () => openAuthoringDatabase(dbPath),
        throwsA(isA<DatabaseCorruptedException>()),
      );
    });

    test('creates parent directory if missing', () {
      final nestedPath = '${tempDir.path}/nested/dir/authoring.db';
      final db = openAuthoringDatabase(nestedPath);
      expect(db, isNotNull);
      db.dispose();
    });

    test('disposes the connection when a future database is rejected', () {
      final unsupportedVersion = authoringSchemaMigrations.last.version + 1;
      final raw = sqlite3.open(dbPath);
      raw.execute('PRAGMA user_version = $unsupportedVersion');
      raw.dispose();

      expect(
        () => openAuthoringDatabase(dbPath),
        throwsA(isA<UnsupportedDatabaseSchemaVersion>()),
      );

      final reopened = sqlite3.open(dbPath);
      expect(
        reopened.select('PRAGMA user_version').single['user_version'],
        unsupportedVersion,
      );
      reopened.dispose();
      File(dbPath).deleteSync();
      expect(File(dbPath).existsSync(), isFalse);
    });

    test('existing-schema mismatch disposes before returning failure', () {
      final raw = sqlite3.open(dbPath);
      raw.execute('PRAGMA user_version = 26');
      raw.dispose();

      expect(
        () => openExistingAuthoringDatabase(dbPath),
        throwsA(isA<DatabaseCorruptedException>()),
      );

      final reopened = sqlite3.open(dbPath);
      expect(reopened.select('PRAGMA user_version').single['user_version'], 26);
      reopened.dispose();
      File(dbPath).deleteSync();
      expect(File(dbPath).existsSync(), isFalse);
    });
  });

  test('V29 rows retain the V30 defaults after upgrading to V31', () {
    final db = sqlite3.open(dbPath);
    addTearDown(db.dispose);
    db.execute('''
      CREATE TABLE workspace_scenes (
        scope_key TEXT NOT NULL,
        project_id TEXT NOT NULL,
        position_no INTEGER NOT NULL,
        id TEXT NOT NULL,
        chapter_label TEXT NOT NULL,
        title TEXT NOT NULL,
        summary TEXT NOT NULL,
        PRIMARY KEY (scope_key, project_id, position_no)
      );
      CREATE TABLE version_entries (
        project_id TEXT NOT NULL,
        sequence_no INTEGER NOT NULL,
        label TEXT NOT NULL,
        content TEXT NOT NULL,
        updated_at_ms INTEGER NOT NULL,
        PRIMARY KEY (project_id, sequence_no)
      );
    ''');
    DatabaseSchemaManager(
      migrations: authoringSchemaMigrations
          .where((m) => m.version <= 29)
          .toList(),
    ).ensureSchema(db);
    expect(db.select('PRAGMA user_version').single['user_version'], 29);
    db.execute('''
      INSERT INTO workspace_scenes VALUES ('scope', 'book', 0, 'scene',
        'chapter', 'scene title', 'summary');
      INSERT INTO version_entries VALUES ('book::scene', 0, 'draft', 'prose', 123);
    ''');

    final upgraded = openAuthoringDatabase(dbPath);
    addTearDown(upgraded.dispose);
    expect(upgraded.select('PRAGMA user_version').single['user_version'], 33);
    expect(
      upgraded.select('SELECT id, writing_status FROM workspace_scenes').single,
      {'id': 'scene', 'writing_status': 'drafting'},
    );
    expect(
      upgraded
          .select(
            'SELECT content, updated_at_ms, kind, content_hash FROM version_entries',
          )
          .single,
      {
        'content': 'prose',
        'updated_at_ms': 123,
        'kind': 'auto',
        'content_hash': '',
      },
    );
  });

  test(
    'V31 upgrades a V30 database and agrees with the compatibility matrix',
    () {
      final db = sqlite3.open(dbPath);
      addTearDown(db.dispose);
      DatabaseSchemaManager(
        migrations: authoringSchemaMigrations
            .where((m) => m.version <= 30)
            .toList(),
      ).ensureSchema(db);
      expect(db.select('PRAGMA user_version').single['user_version'], 30);
      expect(
        db.select(
          "SELECT name FROM sqlite_master WHERE name = 'workbench_annotations'",
        ),
        isEmpty,
      );
      db.execute('''
      INSERT INTO version_entries (project_id, sequence_no, label, content,
        updated_at_ms, kind, content_hash)
      VALUES ('book::scene', 0, 'draft', 'prose', 123, 'manual', 'hash')
    ''');

      final upgraded = openAuthoringDatabase(dbPath);
      addTearDown(upgraded.dispose);
      expect(upgraded.select('PRAGMA user_version').single['user_version'], 33);
      expect(
        upgraded.select('PRAGMA integrity_check').single['integrity_check'],
        'ok',
      );
      expect(
        upgraded
            .select('SELECT kind, content_hash FROM version_entries')
            .single,
        {'kind': 'manual', 'content_hash': 'hash'},
      );
      upgraded.execute('''
      INSERT INTO workbench_annotations (id, scene_scope_id, category, note,
        anchor_json, created_at_ms, updated_at_ms)
      VALUES ('annotation', 'book::scene', 'typo', '', '{}', 123, 123);
      INSERT INTO workbench_dialogue_speakers (id, scene_scope_id, speaker_name,
        anchor_json, updated_at_ms)
      VALUES ('speaker', 'book::scene', '林默', '{}', 123);
      INSERT INTO workbench_quality_reports (id, project_id, scene_scope_id,
        chapter_key, content_hash, evaluator_version, status, evaluated_at_ms)
      VALUES ('report', 'book', 'book::scene', 'chapter', 'hash', 'v2', 'pending', 123);
    ''');
      expect(
        upgraded
            .select('SELECT status FROM workbench_annotations')
            .single['status'],
        'open',
      );
      expect(
        upgraded
            .select('SELECT is_manual FROM workbench_dialogue_speakers')
            .single['is_manual'],
        1,
      );
      expect(
        upgraded
            .select('SELECT overall_score FROM workbench_quality_reports')
            .single['overall_score'],
        isNull,
      );

      final matrix =
          jsonDecode(
                File(
                  'docs/schema-compatibility-matrix.json',
                ).readAsStringSync(),
              )
              as Map;
      expect(matrix['currentVersion'], authoringDatabaseVersion);
      final rows = upgraded.select('''
      SELECT * FROM schema_compatibility_contracts WHERE schema_version >= 28
      ORDER BY schema_version
    ''');
      expect(rows.map((row) => row['schema_version']), [
        28,
        29,
        30,
        31,
        32,
        33,
      ]);
      for (final row in rows) {
        final release = (matrix['releases'] as List).cast<Map>().singleWhere(
          (release) => release['version'] == row['schema_version'],
        );
        final upgrade = jsonDecode(row['upgrade_policy_json'] as String) as Map;
        final rollback =
            jsonDecode(row['rollback_policy_json'] as String) as Map;
        expect(release['minReaderVersion'], row['min_reader_version']);
        expect(release['minWriterVersion'], row['min_writer_version']);
        expect(release['upgrade'], upgrade['policy']);
        expect(release['rollback'], rollback['policy']);
        expect(release['inPlaceDowngrade'], rollback['inPlaceDowngrade']);
      }
    },
  );

  test('scene writing status survives workspace persistence', () async {
    final storage = SqliteAppWorkspaceStorage(dbPath: dbPath);
    final store = AppWorkspaceStore(storage: storage);
    addTearDown(store.dispose);
    final project = store.createProject();
    store.updateSceneWritingStatus(
      sceneId: project.sceneId,
      status: SceneWritingStatus.revising,
    );
    expect(store.currentScene.writingStatus, SceneWritingStatus.revising);
    store.createScene('First scene');
    store.renameCurrentScene('Renamed');
    store.updateCurrentSceneChapterLabel('第 2 章');
    store.updateCurrentScene(
      sceneId: project.sceneId,
      recentLocation: '第 3 章 / 场景 01 · Renamed',
    );
    expect(store.currentScene.writingStatus, SceneWritingStatus.revising);
    await store.flushPersistence();

    final saved = (await storage.load())!;
    final scenes = saved['scenesByProject'] as Map;
    final scene = (scenes[project.id] as List).cast<Map>().single;
    expect(scene['writingStatus'], 'revising');
    expect(
      SceneRecord.fromJson(scene).writingStatus,
      SceneWritingStatus.revising,
    );
    expect(
      SceneRecord.fromJson({'id': 'legacy'}).writingStatus,
      SceneWritingStatus.drafting,
    );
  });

  test('reports a workspace database write that SQLite rejects', () async {
    final storage = SqliteAppWorkspaceStorage(dbPath: dbPath);
    final eventBus = AppEventBus();
    addTearDown(eventBus.dispose);
    final store = AppWorkspaceStore(storage: storage, eventBus: eventBus);
    addTearDown(store.dispose);
    store.createProject();
    await store.flushPersistence();
    final previousSnapshot = await storage.load();

    final database = sqlite3.open(dbPath);
    addTearDown(database.dispose);
    database.execute('''
      CREATE TRIGGER simulate_workspace_failure BEFORE INSERT ON workspace_scenes
      BEGIN
        SELECT RAISE(ABORT, 'simulated workspace scene write rejected');
      END;
    ''');
    final console = <String?>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => console.add(message);
    addTearDown(() => debugPrint = previousDebugPrint);
    final notification = eventBus.on<NotificationRequestedEvent>().first;

    store.renameCurrentScene('private-scene-title');
    await store.flushPersistence().then<void>(
      (_) =>
          fail('Expected the workspace save to report the SQLite rejection.'),
      onError: (Object error, StackTrace stackTrace) {
        expect(error, isA<SqliteException>());
        final sqliteError = error as SqliteException;
        final failure = jsonDecode(console.single!) as Map<String, Object?>;
        expect(failure, containsPair('action', 'workspace.save.failed'));
        expect(failure, containsPair('attempts', 1));
        expect(failure, containsPair('errorType', 'SqliteException'));
        expect(
          failure,
          containsPair('errorCode', sqliteError.extendedResultCode),
        );
        expect(failure, containsPair('errorDetail', sqliteError.message));
        expect(failure['errorDetail'], contains('scene write rejected'));
        expect(failure['stackTrace'], stackTrace.toString());
        expect(
          failure['stackTrace'],
          contains('SqliteAppWorkspaceStorage._writeToDatabase'),
        );
        expect(console.single, isNot(contains('private-scene-title')));
        expect(console.single, isNot(contains('INSERT INTO')));
      },
    );
    expect((await notification).title, '数据保存失败');
    expect(await storage.load(), previousSnapshot);

    database.execute('DROP TRIGGER simulate_workspace_failure');
    await store.saveCurrentWorkspace();
    expect(jsonEncode(await storage.load()), contains('private-scene-title'));
  });

  group('DatabaseCorruptedException', () {
    test('carries details message', () {
      final e = DatabaseCorruptedException('row 3 missing');
      expect(e.details, 'row 3 missing');
      expect(e.toString(), contains('row 3 missing'));
    });
  });
}

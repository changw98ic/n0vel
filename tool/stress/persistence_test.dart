import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/events/app_domain_events.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:novel_writer/app/state/app_auto_backup.dart';
import 'package:novel_writer/app/state/app_auto_backup_io.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_storage_io.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_storage_io.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_storage_io.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/authoring_db_schema.dart';
import 'package:novel_writer/app/state/cached_project_storage.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_storage_io.dart';
import 'package:novel_writer/features/workbench/data/dialogue_speaker_store.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_storage_io.dart';
import 'package:novel_writer/features/workbench/data/quick_mark_store.dart';
import 'package:novel_writer/features/workbench/domain/quick_mark_models.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory directory;
  late String dbPath;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'n0vel-persistence-stress',
    );
    addTearDown(() => directory.delete(recursive: true));
    dbPath = '${directory.path}/authoring.db';
  });

  test(
    'STORE-01 a failed deletion preserves another project saved while it waited',
    () async {
      const deletingId = 'project-deleting';
      final storage = _RejectProjectRemoval(dbPath, deletingId);
      final disk = SqliteAppWorkspaceStorage(dbPath: dbPath);
      final cleanerStarted = Completer<void>();
      final finishCleaning = Completer<void>();
      final workspace = AppWorkspaceStore(
        storage: storage,
        projectDeletionCleaners: [
          (_) async {
            cleanerStarted.complete();
            await finishCleaning.future;
          },
        ],
      );
      addTearDown(workspace.dispose);
      final deleting = workspace.createProject(projectId: deletingId);
      await workspace.flushPersistence();
      final deletion = workspace.deleteProjectAndWait(deleting);

      await cleanerStarted.future;
      final kept = workspace.createProject(projectId: 'project-kept');
      await workspace.flushPersistence();
      final beforeRollback = await disk.load();
      storage.rejectRemoval = true;
      finishCleaning.complete();

      final result = await deletion;
      await workspace.flushPersistence();
      final afterRollback = await disk.load();
      expect(_projectIds(beforeRollback!), contains(kept.id));
      expect(result.status, DeleteProjectStatus.failed);
      expect(result.error, isA<FileSystemException>());
      expect([
        workspace.projects.map((project) => project.id).toList(),
        _projectIds(afterRollback!),
      ], everyElement(contains(kept.id)));
    },
  );

  test(
    'STORE-02 a rejected SQLite deletion cannot report the project was deleted',
    () async {
      final events = AppEventBus();
      addTearDown(events.dispose);
      final notices = <String>[];
      final subscription = events.listen<NotificationRequestedEvent>(
        (event) => notices.add(event.title),
      );
      addTearDown(subscription.cancel);

      final disk = SqliteAppWorkspaceStorage(dbPath: dbPath);
      final startedCleaning = Completer<void>();
      final finishCleaning = Completer<void>();
      final workspace = AppWorkspaceStore(
        storage: disk,
        eventBus: events,
        projectDeletionCleaners: [
          (_) async {
            startedCleaning.complete();
            await finishCleaning.future;
          },
        ],
      );
      addTearDown(workspace.dispose);
      final project = workspace.createProject(projectId: 'project-write-error');
      await workspace.flushPersistence();
      final deletion = workspace.deleteProjectAndWait(project);
      await startedCleaning.future;
      _executeSql(dbPath, '''
      CREATE TRIGGER reject_workspace_delete
      BEFORE INSERT ON workspace_preferences
      WHEN NEW.preference_key = 'current_project_id' AND NEW.preference_value = ''
      BEGIN
        SELECT RAISE(ABORT, 'injected workspace write failure');
      END
    ''');
      finishCleaning.complete();

      final result = await deletion;
      await workspace.flushPersistence();
      final persisted = _projectIds((await disk.load())!).contains(project.id);
      expect(persisted, isTrue);
      expect(
        [result.status, workspace.projectById(project.id) != null],
        [DeleteProjectStatus.failed, true],
        reason: 'SQLite retained the row. Generic notices were $notices.',
      );
    },
  );

  test(
    'STORE-03 one failed project cleaner does not erase other local data',
    () async {
      final disk = SqliteAppWorkspaceStorage(dbPath: dbPath);
      final marksDisk = SqliteQuickMarkStorage(dbPath: dbPath);
      final speakersDisk = SqliteDialogueSpeakerStorage(dbPath: dbPath);
      final draftsDisk = SqliteAppDraftStorage(dbPath: dbPath);
      final workspace = AppWorkspaceStore(storage: disk);
      addTearDown(workspace.dispose);
      final project = workspace.createProject(projectId: 'project-cleaners');
      await workspace.flushPersistence();
      final scope = workspace.currentSceneScopeId;
      await draftsDisk.save({'text': '标注所在正文'}, projectId: scope);
      const otherScope = 'project-cleaners-other::scene-1';
      await draftsDisk.save({'text': '另一项目正文'}, projectId: otherScope);
      final marks = QuickMarkStore(
        storage: marksDisk,
        workspaceStore: workspace,
      );
      final speakers = DialogueSpeakerStore(
        storage: speakersDisk,
        workspaceStore: workspace,
      );
      addTearDown(marks.dispose);
      addTearDown(speakers.dispose);
      const text = '“明天见。”';
      final annotation = await marks.addAnnotation(
        category: QuickMarkCategory.dialogueRevision,
        documentText: text,
        startOffset: 0,
        endOffset: text.length,
      );
      await speakers.setManualSpeaker(
        speakerName: '江澜',
        documentText: text,
        startOffset: 0,
        endOffset: text.length,
      );
      expect(marksDisk.load(scope).single.id, annotation.id);
      expect(speakersDisk.load(scope), hasLength(1));

      _executeSql(dbPath, '''
      CREATE TRIGGER reject_speaker_cleanup
      BEFORE DELETE ON workbench_dialogue_speakers
      BEGIN
        SELECT RAISE(ABORT, 'injected speaker cleanup failure');
      END
    ''');
      final result = await workspace.deleteProjectAndWait(project);
      await workspace.flushPersistence();
      expect(result.status, DeleteProjectStatus.failed);
      expect(_projectIds((await disk.load())!), contains(project.id));
      expect((await draftsDisk.load(projectId: scope))!['text'], '标注所在正文');
      expect(speakersDisk.load(scope), hasLength(1));
      expect(
        marksDisk.load(scope).map((annotation) => annotation.id),
        contains(annotation.id),
      );
      _executeSql(dbPath, 'DROP TRIGGER reject_speaker_cleanup');
      expect((await workspace.deleteProjectAndWait(project)).succeeded, isTrue);
      expect(marksDisk.load(scope), isEmpty);
      expect(speakersDisk.load(scope), isEmpty);
      expect(await draftsDisk.load(projectId: scope), isNull);
      expect((await draftsDisk.load(projectId: otherScope))!['text'], '另一项目正文');
    },
  );

  test(
    'STORE-04 opening a chapter during a queued edit keeps the latest saved text',
    () async {
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      addTearDown(workspace.dispose);
      workspace.createProject(projectName: '并发正文');
      workspace.createScene('第一章');
      workspace.createScene('第二章', selectNewScene: false);
      final firstScene = workspace.currentSceneOrNull!;
      final secondScene = workspace.scenes.last;
      expect(secondScene.id, isNot(firstScene.id));
      final scope = workspace.currentSceneScopeId;
      final disk = SqliteAppDraftStorage(dbPath: dbPath);
      await disk.save({'text': '旧正文'}, projectId: scope);

      final draft = AppDraftStore(
        storage: _CachedDraftStorage(disk),
        workspaceStore: workspace,
      );
      addTearDown(draft.dispose);
      draft.updateText('新正文');
      await draft.flushPersistence();
      expect(draft.snapshot.text, '新正文');
      expect((await disk.load(projectId: scope))!['text'], '新正文');

      workspace.updateCurrentScene(
        sceneId: secondScene.id,
        recentLocation: secondScene.displayLocation,
      );
      expect(draft.activeProjectId, isNot(scope));
      workspace.updateCurrentScene(
        sceneId: firstScene.id,
        recentLocation: firstScene.displayLocation,
      );
      await Future<void>.delayed(Duration.zero);
      await workspace.flushPersistence();
      expect(
        [draft.persistenceStatus, draft.snapshot.text],
        [DraftPersistenceStatus.saved, '新正文'],
      );
    },
  );

  test(
    'STORE-05 a failed explicit draft save reports its error after a scene switch',
    () async {
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      addTearDown(workspace.dispose);
      workspace.createProject(projectId: 'project-explicit-save');
      workspace.createScene('第一章');
      workspace.createScene('第二章', selectNewScene: false);
      final scope = workspace.currentSceneScopeId;
      final otherScene = workspace.scenes.last;
      final disk = SqliteAppDraftStorage(dbPath: dbPath);
      await disk.save({'text': '第一章原稿'}, projectId: scope);
      final draft = AppDraftStore(
        storage: _CachedDraftStorage(disk),
        workspaceStore: workspace,
      );
      addTearDown(draft.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(draft.snapshot.text, '第一章原稿');

      _executeSql(dbPath, '''
      CREATE TRIGGER reject_draft_save
      BEFORE INSERT ON draft_documents
      BEGIN
        SELECT RAISE(ABORT, 'injected draft write failure');
      END
    ''');
      final explicitSave = draft
          .updateTextAndPersist('第一章修改稿')
          .then<Object?>(
            (_) => null,
            onError: (Object error, StackTrace _) => error,
          );
      final flush = expectLater(
        draft.flushPersistence(),
        throwsA(isA<CachedProjectStorageWriteException>()),
      );
      workspace.updateCurrentScene(
        sceneId: otherScene.id,
        recentLocation: otherScene.displayLocation,
      );
      await flush;
      final outcome = await explicitSave;
      expect(draft.activeProjectId, isNot(scope));
      expect((await disk.load(projectId: scope))!['text'], '第一章原稿');
      expect(outcome, isA<CachedProjectStorageWriteException>());
      _executeSql(dbPath, 'DROP TRIGGER reject_draft_save');
      await draft.flushPersistence();
      expect((await disk.load(projectId: scope))!['text'], '第一章原稿');
    },
  );

  test(
    'STORE-06 returning to a chapter shows the draft committed by author acceptance',
    () async {
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      addTearDown(workspace.dispose);
      workspace.createProject(projectId: 'project-accepted-draft');
      workspace.createScene('第一章');
      workspace.createScene('第二章', selectNewScene: false);
      final firstScene = workspace.currentSceneOrNull!;
      final otherScene = workspace.scenes.last;
      final scope = workspace.currentSceneScopeId;
      final disk = SqliteAppDraftStorage(dbPath: dbPath);
      await disk.save({'text': '采纳前正文'}, projectId: scope);
      final draft = AppDraftStore(
        storage: _CachedDraftStorage(disk),
        workspaceStore: workspace,
      );
      addTearDown(draft.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(draft.snapshot.text, '采纳前正文');

      await disk.save({'text': '已采纳正文'}, projectId: scope);
      draft.applyCommittedTextFromAuthoringTransaction(
        sceneScopeId: scope,
        text: '已采纳正文',
      );
      expect(draft.snapshot.text, '已采纳正文');
      workspace.updateCurrentScene(
        sceneId: otherScene.id,
        recentLocation: otherScene.displayLocation,
      );
      expect(draft.activeProjectId, isNot(scope));
      workspace.updateCurrentScene(
        sceneId: firstScene.id,
        recentLocation: firstScene.displayLocation,
      );
      await Future<void>.delayed(Duration.zero);
      expect((await disk.load(projectId: scope))!['text'], '已采纳正文');
      expect(
        [draft.persistenceStatus, draft.snapshot.text],
        [DraftPersistenceStatus.saved, '已采纳正文'],
      );
    },
  );

  test('STORE-07 startup surfaces a truncated settings file', () async {
    final file = File('${directory.path}/settings.json');
    final storage = FileAppSettingsStorage(file: file);
    final log = AppEventLog(
      storage: createTestAppEventLogStorage(
        sqlitePath: '${directory.path}/telemetry.db',
        logsDirectory: directory,
      ),
    );
    addTearDown(log.dispose);
    final firstRun = AppSettingsStore(storage: storage, eventLog: log);
    addTearDown(firstRun.dispose);
    await _whenSettingsAreReady(firstRun);
    expect(firstRun.hasPersistenceIssue, isFalse);

    await file.writeAsString('{"model":', flush: true);
    final reopened = AppSettingsStore(storage: storage, eventLog: log);
    addTearDown(reopened.dispose);
    await _whenSettingsAreReady(reopened);
    expect(storage.lastLoadIssue, AppSettingsPersistenceIssue.fileReadFailed);
    expect(
      reopened.activePersistenceIssue,
      AppSettingsPersistenceIssue.fileReadFailed,
      reason: 'Settings startup diagnostic: ${reopened.diagnosticReport}',
    );
    expect(reopened.diagnosticReport, isNotEmpty);
  });

  test(
    'STORE-08 recovery rejects a newer incompatible backup before replacing live data',
    () async {
      const scope = 'project-recovery::scene-1';
      final drafts = SqliteAppDraftStorage(dbPath: dbPath);
      final service = FileAutoBackupService(dbPath: dbPath);
      await drafts.save({'text': '备份正文'}, projectId: scope);
      final backup = await service.createBackup();
      await drafts.save({'text': '当前正文'}, projectId: scope);

      final supportedVersion = authoringSchemaMigrations.last.version;
      final newer = sqlite3.open(
        '${directory.path}/backups/authoring_${backup.id}.db',
      );
      try {
        newer.execute('PRAGMA user_version = ${supportedVersion + 1}');
      } finally {
        newer.dispose();
      }

      final recovery = BackupRecoveryCoordinator(
        prepare: () async {},
        restore: () => service.restoreBackup(backup.id),
      );
      final result = await recovery.recover();
      final live = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      addTearDown(live.dispose);
      final liveVersion = live
          .select('PRAGMA user_version')
          .single['user_version'];
      final liveText = live.select(
        'SELECT text_body FROM draft_documents WHERE project_id = ?',
        [scope],
      ).single['text_body'];
      final reopened = await drafts
          .load(projectId: scope)
          .then<Object?>(
            (row) => row?['text'],
            onError: (Object error, StackTrace _) => error,
          );
      expect(
        [result.phase, liveVersion, liveText],
        [BackupRecoveryPhase.failed, supportedVersion, '当前正文'],
        reason: 'Reopening authoring storage returned $reopened.',
      );
    },
  );
}

List<String> _projectIds(Map<String, Object?> snapshot) =>
    (snapshot['projects'] as List<Object?>)
        .cast<Map<String, Object?>>()
        .map((project) => project['id'] as String)
        .toList();

Future<void> _whenSettingsAreReady(AppSettingsStore settings) async {
  if (settings.isReady) return;
  final ready = Completer<void>();
  void onChange() {
    if (settings.isReady && !ready.isCompleted) ready.complete();
  }

  settings.addListener(onChange);
  await ready.future;
  settings.removeListener(onChange);
}

void _executeSql(String dbPath, String sql) {
  final database = sqlite3.open(dbPath);
  try {
    database.execute(sql);
  } finally {
    database.dispose();
  }
}

class _RejectProjectRemoval extends SqliteAppWorkspaceStorage {
  _RejectProjectRemoval(String dbPath, this.projectId) : super(dbPath: dbPath);

  final String projectId;
  bool rejectRemoval = false;

  @override
  Future<void> deleteProject(String id, Map<String, Object?> data) {
    if (rejectRemoval && id == projectId) {
      return Future<void>.error(
        const FileSystemException('simulated SQLite write failure'),
      );
    }
    return super.deleteProject(id, data);
  }
}

class _CachedDraftStorage extends CachedProjectStorage
    implements AppDraftStorage {
  _CachedDraftStorage(super.delegate);
}

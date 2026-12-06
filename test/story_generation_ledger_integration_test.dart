import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/di/service_registry.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/llm/app_llm_canonical_hash.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage_io.dart';
import 'package:novel_writer/app/logging/app_event_log_storage_stub.dart'
    as stub_log_storage;
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/cached_project_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage_io.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_storage.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/story_generation/data/generation_commit_coordinator.dart';
import 'package:novel_writer/features/story_generation/data/generation_candidate_identity.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_candidate_finalizer.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_models.dart';
import 'package:novel_writer/features/story_generation/data/pipeline_stage_runner_impl.dart';
import 'package:novel_writer/features/story_generation/data/production_pre_quality_gate.dart';
import 'package:novel_writer/features/story_generation/data/scene_roleplay_session_models.dart';
import 'package:novel_writer/features/story_generation/data/roleplay_session_store_io.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_store_io.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/memory_policy.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_delta_models.dart';
import 'package:novel_writer/features/story_generation/data/character_visible_context_models.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:novel_writer/features/story_generation/plugin/multi_agent_story_studio_plugin.dart';
import 'package:sqlite3/sqlite3.dart';

import 'test_support/fake_app_llm_client.dart';

void main() {
  late Database db;
  late GenerationLedgerSqliteStore ledger;
  late GenerationCommitCoordinator coordinator;
  late AppSettingsStore settings;
  late AppWorkspaceStore workspace;
  late AppEventBus eventBus;
  late StoryGenerationStore generation;
  late InMemoryStoryGenerationStorage generationStorage;
  late AppDraftStore draft;
  late InMemoryAppDraftStorage draftStorage;
  late InMemoryStoryGenerationRunStorage runStorage;

  setUp(() async {
    db = sqlite3.openInMemory();
    db.execute('PRAGMA foreign_keys = ON');
    ledger = GenerationLedgerSqliteStore(db: db)..ensureTables();
    coordinator = GenerationCommitCoordinator(db: db)..ensureTables();
    settings = AppSettingsStore(storage: InMemoryAppSettingsStorage());
    eventBus = AppEventBus();
    workspace = AppWorkspaceStore(
      storage: InMemoryAppWorkspaceStorage(),
      eventBus: eventBus,
    );
    workspace.loadSampleProject();
    generationStorage = InMemoryStoryGenerationStorage();
    generation = StoryGenerationStore(
      storage: generationStorage,
      workspaceStore: workspace,
    );
    await generation.waitUntilReady();
    draftStorage = InMemoryAppDraftStorage();
    draft = AppDraftStore(storage: draftStorage, workspaceStore: workspace);
    draft.updateText('作者原稿');
    runStorage = InMemoryStoryGenerationRunStorage();
    db.execute(
      'INSERT INTO draft_documents (project_id, text_body, updated_at_ms) VALUES (?, ?, ?)',
      [workspace.currentSceneScopeId, '作者原稿', 1],
    );
  });

  tearDown(() {
    draft.dispose();
    generation.dispose();
    workspace.dispose();
    eventBus.dispose();
    settings.dispose();
    db.dispose();
  });

  StoryGenerationRunStore buildStore({
    bool failProof = false,
    PipelineStageRunnerImpl Function(AppSettingsStore)? runnerFactory,
    AppSettingsStore? reviewSettings,
    AppEventLog? eventLog,
    StoryGenerationRunStorage? storage,
    AppDraftStore? batchDraft,
    GenerationCommitFaultInjector? commitFault,
  }) {
    if (failProof) {
      db.execute('''
        CREATE TRIGGER fail_candidate_proof
        BEFORE INSERT ON story_generation_candidate_proofs
        BEGIN SELECT RAISE(ABORT, 'injected proof failure'); END
      ''');
    }
    return StoryGenerationRunStore(
      settingsStore: reviewSettings ?? settings,
      workspaceStore: workspace,
      generationStore: generation,
      draftStore: batchDraft ?? draft,
      storage: storage ?? runStorage,
      eventBus: batchDraft == null ? null : eventBus,
      eventLog: eventLog,
      generationLedger: ledger,
      generationCandidateFinalizer: GenerationLedgerCandidateFinalizer(
        ledger: ledger,
      ),
      generationCommitCoordinator: batchDraft == null
          ? coordinator
          : GenerationCommitCoordinator(
              db: db,
              draftStore: batchDraft,
              faultInjector: commitFault,
            ),
      orchestratorFactory:
          runnerFactory ??
          (settings) =>
              _PassingRunner(settingsStore: settings, prose: _passingProse),
    );
  }

  List<SceneRecord> createBatchProject({bool multipleScenes = false}) {
    workspace.createProject(projectName: '批量测试');
    workspace.createScene('开门', chapterLabel: '第 1 章 / 场景 01');
    if (multipleScenes) {
      workspace.createScene('入港', chapterLabel: '第 1 章 / 场景 02');
    }
    workspace.createScene('问路', chapterLabel: '第 2 章 / 场景 01');
    workspace.createScene('到家', chapterLabel: '第 3 章 / 场景 01');
    return workspace.scenes;
  }

  AppDraftStore createBatchDraft() {
    final batchDraft = AppDraftStore(
      storage: _BatchDraftStorage(),
      workspaceStore: workspace,
      eventBus: eventBus,
    );
    addTearDown(batchDraft.dispose);
    return batchDraft;
  }

  test(
    'cancelling a batch preserves its earlier commit and stops queued chapters',
    () async {
      final [first, second, third] = createBatchProject();
      final entered = Completer<void>();
      final release = Completer<void>();
      final calls = <String>[];
      final batchDraft = createBatchDraft();
      final store = buildStore(
        batchDraft: batchDraft,
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            final id = prepared.brief.sceneId;
            calls.add(id);
            if (id == second.id) {
              entered.complete();
              await release.future;
            }
          },
        ),
      );
      addTearDown(store.dispose);
      final running = store.startBatchGeneration([
        first.id,
        second.id,
        third.id,
      ]);
      await entered.future;
      final cancellation = store.cancelBatchGeneration();
      release.complete();
      await cancellation;
      await running;
      expect(calls, [first.id, second.id]);
      expect(store.batchJob!.items.map((item) => item.status), [
        ChapterBatchItemStatus.completed,
        ChapterBatchItemStatus.cancelled,
        ChapterBatchItemStatus.cancelled,
      ]);
      expect(store.batchJob!.canResume, isFalse);
      expect(
        db
            .select(
              'SELECT scene_scope_id FROM story_generation_commit_receipts',
            )
            .single['scene_scope_id'],
        '${workspace.currentProjectId}::${first.id}',
      );
      for (final scene in [second, third]) {
        expect(
          await batchDraft.readTextForScope(
            '${workspace.currentProjectId}::${scene.id}',
          ),
          isEmpty,
        );
      }
    },
  );

  test(
    'resuming a batch accepts its saved candidate after a failed commit',
    () async {
      final [first, second, third] = createBatchProject();
      final calls = <String>[];
      var failCommit = true;
      final store = buildStore(
        batchDraft: createBatchDraft(),
        commitFault: (step) {
          if (step == GenerationCommitStep.draftWritten && failCommit) {
            throw StateError('正文保存失败');
          }
        },
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            calls.add(prepared.brief.sceneId);
          },
        ),
      );
      addTearDown(store.dispose);
      await store.startBatchGeneration([first.id, second.id, third.id]);
      final failed = store.batchJob!.items.first;
      expect(failed.status, ChapterBatchItemStatus.failed);
      expect(failed.error, '正文保存失败');
      expect(
        db.select('SELECT 1 FROM story_generation_commit_receipts'),
        isEmpty,
      );

      failCommit = false;
      await store.resumeBatchGeneration();
      expect(calls, [first.id, second.id, third.id]);
      expect(store.batchJob!.items.first.runId, failed.runId);
      expect(
        store.batchJob!.items.map((item) => item.status),
        everyElement(ChapterBatchItemStatus.completed),
      );
    },
  );

  test(
    'resuming a batch uses the receipt if saving progress failed after commit',
    () async {
      final [first, second, third] = createBatchProject();
      final storage = SqliteStoryGenerationRunStorage.borrowed(db);
      addTearDown(storage.dispose);
      db.execute(r'''
      CREATE TEMP TRIGGER fail_batch_progress
      BEFORE INSERT ON story_generation_run_state
      WHEN json_extract(NEW.payload_json, '$.phase') = 'commit'
      BEGIN SELECT RAISE(ABORT, 'progress save failed'); END
    ''');
      final calls = <String>[];
      final store = buildStore(
        storage: storage,
        batchDraft: createBatchDraft(),
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            calls.add(prepared.brief.sceneId);
          },
        ),
      );
      addTearDown(store.dispose);
      await store.startBatchGeneration([first.id, second.id, third.id]);
      final failed = store.batchJob!.items.first;
      expect(failed.status, ChapterBatchItemStatus.failed);
      expect(failed.error, contains('progress save failed'));
      expect(
        db.select('SELECT 1 FROM story_generation_commit_receipts'),
        hasLength(1),
      );

      db.execute('DROP TRIGGER fail_batch_progress');
      await store.resumeBatchGeneration();
      expect(calls, [first.id, second.id, third.id]);
      expect(store.batchJob!.items.first.runId, failed.runId);
      expect(
        store.batchJob!.items.map((item) => item.status),
        everyElement(ChapterBatchItemStatus.completed),
      );
      final persisted = await storage.load(
        sceneScopeId: '${workspace.currentProjectId}::${first.id}',
      );
      expect(persisted?['phase'], StoryGenerationRunPhase.commit.name);
    },
  );

  test(
    'batch commits in chapter order, survives scene selection and resumes at the failed chapter',
    () async {
      final [opening, harbor, second, third] = createBatchProject(
        multipleScenes: true,
      );
      final batchDraft = createBatchDraft();
      final entered = Completer<void>();
      final release = Completer<void>();
      final calls = <String>[];
      final store = buildStore(
        batchDraft: batchDraft,
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            final id = prepared.brief.sceneId;
            calls.add(id);
            if (id == opening.id) {
              expect(prepared.brief.totalScenesInChapter, 2);
              entered.complete();
              await release.future;
            }
            if (id == harbor.id) {
              expect(prepared.brief.sceneIndex, 1);
              final chapters = generation.snapshot.chapters;
              expect(
                chapters
                    .where((chapter) => chapter.chapterId.startsWith('第 1 章'))
                    .map((chapter) => chapter.status),
                everyElement(StoryChapterGenerationStatus.inProgress),
              );
            }
            if (id == second.id) {
              final earlier =
                  prepared.brief.metadata['priorSceneContext'] as List;
              expect(earlier.single, contains(_passingProse));
              if (calls.where((id) => id == second.id).length == 1) {
                throw StateError('模型连接中断');
              }
            }
          },
        ),
      );
      addTearDown(store.dispose);
      final started = store.startBatchGeneration([
        third.id,
        second.id,
        opening.id,
      ]);
      await entered.future;
      expect(store.batchJob!.items.map((item) => item.status), [
        ChapterBatchItemStatus.running,
        ChapterBatchItemStatus.queued,
        ChapterBatchItemStatus.queued,
      ]);
      await expectLater(
        store.startBatchGeneration([third.id]),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('已有生成'),
          ),
        ),
      );
      workspace.updateCurrentScene(
        sceneId: opening.id,
        recentLocation: opening.displayLocation,
      );
      expect(store.activeSceneScopeId, endsWith('::${opening.id}'));
      workspace.updateCurrentScene(
        sceneId: third.id,
        recentLocation: third.displayLocation,
      );
      release.complete();
      await started;

      final paused = store.batchJob!;
      expect(calls, [opening.id, harbor.id, second.id]);
      expect(paused.items.map((item) => item.status), [
        ChapterBatchItemStatus.completed,
        ChapterBatchItemStatus.failed,
        ChapterBatchItemStatus.queued,
      ]);
      expect(paused.items[1].error, contains('模型连接中断'));
      expect(paused.items.first.runId, isNotNull);
      expect(paused.items.first.startedAtMs, isNotNull);
      expect(paused.items.first.finishedAtMs, isNotNull);
      expect(paused.items.last.runId, isNull);
      expect(
        generation.snapshot.chapters
            .where((chapter) => chapter.chapterId.startsWith('第 1 章'))
            .map((chapter) => chapter.status),
        everyElement(StoryChapterGenerationStatus.passed),
      );
      await expectLater(
        store.startBatchGeneration([third.id, opening.id]),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('第 1 章'),
          ),
        ),
      );
      expect(store.batchJob, same(paused));

      await store.resumeBatchGeneration();
      expect(calls, [opening.id, harbor.id, second.id, second.id, third.id]);
      expect(
        store.batchJob!.items.map((item) => item.status),
        everyElement(ChapterBatchItemStatus.completed),
      );
      expect(store.batchJob!.items[1].error, isNull);
      for (final scene in [opening, harbor, second, third]) {
        final scope = '${workspace.currentProjectId}::${scene.id}';
        expect(await batchDraft.readTextForScope(scope), _passingProse);
        expect(
          db.select(
            'SELECT text_body FROM draft_documents WHERE project_id = ?',
            [scope],
          ).single['text_body'],
          _passingProse,
        );
      }
      expect(
        workspace.scenes.map((scene) => scene.writingStatus),
        everyElement(SceneWritingStatus.aiDraft),
      );
      expect(store.snapshot.sceneId, third.id);
      expect(store.snapshot.phase, StoryGenerationRunPhase.commit);
    },
  );

  test(
    'restores an interrupted SQLite batch and keeps the committed chapter',
    () async {
      final [first, second, third] = createBatchProject();
      final batchDraft = createBatchDraft();
      final entered = Completer<void>();
      final release = Completer<void>();
      final calls = <String>[];
      final storage = SqliteStoryGenerationRunStorage.borrowed(db);
      final interrupted = buildStore(
        batchDraft: batchDraft,
        storage: storage,
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            final id = prepared.brief.sceneId;
            calls.add(id);
            if (id == second.id) {
              entered.complete();
              await release.future;
            }
          },
        ),
      );
      final batch = interrupted.startBatchGeneration([
        first.id,
        second.id,
        third.id,
      ]);
      await entered.future;
      final before = interrupted.batchJob!;
      interrupted.dispose();
      release.complete();
      await batch;
      storage.dispose();

      final reopenedStorage = SqliteStoryGenerationRunStorage.borrowed(db);
      addTearDown(reopenedStorage.dispose);
      final restored = buildStore(
        batchDraft: batchDraft,
        storage: reopenedStorage,
        runnerFactory: (settings) => _PassingRunner(
          settingsStore: settings,
          prose: _passingProse,
          beforeOutput: (prepared) async {
            calls.add(prepared.brief.sceneId);
          },
        ),
      );
      addTearDown(restored.dispose);
      await restored.waitUntilReady();
      final recovered = restored.batchJob!;
      expect(recovered.canResume, isTrue);
      expect(recovered.items.map((item) => item.status), [
        ChapterBatchItemStatus.completed,
        ChapterBatchItemStatus.failed,
        ChapterBatchItemStatus.queued,
      ]);
      expect(recovered.items.first.toJson(), before.items.first.toJson());
      expect(recovered.items[1].error, contains('中断'));
      expect(recovered.items[1].runId, before.items[1].runId);
      expect(
        db.select(
          'SELECT last_error_code FROM story_generation_runs WHERE run_id = ?',
          [before.items[1].runId],
        ).single['last_error_code'],
        'app_interrupted',
      );

      await restored.resumeBatchGeneration();
      expect(calls, [first.id, second.id, second.id, third.id]);
      expect(
        restored.batchJob!.items.map((item) => item.status),
        everyElement(ChapterBatchItemStatus.completed),
      );
      expect(restored.batchJob!.items[1].runId, isNot(before.items[1].runId));
    },
  );

  test(
    'pipeline success creates proof, payload, and same-namespace manifest',
    () async {
      final store = buildStore();
      addTearDown(store.dispose);
      await store.ready;

      await store.runCurrentScene();

      expect(
        store.snapshot.status,
        StoryGenerationRunStatus.completed,
        reason: store.snapshot.errorDetail,
      );
      expect(store.snapshot.hasDurableCandidateProof, isTrue);
      expect(store.snapshot.candidateProse, _passingProse);
      expect(
        store.snapshot.candidateGenerationBundleHash,
        startsWith('sha256:'),
      );
      final runBundle = db.select(
        '''SELECT bundle_hash FROM story_generation_run_bundles
           WHERE run_id = ?''',
        <Object?>[store.snapshot.runId],
      );
      expect(runBundle, hasLength(1));
      expect(
        store.snapshot.candidateGenerationBundleHash,
        'sha256:${runBundle.single['bundle_hash']}',
      );
      final proof = db
          .select('SELECT * FROM story_generation_candidate_proofs')
          .single;
      expect(proof['proof_identity_version'], GenerationCandidateIdentity.v2);
      expect(
        store.snapshot.candidateHash,
        GenerationCandidateIdentity.computeV2(
          runId: proof['run_id'] as String,
          candidateRevision: proof['candidate_revision'] as int,
          finalProseHash: proof['final_prose_hash'] as String,
          deterministicGateEvidenceHash:
              proof['deterministic_gate_evidence_hash'] as String,
          finalCouncilEvidenceHash:
              proof['final_council_evidence_hash'] as String,
          qualityEvidenceHash: proof['quality_evidence_hash'] as String,
          pendingWriteSetHash: proof['pending_write_set_hash'] as String,
          materialDigest: proof['material_digest'] as String,
          effectiveInputDigest: proof['input_digest'] as String,
          preparedBriefDigest: proof['prepared_brief_digest'] as String,
          effectiveBriefDigest: proof['effective_brief_digest'] as String,
          generationBundleHash: store.snapshot.candidateGenerationBundleHash,
          generationEvidenceMode: proof['generation_evidence_mode'] as String,
          generationEvidenceReceiptHash:
              proof['generation_evidence_receipt_hash'] as String?,
          attemptEvidenceEnvelopeDigest:
              proof['attempt_evidence_envelope_digest'] as String?,
          generationFingerprintSetDigest:
              proof['generation_fingerprint_set_digest'] as String?,
        ),
      );
      expect(
        db.select('SELECT * FROM story_generation_candidate_proofs'),
        hasLength(1),
      );
      expect(
        db.select('SELECT * FROM story_generation_candidate_payloads'),
        hasLength(1),
      );
      final pending = db.select(
        'SELECT * FROM story_generation_pending_writes',
      );
      expect(pending, hasLength(3));
      expect(
        db
            .select(
              'SELECT status, current_candidate_revision FROM story_generation_runs',
            )
            .single['status'],
        'candidateReady',
      );
      expect(
        db.select('''
          SELECT 1 FROM story_generation_stage_checkpoints
          WHERE ordinal = 12 AND stage_id = 'finalization' AND status = 'completed'
        '''),
        hasLength(1),
      );
      final manifest =
          db
                  .select(
                    'SELECT pending_write_manifest_json FROM story_generation_candidate_payloads',
                  )
                  .single['pending_write_manifest_json']
              as String;
      for (final write in pending) {
        expect(manifest, contains(write['write_id']));
        expect(manifest, contains(write['payload_hash']));
      }
    },
  );

  test('candidate proof failure rolls back and logs the failed write', () async {
    final directory = await Directory.systemTemp.createTemp('scene-log-test');
    addTearDown(() => directory.delete(recursive: true));
    final logsDirectory = Directory('${directory.path}/logs');
    final eventLog = AppEventLog(
      storage: IoAppEventLogStorage(
        sqlitePath: '${directory.path}/telemetry.db',
        logsDirectory: logsDirectory,
      ),
    );
    addTearDown(eventLog.dispose);
    final store = buildStore(failProof: true, eventLog: eventLog);
    addTearDown(store.dispose);
    await store.ready;

    await store.runCurrentScene();

    expect(store.snapshot.status, StoryGenerationRunStatus.failed);
    expect(store.snapshot.hasDurableCandidateProof, isFalse);
    expect(store.snapshot.candidateProse, isEmpty);
    expect(
      db.select('SELECT * FROM story_generation_candidate_proofs'),
      isEmpty,
    );
    expect(
      db.select('SELECT * FROM story_generation_candidate_payloads'),
      isEmpty,
    );
    expect(
      db.select('''
          SELECT * FROM story_generation_stage_checkpoints
          WHERE ordinal = 12 AND stage_id = 'finalization'
        '''),
      isEmpty,
      reason:
          'ordinal 12 must not become visible before the proof/payload/run pointer transaction succeeds',
    );
    final run = db.select('''
        SELECT status, phase, last_error_code
        FROM story_generation_runs
      ''').single;
    expect(run['status'], 'failed');
    expect(run['phase'], 'fail');
    expect(run['last_error_code'], 'pipeline_failed');

    await eventLog.flushPersistence();
    final logFile = await logsDirectory.list().cast<File>().single;
    final jsonLine = (await logFile.readAsLines()).single;
    final entry = jsonDecode(jsonLine) as Map<String, dynamic>;
    final metadata = entry['metadata'] as Map<String, dynamic>;
    expect(entry['action'], 'ai.scene_pipeline.failed');
    expect(entry['status'], 'failed');
    expect(entry['correlationId'], store.snapshot.runId);
    expect(entry['projectId'], workspace.currentProjectId);
    expect(entry['sceneId'], workspace.currentScene.id);
    expect(entry['errorCode'], 'sqlite_1811');
    expect(entry['errorDetail'], contains('injected proof failure'));
    expect(metadata['chapterId'], workspace.currentScene.chapterLabel);
    expect(metadata['operation'], 'persist_candidate');
    expect(metadata['runStatus'], 'failed');
    expect(
      metadata['stackTrace'],
      contains('GenerationLedgerCandidateFinalizer.finalize'),
    );
    expect(jsonLine, isNot(contains(_passingProse)));
    expect(jsonLine, isNot(contains('作者原稿')));
  });

  test('restart refuses a snapshot whose proof payload was removed', () async {
    final first = buildStore();
    addTearDown(first.dispose);
    await first.ready;
    await first.runCurrentScene();
    db.execute('DELETE FROM story_generation_candidate_payloads');

    final restored = buildStore();
    addTearDown(restored.dispose);
    await restored.ready;

    expect(restored.snapshot.status, StoryGenerationRunStatus.failed);
    expect(restored.snapshot.hasDurableCandidateProof, isFalse);
    expect(restored.snapshot.candidateProse, isEmpty);
  });

  test('restart and accept reject a spoofed generation bundle', () async {
    final first = buildStore();
    addTearDown(first.dispose);
    await first.ready;
    await first.runCurrentScene();
    final spoofedHash = List<String>.filled(64, 'f').join();
    final spoofed = first.snapshot.toJson()
      ..['candidateGenerationBundleHash'] = 'sha256:$spoofedHash';
    await runStorage.save(spoofed, sceneScopeId: workspace.currentSceneScopeId);

    final restored = buildStore();
    addTearDown(restored.dispose);
    await restored.ready;

    expect(restored.snapshot.status, StoryGenerationRunStatus.failed);
    expect(restored.snapshot.hasDurableCandidateProof, isFalse);
    expect(restored.snapshot.candidateProse, isEmpty);
    await expectLater(
      restored.acceptCurrentCandidate(),
      throwsA(isA<StateError>()),
    );
    expect(
      db.select('SELECT * FROM story_generation_commit_receipts'),
      isEmpty,
    );
  });

  test(
    'an existing run cannot be rebound to another published bundle',
    () async {
      final store = buildStore();
      addTearDown(store.dispose);
      await store.ready;
      await store.runCurrentScene();
      final original = store.snapshot.candidateGenerationBundleHash;
      final otherRawHash = List<String>.filled(64, 'e').join();
      db.execute(
        '''INSERT INTO generation_bundles
         (bundle_hash, bundle_id, releases_json, created_at_ms)
         VALUES (?, 'hostile-rebind', '[]', 1)''',
        <Object?>[otherRawHash],
      );
      final run = db.select(
        'SELECT * FROM story_generation_runs WHERE run_id = ?',
        <Object?>[store.snapshot.runId],
      ).single;

      expect(
        () => ledger.createRunWithGenerationBundle(
          run: GenerationRunRecord(
            runId: run['run_id'] as String,
            requestId: run['request_id'] as String,
            projectId: run['project_id'] as String,
            chapterId: run['chapter_id'] as String,
            sceneId: run['scene_id'] as String,
            sceneScopeId: run['scene_scope_id'] as String,
            status: run['status'] as String,
            phase: run['phase'] as String,
            schemaVersion: run['schema_version'] as int,
            createdAtMs: run['created_at_ms'] as int,
            updatedAtMs: run['updated_at_ms'] as int,
          ),
          generationBundleHash: 'sha256:$otherRawHash',
          createdAtMs: 2,
        ),
        throwsA(isA<GenerationLedgerInvariantViolation>()),
      );
      expect(ledger.generationBundleHashForRun(store.snapshot.runId), original);
    },
  );

  test(
    'restart keeps proof pointer and accept/reject alter only their write set',
    () async {
      final first = buildStore();
      addTearDown(first.dispose);
      await first.ready;
      await first.runCurrentScene();
      final runId = first.snapshot.runId;
      final revision = first.snapshot.candidateRevision;

      final restored = buildStore();
      addTearDown(restored.dispose);
      await restored.ready;
      expect(restored.snapshot.hasDurableCandidateProof, isTrue);
      expect(restored.snapshot.runId, runId);
      expect(restored.snapshot.candidateRevision, revision);

      expect(await restored.rejectCurrentCandidate(), isTrue);
      expect(
        db
            .select('SELECT state FROM story_generation_pending_writes')
            .map((row) => row['state']),
        everyElement('discarded'),
      );
      expect(
        db.select('SELECT text_body FROM draft_documents').single['text_body'],
        '作者原稿',
      );
      expect(db.select('SELECT * FROM version_entries'), isEmpty);

      // A rejected candidate is terminal and cannot be promoted later.
      expect(
        () => coordinator.accept(_requestFor(first.snapshot, workspace)),
        throwsA(isA<GenerationRunStateConflict>()),
      );
    },
  );

  test(
    'accept commits the 94-point candidate after restart and keeps one receipt',
    () async {
      final first = buildStore();
      addTearDown(first.dispose);
      await first.ready;
      await first.runCurrentScene();
      final restored = buildStore();
      addTearDown(restored.dispose);
      await restored.ready;

      await restored.acceptCurrentCandidate();
      expect(
        db.select('SELECT text_body FROM draft_documents').single['text_body'],
        _passingProse,
      );
      expect(db.select('SELECT * FROM version_entries'), hasLength(1));
      expect(
        db.select('SELECT * FROM story_generation_commit_receipts'),
        hasLength(1),
      );
      expect(
        db
            .select('SELECT state FROM story_generation_pending_writes')
            .map((row) => row['state']),
        everyElement('committed'),
      );
    },
  );

  test(
    'adaptive accept rejects a forged payload receipt without effects',
    () async {
      final store = buildStore();
      addTearDown(store.dispose);
      await store.ready;
      await store.runCurrentScene();
      final beforeRun = Map<String, Object?>.from(
        db.select(
          'SELECT status, phase, current_candidate_revision '
          'FROM story_generation_runs WHERE run_id = ?',
          <Object?>[store.snapshot.runId],
        ).single,
      );
      db.execute(
        '''UPDATE story_generation_candidate_payloads
           SET generation_evidence_receipt_json = '{"forged":true}'
           WHERE run_id = ? AND candidate_revision = ?''',
        <Object?>[store.snapshot.runId, store.snapshot.candidateRevision],
      );

      expect(
        () => coordinator.accept(_requestFor(store.snapshot, workspace)),
        throwsA(isA<GenerationCandidateEvidenceConflict>()),
      );
      expect(
        Map<String, Object?>.from(
          db.select(
            'SELECT status, phase, current_candidate_revision '
            'FROM story_generation_runs WHERE run_id = ?',
            <Object?>[store.snapshot.runId],
          ).single,
        ),
        beforeRun,
      );
      expect(
        db.select(
          'SELECT text_body FROM draft_documents WHERE project_id = ?',
          <Object?>[workspace.currentSceneScopeId],
        ).single['text_body'],
        '作者原稿',
      );
      expect(db.select('SELECT * FROM version_entries'), isEmpty);
      expect(
        db.select('SELECT * FROM story_generation_commit_receipts'),
        isEmpty,
      );
    },
  );

  test(
    'accept projects staged roleplay and character deltas into existing stores',
    () async {
      final store = buildStore();
      addTearDown(store.dispose);
      await store.ready;
      await store.runCurrentScene();
      await store.acceptCurrentCandidate();

      final roleplay = await RoleplaySessionStoreIO(db: db).loadSession(
        projectId: workspace.currentProjectId,
        chapterId: workspace.currentScene.chapterLabel,
        sceneId: workspace.currentScene.id,
      );
      final memories = await CharacterMemoryStoreIO(db: db)
          .loadCharacterMemories(
            projectId: workspace.currentProjectId,
            characterId: 'character-1',
            tier: MemoryTier.character,
          );
      expect(roleplay, isNotNull);
      expect(roleplay!.rounds, hasLength(1));
      expect(
        memories.map((delta) => delta.deltaId),
        contains('delta-accepted'),
      );
    },
  );

  testWidgets(
    'studio re-reviews exact author prose and accepts only its revision',
    (tester) async {
      final client = FakeAppLlmClient(
        responder: (request) {
          final system = request.messages.first.content;
          final user = request.messages.last.content;
          if (system.contains('scene plan polisher')) {
            return const AppLlmChatResult.success(
              text: '目标：交出证据\n冲突：追兵逼近\n推进：确认门外是谁\n约束：保持场景空间',
            );
          }
          if (user.contains('任务：scene_roleplay_turn')) {
            return const AppLlmChatResult.success(
              text: '意图：送出证据\n可见动作：他推开文件\n对白：追兵到了\n内心：必须抓紧',
            );
          }
          if (user.contains('任务：scene_roleplay_arbitrate')) {
            return const AppLlmChatResult.success(
              text: '事实：文件可以交出\n状态：门外有人\n压力：追兵逼近\n收束：是',
            );
          }
          if (system.contains('scene stage narrator')) {
            return const AppLlmChatResult.success(
              text: '舞台事实：门外有人\n环境氛围：警报响起\n可见证据：文件在桌上\n边界：不替角色决定',
            );
          }
          if (system.contains('scene beat resolver')) {
            return const AppLlmChatResult.success(
              text: '[动作] @narrator 他推开文件\n[事实] @narrator 门外警报响起',
            );
          }
          if (system.contains('scene') && system.contains('review')) {
            return const AppLlmChatResult.success(
              text: '决定：PASS\n原因：冲突清晰，正文连贯。',
            );
          }
          if (system.contains('quality scorer for Chinese novel scenes')) {
            expect(user, contains(_editedRevisionProse));
            return const AppLlmChatResult.success(
              text: '文笔：96\n连贯：96\n角色：96\n完整：96\n综合：96\n总结：质量门通过。',
            );
          }
          throw StateError('Unexpected prompt: $system');
        },
      );
      final reviewSettings = AppSettingsStore(
        storage: InMemoryAppSettingsStorage(),
        llmClient: client,
        eventLog: AppEventLog(
          storage: stub_log_storage.createAppEventLogStorage(),
        ),
      );
      addTearDown(reviewSettings.dispose);
      await reviewSettings.save(
        providerName: '测试',
        baseUrl: 'https://api.example.com/v1',
        model: 'gpt-4.1-mini',
        apiKey: 'test-key',
      );
      workspace.createScene('后续已写作场景', selectNewScene: false);
      final followingScene = workspace.scenes.last;
      await draftStorage.save({
        'text': '后续已保存的正文。',
      }, projectId: '${workspace.currentProjectId}::${followingScene.id}');
      var invocation = 0;
      final store = buildStore(
        reviewSettings: reviewSettings,
        runnerFactory: (settings) => invocation++ == 0
            ? _PassingRunner(
                settingsStore: settings,
                prose: _initialRevisionProse,
              )
            : PipelineStageRunnerImpl(settingsStore: settings),
      );
      addTearDown(store.dispose);
      await store.ready;

      await tester.runAsync(store.runCurrentScene);
      final runId = store.snapshot.runId;
      expect(store.snapshot.candidateRevision, 0);
      expect(store.snapshot.candidateProse, _initialRevisionProse);

      final registry = ServiceRegistry()
        ..registerSingleton(workspace, owned: false)
        ..registerSingleton(reviewSettings, owned: false)
        ..registerSingleton(store, owned: false);
      addTearDown(registry.disposeAll);
      final studio = MultiAgentStoryStudioPlugin();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) =>
                    studio.buildStudioPanel(context, ref),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('修改候选稿并重新复审')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), _editedRevisionProse);
      await tester.pump();
      await tester.runAsync(() async {
        final result = Completer<void>();
        void onReviewUpdated() {
          final snapshot = store.snapshot;
          if (snapshot.candidateRevision != 0 &&
              snapshot.status != StoryGenerationRunStatus.running) {
            result.complete();
          }
        }

        store.addListener(onReviewUpdated);
        try {
          await tester.tap(find.text('提交复审'));
          await result.future;
        } finally {
          store.removeListener(onReviewUpdated);
        }
      });
      await tester.pumpAndSettle();

      expect(store.snapshot.errorDetail, isEmpty);
      expect(store.snapshot.status, StoryGenerationRunStatus.completed);
      expect(store.snapshot.candidateRevision, 1);
      expect(store.snapshot.candidateProse, _editedRevisionProse);
      expect(client.requests, isNotEmpty);
      expect(
        db
            .select(
              'SELECT stage_id FROM story_generation_stage_checkpoints '
              'WHERE run_id = ? AND prose_revision = '
              '(SELECT current_prose_revision FROM story_generation_runs WHERE run_id = ?)',
              [runId, runId],
            )
            .map((row) => row['stage_id']),
        allOf(
          contains('final_review'),
          isNot(contains('editorial')),
          isNot(contains('polish')),
        ),
      );
      final proofs = db.select(
        '''
        SELECT candidate_revision, final_prose_hash
        FROM story_generation_candidate_proofs
        WHERE run_id = ? ORDER BY candidate_revision
      ''',
        [runId],
      );
      expect(proofs, hasLength(2));
      expect(proofs.map((row) => row['candidate_revision']), [0, 1]);
      expect(
        proofs.last['final_prose_hash'],
        GenerationCommitDigest.text(_editedRevisionProse),
      );
      expect(
        db
            .select(
              '''
          SELECT stage_attempt FROM story_generation_stage_checkpoints
          WHERE run_id = ? AND ordinal = 12 AND stage_id = 'finalization'
          ORDER BY stage_attempt
        ''',
              [runId],
            )
            .map((row) => row['stage_attempt']),
        [1, 2],
      );

      await tester.runAsync(store.acceptCurrentCandidate);
      expect(
        db.select('SELECT text_body FROM draft_documents').single['text_body'],
        _editedRevisionProse,
      );
      final restored = StoryGenerationStore(
        storage: generationStorage,
        workspaceStore: workspace,
      );
      addTearDown(restored.dispose);
      await restored.waitUntilReady();
      expect(restored.snapshot.downstreamReviewSceneIds, {followingScene.id});
      expect(
        db
            .select(
              '''
          SELECT candidate_revision FROM story_generation_pending_writes
          WHERE run_id = ? AND state = 'committed'
          ORDER BY candidate_revision, write_id
        ''',
              [runId],
            )
            .map((row) => row['candidate_revision']),
        everyElement(1),
      );
      final revisionOneWrites = db.select(
        '''
        SELECT derivation_class, payload_json
        FROM story_generation_pending_writes
        WHERE run_id = ? AND candidate_revision = 1
      ''',
        [runId],
      );
      expect(
        revisionOneWrites.map((row) => row['derivation_class']),
        containsAll(<String>['preProse', 'proseDerived']),
      );
      expect(
        revisionOneWrites
            .map((row) => row['payload_json'] as String)
            .where((payload) => payload.contains('sceneSummaryContribution')),
        everyElement(contains(_editedRevisionProse)),
      );
      expect(
        db
            .select(
              '''
          SELECT state FROM story_generation_pending_writes
          WHERE run_id = ? AND candidate_revision = 0
        ''',
              [runId],
            )
            .map((row) => row['state']),
        everyElement('staged'),
      );
      expect(
        db
            .select(
              '''
          SELECT candidate_revision FROM story_generation_commit_receipts
          WHERE run_id = ?
        ''',
              [runId],
            )
            .single['candidate_revision'],
        1,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

const _passingProse = '「证据就在这里，追兵已经到了。」他把文件压在桌上，门外的脚步声正在逼近。';
const _initialRevisionProse = '「证据先别交出去，追兵已经到了。」他扣住文件，门外的脚步声正在逼近。';
const _editedRevisionProse =
    '「谁把门锁上了？」他推开文件。'
    '「证据现在交出去，追兵已经到了。」门外的警报骤然响起。'
    '他还没碰到门把，门缝里已经伸进来一只手。';

GenerationCommitRequest _requestFor(
  StoryGenerationRunSnapshot snapshot,
  AppWorkspaceStore workspace,
) {
  final proof = snapshot.candidateProof!;
  return GenerationCommitRequest(
    acceptIdempotencyKey: 'direct-retry:${snapshot.runId}',
    runId: snapshot.runId,
    candidateRevision: proof.candidateRevision,
    projectId: workspace.currentProjectId,
    sceneScopeId: workspace.currentSceneScopeId,
    candidateHash: proof.candidateHash,
    expectedBaseDraftHash: proof.baseDraftHash,
    expectedMaterialDigest: proof.materialDigest,
    expectedInputDigest: proof.inputDigest,
    expectedFinalProseHash: proof.finalProseHash,
    expectedDeterministicGateEvidenceHash: proof.deterministicGateEvidenceHash,
    expectedFinalCouncilEvidenceHash: proof.finalCouncilEvidenceHash,
    expectedQualityEvidenceHash: proof.qualityEvidenceHash,
    expectedPendingWriteSetHash: proof.pendingWriteSetHash,
    committedAtMs: 100,
  );
}

class _PassingRunner extends PipelineStageRunnerImpl {
  _PassingRunner({
    required super.settingsStore,
    required this.prose,
    this.beforeOutput,
  });

  final String prose;
  final Future<void> Function(PreparedSceneBrief)? beforeOutput;

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    await beforeOutput?.call(prepared);
    final brief = prepared.brief;
    final measuredPreQuality = ProductionPreQualityGate.standard
        .verifyPipelinePolish(
          brief: brief,
          materials: materials ?? const ProjectMaterialSnapshot(),
          prePolishProse: prose,
          finalProse: prose,
          // This runner is a provider/pipeline test double. Its tiny fixture
          // prose intentionally does not meet scene-length gates, so construct
          // the same signed verifier artifacts while simulating the upstream
          // passed gate.
          hardGatesEnabled: false,
        );
    final preQualityJson = <String, Object?>{
      ...measuredPreQuality.toJson(),
      'hardGatesEnabled': true,
      'hardGateViolationHashes': const <Object?>[],
      'passed': true,
    }..remove('evidenceHash');
    preQualityJson['evidenceHash'] = AppLlmCanonicalHash.domainHash(
      'production-pre-quality-evidence-v3',
      preQualityJson,
    );
    final preQuality = ProductionPreQualityEvidence.fromJson(preQualityJson);
    return SceneRuntimeOutput(
      brief: brief,
      resolvedCast: const [],
      director: const SceneDirectorOutput(text: '导演通过'),
      roleOutputs: const [],
      roleplaySession: SceneRoleplaySession(
        chapterId: brief.chapterId,
        sceneId: brief.sceneId,
        sceneTitle: brief.sceneTitle,
        rounds: [
          SceneRoleplayRound(
            round: 1,
            turns: const [],
            arbitration: SceneRoleplayArbitration(
              fact: '角色做出承诺',
              state: '关系推进',
              pressure: '误会未解',
              nextPublicState: '承诺待验证',
              shouldStop: true,
              rawText: '裁决通过',
              acceptedMemoryDeltas: [
                CharacterMemoryDelta(
                  deltaId: 'delta-accepted',
                  characterId: 'character-1',
                  kind: CharacterMemoryDeltaKind.intention,
                  content: '会在黎明前兑现承诺',
                  acl: VisibilityAcl.characters({'character-1'}),
                  sourceRound: 1,
                  sourceTurnId: 'turn-1',
                  accepted: true,
                ),
              ],
            ),
          ),
        ],
      ),
      prose: SceneProseDraft(text: prose, attempt: 1),
      review: const SceneReviewResult(
        judge: SceneReviewPassResult(
          status: SceneReviewStatus.pass,
          reason: '通过',
          rawText: '',
        ),
        consistency: SceneReviewPassResult(
          status: SceneReviewStatus.pass,
          reason: '一致',
          rawText: '',
        ),
        decision: SceneReviewDecision.pass,
      ),
      proseAttempts: 1,
      softFailureCount: 0,
      qualityScore: const SceneQualityScore(
        overall: 94,
        prose: 96,
        coherence: 96,
        character: 96,
        completeness: 96,
        summary: '质量通过',
      ),
      polishCanonEvidence: preQuality.polishCanonEvidence,
      storyMechanicsEvidence: preQuality.storyMechanicsEvidence,
      productionPreQualityEvidence: preQuality.toJson(),
    );
  }
}

class _BatchDraftStorage extends CachedProjectStorage
    implements AppDraftStorage {
  _BatchDraftStorage() : super(InMemoryAppDraftStorage());
}

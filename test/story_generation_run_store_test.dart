import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/llm/app_llm_client.dart';
import 'package:novel_writer/app/rag/hybrid_retriever.dart';
import 'package:novel_writer/app/events/app_domain_events.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_storage_io.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_authoring_storage_io_support.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_storage_io.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/authoring_db_schema.dart';
import 'package:novel_writer/app/state/db_schema_manager.dart';
import 'package:novel_writer/app/state/story_generation_run_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage_io.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_storage.dart';
import 'package:novel_writer/app/state/story_generation_storage_io.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/state/story_outline_storage.dart';
import 'package:novel_writer/app/state/story_outline_store.dart';
import 'package:novel_writer/features/import_export/data/external_document_importer.dart';
import 'package:novel_writer/features/story_generation/data/character_consistency_verifier.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_delta_models.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_store.dart';
import 'package:novel_writer/features/story_generation/data/dynamic_role_agent_runner.dart';
import 'package:novel_writer/features/story_generation/data/generation_commit_coordinator.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_digest.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_candidate_finalizer.dart';
import 'package:novel_writer/features/story_generation/data/generation_material_manifest_repository.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/memory_policy.dart';
import 'package:novel_writer/features/story_generation/data/character_visible_context_models.dart';
import 'package:novel_writer/features/story_generation/data/pipeline_stage_runner_impl.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_models.dart';
import 'package:novel_writer/features/story_generation/data/scene_pipeline_models.dart'
    show SceneTaskCard;

import 'test_support/legacy_generation_candidate_seed.dart';
import 'package:novel_writer/features/story_generation/data/story_memory_storage.dart';
import 'package:novel_writer/features/story_generation/data/story_memory_storage_io.dart';
import 'package:novel_writer/features/story_generation/domain/outline_plan_models.dart';
import 'package:novel_writer/features/story_generation/domain/memory_models.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:novel_writer/features/story_generation/domain/story_pipeline_interfaces.dart';
import 'package:novel_writer/features/review_tasks/data/review_task_storage.dart';
import 'package:novel_writer/features/review_tasks/data/review_task_store.dart';
import 'package:novel_writer/features/review_tasks/domain/review_task_models.dart';
import 'package:sqlite3/sqlite3.dart';

import 'test_support/checkpoint_recovery_provider.dart';
import 'test_support/fake_app_llm_client.dart';

void main() {
  group('StoryGenerationRunSnapshot lifecycle phase', () {
    test(
      'persists and restores the PRD workflow phase separately from status',
      () {
        const snapshot = StoryGenerationRunSnapshot(
          status: StoryGenerationRunStatus.completed,
          phase: StoryGenerationRunPhase.feedback,
          sceneId: 'scene-1',
          sceneLabel: 'Project / Scene',
          headline: 'headline',
          summary: 'summary',
          stageSummary: 'stage',
        );

        final json = snapshot.toJson();
        expect(json['status'], StoryGenerationRunStatus.completed.name);
        expect(json['phase'], StoryGenerationRunPhase.feedback.name);

        final restored = StoryGenerationRunSnapshot.fromJson(json);
        expect(restored.status, StoryGenerationRunStatus.completed);
        expect(restored.phase, StoryGenerationRunPhase.feedback);
      },
    );

    test('validates PRD workflow phase transitions', () {
      expect(
        StoryGenerationRunPhaseTransitions.validate(
          StoryGenerationRunPhase.draft,
          StoryGenerationRunPhase.feedback,
        ).accepted,
        isFalse,
      );
      expect(
        StoryGenerationRunPhaseTransitions.validate(
          StoryGenerationRunPhase.feedback,
          StoryGenerationRunPhase.check,
        ).accepted,
        isTrue,
      );
      expect(
        StoryGenerationRunPhaseTransitions.validate(
          StoryGenerationRunPhase.cancel,
          StoryGenerationRunPhase.resume,
        ).accepted,
        isFalse,
      );
    });
  });

  group('StoryGenerationRunStore scene state persistence', () {
    late AppSettingsStore settingsStore;
    late AppWorkspaceStore workspaceStore;
    late StoryGenerationStore generationStore;

    setUp(() async {
      settingsStore = AppSettingsStore(storage: InMemoryAppSettingsStorage());
      workspaceStore = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      generationStore = StoryGenerationStore(
        storage: InMemoryStoryGenerationStorage(),
        workspaceStore: workspaceStore,
      );
      await generationStore.waitUntilReady();
    });

    tearDown(() {
      generationStore.dispose();
      workspaceStore.dispose();
      settingsStore.dispose();
    });

    test(
      'logs the director exception before failure-state persistence throws',
      () async {
        workspaceStore.loadSampleProject();
        final logStorage = _RecordingEventLogStorage();
        final runStorage = _FailingStoryGenerationRunStorage(
          failOnStatus: StoryGenerationRunStatus.failed,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: runStorage,
          eventLog: AppEventLog(storage: logStorage),
          orchestratorFactory: (_) => PipelineStageRunnerImpl(
            settingsStore: settingsStore,
            directorOrchestrator: _MalformedDirector(),
          ),
        );
        addTearDown(runStore.dispose);
        await runStore.ready;

        await expectLater(
          runStore.runCurrentScene(),
          throwsA(same(runStorage.error)),
        );

        expect(runStore.snapshot.status, StoryGenerationRunStatus.running);
        expect(runStore.snapshot.hasDurableCandidateProof, isFalse);
        expect(logStorage.entries, hasLength(2));
        final [entry, terminalWrite] = logStorage.entries;
        expect(entry.action, 'ai.scene_pipeline.failed');
        expect(entry.status, AppEventLogStatus.failed);
        expect(entry.correlationId, runStore.snapshot.runId);
        expect(entry.projectId, workspaceStore.currentProjectId);
        expect(entry.sceneId, workspaceStore.currentScene.id);
        expect(entry.errorCode, 'invalid_format');
        expect(entry.metadata['operation'], 'execute_pipeline');
        expect(entry.metadata['stageId'], 'director');
        expect(
          entry.metadata['chapterId'],
          workspaceStore.currentScene.chapterOnlyLabel,
        );
        expect(
          entry.metadata['sceneScopeId'],
          workspaceStore.currentSceneScopeId,
        );
        expect(entry.metadata['exceptionType'], 'FormatException');
        expect(
          entry.metadata['stackTrace'],
          contains('_MalformedDirector.run'),
        );
        expect(
          jsonEncode(entry.toJson()),
          isNot(contains('PRIVATE_SCENE_CONTENT')),
        );
        expect(terminalWrite.correlationId, entry.correlationId);
        expect(terminalWrite.errorCode, 'persist_terminal_snapshot_failed');
        expect(
          terminalWrite.metadata['operation'],
          'persist_terminal_snapshot',
        );
        expect(
          terminalWrite.metadata['stackTrace'],
          contains('_FailingStoryGenerationRunStorage.save'),
        );
      },
    );

    test(
      'resumes a failed run from the ledger after reopening the scene',
      () async {
        workspaceStore.loadSampleProject();
        final db = sqlite3.openInMemory();
        addTearDown(db.dispose);
        DatabaseSchemaManager(
          migrations: authoringSchemaMigrations,
        ).ensureSchema(db);
        final ledger = GenerationLedgerSqliteStore(db: db);
        final storage = InMemoryStoryGenerationRunStorage();

        StoryGenerationRunStore openRunStore() => StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: storage,
          generationLedger: ledger,
          generationCandidateFinalizer: GenerationLedgerCandidateFinalizer(
            ledger: ledger,
          ),
          orchestratorFactory: (_) => PipelineStageRunnerImpl(
            settingsStore: settingsStore,
            directorOrchestrator: _MalformedDirector(),
          ),
        );

        final first = openRunStore();
        addTearDown(first.dispose);
        await first.ready;
        await first.runCurrentScene();
        expect(first.snapshot.status, StoryGenerationRunStatus.failed);
        final runId = first.snapshot.runId;
        expect(ledger.loadStageCheckpoints(runId: runId), isNotEmpty);
        expect(first.snapshot.toJson().containsKey('checkpoints'), isFalse);

        final reopened = openRunStore();
        addTearDown(reopened.dispose);
        await reopened.ready;
        await reopened.runCurrentScene();

        expect(reopened.snapshot.status, StoryGenerationRunStatus.failed);
        expect(reopened.snapshot.runId, runId);
        expect(
          db.select('SELECT run_id FROM story_generation_runs'),
          hasLength(1),
        );
      },
    );

    test('passes current project materials into every pipeline run', () async {
      workspaceStore.loadSampleProject();
      final orchestrator = _ControlledOrchestrator(
        settingsStore: settingsStore,
      );
      final runStore = StoryGenerationRunStore(
        settingsStore: settingsStore,
        workspaceStore: workspaceStore,
        generationStore: generationStore,
        storage: InMemoryStoryGenerationRunStorage(),
        orchestratorFactory: (_) => orchestrator,
      );
      addTearDown(runStore.dispose);
      await runStore.waitUntilReady();

      final runFuture = runStore.runCurrentScene();
      await orchestrator.started.future;

      expect(orchestrator.receivedMaterials, isNotNull);
      expect(orchestrator.receivedMaterials!.worldFacts, isNotEmpty);
      expect(orchestrator.receivedMaterials!.characterProfiles, isNotEmpty);
      expect(orchestrator.receivedMaterials!.sceneSummaries, isNotEmpty);

      orchestrator.release.complete();
      await runFuture;
    });

    test(
      'formal first scene passes an explicit empty continuity ledger',
      () async {
        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) => orchestrator,
          allowLocalOnlyFallback: false,
          formalEvaluation: true,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await orchestrator.started.future;

        expect(
          orchestrator.receivedBrief!.metadata,
          containsPair('continuityLedger', isEmpty),
        );

        orchestrator.release.complete();
        await runFuture;
      },
    );

    test(
      'reloads committed prior-scene continuity into brief and materials',
      () async {
        workspaceStore.loadSampleProject();
        final db = sqlite3.openInMemory();
        addTearDown(db.dispose);
        DatabaseSchemaManager(
          migrations: authoringSchemaMigrations,
        ).ensureSchema(db);
        final ledger = GenerationLedgerSqliteStore(db: db)..ensureTables();
        final currentScene = workspaceStore.currentScene;
        final priorScene = workspaceStore.scenes.first;
        expect(priorScene.id, isNot(currentScene.id));
        _commitPriorContinuity(
          ledger: ledger,
          db: db,
          projectId: workspaceStore.currentProjectId,
          chapterId: priorScene.chapterLabel,
          sceneId: priorScene.id,
          sourceSceneId: '${priorScene.chapterLabel}/${priorScene.id}',
        );
        final draftStorage = InMemoryAppDraftStorage();
        await draftStorage.save({
          'text': '柳溪取得证据手机。',
        }, projectId: '${workspaceStore.currentProjectId}::${priorScene.id}');
        final drafts = AppDraftStore(
          storage: draftStorage,
          workspaceStore: workspaceStore,
        );
        addTearDown(drafts.dispose);

        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          generationLedger: ledger,
          draftStore: drafts,
          orchestratorFactory: (_) => orchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await orchestrator.started.future;

        final rawLedger =
            orchestrator.receivedBrief!.metadata['continuityLedger'] as List;
        expect(rawLedger, hasLength(1));
        expect((rawLedger.single as Map)['entityId'], 'evidence-phone');
        expect((rawLedger.single as Map)['holder'], 'character-liuxi');
        expect(
          orchestrator.receivedBrief!.metadata['revisedPriorSceneIds'],
          isEmpty,
        );
        expect(
          orchestrator.receivedMaterials!.acceptedStates,
          containsAll([
            contains('柳溪取得证据手机。'),
            contains(
              '[连续性状态] evidence-phone（证据手机/手机）'
              '持有人：character-liuxi；地点：蓝色柜机；状态：held',
            ),
          ]),
        );

        orchestrator.release.complete();
        await runFuture;
      },
    );

    test(
      'uses saved author prose and drops superseded continuity in the next brief',
      () async {
        workspaceStore.loadSampleProject();
        final db = sqlite3.openInMemory();
        addTearDown(db.dispose);
        DatabaseSchemaManager(
          migrations: authoringSchemaMigrations,
        ).ensureSchema(db);
        final ledger = GenerationLedgerSqliteStore(db: db)..ensureTables();
        final current = workspaceStore.currentScene;
        final prior = workspaceStore.scenes.first;
        final projectId = workspaceStore.currentProjectId;
        _commitPriorContinuity(
          ledger: ledger,
          db: db,
          projectId: projectId,
          chapterId: prior.chapterLabel,
          sceneId: prior.id,
          sourceSceneId: '${prior.chapterLabel}/${prior.id}',
        );
        final planned = workspaceStore.characters.first;
        final plannedWorld = workspaceStore.worldNodes.first;
        final newHolder = workspaceStore.createCharacter(name: '方微');
        final linked = workspaceStore.createCharacter(name: '陈岭');
        final inCurrentDraft = workspaceStore.createCharacter(name: '卢明');
        workspaceStore.setCharacterSceneLinked(
          characterId: linked.id,
          sceneId: current.id,
          linked: true,
        );
        final newWorld = workspaceStore.createWorldNode(title: '北站储物柜')!;
        final outline = StoryOutlineStore(
          storage: InMemoryStoryOutlineStorage(),
          workspaceStore: workspaceStore,
        );
        addTearDown(outline.dispose);
        outline.replaceSnapshot(
          StoryOutlineSnapshot(
            projectId: projectId,
            executablePlan: NovelPlan(
              id: 'plan',
              projectId: projectId,
              title: '试写计划',
              premise: '接续证据手机的去向',
              chapters: [
                ChapterPlan(
                  id: 'chapter',
                  novelPlanId: 'plan',
                  title: '本章',
                  summary: current.summary,
                  scenes: [
                    ScenePlan(
                      id: current.id,
                      chapterPlanId: 'chapter',
                      title: current.title,
                      summary: current.summary,
                      povCharacterId: planned.id,
                      castIds: [planned.id],
                      worldNodeIds: [plannedWorld.id],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        const revisedProse = '方微从北站储物柜取走证据手机，贴身保管。';
        final drafts = InMemoryAppDraftStorage();
        await drafts.save({
          'text': revisedProse,
        }, projectId: '$projectId::${prior.id}');
        await drafts.save({
          'text': '卢明向外看了一眼。',
        }, projectId: '$projectId::${current.id}');
        final draftStore = AppDraftStore(
          storage: drafts,
          workspaceStore: workspaceStore,
        );
        addTearDown(draftStore.dispose);
        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          outlineStore: outline,
          draftStore: draftStore,
          storage: InMemoryStoryGenerationRunStorage(),
          generationLedger: ledger,
          orchestratorFactory: (_) => orchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await orchestrator.started.future;
        orchestrator.release.complete();
        await runFuture;

        final brief = orchestrator.receivedBrief!;
        expect(brief.cast.first.characterId, planned.id);
        expect(
          brief.cast.map((member) => member.characterId),
          containsAll([newHolder.id, linked.id, inCurrentDraft.id]),
        );
        expect(brief.worldNodeIds, containsAll([plannedWorld.id, newWorld.id]));
        expect(brief.metadata['revisedPriorSceneIds'], [prior.id]);
        expect(brief.metadata['continuityLedger'], isEmpty);
        expect(
          orchestrator.receivedMaterials!.acceptedStates,
          contains(contains(revisedProse)),
        );
        expect(
          orchestrator.receivedMaterials!.acceptedStates.join(),
          isNot(contains('character-liuxi')),
        );
      },
    );

    test(
      'formal harness can inject the authoritative lifecycle run ID',
      () async {
        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          lifecycleRunIdFactory: (_) => 'eval-attempt-authority-1',
          orchestratorFactory: (_) => orchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await orchestrator.started.future;
        expect(runStore.snapshot.runId, 'eval-attempt-authority-1');
        orchestrator.release.complete();
        await runFuture;
      },
    );

    test(
      'persists typed pipeline terminal states instead of flattening to failed',
      () async {
        final cases =
            <
              ({
                Object error,
                StoryGenerationRunStatus status,
                StoryGenerationRunPhase phase,
              })
            >[
              (
                error: const GenerationBudgetUnavailable('run-budget'),
                status: StoryGenerationRunStatus.budgetBlocked,
                phase: StoryGenerationRunPhase.budgetBlocked,
              ),
              (
                error: StateError(
                  'Preliminary review did not pass after 2 prose retries.',
                ),
                status: StoryGenerationRunStatus.preliminaryReviewBlocked,
                phase: StoryGenerationRunPhase.preliminaryReviewBlocked,
              ),
              (
                error: StateError(
                  'Final council review did not pass after 2 prose retries.',
                ),
                status: StoryGenerationRunStatus.finalReviewBlocked,
                phase: StoryGenerationRunPhase.finalReviewBlocked,
              ),
              (
                error: StateError('Quality gate blocked: overall=80.'),
                status: StoryGenerationRunStatus.qualityBlocked,
                phase: StoryGenerationRunPhase.qualityBlocked,
              ),
              (
                error: const PipelineRunCancelled('editorial'),
                status: StoryGenerationRunStatus.cancelled,
                phase: StoryGenerationRunPhase.cancel,
              ),
              (
                error: StateError('draft conflict'),
                status: StoryGenerationRunStatus.conflict,
                phase: StoryGenerationRunPhase.conflict,
              ),
            ];
        for (final entry in cases) {
          final storage = InMemoryStoryGenerationRunStorage();
          final runner = _TerminalErrorOrchestrator(
            settingsStore: settingsStore,
            error: entry.error,
          );
          final runStore = StoryGenerationRunStore(
            settingsStore: settingsStore,
            workspaceStore: workspaceStore,
            generationStore: generationStore,
            storage: storage,
            orchestratorFactory: (_) => runner,
          );
          await runStore.waitUntilReady();
          await runStore.runCurrentScene();

          expect(runStore.snapshot.status, entry.status);
          expect(runStore.snapshot.phase, entry.phase);
          expect(
            runStore.snapshot.status,
            isNot(StoryGenerationRunStatus.failed),
          );

          final persisted = await storage.load(
            sceneScopeId: workspaceStore.currentSceneScopeId,
          );
          final restored = StoryGenerationRunSnapshot.fromJson(persisted!);
          expect(restored.status, entry.status);
          expect(restored.phase, entry.phase);
          runStore.dispose();
        }
      },
    );

    test(
      'allows a blocked run to be explicitly cancelled but not resumed',
      () async {
        final runner = _TerminalErrorOrchestrator(
          settingsStore: settingsStore,
          error: const GenerationBudgetUnavailable('run-budget'),
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) => runner,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();
        await runStore.runCurrentScene();

        expect(
          runStore.snapshot.status,
          StoryGenerationRunStatus.budgetBlocked,
        );
        expect(await runStore.cancelCurrentRun(), isTrue);
        expect(runStore.snapshot.status, StoryGenerationRunStatus.cancelled);
        expect(runStore.snapshot.phase, StoryGenerationRunPhase.cancel);
      },
    );

    test(
      'builds a complete production SceneBrief and persists exact candidate prose',
      () async {
        workspaceStore.loadSampleProject();
        final currentScene = workspaceStore.currentScene;
        final character = workspaceStore.characters.first;
        final worldNode = workspaceStore.worldNodes.first;
        workspaceStore
          ..setCharacterSceneLinked(
            characterId: character.id,
            sceneId: currentScene.id,
            linked: true,
          )
          ..setWorldNodeSceneLinked(
            nodeId: worldNode.id,
            sceneId: currentScene.id,
            linked: true,
          );
        final outlineStore = StoryOutlineStore(
          storage: InMemoryStoryOutlineStorage(),
          workspaceStore: workspaceStore,
        );
        addTearDown(outlineStore.dispose);
        outlineStore.replaceSnapshot(
          StoryOutlineSnapshot(
            projectId: workspaceStore.currentProjectId,
            executablePlan: NovelPlan(
              id: 'novel-plan',
              projectId: workspaceStore.currentProjectId,
              title: '测试小说',
              premise: '测试前提',
              chapters: [
                ChapterPlan(
                  id: 'chapter-plan',
                  novelPlanId: 'novel-plan',
                  title: '第一章',
                  summary: '章节摘要',
                  scenes: [
                    ScenePlan(
                      id: currentScene.id,
                      chapterPlanId: 'chapter-plan',
                      title: '计划场景',
                      summary: '计划场景摘要',
                      targetLength: 1200,
                      povCharacterId: character.id,
                      castIds: [character.id],
                      worldNodeIds: [worldNode.id],
                      beats: [
                        BeatPlan(
                          id: 'beat-1',
                          scenePlanId: currentScene.id,
                          sequence: 1,
                          beatType: 'action',
                          content: '主角必须拿到钥匙。',
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        final storage = InMemoryStoryGenerationRunStorage();
        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          outlineStore: outlineStore,
          storage: storage,
          orchestratorFactory: (_) => orchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene(rulesOverride: '保持悬念。');
        await orchestrator.started.future;

        final brief = orchestrator.receivedBrief!;
        expect(brief.sceneIndex, 0);
        expect(brief.totalScenesInChapter, 1);
        expect(brief.targetLength, 1200);
        expect(brief.targetBeat, '主角必须拿到钥匙。');
        expect(brief.cast.first.characterId, character.id);
        expect(brief.characterProfiles.first.id, character.id);
        expect(brief.worldNodeIds.first, worldNode.id);
        expect(
          brief.knowledgeAtoms.map((atom) => atom.id),
          containsAll(['world:${worldNode.id}', 'character:${character.id}']),
        );
        expect(brief.metadata['authorRevisionRequests'], ['保持悬念。']);

        orchestrator.release.complete();
        await runFuture;

        expect(runStore.snapshot.status, StoryGenerationRunStatus.completed);
        expect(runStore.snapshot.candidateProse, 'prose');
        expect(
          runStore.snapshot.messages.any(
            (message) => message.title == '候选正文' && message.body == 'prose',
          ),
          isTrue,
        );

        final restored = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: storage,
        );
        addTearDown(restored.dispose);
        await restored.ready;
        expect(restored.snapshot.candidateProse, 'prose');
      },
    );

    test(
      'records running and success without clearing existing scene states',
      () async {
        final currentScene = workspaceStore.currentScene;
        final currentChapterId = currentScene.chapterOnlyLabel;
        generationStore.replaceSnapshot(
          StoryGenerationSnapshot(
            projectId: workspaceStore.currentProjectId,
            chapters: [
              StoryChapterGenerationState(
                chapterId: currentChapterId,
                status: StoryChapterGenerationStatus.invalidated,
                targetLength: 1200,
                actualLength: 300,
                participatingRoleIds: const ['existing-role'],
                worldNodeIds: const ['existing-world'],
                scenes: [
                  StorySceneGenerationState(
                    sceneId: 'preserved-scene',
                    status: StorySceneGenerationStatus.passed,
                    judgeStatus: StoryReviewStatus.passed,
                    consistencyStatus: StoryReviewStatus.passed,
                    proseRetryCount: 1,
                    directorRetryCount: 2,
                    upstreamFingerprint: 'preserved-fp',
                  ),
                ],
              ),
              StoryChapterGenerationState(
                chapterId: 'other-chapter',
                status: StoryChapterGenerationStatus.passed,
                scenes: [
                  StorySceneGenerationState(
                    sceneId: 'other-scene',
                    status: StorySceneGenerationStatus.passed,
                    judgeStatus: StoryReviewStatus.passed,
                    consistencyStatus: StoryReviewStatus.passed,
                    proseRetryCount: 0,
                    directorRetryCount: 0,
                    upstreamFingerprint: 'other-fp',
                  ),
                ],
              ),
            ],
          ),
        );

        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) => orchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await orchestrator.started.future;

        expect(runStore.snapshot.phase, StoryGenerationRunPhase.draft);

        var chapter = generationStore.snapshot.chapters.firstWhere(
          (candidate) => candidate.chapterId == currentChapterId,
        );
        var current = chapter.scenes.firstWhere(
          (candidate) => candidate.sceneId == currentScene.id,
        );
        expect(chapter.status, StoryChapterGenerationStatus.inProgress);
        expect(current.status, StorySceneGenerationStatus.roleRunning);
        expect(current.judgeStatus, StoryReviewStatus.pending);
        expect(current.consistencyStatus, StoryReviewStatus.pending);

        orchestrator.release.complete();
        await runFuture;

        expect(runStore.snapshot.status, StoryGenerationRunStatus.completed);
        expect(runStore.snapshot.phase, StoryGenerationRunPhase.feedback);

        chapter = generationStore.snapshot.chapters.firstWhere(
          (candidate) => candidate.chapterId == currentChapterId,
        );
        current = chapter.scenes.firstWhere(
          (candidate) => candidate.sceneId == currentScene.id,
        );
        expect(chapter.status, StoryChapterGenerationStatus.passed);
        expect(current.status, StorySceneGenerationStatus.passed);
        expect(current.judgeStatus, StoryReviewStatus.passed);
        expect(current.consistencyStatus, StoryReviewStatus.passed);
        expect(
          chapter.scenes
              .singleWhere(
                (candidate) => candidate.sceneId == 'preserved-scene',
              )
              .status,
          StorySceneGenerationStatus.passed,
        );
        expect(
          generationStore.snapshot.chapters
              .singleWhere(
                (candidate) => candidate.chapterId == 'other-chapter',
              )
              .scenes
              .single
              .sceneId,
          'other-scene',
        );
      },
    );

    test(
      'records force-failure as blocked and preserves existing counters',
      () async {
        final currentScene = workspaceStore.currentScene;
        final currentChapterId = currentScene.chapterOnlyLabel;
        generationStore.replaceSnapshot(
          StoryGenerationSnapshot(
            projectId: workspaceStore.currentProjectId,
            chapters: [
              StoryChapterGenerationState(
                chapterId: currentChapterId,
                status: StoryChapterGenerationStatus.reviewing,
                scenes: [
                  StorySceneGenerationState(
                    sceneId: currentScene.id,
                    status: StorySceneGenerationStatus.reviewing,
                    judgeStatus: StoryReviewStatus.softFailed,
                    consistencyStatus: StoryReviewStatus.pending,
                    proseRetryCount: 3,
                    directorRetryCount: 4,
                    upstreamFingerprint: 'existing-fp',
                  ),
                ],
              ),
            ],
          ),
        );

        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        await runStore.runCurrentScene(forceFailure: true);

        expect(runStore.snapshot.status, StoryGenerationRunStatus.failed);
        expect(runStore.snapshot.phase, StoryGenerationRunPhase.fail);

        final chapter = generationStore.snapshot.chapters.singleWhere(
          (candidate) => candidate.chapterId == currentChapterId,
        );
        final current = chapter.scenes.singleWhere(
          (candidate) => candidate.sceneId == currentScene.id,
        );
        expect(chapter.status, StoryChapterGenerationStatus.blocked);
        expect(current.status, StorySceneGenerationStatus.blocked);
        expect(current.judgeStatus, StoryReviewStatus.failed);
        expect(current.consistencyStatus, StoryReviewStatus.failed);
        expect(current.proseRetryCount, 3);
        expect(current.directorRetryCount, 4);
        expect(current.upstreamFingerprint, 'existing-fp');
      },
    );

    test(
      'does not advance the visible snapshot when persistence fails',
      () async {
        final storage = _FailingStoryGenerationRunStorage();
        final logStorage = _RecordingEventLogStorage();
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: storage,
          eventLog: AppEventLog(storage: logStorage),
          lifecycleRunIdFactory: (_) => 'failed-snapshot-1',
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final initialSnapshot = runStore.snapshot;

        await expectLater(
          runStore.runCurrentScene(forceFailure: true),
          throwsA(same(storage.error)),
        );

        expect(runStore.snapshot, same(initialSnapshot));
        expect(runStore.snapshot.status, StoryGenerationRunStatus.idle);
        final entry = logStorage.entries.single;
        expect(entry.correlationId, 'failed-snapshot-1');
        expect(entry.errorCode, 'persist_running_snapshot_failed');
        expect(entry.metadata['operation'], 'persist_running_snapshot');
      },
    );

    test('cancels an active run and ignores later completion', () async {
      generationStore.dispose();
      final bus = AppEventBus();
      addTearDown(bus.dispose);
      final failedEvents = <StoryGenerationFailedEvent>[];
      final cancelledEvents = <StoryGenerationCancelledEvent>[];
      bus.listen<StoryGenerationFailedEvent>(failedEvents.add);
      bus.listen<StoryGenerationCancelledEvent>(cancelledEvents.add);
      generationStore = StoryGenerationStore(
        storage: InMemoryStoryGenerationStorage(),
        workspaceStore: workspaceStore,
        eventBus: bus,
      );
      await generationStore.waitUntilReady();

      final currentScene = workspaceStore.currentScene;
      final currentChapterId = currentScene.chapterOnlyLabel;
      final storage = InMemoryStoryGenerationRunStorage();
      final orchestrator = _ControlledOrchestrator(
        settingsStore: settingsStore,
      );
      final runStore = StoryGenerationRunStore(
        settingsStore: settingsStore,
        workspaceStore: workspaceStore,
        generationStore: generationStore,
        storage: storage,
        orchestratorFactory: (_) => orchestrator,
      );
      addTearDown(runStore.dispose);
      await runStore.waitUntilReady();

      final runFuture = runStore.runCurrentScene();
      await orchestrator.started.future;

      expect(runStore.snapshot.status, StoryGenerationRunStatus.running);
      expect(runStore.snapshot.phase, StoryGenerationRunPhase.draft);
      expect(await runStore.cancelCurrentRun(), isTrue);
      expect(runStore.snapshot.status, StoryGenerationRunStatus.cancelled);
      expect(runStore.snapshot.phase, StoryGenerationRunPhase.cancel);
      expect(runStore.snapshot.stageSummary, '已取消');
      expect(
        runStore.snapshot.messages.map((message) => message.title),
        containsAll(<String>['进行中', '运行已取消']),
      );

      orchestrator.release.complete();
      await runFuture;

      expect(runStore.snapshot.status, StoryGenerationRunStatus.cancelled);
      expect(runStore.snapshot.headline, 'AI 试写已取消');
      final stored = await storage.load(
        sceneScopeId: workspaceStore.currentSceneScopeId,
      );
      expect(stored?['status'], StoryGenerationRunStatus.cancelled.name);
      expect(stored?['phase'], StoryGenerationRunPhase.cancel.name);

      final chapter = generationStore.snapshot.chapters.singleWhere(
        (candidate) => candidate.chapterId == currentChapterId,
      );
      final current = chapter.scenes.singleWhere(
        (candidate) => candidate.sceneId == currentScene.id,
      );
      expect(chapter.status, StoryChapterGenerationStatus.blocked);
      expect(current.status, StorySceneGenerationStatus.blocked);
      expect(current.judgeStatus, StoryReviewStatus.failed);
      expect(current.consistencyStatus, StoryReviewStatus.failed);
      expect(failedEvents, isEmpty);
      expect(cancelledEvents, hasLength(1));
      expect(cancelledEvents.first.projectId, generationStore.activeProjectId);
      expect(cancelledEvents.first.sceneId, currentScene.id);
    });

    test('double-clicking an active scene joins one provider run', () async {
      final orchestrator = _ControlledOrchestrator(
        settingsStore: settingsStore,
      );
      var factoryCalls = 0;
      final runStore = StoryGenerationRunStore(
        settingsStore: settingsStore,
        workspaceStore: workspaceStore,
        generationStore: generationStore,
        storage: InMemoryStoryGenerationRunStorage(),
        orchestratorFactory: (_) {
          factoryCalls += 1;
          return orchestrator;
        },
      );
      addTearDown(runStore.dispose);
      await runStore.waitUntilReady();

      final first = runStore.runCurrentScene();
      await orchestrator.started.future;
      final second = runStore.runCurrentScene();
      await Future<void>.delayed(Duration.zero);

      expect(factoryCalls, 1);
      expect(runStore.snapshot.status, StoryGenerationRunStatus.running);
      orchestrator.release.complete();
      await Future.wait([first, second]);
      expect(runStore.snapshot.status, StoryGenerationRunStatus.completed);
    });

    test(
      'a fresh run after cancellation cannot be overwritten by old token',
      () async {
        final firstOrchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        final secondOrchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
        );
        var factoryCalls = 0;
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) =>
              factoryCalls++ == 0 ? firstOrchestrator : secondOrchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final oldRun = runStore.runCurrentScene();
        await firstOrchestrator.started.future;
        expect(await runStore.cancelCurrentRun(), isTrue);
        final freshRun = runStore.runCurrentScene();
        await secondOrchestrator.started.future;

        firstOrchestrator.release.complete();
        await oldRun;
        expect(runStore.snapshot.status, StoryGenerationRunStatus.running);
        secondOrchestrator.release.complete();
        await freshRun;

        expect(factoryCalls, 2);
        expect(runStore.snapshot.status, StoryGenerationRunStatus.completed);
        expect(runStore.snapshot.runId, isNotEmpty);
      },
    );

    test(
      'cancelled run must not persist character memory deltas from in-flight orchestrator',
      () async {
        final pausingStorage = _PausingStoryMemoryStorage();
        final characterMemorySpy = _RecordingCharacterMemoryStore();
        final orchestrator = _MemoryPausingOrchestrator(
          settingsStore: settingsStore,
          pausingStorage: pausingStorage,
          characterMemorySpy: characterMemorySpy,
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) => orchestrator,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await pausingStorage.saveChunksEntered;

        expect(runStore.snapshot.status, StoryGenerationRunStatus.running);
        expect(runStore.snapshot.phase, StoryGenerationRunPhase.draft);
        expect(await runStore.cancelCurrentRun(), isTrue);

        pausingStorage.releaseSaveChunks();
        await runFuture;

        expect(runStore.snapshot.status, StoryGenerationRunStatus.cancelled);
        expect(runStore.snapshot.phase, StoryGenerationRunPhase.cancel);
        expect(characterMemorySpy.acceptedDeltaWrites, isEmpty);
      },
    );
  });

  group('StoryGenerationRunStore SQLite batch recovery', () {
    const sceneTitles = ['码头盘问', '仓库搜查', '旧账追查'];
    const importedDrafts = ['码头已经封锁。', '仓库里没有灯。', '她把旧账锁进抽屉。'];
    late Database db;
    late GenerationLedgerSqliteStore ledger;
    late StoryGenerationRunStore runStore;
    late AppWorkspaceStore workspace;
    late AppDraftStore draft;
    late String projectId;
    late List<String> sceneIds;
    late String path;
    late Future<void> Function() closeStores;

    Future<void> openStores(
      FakeAppLlmClient client, {
      bool create = false,
      bool verifyCharacterConsistency = false,
      bool importChapters = false,
      bool addCharacter = true,
      bool addWorldNode = false,
    }) async {
      db = openAuthoringDatabase(path);
      ledger = GenerationLedgerSqliteStore(db: db);
      final runStorage = SqliteStoryGenerationRunStorage.borrowed(db);
      workspace = AppWorkspaceStore(
        storage: SqliteAppWorkspaceStorage(dbPath: path),
      );
      draft = AppDraftStore(
        storage: SqliteAppDraftStorage(dbPath: path),
        workspaceStore: workspace,
      );
      final settings = await checkpointRecoverySettings(client);
      if (create) {
        if (importChapters) {
          await applyExternalImportPlan(
            plan: ExternalImportPlan(
              bookTitle: '雨夜线索',
              items: [
                for (final (index, title) in sceneTitles.indexed)
                  ImportedDocumentItem(
                    sourceName: '$title.txt',
                    content: importedDrafts[index],
                    role: ImportedDocumentRole.manuscript,
                  ),
              ],
            ),
            workspaceStore: workspace,
            draftStore: draft,
          );
        } else {
          workspace.createProject(
            projectId: 'project-batch-recovery',
            projectName: '雨夜线索',
          );
          for (final (index, title) in sceneTitles.indexed) {
            workspace.createScene(
              title,
              chapterLabel: '第 ${index + 1} 章',
              summary: '阿岚追查仓库编号。',
              selectNewScene: index == 0,
            );
          }
        }
        projectId = workspace.currentProjectId;
        if (addCharacter) {
          workspace.createCharacter(name: '阿岚', role: '主角', summary: '追查仓库线索。');
        }
        if (addWorldNode) {
          workspace.createWorldNode(title: '旧码头', type: '地点');
        }
        await workspace.flushPersistence();
      } else if (workspace.currentProjectId != projectId) {
        final restored = Completer<void>();
        void onRestore() {
          if (workspace.currentProjectId == projectId) restored.complete();
        }

        workspace.addListener(onRestore);
        await restored.future;
        workspace.removeListener(onRestore);
      }
      expect(workspace.scenes.map((scene) => scene.title), sceneTitles);
      sceneIds = workspace.scenes.map((scene) => scene.id).toList();
      final generation = StoryGenerationStore(
        storage: SqliteStoryGenerationStorage(dbPath: path),
        workspaceStore: workspace,
      );
      runStore = StoryGenerationRunStore(
        settingsStore: settings,
        workspaceStore: workspace,
        generationStore: generation,
        draftStore: draft,
        storage: runStorage,
        generationLedger: ledger,
        generationCandidateFinalizer: GenerationLedgerCandidateFinalizer(
          ledger: ledger,
        ),
        generationCommitCoordinator: GenerationCommitCoordinator(db: db)
          ..ensureTables(),
        orchestratorFactory: (settings) {
          final retriever = HybridRetriever.local(db: db);
          return PipelineStageRunnerImpl(
            settingsStore: settings,
            castResolver: const _BatchRecoveryCastResolver(),
            dynamicRoleAgentRunner: verifyCharacterConsistency
                ? null
                : _BatchRecoveryRoleplay(settingsStore: settings),
            consistencyVerifier: verifyCharacterConsistency
                ? CharacterConsistencyVerifier(settingsStore: settings)
                : null,
            hybridRetriever: retriever,
            memoryRetriever: retriever,
            memoryStorage: StoryMemoryStorageIO(db: db),
          );
        },
      );
      closeStores = () async {
        await workspace.flushPersistence();
        await generation.flushPersistence();
        await draft.flushPersistence();
        runStore.dispose();
        runStorage.dispose();
        draft.dispose();
        generation.dispose();
        workspace.dispose();
        settings.dispose();
        db.dispose();
      };
      await runStore.waitUntilReady();
    }

    List<ChapterBatchItemStatus> statuses() =>
        runStore.batchJob!.items.map((item) => item.status).toList();

    Row runRow(String runId) => db.select(
      'SELECT status, phase, blocked_stage, last_error_code FROM story_generation_runs WHERE run_id = ?',
      [runId],
    ).single;

    void expectInitialCheckpoints(String runId) {
      final completed = ledger
          .loadStageCheckpoints(runId: runId)
          .where((stage) => stage.isCompleted)
          .toList();
      expect(completed.map((stage) => stage.ordinal), [0, 1, 2, 3, 4]);
      for (final stage in completed) {
        expect(stage.stageAttempt, 1);
        final artifact = jsonDecode(stage.artifactJson) as Map;
        expect(
          artifact['payload']['resumeSafe'],
          isFalse,
          reason: 'ordinal ${stage.ordinal}',
        );
      }
    }

    void expectCommitted(
      FakeAppLlmClient client,
      List<String> expectedIds, {
      String expectedProse = checkpointRecoveryProse,
    }) {
      expect(
        statuses(),
        List.filled(expectedIds.length, ChapterBatchItemStatus.completed),
        reason: runStore.batchJob!.items.map((item) => item.error).join('\n'),
      );
      final edits = client.requests.where(
        (request) => checkpointRecoveryTask(request) == '任务：scene_editorial',
      );
      expect(
        edits.map((request) => request.messages.last.content.split('\n')[1]),
        [
          for (final sceneId in expectedIds)
            '场：${sceneTitles[sceneIds.indexOf(sceneId)]}',
        ],
      );
      final receipts = db.select('''SELECT run.scene_id, run.status
        FROM story_generation_commit_receipts AS receipt
        JOIN story_generation_runs AS run ON run.run_id = receipt.run_id
        ORDER BY receipt.rowid''');
      expect(receipts.map((row) => row['scene_id']), expectedIds);
      expect(receipts.map((row) => row['status']), everyElement('committed'));
      for (final sceneId in expectedIds) {
        final saved = db.select(
          'SELECT text_body FROM draft_documents WHERE project_id = ?',
          ['$projectId::$sceneId'],
        ).single;
        expect(saved['text_body'], expectedProse);
      }
    }

    setUp(() {
      final directory = Directory.systemTemp.createTempSync(
        'chapter-batch-recovery-',
      );
      path = '${directory.path}/authoring.db';
      addTearDown(() => directory.deleteSync(recursive: true));
    });

    test(
      'default batch commits after review despite mechanical style findings',
      () async {
        const prose =
            '细雨沾湿了铁棚檐下折叠整齐的几张旧报纸。'
            '阿岚核对仓库编号。'
            '雨落在石阶上。雨落在石阶上。雨落在石阶上。\n\n'
            '他把账页收好，沿原路离开。';
        final client = FakeAppLlmClient(
          responder: (request) {
            if (request.messages.last.content.endsWith('请检查角色一致性：')) {
              return const AppLlmChatResult.success(text: 'PASS');
            }
            if (checkpointRecoveryTask(request) == '任务：scene_quality_scoring') {
              return const AppLlmChatResult.success(
                text: '文笔：20\n连贯：20\n角色：20\n完整：20\n综合：20\n总结：未通过。',
              );
            }
            return checkpointRecoveryResponse(request, prose: prose);
          },
        );
        await openStores(
          client,
          create: true,
          verifyCharacterConsistency: true,
        );
        addTearDown(closeStores);

        final sceneId = sceneIds.first;
        await runStore.startBatchGeneration([sceneId]);

        expectCommitted(client, [sceneId], expectedProse: prose);
        expect(
          client.requests.map(checkpointRecoveryTask),
          containsAllInOrder([
            '任务：scene_roleplay_turn',
            '任务：scene_roleplay_arbitrate',
            '任务：scene_judge_review:preliminaryReview',
            '场景: ${sceneTitles.first}',
            '任务：scene_judge_review:finalCouncil',
          ]),
        );
        expect(
          client.requests.map(checkpointRecoveryTask),
          isNot(contains('任务：scene_quality_scoring')),
        );
        final runId = runStore.batchJob!.items.single.runId!;
        expect(
          ledger
              .loadStageCheckpoints(runId: runId)
              .where((stage) => stage.isCompleted && stage.ordinal >= 10)
              .map((stage) => stage.ordinal),
          [10, 12],
        );
        final candidate = db
            .select(
              '''
          SELECT proof.final_prose_hash, proof.quality_evidence_hash,
                 payload.quality_payload_json, payload.review_payload_json
          FROM story_generation_candidate_proofs AS proof
          JOIN story_generation_candidate_payloads AS payload USING (run_id, candidate_revision)
          WHERE proof.run_id = ?
        ''',
              [runId],
            )
            .single;
        final qualityPayload =
            jsonDecode(candidate['quality_payload_json'] as String) as Map;
        expect(qualityPayload['qualityScore'], {'qualityGate': 'disabled'});
        final gate = qualityPayload['deterministicGate'] as Map;
        expect(gate['passed'], isTrue);
        final preQuality = gate['productionPreQualityEvidence'] as Map;
        expect(preQuality['hardGatesEnabled'], isTrue);
        expect(preQuality['strictProseGates'], isFalse);
        expect(
          (gate['storyMechanicsEvidence'] as Map)['failureCodes'],
          contains('quality.repetition_loop'),
        );
        expect(
          candidate['quality_evidence_hash'],
          GenerationLedgerDigest.object({
            'finalProseHash': candidate['final_prose_hash'],
            'qualityGate': 'disabled',
          }),
        );
        final reviewPayload =
            jsonDecode(candidate['review_payload_json'] as String) as Map;
        expect(
          (reviewPayload['reviewAttempts'] as List).map(
            (attempt) => attempt['phase'],
          ),
          ['preliminary', 'deterministic', 'final'],
        );
        final memories = db.select(
          'SELECT character_id, data FROM character_memories WHERE project_id = ? AND scene_id = ?',
          [projectId, sceneId],
        );
        expect(
          memories.where((row) => (row['character_id'] as String).isNotEmpty),
          isNotEmpty,
        );
        expect(
          memories.where(
            (row) =>
                row['character_id'] == '' &&
                jsonDecode(row['data'] as String)['acl']['isPublic'] == true,
          ),
          hasLength(1),
        );
      },
    );

    for (final resume in [true, false]) {
      test(
        resume
            ? 'resumes three chapters in order after restart during editorial'
            : 'starts a new batch after restart during editorial',
        () async {
          final enteredEditorial = Completer<void>();
          final releaseEditorial = Completer<void>();
          final interruptedClient = FakeAppLlmClient(
            responder: (request) async {
              if (checkpointRecoveryTask(request) == '任务：scene_editorial') {
                enteredEditorial.complete();
                await releaseEditorial.future;
              }
              return checkpointRecoveryResponse(request);
            },
          );
          await openStores(interruptedClient, create: true);
          final batch = runStore.startBatchGeneration(sceneIds);
          addTearDown(() async {
            if (!releaseEditorial.isCompleted) {
              runStore.dispose();
              releaseEditorial.complete();
              await batch;
            }
            await closeStores();
          });
          await Future.any([enteredEditorial.future, batch]);
          expect(
            enteredEditorial.isCompleted,
            isTrue,
            reason: runStore.batchJob?.items.first.error,
          );
          expect(statuses(), [
            ChapterBatchItemStatus.running,
            ChapterBatchItemStatus.queued,
            ChapterBatchItemStatus.queued,
          ]);
          final runId = runStore.batchJob!.items.first.runId!;
          expectInitialCheckpoints(runId);
          runStore.dispose();
          releaseEditorial.complete();
          await batch;
          expect(runRow(runId)['status'], 'running');
          await closeStores();

          final resumedClient = FakeAppLlmClient(
            responder: checkpointRecoveryResponse,
          );
          await openStores(resumedClient);
          expect(statuses(), [
            ChapterBatchItemStatus.failed,
            ChapterBatchItemStatus.queued,
            ChapterBatchItemStatus.queued,
          ]);
          expect(runStore.batchJob!.items.first.error, contains('中断'));
          expect(
            runRow(runId),
            containsPair('last_error_code', 'app_interrupted'),
          );
          expect(runRow(runId)['status'], 'failed');
          expect(runRow(runId)['phase'], 'fail');

          if (resume) {
            await runStore.resumeBatchGeneration();
            expectCommitted(resumedClient, sceneIds);
            expect(runStore.batchJob!.items.first.runId, runId);
            expect(runRow(runId)['last_error_code'], isNull);
          } else {
            await runStore.startBatchGeneration([sceneIds.first]);
            expectCommitted(resumedClient, [sceneIds.first]);
            expect(runStore.batchJob!.items.first.runId, isNot(runId));
            expect(runRow(runId)['status'], 'failed');
          }
        },
      );
    }

    for (final (name, importChapters, addCharacter, addWorldNode, editDraft)
        in const [
          ('blank chapters without resources', false, false, false, false),
          ('imported chapters without resources', true, false, false, false),
          ('a world node and no characters', false, false, true, false),
          ('a character and no world nodes', false, true, false, false),
          ('a saved manual edit after restart', true, false, false, true),
        ]) {
      test('recovers a two-chapter batch with $name', () async {
        final enteredEditorial = Completer<void>();
        final releaseEditorial = Completer<void>();
        final interruptedClient = FakeAppLlmClient(
          responder: (request) async {
            if (checkpointRecoveryTask(request) == '任务：scene_editorial') {
              enteredEditorial.complete();
              await releaseEditorial.future;
            }
            return checkpointRecoveryResponse(request);
          },
        );
        await openStores(
          interruptedClient,
          create: true,
          importChapters: importChapters,
          addCharacter: addCharacter,
          addWorldNode: addWorldNode,
        );
        final [first, second, third] = sceneIds;
        final firstScope = '$projectId::$first';
        final secondScope = '$projectId::$second';
        final originalThirdScene = workspace.scenes.last.toJson();
        final thirdScope = '$projectId::$third';
        final draftStorage = SqliteAppDraftStorage(dbPath: path);
        final originalThirdDraft = await draftStorage.load(
          projectId: thirdScope,
        );
        expect(
          originalThirdDraft,
          importChapters ? {'text': importedDrafts.last} : null,
        );
        final batch = runStore.startBatchGeneration([first, second]);
        addTearDown(() async {
          if (!releaseEditorial.isCompleted) {
            runStore.dispose();
            releaseEditorial.complete();
            await batch;
          }
          await closeStores();
        });
        await Future.any([enteredEditorial.future, batch]);
        expect(
          enteredEditorial.isCompleted,
          isTrue,
          reason: runStore.batchJob?.items.first.error,
        );
        expect(statuses(), [
          ChapterBatchItemStatus.running,
          ChapterBatchItemStatus.queued,
        ]);
        final runId = runStore.batchJob!.items.first.runId!;
        final frozenDraftHash = db
            .select(
              '''
          SELECT prose_hash FROM story_generation_working_prose_revisions
          WHERE run_id = ? AND prose_revision = 0
          ''',
              [runId],
            )
            .single['prose_hash'];
        expect(
          frozenDraftHash,
          GenerationLedgerDigest.text(
            importChapters ? importedDrafts.first : '',
          ),
        );
        expect(
          ledger
              .loadStageCheckpoints(runId: runId)
              .where((stage) => stage.isCompleted)
              .map((stage) => stage.ordinal),
          [0, 1, 2, 3, 4],
        );
        final originalManifest = GenerationMaterialManifestRepository(
          db: db,
        ).buildCurrent(projectId: projectId, sceneId: first).materialDigest;
        runStore.dispose();
        releaseEditorial.complete();
        await batch;
        await closeStores();

        final resumedClient = FakeAppLlmClient(
          responder: checkpointRecoveryResponse,
        );
        await openStores(resumedClient);
        expect(statuses(), [
          ChapterBatchItemStatus.failed,
          ChapterBatchItemStatus.queued,
        ]);
        expect(runRow(runId)['last_error_code'], 'app_interrupted');
        workspace.openProject(projectId);
        await workspace.flushPersistence();
        final reopenedManifest = GenerationMaterialManifestRepository(
          db: db,
        ).buildCurrent(projectId: projectId, sceneId: first).materialDigest;
        expect(
          workspace.characters.map((record) => record.name),
          addCharacter ? ['阿岚'] : [],
        );
        expect(
          workspace.worldNodes.map((record) => record.title),
          addWorldNode ? ['旧码头'] : [],
        );
        expect(workspace.auditIssues, isEmpty);
        expect(reopenedManifest, originalManifest);

        if (editDraft) {
          const manualEdit = '作者手动改稿。\n码头空无一人。\n';
          final originalSecondDraft = await draftStorage.load(
            projectId: secondScope,
          );
          workspace.updateCurrentScene(
            sceneId: first,
            recentLocation: workspace.scenes.first.displayLocation,
          );
          expect(draft.activeProjectId, firstScope);
          await draft.updateTextAndPersist(manualEdit);
          expect(await draftStorage.load(projectId: firstScope), {
            'text': manualEdit,
          });
          for (final _ in [1, 2]) {
            await runStore.resumeBatchGeneration();
            expect(await draftStorage.load(projectId: firstScope), {
              'text': manualEdit,
            });
            expect(statuses(), [
              ChapterBatchItemStatus.failed,
              ChapterBatchItemStatus.queued,
            ]);
            expect(
              runStore.batchJob!.items.first.error,
              allOf(contains('已手动修改并保存'), contains('请单独勾选对应章节后点击「开始批量生成」')),
            );
            expect(runStore.batchJob!.items[1].runId, isNull);
            expect(runRow(runId)['status'], 'conflict');
            expect(runRow(runId)['last_error_code'], 'draft_conflict');
            expect(resumedClient.requests, isEmpty);
            expect(
              await draftStorage.load(projectId: secondScope),
              originalSecondDraft,
            );
            expect(
              db.select('SELECT 1 FROM story_generation_commit_receipts'),
              isEmpty,
            );
            expect(
              db.select(
                "SELECT 1 FROM version_entries WHERE kind = 'ai_commit'",
              ),
              isEmpty,
            );
          }
        } else {
          await runStore.resumeBatchGeneration();
          expectCommitted(resumedClient, [first, second]);
          expect(runStore.batchJob!.items.first.runId, runId);
          expect(runRow(runId)['last_error_code'], isNull);
        }
        expect(workspace.scenes.last.toJson(), originalThirdScene);
        expect(
          await draftStorage.load(projectId: thirdScope),
          originalThirdDraft,
        );
      });
    }

    test(
      'starts a batch after a standalone run is interrupted before its first checkpoint',
      () async {
        final client = FakeAppLlmClient(responder: checkpointRecoveryResponse);
        await openStores(client, create: true);
        final sceneId = sceneIds.first;
        const runId = 'standalone-interrupted';
        ledger.createRun(
          GenerationRunRecord(
            runId: runId,
            requestId: runId,
            projectId: projectId,
            chapterId: '第 1 章',
            sceneId: sceneId,
            sceneScopeId: '$projectId::$sceneId',
            status: 'running',
            phase: 'preparing',
            schemaVersion: 9,
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        );
        await closeStores();

        await openStores(client);
        addTearDown(closeStores);
        expect(runStore.batchJob, isNull);
        expect(runRow(runId)['last_error_code'], 'app_interrupted');
        await runStore.startBatchGeneration([sceneId]);

        expectCommitted(client, [sceneId]);
        expect(runStore.batchJob!.items.first.runId, isNot(runId));
      },
    );

    test(
      'resumes the same batch run after an in-process editorial failure',
      () async {
        var failEditorial = true;
        late String runId;
        final client = FakeAppLlmClient(
          responder: (request) {
            if (checkpointRecoveryTask(request) == '任务：scene_editorial') {
              if (failEditorial) {
                return const AppLlmChatResult.failure(
                  failureKind: AppLlmFailureKind.unauthorized,
                  detail: 'injected editorial failure',
                );
              }
              if (request.messages.last.content.contains(
                '场：${sceneTitles.first}',
              )) {
                expect(runRow(runId), containsPair('status', 'running'));
                expect(runRow(runId)['last_error_code'], isNull);
              }
            }
            return checkpointRecoveryResponse(request);
          },
        );
        await openStores(client, create: true);
        addTearDown(closeStores);
        await runStore.startBatchGeneration(sceneIds);
        expect(statuses(), [
          ChapterBatchItemStatus.failed,
          ChapterBatchItemStatus.queued,
          ChapterBatchItemStatus.queued,
        ]);
        expect(
          runStore.batchJob!.items.first.error,
          contains('injected editorial failure'),
        );
        runId = runStore.batchJob!.items.first.runId!;
        expectInitialCheckpoints(runId);
        expect(runRow(runId)['status'], 'failed');

        failEditorial = false;
        client.requests.clear();
        await runStore.resumeBatchGeneration();
        expectCommitted(client, sceneIds);
        expect(runStore.batchJob!.items.first.runId, runId);
      },
    );
  });

  group('StoryGenerationRunStore review task integration', () {
    late AppSettingsStore settingsStore;
    late AppWorkspaceStore workspaceStore;
    late StoryGenerationStore generationStore;

    setUp(() async {
      settingsStore = AppSettingsStore(storage: InMemoryAppSettingsStorage());
      workspaceStore = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      generationStore = StoryGenerationStore(
        storage: InMemoryStoryGenerationStorage(),
        workspaceStore: workspaceStore,
      );
      await generationStore.waitUntilReady();
    });

    tearDown(() {
      generationStore.dispose();
      workspaceStore.dispose();
      settingsStore.dispose();
    });

    test('rewrite review creates open review tasks', () async {
      final reviewTaskStore = ReviewTaskStore(
        storage: InMemoryReviewTaskStorage(),
        workspaceStore: workspaceStore,
      );
      addTearDown(reviewTaskStore.dispose);

      final orchestrator = _ControlledOrchestrator(
        settingsStore: settingsStore,
        reviewResult: const SceneReviewResult(
          judge: SceneReviewPassResult(
            status: SceneReviewStatus.rewriteProse,
            reason: 'prose needs improvement',
            rawText: '',
          ),
          consistency: SceneReviewPassResult(
            status: SceneReviewStatus.pass,
            reason: 'consistent',
            rawText: '',
          ),
          decision: SceneReviewDecision.rewriteProse,
        ),
      );
      final runStore = StoryGenerationRunStore(
        settingsStore: settingsStore,
        workspaceStore: workspaceStore,
        generationStore: generationStore,
        storage: InMemoryStoryGenerationRunStorage(),
        orchestratorFactory: (_) => orchestrator,
        reviewTaskStore: reviewTaskStore,
      );
      addTearDown(runStore.dispose);
      await runStore.waitUntilReady();

      final runFuture = runStore.runCurrentScene();
      await orchestrator.started.future;
      orchestrator.release.complete();
      await runFuture;

      expect(reviewTaskStore.tasks, isNotEmpty);
      for (final task in reviewTaskStore.tasks) {
        expect(task.status, ReviewTaskStatus.open);
        expect(task.body, contains('prose needs improvement'));
      }
    });

    test('pass review does not create review tasks', () async {
      final reviewTaskStore = ReviewTaskStore(
        storage: InMemoryReviewTaskStorage(),
        workspaceStore: workspaceStore,
      );
      addTearDown(reviewTaskStore.dispose);

      final orchestrator = _ControlledOrchestrator(
        settingsStore: settingsStore,
      );
      final runStore = StoryGenerationRunStore(
        settingsStore: settingsStore,
        workspaceStore: workspaceStore,
        generationStore: generationStore,
        storage: InMemoryStoryGenerationRunStorage(),
        orchestratorFactory: (_) => orchestrator,
        reviewTaskStore: reviewTaskStore,
      );
      addTearDown(runStore.dispose);
      await runStore.waitUntilReady();

      final runFuture = runStore.runCurrentScene();
      await orchestrator.started.future;
      orchestrator.release.complete();
      await runFuture;

      expect(reviewTaskStore.tasks, isEmpty);
    });

    test(
      'replan review creates open review tasks for all failing passes',
      () async {
        final reviewTaskStore = ReviewTaskStore(
          storage: InMemoryReviewTaskStorage(),
          workspaceStore: workspaceStore,
        );
        addTearDown(reviewTaskStore.dispose);

        final orchestrator = _ControlledOrchestrator(
          settingsStore: settingsStore,
          reviewResult: const SceneReviewResult(
            judge: SceneReviewPassResult(
              status: SceneReviewStatus.replanScene,
              reason: 'plot contradiction detected',
              rawText: '',
            ),
            consistency: SceneReviewPassResult(
              status: SceneReviewStatus.replanScene,
              reason: 'timeline inconsistency',
              rawText: '',
            ),
            decision: SceneReviewDecision.replanScene,
          ),
        );
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) => orchestrator,
          reviewTaskStore: reviewTaskStore,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        final runFuture = runStore.runCurrentScene();
        await orchestrator.started.future;
        orchestrator.release.complete();
        await runFuture;

        expect(reviewTaskStore.tasks.length, 2);
        for (final task in reviewTaskStore.tasks) {
          expect(task.status, ReviewTaskStatus.open);
        }
      },
    );

    test(
      'existing review task status is preserved on repeated upsert',
      () async {
        final reviewTaskStore = ReviewTaskStore(
          storage: InMemoryReviewTaskStorage(),
          workspaceStore: workspaceStore,
        );
        addTearDown(reviewTaskStore.dispose);

        const rewriteResult = SceneReviewResult(
          judge: SceneReviewPassResult(
            status: SceneReviewStatus.rewriteProse,
            reason: 'prose needs improvement',
            rawText: '',
          ),
          consistency: SceneReviewPassResult(
            status: SceneReviewStatus.pass,
            reason: 'consistent',
            rawText: '',
          ),
          decision: SceneReviewDecision.rewriteProse,
        );

        final orchestrator1 = _ControlledOrchestrator(
          settingsStore: settingsStore,
          reviewResult: rewriteResult,
        );
        final orchestrator2 = _ControlledOrchestrator(
          settingsStore: settingsStore,
          reviewResult: rewriteResult,
        );
        var factoryCallCount = 0;
        final runStore = StoryGenerationRunStore(
          settingsStore: settingsStore,
          workspaceStore: workspaceStore,
          generationStore: generationStore,
          storage: InMemoryStoryGenerationRunStorage(),
          orchestratorFactory: (_) {
            factoryCallCount++;
            return factoryCallCount == 1 ? orchestrator1 : orchestrator2;
          },
          reviewTaskStore: reviewTaskStore,
        );
        addTearDown(runStore.dispose);
        await runStore.waitUntilReady();

        // First run: creates open review task.
        final runFuture1 = runStore.runCurrentScene();
        await orchestrator1.started.future;
        orchestrator1.release.complete();
        await runFuture1;

        expect(reviewTaskStore.tasks.length, 1);
        final taskId = reviewTaskStore.tasks.first.id;
        expect(reviewTaskStore.tasks.first.status, ReviewTaskStatus.open);

        // Manually advance status.
        reviewTaskStore.updateStatus(taskId, ReviewTaskStatus.inProgress);
        expect(reviewTaskStore.tasks.first.status, ReviewTaskStatus.inProgress);

        // Second run: same review result produces same task IDs.
        final runFuture2 = runStore.runCurrentScene();
        await orchestrator2.started.future;
        orchestrator2.release.complete();
        await runFuture2;

        expect(reviewTaskStore.tasks.length, 1);
        expect(
          reviewTaskStore.tasks.first.status,
          ReviewTaskStatus.inProgress,
          reason: 'upsertAll should preserve existing task status',
        );
      },
    );
  });
}

class _BatchRecoveryCastResolver implements SceneCastResolverService {
  const _BatchRecoveryCastResolver();

  @override
  List<ResolvedSceneCastMember> resolve(SceneBrief brief) => [
    for (final profile in brief.characterProfiles)
      ResolvedSceneCastMember(
        characterId: profile.id,
        name: profile.name,
        role: '主角',
        contributions: const [SceneCastContribution.action],
        profile: profile,
      ),
  ];
}

class _BatchRecoveryRoleplay extends DynamicRoleAgentRunner {
  _BatchRecoveryRoleplay({required super.settingsStore});

  @override
  Future<DynamicRoleAgentResult> run({
    required SceneBrief brief,
    required List<ResolvedSceneCastMember> cast,
    required SceneDirectorOutput director,
    SceneTaskCard? taskCard,
    String? ragContext,
  }) => super.run(
    brief: brief.copyWith(
      metadata: {...brief.metadata, 'localStructuredRoleplayOnly': true},
    ),
    cast: cast,
    director: director,
    taskCard: taskCard,
    ragContext: ragContext,
  );
}

void _commitPriorContinuity({
  required GenerationLedgerSqliteStore ledger,
  required Database db,
  required String projectId,
  required String chapterId,
  required String sceneId,
  required String sourceSceneId,
}) {
  const runId = 'prior-continuity-run';
  const finalProse = '柳溪取得证据手机。';
  const writeId = 'prior-continuity-write';
  const candidateHash = 'prior-continuity-candidate';
  const materialDigest = 'prior-continuity-material';
  const inputDigest = 'prior-continuity-input';
  const deterministicGateHash = 'prior-continuity-gate';
  const finalCouncilHash = 'prior-continuity-council';
  const qualityHash = 'prior-continuity-quality';
  const baseDraft = '上一场景旧草稿。';
  final sceneScopeId = '$projectId::$sceneId';
  final finalProseHash = GenerationCommitDigest.text(finalProse);
  final payload = <String, Object?>{
    'kind': 'sceneSummaryContribution',
    'schemaVersion': 1,
    'projectId': projectId,
    'chapterId': chapterId,
    'sceneId': sceneId,
    'target': <String, Object?>{
      'projectId': projectId,
      'chapterId': chapterId,
      'sceneId': sceneId,
    },
    'contribution': <String, Object?>{
      'sceneId': sceneId,
      'finalProseHash': finalProseHash,
      'prose': finalProse,
      'continuityLedger': <Object?>[
        <String, Object?>{
          'entityId': 'evidence-phone',
          'aliases': <String>['证据手机', '手机'],
          'holder': 'character-liuxi',
          'location': '蓝色柜机',
          'status': 'held',
          'sourceSceneId': sourceSceneId,
        },
      ],
    },
  };
  final payloadJson = GenerationPendingWritePayloadIntegrity.canonicalJson(
    payload,
  );
  final payloadHash = GenerationPendingWritePayloadIntegrity.hashCanonicalJson(
    payloadJson,
  );
  final manifest = <Object?>[
    <String, Object?>{
      'writeId': writeId,
      'payloadHash': payloadHash,
      'runId': runId,
      'candidateRevision': 0,
    },
  ];
  final pendingWriteSetHash = GenerationPendingWritePayloadIntegrity.hashValue(
    manifest,
  );

  ledger.createRun(
    GenerationRunRecord(
      runId: runId,
      requestId: 'prior-continuity-request',
      projectId: projectId,
      chapterId: chapterId,
      sceneId: sceneId,
      sceneScopeId: sceneScopeId,
      status: 'running',
      phase: 'finalization',
      schemaVersion: 9,
      createdAtMs: 1,
      updatedAtMs: 1,
    ),
  );
  ledger.createWorkingProseRevision(
    WorkingProseRevisionRecord(
      runId: runId,
      proseRevision: 0,
      proseHash: finalProseHash,
      proseText: finalProse,
      sourceKind: 'polish',
      createdAtMs: 2,
    ),
  );
  ledger.reserveCandidateNamespace(
    const CandidateNamespaceRecord(
      runId: runId,
      candidateRevision: 0,
      sourceProseRevision: 0,
      reservedAtMs: 3,
    ),
  );
  ledger.upsertPendingWrite(
    PendingWriteRecord(
      runId: runId,
      candidateRevision: 0,
      writeId: writeId,
      projectId: projectId,
      chapterId: chapterId,
      sceneId: sceneId,
      logicalEntityId: sceneId,
      writeKind: 'sceneSummaryContribution',
      payloadHash: payloadHash,
      payloadJson: payloadJson,
      derivationClass: 'proseDerived',
      createdAtMs: 4,
      expiresAtMs: 1000,
    ),
  );
  seedHistoricalV1Candidate(
    db: db,
    runId: runId,
    candidateRevision: 0,
    projectId: projectId,
    chapterId: chapterId,
    sceneId: sceneId,
    sourceProseRevision: 0,
    candidateHash: candidateHash,
    finalProseHash: finalProseHash,
    deterministicGateEvidenceHash: deterministicGateHash,
    finalCouncilEvidenceHash: finalCouncilHash,
    qualityEvidenceHash: qualityHash,
    pendingWriteSetHash: pendingWriteSetHash,
    materialDigest: materialDigest,
    inputDigest: inputDigest,
    finalProse: finalProse,
    pendingWriteManifestJson:
        GenerationPendingWritePayloadIntegrity.canonicalJson(manifest),
    createdAtMs: 4,
    expiresAtMs: 1000,
  );
  db.execute(
    '''UPDATE story_generation_runs
       SET status = 'candidateReady', current_candidate_revision = 0
       WHERE run_id = ?''',
    <Object?>[runId],
  );
  db.execute(
    '''INSERT INTO draft_documents (project_id, text_body, updated_at_ms)
       VALUES (?, ?, ?)''',
    <Object?>[sceneScopeId, baseDraft, 4],
  );

  final result = (GenerationCommitCoordinator(db: db)..ensureTables()).accept(
    GenerationCommitRequest(
      acceptIdempotencyKey: 'prior-continuity-accept',
      runId: runId,
      candidateRevision: 0,
      projectId: projectId,
      sceneScopeId: sceneScopeId,
      candidateHash: candidateHash,
      expectedBaseDraftHash: GenerationCommitDigest.text(baseDraft),
      expectedMaterialDigest: materialDigest,
      expectedInputDigest: inputDigest,
      expectedFinalProseHash: finalProseHash,
      expectedDeterministicGateEvidenceHash: deterministicGateHash,
      expectedFinalCouncilEvidenceHash: finalCouncilHash,
      expectedQualityEvidenceHash: qualityHash,
      expectedPendingWriteSetHash: pendingWriteSetHash,
      committedAtMs: 5,
    ),
  );
  expect(result, isA<GenerationCommitApplied>());
}

class _FailingStoryGenerationRunStorage
    extends InMemoryStoryGenerationRunStorage {
  _FailingStoryGenerationRunStorage({this.failOnStatus});

  final StoryGenerationRunStatus? failOnStatus;
  final error = StateError('snapshot persistence failed');

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String sceneScopeId,
  }) async {
    if (failOnStatus == null || data['status'] == failOnStatus?.name) {
      throw error;
    }
    await super.save(data, sceneScopeId: sceneScopeId);
  }
}

class _RecordingEventLogStorage implements AppEventLogStorage {
  final entries = <AppEventLogEntry>[];

  @override
  Future<void> write(AppEventLogEntry entry) async {
    entries.add(entry);
  }
}

class _MalformedDirector implements SceneDirectorService {
  @override
  Future<SceneDirectorOutput> run({
    required SceneBrief brief,
    required List<ResolvedSceneCastMember> cast,
    String? ragContext,
  }) async {
    throw const FormatException('Malformed plan', 'PRIVATE_SCENE_CONTENT');
  }
}

class _ControlledOrchestrator extends PipelineStageRunnerImpl {
  _ControlledOrchestrator({required super.settingsStore, this.reviewResult});

  final SceneReviewResult? reviewResult;
  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();
  SceneBrief? receivedBrief;
  ProjectMaterialSnapshot? receivedMaterials;

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    final brief = prepared.brief;
    receivedBrief = brief;
    receivedMaterials = materials;
    started.complete();
    await release.future;
    return SceneRuntimeOutput(
      brief: brief,
      resolvedCast: const [],
      director: const SceneDirectorOutput(text: 'director output'),
      roleOutputs: const [],
      prose: const SceneProseDraft(text: 'prose', attempt: 1),
      review:
          reviewResult ??
          const SceneReviewResult(
            judge: SceneReviewPassResult(
              status: SceneReviewStatus.pass,
              reason: 'pass',
              rawText: '',
            ),
            consistency: SceneReviewPassResult(
              status: SceneReviewStatus.pass,
              reason: 'consistent',
              rawText: '',
            ),
            decision: SceneReviewDecision.pass,
          ),
      proseAttempts: 1,
      softFailureCount: 0,
    );
  }
}

class _TerminalErrorOrchestrator extends PipelineStageRunnerImpl {
  _TerminalErrorOrchestrator({
    required super.settingsStore,
    required this.error,
  });

  final Object error;

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) => Future<SceneRuntimeOutput>.error(error);
}

class _PausingStoryMemoryStorage implements StoryMemoryStorage {
  final Completer<void> _saveChunksEntered = Completer<void>();
  final Completer<void> _releaseSaveChunks = Completer<void>();
  int attemptedSaveChunksCount = 0;

  Future<void> get saveChunksEntered => _saveChunksEntered.future;

  void releaseSaveChunks() {
    if (!_releaseSaveChunks.isCompleted) {
      _releaseSaveChunks.complete();
    }
  }

  @override
  Future<void> saveChunks(
    String projectId,
    List<StoryMemoryChunk> chunks,
  ) async {
    attemptedSaveChunksCount++;
    if (!_saveChunksEntered.isCompleted) {
      _saveChunksEntered.complete();
    }
    await _releaseSaveChunks.future;
  }

  @override
  Future<void> saveSources(
    String projectId,
    List<StoryMemorySource> sources,
  ) async {}

  @override
  Future<List<StoryMemorySource>> loadSources(String projectId) async => [];

  @override
  Future<List<StoryMemoryChunk>> loadChunks(String projectId) async => [];

  @override
  Future<void> saveThoughts(
    String projectId,
    List<ThoughtAtom> thoughts,
  ) async {}

  @override
  Future<List<ThoughtAtom>> loadThoughts(String projectId) async => [];

  @override
  Future<void> clearProject(String projectId) async {}
}

class _RecordingCharacterMemoryStore implements CharacterMemoryStore {
  final List<List<CharacterMemoryDelta>> acceptedDeltaWrites = [];

  @override
  Future<void> saveAcceptedDeltas({
    required String projectId,
    required String chapterId,
    required String sceneId,
    required MemoryTier tier,
    required String producer,
    required List<CharacterMemoryDelta> deltas,
  }) async {
    acceptedDeltaWrites.add(List.unmodifiable(deltas));
  }

  @override
  Future<List<CharacterMemoryDelta>> loadCharacterMemories({
    required String projectId,
    required String characterId,
    required MemoryTier tier,
  }) async => [];

  @override
  Future<List<CharacterMemoryDelta>> loadPublicMemories({
    required String projectId,
    required MemoryTier tier,
  }) async => [];

  @override
  Future<void> clearProject(String projectId) async {}
}

class _MemoryPausingOrchestrator extends PipelineStageRunnerImpl {
  _MemoryPausingOrchestrator({
    required super.settingsStore,
    required this.pausingStorage,
    required this.characterMemorySpy,
  });

  final _PausingStoryMemoryStorage pausingStorage;
  final _RecordingCharacterMemoryStore characterMemorySpy;

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    final brief = prepared.brief;
    await pausingStorage.saveChunks(
      brief.projectId ?? brief.chapterId,
      const [],
    );
    if (isRunCancelled?.call() != true) {
      await characterMemorySpy.saveAcceptedDeltas(
        projectId: brief.projectId ?? brief.chapterId,
        chapterId: brief.chapterId,
        sceneId: brief.sceneId,
        tier: MemoryTier.character,
        producer: 'roleplay',
        deltas: [
          CharacterMemoryDelta(
            deltaId: 'test-delta-1',
            kind: CharacterMemoryDeltaKind.observation,
            content: 'should not persist after cancel',
            acl: VisibilityAcl(),
            sourceRound: 1,
            accepted: true,
          ),
        ],
      );
    }
    return SceneRuntimeOutput(
      brief: brief,
      resolvedCast: const [],
      director: const SceneDirectorOutput(text: 'director output'),
      roleOutputs: const [],
      prose: const SceneProseDraft(text: 'prose', attempt: 1),
      review: const SceneReviewResult(
        judge: SceneReviewPassResult(
          status: SceneReviewStatus.pass,
          reason: 'pass',
          rawText: '',
        ),
        consistency: SceneReviewPassResult(
          status: SceneReviewStatus.pass,
          reason: 'consistent',
          rawText: '',
        ),
        decision: SceneReviewDecision.pass,
      ),
      proseAttempts: 1,
      softFailureCount: 0,
    );
  }
}

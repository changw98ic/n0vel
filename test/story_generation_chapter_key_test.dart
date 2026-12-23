import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/di/app_providers.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/state/app_draft_storage.dart';
import 'package:novel_writer/app/state/app_draft_store.dart';
import 'package:novel_writer/app/state/app_scene_context_store.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/cached_project_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_storage.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/state/story_outline_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/features/author_feedback/data/author_feedback_store.dart';
import 'package:novel_writer/features/story_generation/data/character_memory_delta_models.dart';
import 'package:novel_writer/features/story_generation/data/character_visible_context_models.dart';
import 'package:novel_writer/features/story_generation/data/generation_commit_coordinator.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger.dart';
import 'package:novel_writer/features/story_generation/data/generation_ledger_candidate_finalizer.dart';
import 'package:novel_writer/features/story_generation/data/pipeline_stage_runner_impl.dart';
import 'package:novel_writer/features/story_generation/data/production_pre_quality_gate.dart';
import 'package:novel_writer/features/story_generation/data/scene_roleplay_session_models.dart';
import 'package:novel_writer/features/story_generation/data/story_material_snapshot_builder.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_shell_page.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite3;

import 'test_support/test_registry.dart';

void main() {
  test(
    'SceneBrief uses volume-qualified chapter ids for duplicate numbers',
    () {
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      addTearDown(workspace.dispose);
      workspace.createProject(projectName: '分卷章节键');
      workspace.createScene(
        '启程',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第一卷 启程',
      );
      final first = workspace.currentScene;
      workspace.createScene(
        '归途',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第二卷 归途',
      );
      final second = workspace.currentScene;

      const builder = StoryMaterialSnapshotBuilder();
      final firstBrief = builder.buildSceneBrief(
        workspaceStore: workspace,
        targetScene: first,
      );
      final secondBrief = builder.buildSceneBrief(
        workspaceStore: workspace,
        targetScene: second,
      );

      expect(first.chapterLabel, second.chapterLabel);
      expect(firstBrief.chapterId, first.chapterOnlyLabel);
      expect(secondBrief.chapterId, second.chapterOnlyLabel);
      expect(firstBrief.chapterId, isNot(secondBrief.chapterId));
      expect(firstBrief.chapterId, contains('第一卷 启程'));
      expect(secondBrief.chapterId, contains('第二卷 归途'));
      expect(firstBrief.chapterTitle, first.chapterOnlyLabel);
      expect(secondBrief.chapterTitle, second.chapterOnlyLabel);
    },
  );

  test(
    'scene state keeps same-numbered chapters from different volumes independent',
    () async {
      final settings = AppSettingsStore(storage: InMemoryAppSettingsStorage());
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
      );
      final generation = StoryGenerationStore(
        storage: InMemoryStoryGenerationStorage(),
        workspaceStore: workspace,
      );
      addTearDown(() {
        generation.dispose();
        workspace.dispose();
        settings.dispose();
      });
      await generation.waitUntilReady();
      workspace.createProject(projectName: '分卷状态');
      workspace.createScene(
        '启程',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第一卷 启程',
      );
      final first = workspace.currentScene;
      final firstOrchestrator = _ControlledOrchestrator(
        settingsStore: settings,
      );
      final firstStore = StoryGenerationRunStore(
        settingsStore: settings,
        workspaceStore: workspace,
        generationStore: generation,
        storage: InMemoryStoryGenerationRunStorage(),
        orchestratorFactory: (_) => firstOrchestrator,
      );
      addTearDown(firstStore.dispose);
      await firstStore.waitUntilReady();
      final firstRun = firstStore.runCurrentScene();
      await firstOrchestrator.started.future;
      firstOrchestrator.release.complete();
      await firstRun;

      workspace.createScene(
        '归途',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第二卷 归途',
      );
      final second = workspace.currentScene;
      final secondStore = StoryGenerationRunStore(
        settingsStore: settings,
        workspaceStore: workspace,
        generationStore: generation,
        storage: InMemoryStoryGenerationRunStorage(),
        orchestratorFactory: (_) =>
            _ControlledOrchestrator(settingsStore: settings),
      );
      addTearDown(secondStore.dispose);
      await secondStore.waitUntilReady();
      await secondStore.runCurrentScene(forceFailure: true);

      final chapters = generation.snapshot.chapters;
      expect(chapters, hasLength(2));
      expect(
        {for (final chapter in chapters) chapter.chapterId: chapter.status},
        {
          first.chapterOnlyLabel: StoryChapterGenerationStatus.passed,
          second.chapterOnlyLabel: StoryChapterGenerationStatus.blocked,
        },
      );
      expect(
        {
          for (final chapter in chapters)
            chapter.chapterId: chapter.scenes.single.sceneId,
        },
        {first.chapterOnlyLabel: first.id, second.chapterOnlyLabel: second.id},
      );
    },
  );

  test(
    'batch generation records volume-qualified chapters separately',
    () async {
      final db = sqlite3.sqlite3.openInMemory();
      final eventBus = AppEventBus();
      final settings = AppSettingsStore(storage: InMemoryAppSettingsStorage());
      final workspace = AppWorkspaceStore(
        storage: InMemoryAppWorkspaceStorage(),
        eventBus: eventBus,
      );
      final generation = StoryGenerationStore(
        storage: InMemoryStoryGenerationStorage(),
        workspaceStore: workspace,
      );
      final draft = AppDraftStore(
        storage: _BatchDraftStorage(),
        workspaceStore: workspace,
        eventBus: eventBus,
      );
      final ledger = GenerationLedgerSqliteStore(db: db)..ensureTables();
      final coordinator = GenerationCommitCoordinator(db: db, draftStore: draft)
        ..ensureTables();
      final runStore = StoryGenerationRunStore(
        settingsStore: settings,
        workspaceStore: workspace,
        generationStore: generation,
        draftStore: draft,
        storage: InMemoryStoryGenerationRunStorage(),
        eventBus: eventBus,
        generationLedger: ledger,
        generationCandidateFinalizer: GenerationLedgerCandidateFinalizer(
          ledger: ledger,
        ),
        generationCommitCoordinator: coordinator,
        orchestratorFactory: (settings) =>
            _PassingRunner(settingsStore: settings, prose: _passingProse),
      );
      addTearDown(() {
        runStore.dispose();
        draft.dispose();
        generation.dispose();
        workspace.dispose();
        settings.dispose();
        eventBus.dispose();
        db.dispose();
      });
      await generation.waitUntilReady();
      workspace.createProject(projectName: '分卷批量');
      workspace.createScene(
        '启程',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第一卷 启程',
      );
      final first = workspace.currentScene;
      workspace.createScene(
        '归途',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第二卷 归途',
      );
      final second = workspace.currentScene;

      await runStore.startBatchGeneration([first.id, second.id]);

      expect(runStore.batchJob!.items.map((item) => item.chapterLabel), [
        first.chapterOnlyLabel,
        second.chapterOnlyLabel,
      ]);
      expect(
        runStore.batchJob!.items.map((item) => item.status),
        everyElement(ChapterBatchItemStatus.completed),
      );
      final chapters = generation.snapshot.chapters;
      expect(
        {for (final chapter in chapters) chapter.chapterId: chapter.status},
        {
          first.chapterOnlyLabel: StoryChapterGenerationStatus.passed,
          second.chapterOnlyLabel: StoryChapterGenerationStatus.passed,
        },
      );
      expect(
        {
          for (final chapter in chapters)
            chapter.chapterId: chapter.scenes.single.sceneId,
        },
        {first.chapterOnlyLabel: first.id, second.chapterOnlyLabel: second.id},
      );
    },
  );

  testWidgets(
    'chapter list and batch dialog map status labels to both volume chapters',
    (tester) async {
      final registry = createTestRegistry();
      addTearDown(registry.disposeAll);
      final workspace = registry.resolve<AppWorkspaceStore>();
      workspace.createProject(projectName: '分卷批量状态');
      workspace.createScene(
        '启程',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第一卷 启程',
      );
      final first = workspace.currentScene;
      workspace.createScene(
        '归途',
        chapterLabel: '第 1 章 / 场景 01',
        volumeTitle: '第二卷 归途',
      );
      final second = workspace.currentScene;
      final projectId = workspace.currentProjectId;
      final storage = InMemoryStoryGenerationRunStorage();
      await storage.save(
        ChapterBatchGenerationJob(
          projectId: projectId,
          createdAtMs: 1,
          items: [
            ChapterBatchItemState(
              chapterLabel: first.chapterOnlyLabel,
              sceneIds: [first.id],
              status: ChapterBatchItemStatus.completed,
            ),
            ChapterBatchItemState(
              chapterLabel: second.chapterOnlyLabel,
              sceneIds: [second.id],
              status: ChapterBatchItemStatus.failed,
              error: '模型连接中断',
            ),
          ],
        ).toJson(),
        sceneScopeId: '$projectId::',
      );
      registry.registerFactory<StoryGenerationRunStore>(
        (r) => StoryGenerationRunStore(
          settingsStore: r.resolve<AppSettingsStore>(),
          workspaceStore: r.resolve<AppWorkspaceStore>(),
          generationStore: r.resolve<StoryGenerationStore>(),
          sceneContextStore: r.resolve<AppSceneContextStore>(),
          outlineStore: r.resolve<StoryOutlineStore>(),
          authorFeedbackStore: r.resolve<AuthorFeedbackStore>(),
          storage: storage,
        ),
      );
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [serviceRegistryProvider.overrideWithValue(registry)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const WorkbenchShellPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(WorkbenchShellPage.chapterListToggleKey));
      await tester.pumpAndSettle();

      expect(find.text(first.chapterOnlyLabel), findsOneWidget);
      expect(find.text(second.chapterOnlyLabel), findsOneWidget);
      expect(
        find.descendant(
          of: _chipForChapter(tester, first.chapterOnlyLabel),
          matching: find.text('已完成'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _chipForChapter(tester, second.chapterOnlyLabel),
          matching: find.text('失败'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(OutlinedButton, '多章批量生成'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckboxListTile, first.chapterOnlyLabel),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckboxListTile, second.chapterOnlyLabel),
        findsOneWidget,
      );
      expect(find.text('已完成 · 不可重复提交'), findsOneWidget);
      expect(find.text('失败 · 模型连接中断'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

Finder _chipForChapter(WidgetTester tester, String chapterLabel) {
  final textElement = tester.element(find.text(chapterLabel));
  Element? row;
  textElement.visitAncestorElements((ancestor) {
    if (ancestor.widget is Row) {
      row = ancestor;
      return false;
    }
    return true;
  });
  return find.descendant(
    of: find.byElementPredicate((element) => element == row),
    matching: find.byType(Chip),
  );
}

class _BatchDraftStorage extends CachedProjectStorage
    implements AppDraftStorage {
  _BatchDraftStorage() : super(InMemoryAppDraftStorage());
}

class _ControlledOrchestrator extends PipelineStageRunnerImpl {
  _ControlledOrchestrator({required super.settingsStore});

  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    final brief = prepared.brief;
    started.complete();
    await release.future;
    return SceneRuntimeOutput(
      brief: brief,
      resolvedCast: const [],
      director: const SceneDirectorOutput(text: '导演通过'),
      roleOutputs: const [],
      prose: const SceneProseDraft(text: 'prose', attempt: 1),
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
    );
  }
}

const _passingProse = '「证据就在这里，追兵已经到了。」他把文件压在桌上，门外的脚步声正在逼近。';

class _PassingRunner extends PipelineStageRunnerImpl {
  _PassingRunner({required super.settingsStore, required this.prose});

  final String prose;

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    final brief = prepared.brief;
    final preQuality = ProductionPreQualityGate.standard.verifyPipelinePolish(
      brief: brief,
      materials: materials ?? const ProjectMaterialSnapshot(),
      prePolishProse: prose,
      finalProse: prose,
    );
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

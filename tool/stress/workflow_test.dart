import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/events/app_event_bus.dart';
import 'package:novel_writer/app/llm/app_llm_client_types.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_invocation.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_release.dart';
import 'package:novel_writer/app/llm/app_llm_prompt_version.dart';
import 'package:novel_writer/app/logging/app_event_log.dart';
import 'package:novel_writer/app/logging/app_event_log_storage.dart';
import 'package:novel_writer/app/state/app_settings_storage.dart';
import 'package:novel_writer/app/state/app_settings_store.dart';
import 'package:novel_writer/app/state/app_workspace_storage.dart';
import 'package:novel_writer/app/state/app_workspace_store.dart';
import 'package:novel_writer/app/state/cached_project_storage.dart';
import 'package:novel_writer/app/state/story_generation_run_storage_io.dart';
import 'package:novel_writer/app/state/story_generation_run_store.dart';
import 'package:novel_writer/app/state/story_generation_storage.dart';
import 'package:novel_writer/app/state/story_generation_storage_io.dart';
import 'package:novel_writer/app/state/story_generation_store.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/domain/prompt_language.dart';
import 'package:novel_writer/features/story_generation/data/pipeline_stage_runner_impl.dart';
import 'package:novel_writer/features/story_generation/data/scene_literary_quality_evaluator.dart';
import 'package:novel_writer/features/story_generation/domain/contracts/settings_contract.dart';
import 'package:novel_writer/features/story_generation/domain/scene_models.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_engine.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_storage_io.dart';
import 'package:novel_writer/features/workbench/data/chapter_quality_report_store.dart';
import 'package:novel_writer/features/workbench/domain/chapter_quality_report_models.dart';
import 'package:novel_writer/features/workbench/domain/local_fast_proofreader.dart';
import 'package:novel_writer/features/workbench/presentation/workbench_revision_studio_drawer.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../test/test_support/literary_quality_test_data.dart';

const _proseFromFirstScene = '屋檐下的雨滴打湿了他的衣袖。';

enum _TrialSchedule {
  noSwitch,
  switchBeforeModelResponse,
  switchBeforeFinalSaveReturns,
  retryAfterInitialWriteFailure,
}

void main() {
  group('rating after a network failure', () {
    for (final lockWrites in [false, true]) {
      testWidgets(
        lockWrites
            ? 'WF-03 offers retry after a disconnect and a failed terminal write'
            : 'WF-00 offers retry after a disconnect while SQLite is writable',
        (tester) async {
          final observation = (await tester.runAsync(
            () => _rateWhileProviderDisconnects(lockWrites: lockWrites),
          ))!;
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: WorkbenchRevisionStudioDrawer(
                  annotations: const [],
                  selectedAnnotationIds: const {},
                  localReport: null,
                  qualityReport: observation.report,
                  comparison: null,
                  canGenerateAi: true,
                  isGeneratingAi: false,
                  onSelectionChanged: (_) {},
                  onBatchRevise: (_) {},
                  onJumpToAnchor: (_) {},
                  onRepairAnchor: (_) {},
                  onEditNote: (_) {},
                  onToggleResolved: (_) {},
                  onDelete: (_) {},
                  onRunLocalCheck: () {},
                  onTriggerQualityRating: () {},
                  onJumpToEvidence: (_) {},
                  onClose: () {},
                ),
              ),
            ),
          );
          await tester.tap(find.text('章节评分'));
          await tester.pumpAndSettle();

          final retryButton = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, '重新评分'),
          );
          expect(
            (
              failureVisible: find.text('评分失败').evaluate().isNotEmpty,
              stillRunning: find.text('后台评分中…').evaluate().isNotEmpty,
              canRetry: retryButton.onPressed != null,
            ),
            (failureVisible: true, stillRunning: false, canRetry: true),
            reason:
                'The rating worker finished. SQLite still reports ${observation.persistedStatus.name}.',
          );
          if (lockWrites) {
            expect(find.text('评分状态未能保存，请重新评分。'), findsOneWidget);
            final retried = await tester.runAsync(observation.retry);
            expect(retried?.status, QualityReportStatus.ready);
            expect(retried?.layeredResult, isNotNull);
          }
        },
      );
    }
  });

  group('trial generation and recovery', () {
    for (final schedule in _TrialSchedule.values) {
      test(
        switch (schedule) {
          _TrialSchedule.noSwitch =>
            'WF-00 a delayed final write publishes a candidate for its own scene',
          _TrialSchedule.switchBeforeModelResponse =>
            'WF-02 switching scenes cancels the old scene and leaves the new one untouched',
          _TrialSchedule.switchBeforeFinalSaveReturns =>
            'WF-01 switching scenes never files the old candidate under the new scene',
          _TrialSchedule.retryAfterInitialWriteFailure =>
            'WF-04 retry starts after the initial run snapshot write failed',
        },
        () async {
          final directory = await Directory.systemTemp.createTemp(
            'workflow-stress-',
          );
          addTearDown(() => directory.delete(recursive: true));
          final databasePath = '${directory.path}/authoring.db';
          final eventBus = AppEventBus();
          addTearDown(eventBus.dispose);
          final eventLog = AppEventLog(
            storage: createTestAppEventLogStorage(
              sqlitePath: '${directory.path}/telemetry.db',
              logsDirectory: directory,
            ),
          );
          addTearDown(eventLog.dispose);
          final settings = AppSettingsStore(
            storage: InMemoryAppSettingsStorage(),
            eventLog: eventLog,
          );
          addTearDown(settings.dispose);
          final workspace = AppWorkspaceStore(
            storage: InMemoryAppWorkspaceStorage(),
            eventBus: eventBus,
          );
          addTearDown(workspace.dispose);
          workspace.createProject(
            projectId: 'workflow-stress',
            projectName: '隔离测试',
          );
          workspace.createScene('檐下等雨', selectNewScene: false);
          workspace.createScene('岸边灯火', selectNewScene: false);
          final firstScope = workspace.currentSceneScopeId;
          final firstScene = workspace.currentScene;
          final secondScene = workspace.scenes.firstWhere(
            (scene) => scene.id != firstScene.id,
          );
          final storage = _DelayedPassedSceneWrite(databasePath);
          final generation = StoryGenerationStore(
            storage: _CachedGenerationState(storage),
            workspaceStore: workspace,
            eventBus: eventBus,
          );
          addTearDown(generation.dispose);
          final runDb = sqlite3.openInMemory();
          addTearDown(runDb.dispose);
          final runs = SqliteStoryGenerationRunStorage.borrowed(runDb);
          addTearDown(runs.dispose);
          final runner = _PausedSceneRunner(settingsStore: settings);
          final runStore = StoryGenerationRunStore(
            settingsStore: settings,
            workspaceStore: workspace,
            generationStore: generation,
            eventBus: eventBus,
            storage: runs,
            orchestratorFactory: (_) => runner,
          );
          addTearDown(runStore.dispose);
          await runStore.waitUntilReady();

          if (schedule == _TrialSchedule.retryAfterInitialWriteFailure) {
            runDb.execute('''
              CREATE TRIGGER fail_initial_run_write
              BEFORE INSERT ON story_generation_run_state
              BEGIN
                SELECT RAISE(ABORT, 'fixture: initial run write failed');
              END
              ''');
            await expectLater(
              runStore.runCurrentScene(),
              throwsA(isA<SqliteException>()),
            );
            expect(runStore.snapshot.status, StoryGenerationRunStatus.idle);
            runDb.execute('DROP TRIGGER fail_initial_run_write');
            runner.release.complete();
            storage.allowSaveToReturn.complete();
            await runStore.runCurrentScene();
          } else {
            final run = runStore.runCurrentScene();
            await runner.started.future;
            if (schedule != _TrialSchedule.switchBeforeModelResponse) {
              runner.release.complete();
              await storage.passedStateWritten.future;
            }
            expect(runStore.snapshot.status, StoryGenerationRunStatus.running);
            expect(runStore.snapshot.sceneId, firstScene.id);
            if (schedule != _TrialSchedule.noSwitch) {
              workspace.updateCurrentScene(
                sceneId: secondScene.id,
                recentLocation: secondScene.title,
              );
              await runStore.waitUntilReady();
              expect(runStore.snapshot.sceneId, secondScene.id);
              expect(runStore.snapshot.status, StoryGenerationRunStatus.idle);
            }
            if (schedule == _TrialSchedule.switchBeforeModelResponse) {
              runner.release.complete();
            }
            storage.allowSaveToReturn.complete();
            await run;
          }
          await generation.waitUntilReady();

          final oldRecord = await runs.load(sceneScopeId: firstScope);
          if (schedule == _TrialSchedule.switchBeforeModelResponse) {
            final projectRecord = await storage.load(
              projectId: workspace.currentProjectId,
            );
            final persistedScenes = StoryGenerationSnapshot.fromJson(
              projectRecord!,
            ).chapters.expand((chapter) => chapter.scenes);
            final firstState = persistedScenes.singleWhere(
              (scene) => scene.sceneId == firstScene.id,
            );
            final secondState = persistedScenes
                .where((scene) => scene.sceneId == secondScene.id)
                .firstOrNull;
            expect(
              (
                originalRunStatus: oldRecord?['status'],
                originalSceneStatus: firstState.status.name,
                originalTerminalReason: firstState.terminalReason,
                newSceneStatus: secondState?.status.name,
                newTerminalReason: secondState?.terminalReason,
              ),
              (
                originalRunStatus: 'cancelled',
                originalSceneStatus: 'blocked',
                originalTerminalReason: 'cancelled',
                newSceneStatus: null,
                newTerminalReason: null,
              ),
            );
            return;
          }
          final loaded = await runs.load(
            sceneScopeId: workspace.currentSceneScopeId,
          );
          final actual = (
            activeScene: runStore.snapshot.sceneId,
            modelStarted: runner.started.isCompleted,
            status: runStore.snapshot.status.name,
            onScreen: runStore.snapshot.candidateProse,
            storedScene: loaded?['sceneId'],
            storedCandidate: loaded?['candidateProse'],
            originalRunStatus: oldRecord?['status'],
          );
          expect(
            actual,
            schedule == _TrialSchedule.switchBeforeFinalSaveReturns
                ? (
                    activeScene: secondScene.id,
                    modelStarted: true,
                    status: 'idle',
                    onScreen: '',
                    storedScene: null,
                    storedCandidate: null,
                    originalRunStatus: 'cancelled',
                  )
                : (
                    activeScene: firstScene.id,
                    modelStarted: true,
                    status: 'completed',
                    onScreen: _proseFromFirstScene,
                    storedScene: firstScene.id,
                    storedCandidate: _proseFromFirstScene,
                    originalRunStatus: 'completed',
                  ),
          );
        },
      );
    }
  });
}

Future<
  ({
    ChapterQualityReportRecord report,
    QualityReportStatus persistedStatus,
    Future<ChapterQualityReportRecord> Function() retry,
  })
>
_rateWhileProviderDisconnects({required bool lockWrites}) async {
  final directory = await Directory.systemTemp.createTemp('rating-stress-');
  addTearDown(() => directory.delete(recursive: true));
  final dbPath = '${directory.path}/authoring.db';
  final storage = SqliteChapterQualityReportStorage(dbPath: dbPath);
  const scope = 'workflow-stress::scene';
  final store = ChapterQualityReportStore(
    storage: storage,
    fallbackProjectId: scope,
  );
  addTearDown(store.dispose);
  final model = _DisconnectingRatingModel();
  final engine = ChapterQualityEngine(
    reportStore: store,
    evaluatorFactory: () => SceneLiteraryQualityEvaluator(settingsStore: model),
    evaluatorModelRelease: () => 'fixture-model',
    proofreader: const LocalFastProofreader(),
    isAutoRatingEnabled: () => true,
    isAiReady: () => true,
  );
  ChapterQualityReportRecord start() => engine.enqueueEvaluation(
    projectId: 'workflow-stress',
    sceneScopeId: scope,
    chapterKey: '第一章',
    prose: '柳溪推开了门。“请把灯递给我。”',
    force: true,
  );
  final first = start();
  await model.started.future;
  expect(store.latestReport!.status, QualityReportStatus.running);
  final lockConnection = lockWrites ? sqlite3.open(dbPath) : null;
  try {
    lockConnection?.execute('BEGIN IMMEDIATE');
    model.disconnect.complete();
    await engine.waitForIdle();
  } finally {
    lockConnection?.dispose();
  }
  return (
    report: store.latestReport!,
    persistedStatus: storage.loadForScene(scope).single.status,
    retry: () async {
      model.isConnected = true;
      final retried = start();
      expect(retried.id, isNot(first.id));
      await engine.waitForIdle();
      return storage
          .loadForScene(scope)
          .singleWhere((report) => report.id == retried.id);
    },
  );
}

final class _DisconnectingRatingModel
    implements StoryGenerationSettingsContract {
  final started = Completer<void>();
  final disconnect = Completer<void>();
  bool isConnected = false;

  @override
  PromptLanguage get promptLanguage => PromptLanguage.zh;

  @override
  Future<AppLlmChatResult> requestAiCompletion({
    required List<AppLlmChatMessage> messages,
    int? maxTokens,
    void Function(String chunk)? onPartialText,
    String? traceName,
    Map<String, Object?> traceMetadata = const {},
    PromptReleaseRef? promptReleaseRef,
    PromptInvocationEvidence? promptInvocationEvidence,
    PromptVersion? promptVersion,
    String? stageId,
    String? callSiteId,
    String? variantId,
    String? generationBundleHash,
  }) async {
    if (isConnected) {
      return AppLlmChatResult.success(
        text: jsonEncode(cleanLiteraryQualityModelOutput()),
        providerModel: 'fixture-model',
      );
    }
    if (!started.isCompleted) started.complete();
    await disconnect.future;
    return const AppLlmChatResult.failure(
      failureKind: AppLlmFailureKind.network,
      detail: '模拟连接已断开',
    );
  }
}

final class _CachedGenerationState extends CachedProjectStorage
    implements StoryGenerationStorage {
  _CachedGenerationState(super.delegate);
}

final class _DelayedPassedSceneWrite extends SqliteStoryGenerationStorage {
  _DelayedPassedSceneWrite(String path) : super(dbPath: path);

  final passedStateWritten = Completer<void>();
  final allowSaveToReturn = Completer<void>();

  @override
  Future<void> save(
    Map<String, Object?> data, {
    required String projectId,
  }) async {
    await super.save(data, projectId: projectId);
    final hasPassingScene = StoryGenerationSnapshot.fromJson(data).chapters
        .expand((chapter) => chapter.scenes)
        .any((scene) => scene.status == StorySceneGenerationStatus.passed);
    if (hasPassingScene && !passedStateWritten.isCompleted) {
      passedStateWritten.complete();
      await allowSaveToReturn.future;
    }
  }
}

final class _PausedSceneRunner extends PipelineStageRunnerImpl {
  _PausedSceneRunner({required super.settingsStore});

  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<SceneRuntimeOutput> runPreparedScene(
    PreparedSceneBrief prepared, {
    ProjectMaterialSnapshot? materials,
    void Function()? onSpeculationReady,
  }) async {
    started.complete();
    await release.future;
    const acceptedReview = SceneReviewPassResult(
      status: SceneReviewStatus.pass,
      reason: '通过',
      rawText: '',
    );
    return SceneRuntimeOutput(
      brief: prepared.brief,
      resolvedCast: const [],
      director: const SceneDirectorOutput(text: '写人物在檐下等雨停。'),
      roleOutputs: const [],
      prose: const SceneProseDraft(text: _proseFromFirstScene, attempt: 1),
      review: const SceneReviewResult(
        judge: acceptedReview,
        consistency: acceptedReview,
        decision: SceneReviewDecision.pass,
      ),
      proseAttempts: 1,
      softFailureCount: 0,
    );
  }
}

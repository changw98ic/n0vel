import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../../features/author_feedback/data/author_feedback_store.dart';
import '../../features/author_feedback/domain/author_feedback_models.dart';
import '../../features/review_tasks/data/review_task_mapper.dart';
import '../../features/review_tasks/data/review_task_store.dart';
// Intentional: run store bridges app state to feature pipeline.
import '../../features/story_generation/data/pipeline_stage_runner_impl.dart';
import '../../features/story_generation/data/generation_commit_coordinator.dart';
import '../../features/story_generation/data/generation_ledger.dart';
import '../../features/story_generation/data/generation_ledger_candidate_finalizer.dart';
import '../../features/story_generation/data/generation_ledger_digest.dart';
import '../../features/story_generation/data/generation_ledger_models.dart';
import '../../features/story_generation/data/generation_outbox_worker.dart';
import '../../features/story_generation/data/generation_stage_checkpoint_codec.dart';
import '../../features/story_generation/data/generation_pipeline_config_workspace.dart';
import '../../features/story_generation/data/formal_evaluation_policy.dart';
import '../../features/story_generation/data/scene_context_assembler.dart';
import '../../features/story_generation/data/story_generation_models.dart';
import '../../features/story_generation/data/story_material_snapshot_builder.dart';
import '../events/app_domain_events.dart';
import '../events/app_event_bus.dart';
import '../logging/app_event_log.dart';
import 'app_store_listenable.dart';
import 'app_scene_context_store.dart';
import 'app_draft_store.dart';
import 'app_settings_store.dart';
import 'app_storage_clone.dart';
import 'app_workspace_store.dart';
import 'story_generation_run_storage.dart';
import 'story_generation_store.dart';
import 'story_outline_store.dart';

part 'story_generation_run/story_generation_run_snapshot.dart';
part 'story_generation_run/story_generation_run_scene_brief.dart';
part 'story_generation_run/story_generation_run_scene_state.dart';
part 'story_generation_run/story_generation_run_snapshot_mapping.dart';
part 'story_generation_run/story_generation_run_snapshot_persistence.dart';
part 'story_generation_run/story_generation_run_batch.dart';

typedef StoryGenerationLifecycleRunIdFactory =
    String Function(String sceneScopeId);

typedef _SceneRun = ({
  int token,
  String projectId,
  String sceneScopeId,
  SceneRecord scene,
  bool batch,
});

class StoryGenerationRunStore extends AppStoreListenable {
  StoryGenerationRunStore({
    required AppSettingsStore settingsStore,
    required AppWorkspaceStore workspaceStore,
    required StoryGenerationStore generationStore,
    AppSceneContextStore? sceneContextStore,
    StoryOutlineStore? outlineStore,
    AuthorFeedbackStore? authorFeedbackStore,
    RoleplaySessionStore? roleplaySessionStore,
    CharacterMemoryStore? characterMemoryStore,
    ReviewTaskStore? reviewTaskStore,
    AppEventBus? eventBus,
    AppEventLog? eventLog,
    StoryGenerationRunStorage? storage,
    SceneContextAssembler? sceneContextAssembler,
    StoryMaterialSnapshotBuilder? materialSnapshotBuilder,
    AppDraftStore? draftStore,
    GenerationLedgerSqliteStore? generationLedger,
    GenerationLedgerCandidateFinalizer? generationCandidateFinalizer,
    GenerationCommitCoordinator? generationCommitCoordinator,
    GenerationOutboxWorker? generationOutboxWorker,
    PipelineStageRunnerImpl Function(AppSettingsStore settingsStore)?
    orchestratorFactory,
    StoryGenerationLifecycleRunIdFactory? lifecycleRunIdFactory,
    this.allowLocalOnlyFallback = true,
    this.formalEvaluation = false,
  }) : _settingsStore = settingsStore,
       _workspaceStore = workspaceStore,
       _generationStore = generationStore,
       _sceneContextStore = sceneContextStore,
       _outlineStore = outlineStore,
       _authorFeedbackStore = authorFeedbackStore,
       _reviewTaskStore = reviewTaskStore,
       _materialSnapshotBuilder =
           materialSnapshotBuilder ?? const StoryMaterialSnapshotBuilder(),
       _draftStore = draftStore,
       _generationLedger = generationLedger,
       _generationCandidateFinalizer = generationCandidateFinalizer,
       _generationCommitCoordinator = generationCommitCoordinator,
       _generationOutboxWorker = generationOutboxWorker,
       _eventBus = eventBus,
       _eventLog = eventLog,
       _storage = storage ?? createDefaultStoryGenerationRunStorage(),
       _lifecycleRunIdFactory = lifecycleRunIdFactory,
       _orchestratorFactory =
           orchestratorFactory ??
           ((settingsStore) {
             final pipelineConfig = generationPipelineConfigFromWorkspace(
               workspaceStore,
             );
             if (!pipelineConfig.contentRedrawAllowed) {
               return PipelineStageRunnerImpl.sealedProduction(
                 settingsStore: settingsStore,
                 pipelineConfig: pipelineConfig,
                 roleplaySessionStore: roleplaySessionStore,
                 characterMemoryStore: characterMemoryStore,
               );
             }
             return PipelineStageRunnerImpl(
               settingsStore: settingsStore,
               pipelineConfig: pipelineConfig,
               roleplaySessionStore: roleplaySessionStore,
               characterMemoryStore: characterMemoryStore,
             );
           }) {
    if (formalEvaluation && allowLocalOnlyFallback) {
      throw ArgumentError('formal evaluation cannot allow local-only fallback');
    }
    _activeSceneScopeId = _workspaceStore.currentSceneScopeId;
    _snapshot = _idleSnapshotForCurrentScene();
    _projectDeletedSubscription = _eventBus?.listen<ProjectDeletedEvent>(
      _handleProjectDeleted,
    );
    _sceneChangedSubscription = _eventBus?.listen<SceneChangedEvent>(
      (e) => _handleSceneScopeChanged(e.sceneScopeId),
    );
    _projectScopeChangedSubscription = _eventBus
        ?.listen<ProjectScopeChangedEvent>(
          (e) => _handleSceneScopeChanged(e.sceneScopeId),
        );
    _readyFuture = _restoreCurrentScope();
    unawaited(_readyFuture);
  }

  final AppSettingsStore _settingsStore;
  final AppWorkspaceStore _workspaceStore;
  final StoryGenerationStore _generationStore;
  final AppSceneContextStore? _sceneContextStore;
  final StoryOutlineStore? _outlineStore;
  final AuthorFeedbackStore? _authorFeedbackStore;
  final ReviewTaskStore? _reviewTaskStore;
  final StoryMaterialSnapshotBuilder _materialSnapshotBuilder;
  final AppDraftStore? _draftStore;
  final GenerationLedgerSqliteStore? _generationLedger;
  final GenerationLedgerCandidateFinalizer? _generationCandidateFinalizer;
  final GenerationCommitCoordinator? _generationCommitCoordinator;
  final GenerationOutboxWorker? _generationOutboxWorker;
  final Set<Future<int>> _pendingOutboxDrains = <Future<int>>{};
  final AppEventBus? _eventBus;
  final AppEventLog? _eventLog;
  final StoryGenerationRunStorage _storage;
  final StoryGenerationLifecycleRunIdFactory? _lifecycleRunIdFactory;

  /// Allows the interactive app to use deterministic local generation when
  /// its provider configuration is not ready.
  ///
  /// A formal evaluation runtime disables this fallback after validating its
  /// frozen route so a newly released or purpose-built model identifier still
  /// exercises the real production pipeline.
  final bool allowLocalOnlyFallback;
  final bool formalEvaluation;
  final PipelineStageRunnerImpl Function(AppSettingsStore settingsStore)
  _orchestratorFactory;
  final Map<String, StoryGenerationRunSnapshot> _snapshotsBySceneScope =
      <String, StoryGenerationRunSnapshot>{};
  final Map<String, List<String>> _directorFeedbackBySceneScope =
      <String, List<String>>{};
  final Map<String, ChapterBatchGenerationJob?> _batchesByProject = {};
  final Map<String, Future<void>> _batchRestores = {};
  _ChapterBatchExecution? _batchExecution;
  late String _activeSceneScopeId;
  late StoryGenerationRunSnapshot _snapshot;
  Future<void> _readyFuture = Future<void>.value();
  int _mutationVersion = 0;
  int _runToken = 0;
  _SceneRun? _activeRun;
  StreamSubscription<ProjectDeletedEvent>? _projectDeletedSubscription;
  StreamSubscription<SceneChangedEvent>? _sceneChangedSubscription;
  StreamSubscription<ProjectScopeChangedEvent>?
  _projectScopeChangedSubscription;

  StoryGenerationRunSnapshot get snapshot => _snapshot;
  String get activeSceneScopeId => _activeSceneScopeId;
  Future<void> get ready => _readyFuture;
  ChapterBatchGenerationJob? get batchJob =>
      _batchesByProject[_workspaceStore.currentProjectId];
  bool get isBatchRunning => _batchExecution != null;
  bool get isBatchCancelling => _batchExecution?.cancelled ?? false;

  Future<StoryGenerationRunPhaseTransitionResult> transitionCurrentPhase(
    StoryGenerationRunPhase nextPhase,
  ) async {
    final transition = StoryGenerationRunPhaseTransitions.validate(
      _snapshot.phase,
      nextPhase,
    );
    if (!transition.accepted) {
      return transition;
    }
    await _setSnapshot(_snapshot.copyWith(phase: nextPhase));
    return transition;
  }

  Future<Map<String, Object?>> exportProjectJson() async {
    await waitUntilReady();
    final projectId = _workspaceStore.currentProjectId;
    final sceneRunsByScope = <String, Object?>{};
    for (final scene in _workspaceStore.scenes) {
      final sceneScopeId = '$projectId::${scene.id}';
      final cached = _snapshotsBySceneScope[sceneScopeId];
      if (cached != null && cached.hasRun) {
        sceneRunsByScope[sceneScopeId] = cached.toJson();
        continue;
      }
      final restored = await _storage.load(sceneScopeId: sceneScopeId);
      if (restored == null) {
        continue;
      }
      final restoredSnapshot = StoryGenerationRunSnapshot.fromJson({
        for (final entry in restored.entries)
          entry.key: cloneStorageValue(entry.value),
      });
      if (!restoredSnapshot.hasRun) {
        continue;
      }
      sceneRunsByScope[sceneScopeId] = restoredSnapshot.toJson();
    }
    return {'projectId': projectId, 'sceneRunsByScope': sceneRunsByScope};
  }

  Future<void> importProjectJson(Map<String, Object?> data) async {
    final projectId = _workspaceStore.currentProjectId;
    final knownSceneScopeIds = {
      for (final scene in _workspaceStore.scenes) '$projectId::${scene.id}',
    };
    for (final sceneScopeId in knownSceneScopeIds) {
      _snapshotsBySceneScope.remove(sceneScopeId);
      _directorFeedbackBySceneScope.remove(sceneScopeId);
      await _storage.clear(sceneScopeId: sceneScopeId);
    }

    final rawByScope = data['sceneRunsByScope'];
    if (rawByScope is Map) {
      for (final entry in rawByScope.entries) {
        final sceneScopeId = entry.key.toString();
        if (entry.value is! Map) {
          continue;
        }
        final payload = _asStringObjectMap(entry.value);
        await _storage.save(payload, sceneScopeId: sceneScopeId);
        final restoredSnapshot = StoryGenerationRunSnapshot.fromJson(payload);
        _snapshotsBySceneScope[sceneScopeId] = restoredSnapshot;
        _directorFeedbackBySceneScope[sceneScopeId] = [
          for (final message in restoredSnapshot.messages)
            if (message.kind == StoryGenerationRunMessageKind.authorFeedback &&
                message.body.trim().isNotEmpty)
              message.body.trim(),
        ];
      }
    }

    _mutationVersion += 1;
    _snapshot = _idleSnapshotForCurrentScene();
    _readyFuture = _restoreCurrentScene();
    unawaited(_readyFuture);
    notifyListeners();
  }

  Future<void> waitUntilReady() async {
    while (true) {
      final currentReadyFuture = _readyFuture;
      await currentReadyFuture;
      if (identical(currentReadyFuture, _readyFuture)) {
        return;
      }
    }
  }

  void _handleProjectDeleted(ProjectDeletedEvent event) {
    final sceneScopePrefix = '${event.projectId}::';
    _mutationVersion += 1;
    _snapshotsBySceneScope.removeWhere(
      (key, _) => key == event.projectId || key.startsWith(sceneScopePrefix),
    );
    _directorFeedbackBySceneScope.removeWhere(
      (key, _) => key == event.projectId || key.startsWith(sceneScopePrefix),
    );
    _batchesByProject.remove(event.projectId);
    if (_batchExecution?.projectId == event.projectId) {
      _batchExecution!.cancelled = true;
      _batchExecution!.discarded = true;
    }
    if (_activeRun?.projectId == event.projectId) {
      _activeRun = null;
      _runToken += 1;
    }
    unawaited(_storage.clearProject(event.projectId));
  }

  Future<void> runCurrentScene({
    bool forceFailure = false,
    String? outlineOverride,
    String? rulesOverride,
  }) async {
    final sceneScopeId = _activeSceneScopeId;
    if (_batchRestores.containsKey(_workspaceStore.currentProjectId)) {
      await waitUntilReady();
    }
    await _generationStore.waitUntilReady();
    await _authorFeedbackStore?.waitUntilReady();
    await _reviewTaskStore?.waitUntilReady();
    // A second click must join the already active scene run. In particular it
    // must not increment the token and cause the first provider request to be
    // treated as stale while a second request is dispatched.
    if (sceneScopeId != _activeSceneScopeId ||
        _activeRun?.sceneScopeId == sceneScopeId) {
      return;
    }
    if (isBatchRunning) {
      throw StateError('多章批量生成正在运行，请在批次结束后试写本场。');
    }
    final run = _beginRun();
    try {
      await _executeSceneRun(
        run,
        forceFailure: forceFailure,
        outlineOverride: outlineOverride,
        rulesOverride: rulesOverride,
      );
    } finally {
      _finishRun(run.token);
    }
  }

  Future<void> _executeSceneRun(
    _SceneRun run, {
    required bool forceFailure,
    required String? outlineOverride,
    required String? rulesOverride,
    String? batchResumeRunId,
    Future<void> Function(String runId)? onRunStarted,
  }) async {
    final runSceneScopeId = run.sceneScopeId;
    bool isCurrentRun() =>
        _activeRun?.token == run.token &&
        (run.batch
            ? _batchExecution?.cancelled == false
            : _activeSceneScopeId == runSceneScopeId);
    StoryGenerationRunSnapshot runSnapshot() =>
        run.batch ? _snapshotsBySceneScope[runSceneScopeId]! : _snapshot;
    Future<void> saveSnapshot(StoryGenerationRunSnapshot next) =>
        _setSnapshot(next, sceneScopeId: runSceneScopeId);

    var operation = 'restore_candidate_namespace';
    String? lifecycleRunId;
    SceneBrief? terminalBrief;
    PipelineStageRunnerImpl? pipeline;
    try {
      // An explicit author edit always reuses the run's ledger namespace even
      // when a controlled/offline runner produced no stage checkpoint.  Treating
      // it as a new run violates the one-active-run-per-scene constraint and,
      // more importantly, would detach N+1 from its source candidate.
      final pendingEditedNamespace =
          !run.batch &&
              _generationLedger != null &&
              _snapshot.runId.isNotEmpty &&
              _snapshot.status != StoryGenerationRunStatus.cancelled
          ? _generationLedger.loadUnfinalizedCandidateNamespace(
              runId: _snapshot.runId,
            )
          : null;
      final authorRevision = pendingEditedNamespace == null
          ? null
          : _generationCandidateFinalizer?.loadAuthorRevision(
              runId: _snapshot.runId,
              candidateRevision: pendingEditedNamespace.candidateRevision,
            );
      final previousRunId = run.batch ? batchResumeRunId : _snapshot.runId;
      final resuming =
          authorRevision != null ||
          (previousRunId != null && _canResumeRun(previousRunId, run));
      operation = 'resolve_run_id';
      final runId = resuming
          ? previousRunId!
          : _newLifecycleRunId(runSceneScopeId, run.token);
      lifecycleRunId = runId;
      if (onRunStarted != null) await onRunStarted(runId);
      if (!isCurrentRun()) return;
      operation = 'build_scene_materials';
      final currentScene = run.scene;
      final revisionRequests = _activeRevisionRequestsForCurrentScene(
        chapterId: currentScene.chapterLabel,
        sceneId: currentScene.id,
      );
      final continuity = await _readSceneContinuity(run);
      if (!isCurrentRun()) return;
      if (run.batch && _workspaceStore.currentProjectId != run.projectId) {
        throw StateError(_batchProjectChanged);
      }
      final brief = _materialSnapshotBuilder.buildSceneBrief(
        workspaceStore: _workspaceStore,
        targetScene: currentScene,
        outlineStore: _outlineStore,
        sceneSummaryOverride: outlineOverride,
        savedProse: continuity.savedProse,
        runtimeMetadata: _runtimeMetadata(
          revisionRequests: revisionRequests,
          rulesOverride: rulesOverride,
          continuityLedger: continuity.ledger,
          revisedPriorSceneIds: continuity.revisedPriorSceneIds,
          priorSceneContext: continuity.priorSceneContext,
        ),
        formalExecution: formalEvaluation,
      );
      final baseParticipants = _participantsForBrief(brief);
      final materials = _materialsWithContinuityLedger(
        _materialSnapshotBuilder.build(
          workspaceStore: _workspaceStore,
          sceneContextStore: run.batch ? null : _sceneContextStore,
          outlineStore: _outlineStore,
          reviewTaskStore: _reviewTaskStore,
        ),
        continuity.ledger,
        continuity.priorSceneContext,
      );
      operation = 'persist_running_snapshot';
      await saveSnapshot(
        StoryGenerationRunSnapshot(
          status: StoryGenerationRunStatus.running,
          phase: StoryGenerationRunPhase.draft,
          sceneId: brief.sceneId,
          sceneLabel: _sceneLabel(currentScene),
          headline: authorRevision != null
              ? 'AI 正在复审作者改稿'
              : (resuming ? 'AI 正在恢复本章' : 'AI 正在准备本章'),
          summary: authorRevision != null
              ? '正在检查作者提交的候选稿原文。通过复审后可采纳。'
              : '正在整理章节目标、出场人物和改稿检查；正文不会被直接覆盖。',
          stageSummary: authorRevision != null
              ? '正在复审候选稿'
              : (resuming ? '正在校验并恢复阶段记录' : '正在准备候选稿'),
          runId: runId,
          participants: baseParticipants,
          messages: [
            StoryGenerationRunMessage(
              title: '进行中',
              body: authorRevision != null
                  ? '正在使用提交的原文进行审稿和评分。'
                  : run.batch
                  ? '生成的候选稿将按批次设置自动采纳并保存。'
                  : 'AI 已开始按当前章节资料试写；生成内容会先作为候选记录，等待作者确认。',
              kind: StoryGenerationRunMessageKind.status,
            ),
            ..._revisionRequestMessages(revisionRequests),
          ],
        ),
      );
      if (!isCurrentRun()) return;
      operation = 'persist_running_scene_state';
      await _recordSceneState(
        projectId: run.projectId,
        brief: brief,
        status: StorySceneGenerationStatus.roleRunning,
        reviewStatus: StoryReviewStatus.pending,
      );
      if (!isCurrentRun()) return;
      if (forceFailure) {
        operation = 'persist_blocked_scene_state';
        await _recordSceneState(
          projectId: run.projectId,
          brief: brief,
          status: StorySceneGenerationStatus.blocked,
          reviewStatus: StoryReviewStatus.failed,
        );
        if (!isCurrentRun()) return;
        operation = 'persist_failed_snapshot';
        await saveSnapshot(
          runSnapshot().copyWith(
            status: StoryGenerationRunStatus.failed,
            phase: StoryGenerationRunPhase.fail,
            headline: 'AI 试写失败',
            summary: 'AI 写作在生成正文前停止，正文未被改动。',
            stageSummary: '失败',
            errorDetail: 'force-failure',
            messages: [
              ...runSnapshot().messages,
              const StoryGenerationRunMessage(
                title: '运行失败摘要',
                body: '这次 AI 试写已被停止，正文未被改动。',
                kind: StoryGenerationRunMessageKind.error,
              ),
            ],
          ),
        );
        return;
      }

      terminalBrief = brief;
      operation = 'prepare_pipeline';
      if (run.batch && _workspaceStore.currentProjectId != run.projectId) {
        throw StateError(_batchProjectChanged);
      }
      final orchestrator = _orchestratorFactory(_settingsStore);
      pipeline = orchestrator;
      // The runner is the only component allowed to prepare a provider-facing
      // brief.  Reuse the exact immutable object for both ledger admission and
      // execution so capture, intent, fingerprint and prose cannot describe
      // subtly different scene inputs.
      final preparedBrief = orchestrator.prepareSceneBrief(
        brief,
        materials: materials,
      );
      final preparedMaterials = preparedBrief.materials!;
      GenerationRunCapture? ledgerCapture;
      final ledgerFinalizer = _generationCandidateFinalizer;
      if (ledgerFinalizer != null) {
        operation = 'admit_run';
        ledgerCapture = ledgerFinalizer.startRun(
          runId: runId,
          requestId: runId,
          projectId: brief.projectId ?? '',
          chapterId: brief.chapterId,
          sceneId: brief.sceneId,
          sceneScopeId: runSceneScopeId,
          baseDraft: continuity.baseDraft,
          brief: preparedBrief.brief,
          materials: preparedMaterials,
          nowMs: DateTime.now().millisecondsSinceEpoch,
          preparedBriefDigest: preparedBrief.digest,
        );
        if (resuming) {
          operation = 'check_resumed_draft';
          final draft = _generationLedger!.db.select(
            'SELECT text_body FROM draft_documents WHERE project_id = ?',
            [runSceneScopeId],
          ).singleOrNull;
          final savedText = draft == null ? '' : draft['text_body'] as String;
          if (ledgerCapture.baseDraftHash !=
              GenerationLedgerDigest.text(savedText)) {
            throw const GenerationDraftConflict(
              _generationDraftConflictMessage,
            );
          }
        }
      }
      orchestrator.generationLedger = _generationLedger;
      orchestrator.deferFinalizationCheckpointToCandidateLedger =
          ledgerFinalizer != null;
      orchestrator.isRunCancelled = () => !isCurrentRun();
      orchestrator.checkpointRunId = runId;
      orchestrator.authorRevision = authorRevision;
      orchestrator.checkpointProseRevision = authorRevision == null
          ? 0
          : pendingEditedNamespace!.sourceProseRevision;
      final ledger = _generationLedger;
      if (ledger != null && ledgerCapture != null) {
        orchestrator.checkpointProvenance = GenerationCheckpointProvenance(
          baseDraftDigest: _checkpointDigest(ledgerCapture.baseDraftHash),
          materialDigest: _checkpointDigest(ledgerCapture.materialDigest),
          promptDigest: _checkpointDigest(
            GenerationLedgerDigest.object({
              'pipelinePromptContract': 'pipeline-prompts-v10',
              // Stage input DTOs are intentionally compact, so the immutable
              // run capture must bind the brief as well as provider language.
              // A changed outline/target can never replay a prior prefix.
              'runInputDigest': ledgerCapture.inputDigest,
              'promptLanguage': _settingsStore.promptLanguage.name,
            }),
          ),
          modelDigest: _checkpointDigest(
            GenerationLedgerDigest.text(
              'prompt-language:${_settingsStore.promptLanguage.name}',
            ),
          ),
        );
        orchestrator.checkpointStore = GenerationLedgerCheckpointStore(
          ledger: ledger,
          provenance: orchestrator.checkpointProvenance!,
        );
      }
      operation = 'execute_pipeline';
      final output = await orchestrator.runPreparedScene(
        preparedBrief,
        // Preserve this argument for runner test doubles while guaranteeing
        // that ledger admission and provider execution receive the same
        // detached object.
        materials: preparedMaterials,
      );
      if (!isCurrentRun()) return;
      operation = 'validate_candidate';
      if (output.prose.text.trim().isEmpty) {
        throw StateError(
          'Story pipeline completed without candidate prose; refusing to '
          'claim that a recoverable candidate was retained.',
        );
      }
      if (run.batch && output.review.decision != SceneReviewDecision.pass) {
        throw StateError(
          output.review.feedback.isEmpty
              ? output.review.decision.name
              : output.review.feedback,
        );
      }
      DurableCandidateReference? durableCandidate;
      if (ledgerFinalizer != null) {
        operation = 'persist_candidate';
        durableCandidate = ledgerFinalizer.finalize(
          runId: runId,
          output: output,
          capture: ledgerCapture!,
          nowMs: DateTime.now().millisecondsSinceEpoch,
          targetCandidateRevision: authorRevision == null
              ? null
              : pendingEditedNamespace!.candidateRevision,
        );
      }
      final (sceneStatus, reviewStatus) = switch (output.review.decision) {
        SceneReviewDecision.pass => (
          StorySceneGenerationStatus.passed,
          StoryReviewStatus.passed,
        ),
        SceneReviewDecision.rewriteProse => (
          StorySceneGenerationStatus.blocked,
          StoryReviewStatus.softFailed,
        ),
        SceneReviewDecision.replanScene => (
          StorySceneGenerationStatus.blocked,
          StoryReviewStatus.failed,
        ),
      };
      operation = 'persist_scene_result';
      if (!run.batch) {
        await _recordSceneState(
          projectId: run.projectId,
          brief: brief,
          status: sceneStatus,
          reviewStatus: reviewStatus,
        );
      }
      if (!isCurrentRun()) return;
      operation = 'persist_candidate_snapshot';
      await saveSnapshot(
        runSnapshot().copyWith(
          phase: StoryGenerationRunPhase.candidate,
          stageSummary: '候选稿已生成',
        ),
      );
      if (!isCurrentRun()) return;
      await saveSnapshot(
        _snapshotFromOutput(
          output,
          sceneScopeId: runSceneScopeId,
          sceneLabel: runSnapshot().sceneLabel,
          runId: runId,
          durableCandidate: durableCandidate,
        ),
      );
      if (!isCurrentRun()) return;
      operation = 'persist_review_tasks';
      _persistReviewTasks(output.review, brief, runSceneScopeId);
    } on Object catch (error, stackTrace) {
      final brief = terminalBrief;
      if (brief != null && !isCurrentRun()) return;
      final terminal = brief == null
          ? null
          : _terminalSnapshotForPipelineError(error);
      _logRunError(
        run: run,
        runId: operation == 'restore_candidate_namespace'
            ? _snapshot.runId
            : lifecycleRunId,
        operation: operation,
        stageId: operation == 'execute_pipeline'
            ? pipeline?.failureStageFor(error)
            : null,
        terminalStatus: terminal?.status,
        error: error,
        stackTrace: stackTrace,
      );
      if (brief == null || terminal == null) rethrow;
      try {
        final ledger = _generationLedger;
        if (ledger != null) {
          operation = 'mark_run_terminal';
          try {
            ledger.markRunTerminal(
              runId: lifecycleRunId!,
              status: terminal.status.name,
              phase: terminal.phase.name,
              blockedStage: _blockedStageFor(terminal.status),
              errorCode: _terminalErrorCode(error),
              updatedAtMs: DateTime.now().millisecondsSinceEpoch,
            );
          } on GenerationLedgerInvariantViolation {
            // Preserve the original pipeline failure. Recovery bookkeeping may
            // legitimately lose a race with an already-terminal run and must
            // never replace the actionable provider/pipeline error.
          }
        }
        operation = 'persist_terminal_scene_state';
        await _recordSceneState(
          projectId: run.projectId,
          brief: brief,
          status: StorySceneGenerationStatus.blocked,
          reviewStatus: StoryReviewStatus.failed,
        );
        if (!isCurrentRun()) return;
        operation = 'persist_terminal_snapshot';
        await saveSnapshot(
          runSnapshot().copyWith(
            status: terminal.status,
            phase: terminal.phase,
            sceneId: brief.sceneId,
            headline: terminal.headline,
            summary: terminal.summary,
            stageSummary: terminal.stageSummary,
            errorDetail: error is GenerationDraftConflict
                ? _generationDraftConflictMessage
                : error.toString(),
            messages: [
              ..._authorFeedbackMessages(runSceneScopeId),
              StoryGenerationRunMessage(
                title: terminal.messageTitle,
                body: terminal.messageBody,
                kind: StoryGenerationRunMessageKind.error,
              ),
            ],
          ),
        );
      } on Object catch (bookkeepingError, bookkeepingStackTrace) {
        _logRunError(
          run: run,
          runId: lifecycleRunId,
          operation: operation,
          error: bookkeepingError,
          stackTrace: bookkeepingStackTrace,
        );
        rethrow;
      }
    }
  }

  Future<void> beginEditedCandidateRevision(String prose) async {
    _ensureCandidateIsInteractive();
    final ledger = _generationLedger;
    if (ledger == null || !_snapshot.hasDisplayableDurableCandidate) {
      throw StateError('no durable candidate is available for author editing');
    }
    ledger.createEditedWorkingRevision(
      runId: _snapshot.runId,
      sourceCandidateRevision: _snapshot.candidateProof!.candidateRevision,
      prose: prose,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _setSnapshot(
      _snapshot.copyWith(
        status: StoryGenerationRunStatus.running,
        phase: StoryGenerationRunPhase.candidate,
        candidateProse: prose,
        clearCandidateProof: true,
        headline: '作者改稿待复审',
        summary: '已建立新的候选命名空间，等待终审与质量门。',
        stageSummary: '等待重新验证',
      ),
    );
  }

  Future<bool> cancelCurrentRun() async {
    if (_activeRun?.batch == true) {
      if (_activeRun?.sceneScopeId != _activeSceneScopeId) return false;
      await cancelBatchGeneration();
      return true;
    }
    final runSnapshot = _snapshot;
    final active = _activeRun;
    final runSceneScopeId = active?.sceneScopeId ?? _activeSceneScopeId;
    final runProjectId = active?.projectId ?? _generationStore.activeProjectId;
    final activeRun =
        runSnapshot.status == StoryGenerationRunStatus.running &&
        runSceneScopeId == _activeSceneScopeId &&
        (active != null || runSnapshot.runId.isNotEmpty);
    final blockedRun = switch (runSnapshot.status) {
      StoryGenerationRunStatus.preliminaryReviewBlocked ||
      StoryGenerationRunStatus.finalReviewBlocked ||
      StoryGenerationRunStatus.qualityBlocked ||
      StoryGenerationRunStatus.budgetBlocked ||
      StoryGenerationRunStatus.conflict => true,
      StoryGenerationRunStatus.idle ||
      StoryGenerationRunStatus.running ||
      StoryGenerationRunStatus.completed ||
      StoryGenerationRunStatus.failed ||
      StoryGenerationRunStatus.cancelled => false,
    };
    if (!activeRun && !blockedRun) {
      return false;
    }
    // Invalidate the pipeline before any awaited ledger/scene-state work. A
    // late provider result must observe the cancelled token and stop before
    // it can finalize a candidate or write a new checkpoint.
    _runToken += 1;
    _activeRun = null;
    await _cancelSceneRun(
      runSnapshot,
      projectId: runProjectId,
      sceneScopeId: runSceneScopeId,
      scene: active?.scene ?? _workspaceStore.currentScene,
      wasRunning: activeRun,
    );
    return true;
  }

  Future<void> _cancelSceneRun(
    StoryGenerationRunSnapshot runSnapshot, {
    required String projectId,
    required String sceneScopeId,
    required SceneRecord scene,
    required bool wasRunning,
  }) async {
    final runId = runSnapshot.runId;
    await _recordCancelledScene(projectId, scene);
    if (_generationLedger != null && runId.isNotEmpty) {
      try {
        _generationLedger.markRunTerminal(
          runId: runId,
          status: 'cancelled',
          phase: 'cancel',
          errorCode: 'cancelled',
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
      } on GenerationLedgerInvariantViolation {
        // A pipeline that won the terminal race already owns the ledger
        // state. Cancellation still needs to close the UI surface safely.
      }
    }
    final cancelledSnapshot = runSnapshot.copyWith(
      status: StoryGenerationRunStatus.cancelled,
      phase: StoryGenerationRunPhase.cancel,
      headline: 'AI 试写已取消',
      summary: wasRunning
          ? '这次 AI 试写已停止，已保留停止前的记录。'
          : '作者已取消这条被阻断的运行；没有候选或权威写入会被提交。',
      stageSummary: '已取消',
      errorDetail: 'cancelled',
      messages: [
        ...runSnapshot.messages,
        const StoryGenerationRunMessage(
          title: '运行已取消',
          body: '用户停止了当前运行；已完成的阶段记录会保留，后续异步结果将被忽略。',
          kind: StoryGenerationRunMessageKind.status,
        ),
      ],
    );
    await _setSnapshot(cancelledSnapshot, sceneScopeId: sceneScopeId);
  }

  /// Commits the currently displayed durable proof.  Snapshot prose is never
  /// used as commit input; every hash comes from the proof pointer persisted
  /// at finalization time.
  Future<GenerationCommitResult> acceptCurrentCandidate({
    String? acceptIdempotencyKey,
    bool scheduleOutboxDrain = true,
  }) async {
    final candidate = _snapshot;
    final sceneScopeId = _activeSceneScopeId;
    _ensureCandidateIsInteractive();
    final draftStore = _draftStore ?? _generationCommitCoordinator?.draftStore;
    return _acceptCandidate(
      candidate: candidate,
      sceneScopeId: sceneScopeId,
      projectId: _workspaceStore.currentProjectId,
      acceptIdempotencyKey: acceptIdempotencyKey,
      scheduleOutboxDrain: scheduleOutboxDrain,
      verifyAfterFlush: () {
        if (draftStore != null &&
            (sceneScopeId != _activeSceneScopeId ||
                candidate.runId != _snapshot.runId ||
                candidate.candidateProof?.candidateHash !=
                    _snapshot.candidateProof?.candidateHash)) {
          throw StateError(
            'The scene or candidate changed while saving the draft.',
          );
        }
      },
    );
  }

  Future<GenerationCommitResult> _acceptCandidate({
    required StoryGenerationRunSnapshot candidate,
    required String sceneScopeId,
    required String projectId,
    required void Function() verifyAfterFlush,
    List<SceneRecord>? scenes,
    String? acceptIdempotencyKey,
    bool scheduleOutboxDrain = true,
    bool batch = false,
  }) async {
    final coordinator = _generationCommitCoordinator;
    if (coordinator == null || !candidate.hasDurableCandidateProof) {
      throw StateError(
        'No durable candidate proof is available for author acceptance.',
      );
    }
    final proof = candidate.candidateProof!;
    final ledger = _generationLedger;
    if (ledger == null ||
        !ledger.isRunBoundToGenerationBundle(
          runId: candidate.runId,
          generationBundleHash: proof.generationBundleHash,
        )) {
      throw StateError(
        'Candidate generation bundle evidence is unavailable or mismatched.',
      );
    }
    final draftStore = _draftStore ?? coordinator.draftStore;
    if (draftStore != null) {
      await draftStore.flushForScope(sceneScopeId);
    }
    verifyAfterFlush();
    final result = coordinator.accept(
      GenerationCommitRequest(
        acceptIdempotencyKey:
            acceptIdempotencyKey ??
            'accept:${candidate.runId}:${proof.candidateRevision}',
        runId: candidate.runId,
        candidateRevision: proof.candidateRevision,
        projectId: projectId,
        sceneScopeId: sceneScopeId,
        candidateHash: proof.candidateHash,
        expectedBaseDraftHash: proof.baseDraftHash,
        expectedMaterialDigest: proof.materialDigest,
        expectedInputDigest: proof.inputDigest,
        expectedFinalProseHash: proof.finalProseHash,
        expectedDeterministicGateEvidenceHash:
            proof.deterministicGateEvidenceHash,
        expectedFinalCouncilEvidenceHash: proof.finalCouncilEvidenceHash,
        expectedQualityEvidenceHash: proof.qualityEvidenceHash,
        expectedPendingWriteSetHash: proof.pendingWriteSetHash,
        committedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (candidate.phase != StoryGenerationRunPhase.commit) {
      await _generationStore.clearDownstreamReview(
        projectId,
        candidate.sceneId,
      );
      if (result.receipt.previousDraftHash !=
          result.receipt.committedDraftHash) {
        await _generationStore.markFollowingScenesForReview(
          projectId: projectId,
          scenes: scenes ?? _workspaceStore.scenes,
          changedSceneId: candidate.sceneId,
          draftStore: draftStore,
        );
      }
    }
    final accepted = _acceptedSnapshot(candidate, batch: batch);
    if (batch ||
        sceneScopeId != _activeSceneScopeId ||
        (_snapshot.runId == candidate.runId &&
            _snapshot.candidateProof?.candidateHash == proof.candidateHash)) {
      await _setSnapshot(accepted, sceneScopeId: sceneScopeId);
    }
    // Derived indexing is receipt-bound and retryable. A worker failure must
    // never compensate or hide the already committed author transaction.
    final outboxWorker = _generationOutboxWorker;
    if (outboxWorker != null && scheduleOutboxDrain) {
      late final Future<int> drain;
      drain = outboxWorker.drainSafely(
        leaseOwner: 'run-store:${candidate.runId}',
      );
      _pendingOutboxDrains.add(drain);
      unawaited(
        drain.whenComplete(() {
          _pendingOutboxDrains.remove(drain);
        }),
      );
    }
    return result;
  }

  StoryGenerationRunSnapshot _acceptedSnapshot(
    StoryGenerationRunSnapshot candidate, {
    required bool batch,
  }) {
    return candidate.copyWith(
      status: batch ? StoryGenerationRunStatus.completed : candidate.status,
      phase: StoryGenerationRunPhase.commit,
      headline: '候选稿已采纳',
      summary: batch
          ? '批次已采纳生成的候选稿，并保存正文和连续性记录。'
          : '作者已采纳候选稿；正文和已批准的生成写入已通过同一事务提交。',
      stageSummary: '已提交',
    );
  }

  /// Test/shutdown coordination point for best-effort derived indexing.
  /// Author acceptance never depends on this work, but owners that are about
  /// to close the shared database can await it to avoid abandoning a claimed
  /// outbox lease.
  Future<void> waitForPendingOutboxDrains() async {
    while (_pendingOutboxDrains.isNotEmpty) {
      await Future.wait(_pendingOutboxDrains.toList(growable: false));
    }
  }

  /// Waits for the durable derived work associated with one accepted receipt.
  /// A timeout is recoverable and does not authorize replaying generation or
  /// the already committed author acceptance.
  Future<void> drainReceiptOutboxUntilCompleted({
    required String receiptId,
    required int deadlineAtMs,
    required String leaseOwner,
  }) async {
    final worker = _generationOutboxWorker;
    if (worker == null) {
      throw StateError('generation outbox worker is unavailable');
    }
    await worker.drainUntilCompleted(
      receiptId: receiptId,
      leaseOwner: leaseOwner,
      deadlineAtMs: deadlineAtMs,
    );
  }

  /// Rejects a candidate by discarding only its staged namespace.  It cannot
  /// mutate drafts, versions, or authoritative story memory.
  Future<bool> rejectCurrentCandidate() async {
    _ensureCandidateIsInteractive();
    final ledger = _generationLedger;
    final candidate = _snapshot;
    if (ledger == null || !candidate.hasDurableCandidateProof) return false;
    ledger.rejectCandidate(
      runId: candidate.runId,
      candidateRevision: candidate.candidateProof!.candidateRevision,
      rejectedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    await _setSnapshot(
      _snapshot.copyWith(
        phase: StoryGenerationRunPhase.feedback,
        headline: '候选稿已拒绝',
        summary: '作者未采纳这份候选稿；没有正文、版本或记忆被提交。',
        stageSummary: '已拒绝',
        candidateProse: '',
        clearCandidateProof: true,
      ),
    );
    return true;
  }

  Future<void> sendDirectorFeedback(String feedback) async {
    _ensureCandidateIsInteractive();
    final trimmed = feedback.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final feedbacks = List<String>.from(
      _directorFeedbackBySceneScope[_activeSceneScopeId] ?? const <String>[],
    )..add(trimmed);
    _directorFeedbackBySceneScope[_activeSceneScopeId] = feedbacks;
    await _setSnapshot(
      _snapshot.copyWith(
        messages: [
          ..._snapshot.messages,
          StoryGenerationRunMessage(
            title: '作者反馈',
            body: trimmed,
            kind: StoryGenerationRunMessageKind.authorFeedback,
          ),
        ],
      ),
    );
  }

  void _handleSceneScopeChanged(String nextSceneScopeId) {
    if (nextSceneScopeId == _activeSceneScopeId) {
      return;
    }
    if (_snapshot.status == StoryGenerationRunStatus.running &&
        _activeRun?.batch == false &&
        _activeRun?.sceneScopeId == _activeSceneScopeId) {
      unawaited(cancelCurrentRun());
    }
    _mutationVersion += 1;
    _activeSceneScopeId = nextSceneScopeId;
    _snapshot = _idleSnapshotForCurrentScene();
    _readyFuture = _restoreCurrentScope();
    unawaited(_readyFuture);
    notifyListeners();
  }

  void _ensureCandidateIsInteractive() {
    if (_activeRun?.batch == true &&
        _activeRun?.sceneScopeId == _activeSceneScopeId) {
      throw StateError('该场景正在由批次处理。');
    }
  }

  _SceneRun _beginRun({SceneRecord? target}) {
    final projectId = _generationStore.activeProjectId;
    final run = (
      token: ++_runToken,
      projectId: projectId,
      sceneScopeId: target == null
          ? _activeSceneScopeId
          : '$projectId::${target.id}',
      scene: target ?? _workspaceStore.currentScene,
      batch: target != null,
    );
    _activeRun = run;
    return run;
  }

  bool _canResumeRun(String runId, _SceneRun run) {
    final ledger = _generationLedger;
    if (ledger == null || runId.isEmpty) return false;
    return ledger.db
        .select(
          '''
      SELECT 1 FROM story_generation_runs AS run
      WHERE run.run_id = ? AND run.scene_scope_id = ?
        AND (
          run.status = 'running'
          OR (run.status = 'failed' AND (
            EXISTS (
              SELECT 1 FROM story_generation_stage_checkpoints AS checkpoint
              WHERE checkpoint.run_id = run.run_id AND checkpoint.prose_revision = 0
            )
            OR (run.last_error_code = 'app_interrupted' AND EXISTS (
              SELECT 1 FROM story_generation_working_prose_revisions AS base
              WHERE base.run_id = run.run_id AND base.prose_revision = 0
            ))
          ))
        )
      ''',
          [runId, run.sceneScopeId],
        )
        .isNotEmpty;
  }

  _PipelineTerminalSnapshot _terminalSnapshotForPipelineError(Object error) {
    if (error is PipelineRunCancelled) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.cancelled,
        phase: StoryGenerationRunPhase.cancel,
        headline: 'AI 试写已取消',
        summary: '这次 AI 试写已停止，未采纳内容不会写入正文或长期记忆。',
        stageSummary: '已取消',
        messageTitle: '运行已取消',
        messageBody: '生成在阶段边界被取消；后续结果不会被采纳。',
      );
    }
    if (error is GenerationBudgetUnavailable) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.budgetBlocked,
        phase: StoryGenerationRunPhase.budgetBlocked,
        headline: '预算门禁阻断了本场生成',
        summary: '当前运行的预算已耗尽，不能继续请求模型。',
        stageSummary: '预算已耗尽',
        messageTitle: '预算阻断',
        messageBody: '只能取消此运行或创建新的运行；不会自动恢复或追加预算。',
      );
    }
    if (error is GenerationDraftConflict) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.conflict,
        phase: StoryGenerationRunPhase.conflict,
        headline: '已保存的正文发生冲突',
        summary: _generationDraftConflictMessage,
        stageSummary: '冲突',
        messageTitle: '正文冲突',
        messageBody: _generationDraftConflictMessage,
      );
    }
    if (error is GenerationCommitConflict ||
        error is GenerationLedgerInvariantViolation) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.conflict,
        phase: StoryGenerationRunPhase.conflict,
        headline: '资料或正文发生冲突',
        summary: '运行没有提交任何候选或权威写入。',
        stageSummary: '冲突',
        messageTitle: '运行冲突',
        messageBody: '请确认正文和资料后创建新的运行；系统没有自动覆盖或恢复。',
      );
    }
    final detail = error.toString().toLowerCase();
    if (detail.contains('sqliteexception')) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.failed,
        phase: StoryGenerationRunPhase.fail,
        headline: '候选持久化失败',
        summary: '候选证明没有完整落盘，系统没有展示或提交候选。',
        stageSummary: '持久化失败',
        messageTitle: '候选持久化失败',
        messageBody: '数据库事务已回滚；可以重新生成。',
      );
    }
    if (detail.contains('preliminary review did not pass')) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.preliminaryReviewBlocked,
        phase: StoryGenerationRunPhase.preliminaryReviewBlocked,
        headline: '初审阻断了候选生成',
        summary: '初审重试已耗尽，当前正文不能进入候选阶段。',
        stageSummary: '初审未通过',
        messageTitle: '初审阻断',
        messageBody: '当前 revision 只能查看、取消或由作者编辑后重新生成；不会自动恢复。',
      );
    }
    if (detail.contains('final council review did not pass')) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.finalReviewBlocked,
        phase: StoryGenerationRunPhase.finalReviewBlocked,
        headline: '终审阻断了候选生成',
        summary: '终审重试已耗尽，当前正文不能进入候选阶段。',
        stageSummary: '终审未通过',
        messageTitle: '终审阻断',
        messageBody: '当前 revision 只能查看、取消或由作者编辑后重新生成；不会自动恢复。',
      );
    }
    if (detail.contains('quality gate blocked') ||
        detail.contains('quality scoring')) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.qualityBlocked,
        phase: StoryGenerationRunPhase.qualityBlocked,
        headline: '质量门禁未通过',
        summary: '质量评分或证据未满足候选门禁。',
        stageSummary: '质量未通过',
        messageTitle: '质量阻断',
        messageBody: '只有仍有预算且形成新正文后才能重新尝试；不会自动恢复。',
      );
    }
    if (detail.contains('material') || detail.contains('draft')) {
      return const _PipelineTerminalSnapshot(
        status: StoryGenerationRunStatus.conflict,
        phase: StoryGenerationRunPhase.conflict,
        headline: '资料或正文发生冲突',
        summary: '运行没有提交任何候选或权威写入。',
        stageSummary: '冲突',
        messageTitle: '运行冲突',
        messageBody: '请确认正文和资料后创建新的运行；系统没有自动覆盖或恢复。',
      );
    }
    return const _PipelineTerminalSnapshot(
      status: StoryGenerationRunStatus.failed,
      phase: StoryGenerationRunPhase.fail,
      headline: 'AI 试写失败',
      summary: '这次 AI 试写没有完成。',
      stageSummary: '失败',
      messageTitle: '运行失败摘要',
      messageBody: '本次运行未产生可采纳候选。',
    );
  }

  String? _blockedStageFor(StoryGenerationRunStatus status) => switch (status) {
    StoryGenerationRunStatus.preliminaryReviewBlocked => 'preliminary_review',
    StoryGenerationRunStatus.finalReviewBlocked => 'final_council_review',
    StoryGenerationRunStatus.qualityBlocked => 'quality_gate',
    StoryGenerationRunStatus.budgetBlocked => 'budget',
    StoryGenerationRunStatus.conflict => 'cas',
    StoryGenerationRunStatus.idle ||
    StoryGenerationRunStatus.running ||
    StoryGenerationRunStatus.completed ||
    StoryGenerationRunStatus.failed ||
    StoryGenerationRunStatus.cancelled => null,
  };

  void _logRunError({
    required _SceneRun run,
    required String? runId,
    required String operation,
    String? stageId,
    StoryGenerationRunStatus? terminalStatus,
    required Object error,
    required StackTrace stackTrace,
  }) {
    final log = _eventLog;
    if (log == null) return;
    final cancelled = error is PipelineRunCancelled;
    final errorCode = switch (error) {
      SqliteException() => 'sqlite_${error.extendedResultCode}',
      TimeoutException() => 'timeout',
      FormatException() => 'invalid_format',
      _ => _typedTerminalErrorCode(error) ?? '${operation}_failed',
    };
    final errorDetail = switch (error) {
      SqliteException() => error.message,
      TimeoutException() => 'The operation exceeded its deadline.',
      FormatException() => 'Input or output did not match the expected format.',
      _ => null,
    };
    unawaited(
      log.logBestEffort(
        level: cancelled ? AppEventLogLevel.info : AppEventLogLevel.error,
        category: AppEventLogCategory.ai,
        action: cancelled
            ? 'ai.scene_pipeline.cancelled'
            : 'ai.scene_pipeline.failed',
        status: cancelled
            ? AppEventLogStatus.cancelled
            : AppEventLogStatus.failed,
        message: cancelled
            ? 'Scene generation was cancelled.'
            : 'Scene generation failed during $operation.',
        correlationId: runId,
        projectId: run.projectId,
        sceneId: run.scene.id,
        errorCode: errorCode,
        errorDetail: errorDetail,
        metadata: {
          'operation': operation,
          'chapterId': run.scene.chapterOnlyLabel,
          'sceneScopeId': run.sceneScopeId,
          'exceptionType': error.runtimeType.toString(),
          'stackTrace': stackTrace.toString(),
          'stageId': ?stageId,
          'runStatus': ?terminalStatus?.name,
        },
      ),
    );
  }

  String? _typedTerminalErrorCode(Object error) => switch (error) {
    GenerationBudgetUnavailable() => 'budget_unavailable',
    PipelineRunCancelled() => 'cancelled',
    GenerationDraftConflict() => 'draft_conflict',
    GenerationCommitConflict() => 'commit_conflict',
    GenerationLedgerInvariantViolation() => 'ledger_invariant',
    QualityGateFailure() => 'quality_blocked',
    _ => null,
  };

  String _terminalErrorCode(Object error) {
    final typedCode = _typedTerminalErrorCode(error);
    if (typedCode != null) return typedCode;
    final detail = error.toString().toLowerCase();
    if (detail.contains('preliminary review did not pass')) {
      return 'preliminary_review_blocked';
    }
    if (detail.contains('final council review did not pass')) {
      return 'final_review_blocked';
    }
    if (detail.contains('quality gate blocked') ||
        detail.contains('quality scoring')) {
      return 'quality_blocked';
    }
    return 'pipeline_failed';
  }

  String _newLifecycleRunId(String sceneScopeId, int runToken) {
    final injected = _lifecycleRunIdFactory?.call(sceneScopeId);
    if (injected != null) {
      final normalized = injected.trim();
      if (normalized.isEmpty) {
        throw StateError('injected story generation run ID must not be empty');
      }
      return normalized;
    }
    final safeScope = sceneScopeId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'local-$safeScope-${DateTime.now().microsecondsSinceEpoch}-$runToken';
  }

  void _finishRun(int runToken) {
    if (_activeRun?.token != runToken) {
      return;
    }
    _activeRun = null;
  }

  void _persistReviewTasks(
    SceneReviewResult review,
    SceneBrief brief,
    String runId,
  ) {
    final store = _reviewTaskStore;
    if (store == null) return;
    final tasks = const ReviewTaskMapper().fromSceneReviewResult(
      result: review,
      brief: brief,
      runId: runId,
    );
    if (tasks.isNotEmpty) {
      store.upsertAll(tasks);
    }
  }

  @override
  void dispose() {
    _batchExecution?.cancelled = true;
    _batchExecution?.discarded = true;
    unawaited(_projectDeletedSubscription?.cancel());
    _projectDeletedSubscription = null;
    unawaited(_sceneChangedSubscription?.cancel());
    _sceneChangedSubscription = null;
    unawaited(_projectScopeChangedSubscription?.cancel());
    _projectScopeChangedSubscription = null;
    super.dispose();
  }

  void _notifySnapshotListeners() {
    notifyListeners();
  }
}

class _PipelineTerminalSnapshot {
  const _PipelineTerminalSnapshot({
    required this.status,
    required this.phase,
    required this.headline,
    required this.summary,
    required this.stageSummary,
    required this.messageTitle,
    required this.messageBody,
  });

  final StoryGenerationRunStatus status;
  final StoryGenerationRunPhase phase;
  final String headline;
  final String summary;
  final String stageSummary;
  final String messageTitle;
  final String messageBody;
}

String _checkpointDigest(String value) =>
    value.startsWith('sha256:') ? value.substring('sha256:'.length) : value;

class StoryGenerationRunScope
    extends InheritedNotifier<StoryGenerationRunStore> {
  const StoryGenerationRunScope({
    super.key,
    required StoryGenerationRunStore store,
    required super.child,
  }) : super(notifier: store);

  static StoryGenerationRunStore of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<StoryGenerationRunScope>();
    assert(
      scope != null,
      'StoryGenerationRunScope is missing in the widget tree.',
    );
    return scope!.notifier!;
  }
}

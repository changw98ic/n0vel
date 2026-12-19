part of '../story_generation_run_store.dart';

const _batchInterrupted = '应用关闭时，本章生成中断。';
const _batchProjectChanged = '已切换项目，请返回原项目续跑。';
const _generationDraftConflictMessage =
    '本章正文在本次生成开始后已手动修改并保存。已保留修改，生成停止；如需继续生成其余排队章节，请单独勾选对应章节后点击「开始批量生成」。';

class _ChapterBatchExecution {
  _ChapterBatchExecution(this.projectId);

  final String projectId;
  final finished = Completer<void>();
  bool cancelled = false;
  bool discarded = false;
}

extension StoryGenerationRunBatch on StoryGenerationRunStore {
  bool get isCurrentProjectBatchRunning =>
      _batchExecution?.projectId == _workspaceStore.currentProjectId;

  bool get isCurrentSceneBatchRun =>
      (_activeRun?.batch == true &&
          _activeRun?.sceneScopeId == _activeSceneScopeId) ||
      (snapshot.runId.isNotEmpty &&
          (batchJob?.items.any((item) => item.runId == snapshot.runId) ??
              false));

  Set<String> get completedBatchSceneIds {
    final projectId = _workspaceStore.currentProjectId;
    return {
      for (final scene in _workspaceStore.scenes)
        if (scene.writingStatus == SceneWritingStatus.completed) scene.id,
      for (final chapter in _generationStore.snapshot.chapters)
        for (final scene in chapter.scenes)
          if (scene.status == StorySceneGenerationStatus.passed) scene.sceneId,
      ..._committedBatchSceneIds(projectId),
      for (final item in batchJob?.items ?? const <ChapterBatchItemState>[])
        if (item.status == ChapterBatchItemStatus.completed) ...item.sceneIds,
    };
  }

  Future<void> startBatchGeneration(List<String> sceneIds) async {
    final projectId = _workspaceStore.currentProjectId;
    final selected = sceneIds.toSet();
    await _prepareBatch(projectId);
    final scenes = _workspaceStore.scenes;
    final selectedScenes = scenes.where((scene) => selected.contains(scene.id));
    if (selected.isEmpty || selectedScenes.length != selected.length) {
      throw StateError('请选择当前项目中的章节。');
    }
    final completedIds = completedBatchSceneIds;
    final completedLabels = {
      for (final scene in selectedScenes)
        if (completedIds.contains(scene.id)) scene.chapterOnlyLabel,
    };
    if (completedLabels.isNotEmpty) {
      throw StateError('已完成，不能重复提交：${completedLabels.join('、')}。');
    }
    final labels = selectedScenes
        .map((scene) => scene.chapterOnlyLabel)
        .toSet();
    final scenesByChapter = <String, List<String>>{};
    for (final scene in scenes) {
      if (!labels.contains(scene.chapterOnlyLabel)) continue;
      final chapterScenes = scenesByChapter[scene.chapterOnlyLabel] ??= [];
      if (!completedIds.contains(scene.id)) chapterScenes.add(scene.id);
    }
    final job = ChapterBatchGenerationJob(
      projectId: projectId,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      items: [
        for (final entry in scenesByChapter.entries)
          ChapterBatchItemState(chapterLabel: entry.key, sceneIds: entry.value),
      ],
    );
    await _runBatch(job, newBatch: true);
  }

  Future<void> resumeBatchGeneration() async {
    final projectId = _workspaceStore.currentProjectId;
    await _prepareBatch(projectId);
    final job = batchJob;
    if (job == null || !job.canResume) {
      throw StateError('当前项目没有可以续跑的批次。');
    }
    await _runBatch(job, newBatch: false);
  }

  Future<void> cancelBatchGeneration() async {
    final execution = _batchExecution;
    if (execution == null ||
        execution.projectId != _workspaceStore.currentProjectId) {
      return;
    }
    execution.cancelled = true;
    _notifySnapshotListeners();
    await execution.finished.future;
  }

  Future<void> _prepareBatch(String projectId) async {
    await waitUntilReady();
    await _generationStore.waitUntilReady();
    await _authorFeedbackStore?.waitUntilReady();
    await _reviewTaskStore?.waitUntilReady();
    if (projectId.isEmpty || _workspaceStore.currentProjectId != projectId) {
      throw StateError('请选择要生成章节的原项目。');
    }
    if (_generationLedger == null ||
        _generationCandidateFinalizer == null ||
        _generationCommitCoordinator == null) {
      throw StateError('批量生成需要可保存候选稿和正文的项目数据库。');
    }
  }

  Future<void> _runBatch(
    ChapterBatchGenerationJob job, {
    required bool newBatch,
  }) async {
    if (_batchExecution != null || _activeRun != null) {
      throw StateError('已有生成正在运行，请等当前生成结束后再提交。');
    }
    final execution = _ChapterBatchExecution(job.projectId);
    _batchExecution = execution;
    final items = job.items.toList();
    try {
      if (newBatch) await _saveBatch(job);
      for (var index = 0; index < items.length; index++) {
        if (execution.cancelled) break;
        final previous = items[index];
        if (!previous.canResume) continue;
        items[index] = previous.transition(ChapterBatchItemStatus.running);
        await _saveBatch(job.withItems(items));
        try {
          for (final sceneId in previous.sceneIds) {
            if (execution.cancelled) break;
            if (_workspaceStore.currentProjectId != job.projectId) {
              throw StateError(_batchProjectChanged);
            }
            final scenes = _workspaceStore.scenes;
            final scene = scenes
                .where((scene) => scene.id == sceneId)
                .firstOrNull;
            if (completedBatchSceneIds.contains(sceneId)) {
              if (previous.runId case final runId? when scene != null) {
                await _restoreCommittedBatchScene(
                  job.projectId,
                  scene,
                  scenes,
                  runId,
                );
              }
              continue;
            }
            if (scene == null) {
              throw StateError('场景已删除，无法续跑：$sceneId。');
            }
            final run = _beginRun(target: scene);
            try {
              await _runBatchScene(
                execution,
                run,
                scenes,
                previous.runId,
                onRunStarted: (runId) async {
                  items[index] = items[index].transition(
                    ChapterBatchItemStatus.running,
                    runId: runId,
                  );
                  await _saveBatch(job.withItems(items));
                },
              );
            } finally {
              _finishRun(run.token);
            }
          }
          if (execution.discarded) return;
          if (execution.cancelled &&
              !_committedBatchSceneIds(
                job.projectId,
              ).containsAll(previous.sceneIds)) {
            break;
          }
          items[index] = items[index].transition(
            ChapterBatchItemStatus.completed,
          );
        } on Object catch (error) {
          if (execution.discarded) return;
          items[index] = items[index].transition(
            ChapterBatchItemStatus.failed,
            error: switch (error) {
              GenerationDraftConflict() => _generationDraftConflictMessage,
              StateError() => error.message,
              _ => error.toString(),
            },
          );
        }
        await _saveBatch(job.withItems(items));
        if (items[index].status == ChapterBatchItemStatus.failed) break;
      }
      if (execution.cancelled && !execution.discarded) {
        await _saveBatch(
          job.withItems([
            for (final item in items)
              if (item.status == ChapterBatchItemStatus.queued ||
                  item.status == ChapterBatchItemStatus.running)
                item.transition(ChapterBatchItemStatus.cancelled)
              else
                item,
          ]),
        );
      }
    } finally {
      _batchExecution = null;
      execution.finished.complete();
      _notifySnapshotListeners();
    }
  }

  Future<void> _runBatchScene(
    _ChapterBatchExecution execution,
    _SceneRun run,
    List<SceneRecord> scenes,
    String? resumeRunId, {
    required Future<void> Function(String runId) onRunStarted,
  }) async {
    final scope = run.sceneScopeId;
    if (resumeRunId != null &&
        _generationLedger!.db
            .select(
              '''
          SELECT 1 FROM story_generation_runs
          WHERE run_id = ? AND scene_scope_id = ?
            AND status = 'conflict' AND last_error_code = 'draft_conflict'
          ''',
              [resumeRunId, scope],
            )
            .isNotEmpty) {
      throw const GenerationDraftConflict(_generationDraftConflictMessage);
    }
    String? activeRunId;
    final readyCandidate = resumeRunId == null
        ? null
        : _loadReadyBatchCandidate(run, resumeRunId);
    if (readyCandidate == null) {
      await _executeSceneRun(
        run,
        forceFailure: false,
        outlineOverride: null,
        rulesOverride: null,
        batchResumeRunId: resumeRunId,
        onRunStarted: (runId) {
          activeRunId = runId;
          return onRunStarted(runId);
        },
      );
    } else {
      activeRunId = readyCandidate.runId;
    }
    if (execution.discarded) return;
    final candidate = readyCandidate ?? _snapshotsBySceneScope[scope];
    if (execution.cancelled) {
      if (candidate != null &&
          candidate.runId == activeRunId &&
          (candidate.status == StoryGenerationRunStatus.running ||
              candidate.hasDisplayableDurableCandidate)) {
        await _cancelSceneRun(
          candidate,
          projectId: run.projectId,
          sceneScopeId: scope,
          scene: run.scene,
          wasRunning: true,
        );
      }
      return;
    }
    if (candidate == null ||
        candidate.runId != activeRunId ||
        !candidate.hasDisplayableDurableCandidate) {
      throw StateError(
        candidate == null || candidate.errorDetail.isEmpty
            ? '本场未生成可采纳的候选稿。'
            : candidate.errorDetail,
      );
    }
    try {
      await _acceptCandidate(
        candidate: candidate,
        sceneScopeId: scope,
        projectId: run.projectId,
        scenes: scenes,
        batch: true,
        verifyAfterFlush: () {
          if (execution.cancelled) throw const PipelineRunCancelled('commit');
        },
      );
    } on PipelineRunCancelled {
      if (!execution.discarded) {
        await _cancelSceneRun(
          candidate,
          projectId: run.projectId,
          sceneScopeId: scope,
          scene: run.scene,
          wasRunning: true,
        );
      }
      return;
    } on GenerationCommitConflict catch (error) {
      _generationLedger!.markRunTerminal(
        runId: candidate.runId,
        status: StoryGenerationRunStatus.conflict.name,
        phase: StoryGenerationRunPhase.conflict.name,
        blockedStage: 'cas',
        errorCode: _terminalErrorCode(error),
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await _setSnapshot(
        candidate.copyWith(
          status: StoryGenerationRunStatus.conflict,
          phase: StoryGenerationRunPhase.conflict,
          headline: '资料或正文发生冲突',
          stageSummary: '冲突',
          errorDetail: error is GenerationDraftConflict
              ? _generationDraftConflictMessage
              : error.toString(),
          candidateProse: '',
          clearCandidateProof: true,
        ),
        sceneScopeId: scope,
      );
      await _recordSceneState(
        projectId: run.projectId,
        projectScenes: scenes,
        brief: _batchSceneBrief(run.projectId, run.scene),
        status: StorySceneGenerationStatus.blocked,
        reviewStatus: StoryReviewStatus.failed,
      );
      rethrow;
    }
    if (execution.discarded) return;
    await _markBatchScenePassed(run.projectId, run.scene, scenes);
  }

  Future<void> _markBatchScenePassed(
    String projectId,
    SceneRecord scene,
    List<SceneRecord> scenes,
  ) async {
    await _recordSceneState(
      projectId: projectId,
      projectScenes: scenes,
      brief: _batchSceneBrief(projectId, scene),
      status: StorySceneGenerationStatus.passed,
      reviewStatus: StoryReviewStatus.passed,
    );
    if (_workspaceStore.currentProjectId == projectId &&
        _workspaceStore.scenes.any(
          (record) =>
              record.id == scene.id &&
              record.writingStatus != SceneWritingStatus.completed,
        )) {
      _workspaceStore.updateSceneWritingStatus(
        sceneId: scene.id,
        status: SceneWritingStatus.aiDraft,
      );
    }
  }

  SceneBrief _batchSceneBrief(String projectId, SceneRecord scene) =>
      SceneBrief(
        projectId: projectId,
        chapterId: scene.chapterOnlyLabel,
        chapterTitle: scene.chapterOnlyLabel,
        sceneId: scene.id,
        sceneTitle: scene.title,
        sceneSummary: scene.summary,
      );

  Future<void> _restoreCommittedBatchScene(
    String projectId,
    SceneRecord scene,
    List<SceneRecord> scenes,
    String runId,
  ) async {
    final scope = '$projectId::${scene.id}';
    final committed = _generationLedger!.db.select(
      'SELECT 1 FROM story_generation_commit_receipts WHERE scene_scope_id = ? AND run_id = ?',
      [scope, runId],
    );
    if (committed.isEmpty) return;
    final snapshot = await _loadSceneSnapshot(scope);
    if (snapshot != null &&
        snapshot.runId == runId &&
        snapshot.phase != StoryGenerationRunPhase.commit) {
      await _setSnapshot(
        _acceptedSnapshot(snapshot, batch: true),
        sceneScopeId: scope,
      );
    }
    await _markBatchScenePassed(projectId, scene, scenes);
  }

  StoryGenerationRunSnapshot? _loadReadyBatchCandidate(
    _SceneRun run,
    String runId,
  ) {
    final ledger = _generationLedger!;
    final row = ledger.db
        .select(
          '''
      SELECT proof.*, payload.final_prose, base.prose_hash AS base_draft_hash
      FROM story_generation_runs AS run
      JOIN story_generation_candidate_proofs AS proof
        ON proof.run_id = run.run_id AND proof.candidate_revision = run.current_candidate_revision
      JOIN story_generation_candidate_payloads AS payload
        ON payload.run_id = proof.run_id AND payload.candidate_revision = proof.candidate_revision
      JOIN story_generation_working_prose_revisions AS base
        ON base.run_id = run.run_id AND base.prose_revision = 0
      WHERE run.run_id = ? AND run.scene_scope_id = ? AND run.status = 'candidateReady'
      ''',
          [runId, run.sceneScopeId],
        )
        .singleOrNull;
    if (row == null) return null;
    return StoryGenerationRunSnapshot(
      status: StoryGenerationRunStatus.completed,
      phase: StoryGenerationRunPhase.feedback,
      sceneId: run.scene.id,
      sceneLabel: _sceneLabel(run.scene),
      headline: '候选稿已恢复',
      summary: '批次已恢复待采纳的候选稿。',
      stageSummary: '等待提交',
      runId: runId,
      candidateProse: row['final_prose'] as String,
      candidateProof: DurableCandidateReference(
        runId: runId,
        candidateRevision: row['candidate_revision'] as int,
        candidateHash: row['candidate_hash'] as String,
        finalProseHash: row['final_prose_hash'] as String,
        deterministicGateEvidenceHash:
            row['deterministic_gate_evidence_hash'] as String,
        finalCouncilEvidenceHash: row['final_council_evidence_hash'] as String,
        qualityEvidenceHash: row['quality_evidence_hash'] as String,
        pendingWriteSetHash: row['pending_write_set_hash'] as String,
        materialDigest: row['material_digest'] as String,
        inputDigest: row['input_digest'] as String,
        baseDraftHash: row['base_draft_hash'] as String,
        generationBundleHash: ledger.generationBundleHashForRun(runId),
      ),
    );
  }

  Set<String> _committedBatchSceneIds(String projectId) {
    final committed = _generationLedger?.db.select(
      '''
      SELECT DISTINCT run.scene_id
      FROM story_generation_commit_receipts AS receipt
      JOIN story_generation_runs AS run ON run.run_id = receipt.run_id
      WHERE run.project_id = ?
      ''',
      [projectId],
    );
    return {for (final row in committed ?? const []) row['scene_id'] as String};
  }

  Future<void> _restoreBatch(String projectId) {
    if (_batchesByProject.containsKey(projectId)) return Future.value();
    return _batchRestores.putIfAbsent(
      projectId,
      () => _loadBatch(projectId).whenComplete(() {
        _batchRestores.remove(projectId);
      }),
    );
  }

  Future<void> _loadBatch(String projectId) async {
    final stored = await _storage.load(sceneScopeId: '$projectId::');
    if (!_workspaceStore.projects.any((project) => project.id == projectId)) {
      return;
    }
    final job = stored == null
        ? null
        : ChapterBatchGenerationJob.fromJson(stored);
    if (job != null && job.projectId != projectId) {
      throw StateError('批次记录与项目不匹配。');
    }
    _generationLedger?.markInterruptedProjectRuns(
      projectId: projectId,
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    if (job == null) {
      _batchesByProject[projectId] = null;
      return;
    }
    if (job.items.any(
      (item) => item.status == ChapterBatchItemStatus.running,
    )) {
      final recovered = job.withItems([
        for (final item in job.items)
          if (item.status == ChapterBatchItemStatus.running)
            item.transition(
              ChapterBatchItemStatus.failed,
              error: _batchInterrupted,
            )
          else
            item,
      ]);
      await _saveBatch(recovered);
    } else {
      _batchesByProject[projectId] = job;
      _notifySnapshotListeners();
    }
  }

  Future<void> _saveBatch(ChapterBatchGenerationJob job) async {
    await _storage.save(job.toJson(), sceneScopeId: '${job.projectId}::');
    if (_batchExecution?.projectId == job.projectId &&
        _batchExecution?.discarded == true) {
      return;
    }
    _batchesByProject[job.projectId] = job;
    _notifySnapshotListeners();
  }
}

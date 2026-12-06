import 'dart:async';
import 'dart:math';

import 'package:novel_writer/app/llm/app_llm_canonical_hash.dart';
import 'package:novel_writer/app/logging/app_log.dart';

import '../../story_generation/data/literary_quality_policy.dart';
import '../../story_generation/data/scene_hard_gates.dart';
import '../../story_generation/data/scene_literary_quality_evaluator.dart';
import '../../story_generation/domain/contracts/memory_policy.dart';
import '../../story_generation/domain/literary_quality_models.dart';
import '../../story_generation/domain/memory_models.dart';
import '../domain/chapter_quality_report_models.dart';
import '../domain/local_fast_proofreader.dart';
import '../domain/publishing_platform_rubric.dart';
import '../domain/review_anchor.dart';
import 'chapter_quality_report_store.dart';

final class ChapterQualityEngine {
  ChapterQualityEngine({
    required this.reportStore,
    required SceneLiteraryQualityEvaluator Function() evaluatorFactory,
    required this.evaluatorModelRelease,
    required this.proofreader,
    required this.isAutoRatingEnabled,
    required this.isAiReady,
  }) : _evaluator = evaluatorFactory();

  static const rubricVersion = 'scene-literary-quality-rubric-v1';
  static final _random = Random.secure();

  final ChapterQualityReportStore reportStore;
  final SceneLiteraryQualityEvaluator _evaluator;
  final String Function() evaluatorModelRelease;
  final LocalFastProofreader proofreader;
  final bool Function() isAutoRatingEnabled;
  final bool Function() isAiReady;
  final _queues = <(String, PublishingPlatformTrack), _SceneQualityQueue>{};

  late final String promptReleaseHash =
      _evaluator.promptInvocation.release.contentHash;
  String get evaluatorVersion => evaluatorVersionFor(
    modelRelease: _currentModelRelease,
    canonSnapshotHash: _canonSnapshotHash(const []),
  );

  String evaluatorVersionFor({
    required String modelRelease,
    required String canonSnapshotHash,
    PublishingPlatformTrack platformTrack = PublishingPlatformTrack.qidian,
  }) =>
      '${platformTrack.name}:${AppLlmCanonicalHash.domainHash('workbench-chapter-quality-evaluator-v1', {'rubricVersion': rubricVersion, 'promptReleaseHash': promptReleaseHash, 'evaluatorModelRelease': modelRelease, 'gateRelease': sceneHardGateReleaseHash, 'canonHash': canonSnapshotHash, 'platformTrack': platformTrack.name})}';

  String get _currentModelRelease {
    final model = evaluatorModelRelease().trim();
    return model.isEmpty ? 'workbench-active-model' : model;
  }

  static List<StoryMemoryChunk> _projectCanon(
    String projectId,
    List<StoryMemoryChunk> memories,
  ) => [
    for (final memory in memories)
      if (memory.projectId == projectId && memory.tier == MemoryTier.canon)
        memory,
  ];

  static String _canonSnapshotHash(List<StoryMemoryChunk> canon) =>
      AppLlmCanonicalHash.domainHash('workbench-canon-snapshot-v1', {
        for (final memory in canon) memory.id: memory.content,
      });

  SceneLiteraryQualityEvaluationInput buildWorkbenchEvaluationInput({
    required String projectId,
    required String sceneScopeId,
    required String chapterKey,
    required String prose,
    List<String> recentSceneTexts = const [],
    List<StoryMemoryChunk> canonMemories = const [],
    String? modelRelease,
    PublishingPlatformTrack platformTrack = PublishingPlatformTrack.qidian,
  }) {
    const unspecified = 'No author-specified constraint for this review.';
    const inferFromProse = 'Assess the submitted chapter on its own terms.';
    final canon = _projectCanon(projectId, canonMemories);
    final ledgerHash = _canonSnapshotHash(canon);
    final localReport = proofreader.check(
      sceneScopeId: sceneScopeId,
      documentText: prose,
      recentSceneTexts: recentSceneTexts,
      canonMemories: canon,
    );
    final gateFindings = [
      for (final finding in localReport.findings)
        if (finding.source == LocalProofreadSource.hardGate ||
            finding.severity == LocalProofreadSeverity.error)
          finding,
    ];
    final deterministicGate = DeterministicGateRef(
      evidenceHash: AppLlmCanonicalHash.domainHash(
        'workbench-deterministic-quality-v1',
        {
          'contentHash': ReviewAnchor.hashDocument(prose),
          'gateRelease': sceneHardGateReleaseHash,
          'canonHash': ledgerHash,
          'dialogueRatio': localReport.dialogueRatio,
          'findings': [
            for (final finding in gateFindings)
              {
                'source': finding.source.name,
                'id': finding.id,
                'message': finding.message,
                'anchor': finding.anchor?.toJson(),
              },
          ],
        },
      ),
      passed: gateFindings.isEmpty,
      failureCodes: {
        for (final finding in gateFindings)
          finding.source == LocalProofreadSource.hardGate
              ? finding.id
              : finding.source.name,
      }.toList(),
    );
    final charter = ProjectNarrativeCharter.create(
      schemaVersion: 1,
      charterId: 'workbench-charter:$projectId',
      revision: 0,
      projectId: projectId,
      corePromiseId: 'workbench-promise:$projectId',
      corePromiseStatement: platformTrack.promptDirective,
      transformationPolicy: unspecified,
    );
    final arc = ArcContract.create(
      schemaVersion: 1,
      arcContractId: 'workbench-arc:$sceneScopeId',
      revision: 0,
      projectCharterId: charter.charterId,
      projectCharterHash: charter.charterHash,
      arcId: 'workbench-standalone:$sceneScopeId',
      phaseGoalId: 'workbench-phase:$sceneScopeId',
      phaseGoalStatement: unspecified,
      currentNarrativeQuestion: unspecified,
      entryCondition: unspecified,
      exitCondition: unspecified,
    );
    final scene = SceneNarrativeContract.create(
      schemaVersion: 1,
      sceneContractId: 'workbench-scene:$sceneScopeId',
      revision: 0,
      projectCharterHash: charter.charterHash,
      arcContractHash: arc.arcContractHash,
      previousAcceptedSceneContractHash: 'workbench-no-previous-contract',
      corePromiseId: charter.corePromiseId,
      phaseGoalId: arc.phaseGoalId,
      chapterId: chapterKey,
      sceneId: sceneScopeId,
      sceneIndex: 0,
      sceneContribution: inferFromProse,
      povPolicy: PovPolicy(
        mode: PovMode.custom,
        allowFreeIndirectDiscourse: true,
        allowUnreliableNarrator: true,
        allowTimelineReordering: true,
      ),
      requiredFactRefs: [for (final memory in canon) memory.id],
      sourceLedgerHash: ledgerHash,
      repairBudget: 0,
      replanBudget: 0,
    );
    final unrestrictedRatio = NumericRange(
      minimum: 0,
      maximum: 1,
      unit: 'ratio',
    );
    final voice = ProjectVoiceProfile.create(
      schemaVersion: 1,
      profileId: 'workbench-voice:$projectId',
      projectId: projectId,
      displayName: 'Standalone chapter review (${platformTrack.displayName})',
      styleIntensity: LiteraryQualitySettings.defaults.styleIntensity,
      povMode: PovMode.custom,
      narrativeDistance: NarrativeDistancePolicy.variable,
      lexiconRegister: RegisterPolicy.custom,
      rhythm: RhythmPolicy(curve: RhythmCurve.custom),
      dialogue: DialoguePolicy(ratio: unrestrictedRatio, cadence: unspecified),
      descriptionDensity: DensityPolicy(
        descriptionRatio: unrestrictedRatio,
        interiorityRatio: unrestrictedRatio,
        expositionRatio: unrestrictedRatio,
      ),
      emotionalTemperature: EmotionalTemperature.variable,
      projectOwnedNotes:
          '${platformTrack.promptDirective} '
          'Evaluate the voice established by the prose.',
      promptReleaseHash: promptReleaseHash,
    );
    final craft = SceneCraftContract.create(
      schemaVersion: 1,
      craftId: 'workbench-craft:$sceneScopeId',
      sceneContractId: scene.sceneContractId,
      sceneContractHash: scene.sceneContractHash,
      voiceProfileId: voice.profileId,
      voiceProfileHash: voice.profileHash,
      revision: 0,
      primaryFunction: SceneFunction.transition,
      sceneGoal: inferFromProse,
      blockingConflict: unspecified,
      progression: unspecified,
      exitCondition: unspecified,
      readerQuestionBefore: unspecified,
      readerQuestionAfterTarget: unspecified,
      pressureCurve: PressureCurve.plateauWithReason,
      rhythmIntent: RhythmIntent(
        sceneFunction: SceneFunction.transition,
        pressureMovement: inferFromProse,
        intendedReaderEffect: unspecified,
      ),
      targetedRepairBudget: 0,
      fullRewriteBudget: 0,
    );
    return SceneLiteraryQualityEvaluationInput(
      prose: prose,
      contractChain: NarrativeContractChain(
        projectCharter: charter,
        arcContract: arc,
        sceneContract: scene,
      ),
      voiceProfile: voice,
      sceneCraftContract: craft,
      ledgerSnapshotHash: ledgerHash,
      deterministicGate: deterministicGate,
      rubricVersion: rubricVersion,
      calibration: SceneLiteraryQualityCalibration(
        certification: EvaluatorPolicyCertification(
          certificationId: 'workbench-uncalibrated',
          rubricVersion: rubricVersion,
          promptReleaseHash: promptReleaseHash,
          evaluatorModelRelease: modelRelease ?? _currentModelRelease,
          thresholdPolicyVersion: LiteraryQualityPolicy.thresholdPolicyVersion,
          status: EvaluatorPolicyCertificationStatus.development,
          calibrationArtifactHash: 'workbench-no-calibration-artifact',
          blindReviewArtifactHash: 'workbench-no-blind-review-artifact',
          certifiedAtMs: 0,
        ),
        historicalOverallLowerBound: 0,
        findingClassLowerBounds: {
          for (final findingClass in QualityFindingClass.values)
            findingClass: 0,
        },
        repeatAgreementConfidence: 0,
      ),
      createdAtMs: localReport.checkedAtMs,
    );
  }

  ChapterQualityReportRecord? onSceneMarkedCompleted({
    required String projectId,
    required String sceneScopeId,
    required String chapterKey,
    required String prose,
    List<String> recentSceneTexts = const [],
    List<StoryMemoryChunk> canonMemories = const [],
    PublishingPlatformTrack platformTrack = PublishingPlatformTrack.qidian,
  }) {
    if (!isAutoRatingEnabled() || !isAiReady() || prose.trim().isEmpty) {
      return null;
    }
    return enqueueEvaluation(
      projectId: projectId,
      sceneScopeId: sceneScopeId,
      chapterKey: chapterKey,
      prose: prose,
      recentSceneTexts: recentSceneTexts,
      canonMemories: canonMemories,
      platformTrack: platformTrack,
    );
  }

  ChapterQualityReportRecord enqueueEvaluation({
    required String projectId,
    required String sceneScopeId,
    required String chapterKey,
    required String prose,
    List<String> recentSceneTexts = const [],
    List<StoryMemoryChunk> canonMemories = const [],
    PublishingPlatformTrack platformTrack = PublishingPlatformTrack.qidian,
    bool force = false,
  }) {
    if (prose.trim().isEmpty) {
      throw ArgumentError.value(prose, 'prose', '正文为空，无法评分');
    }
    final hash = ReviewAnchor.hashDocument(prose);
    final modelRelease = _currentModelRelease;
    final canon = _projectCanon(projectId, canonMemories);
    final version = evaluatorVersionFor(
      modelRelease: modelRelease,
      canonSnapshotHash: _canonSnapshotHash(canon),
      platformTrack: platformTrack,
    );
    _observeContent(
      sceneScopeId,
      hash,
      evaluatorVersion: version,
      platformTrack: platformTrack,
    );
    final queueKey = (sceneScopeId, platformTrack);
    final existingQueue = _queues[queueKey];
    if (!force) {
      final stored = reportStore.findByDedupKey(sceneScopeId, hash, version);
      if (stored != null && stored.status == QualityReportStatus.ready) {
        return stored;
      }
      final running = existingQueue?.running;
      if (running != null &&
          running.contentHash == hash &&
          running.evaluatorVersion == version) {
        return running;
      }
    }
    final pending = existingQueue?.pending;
    if (pending != null) return pending.record;

    final now = DateTime.now();
    final record = ChapterQualityReportRecord(
      id: List.generate(
        16,
        (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join(),
      projectId: projectId,
      sceneScopeId: sceneScopeId,
      chapterKey: chapterKey,
      contentHash: hash,
      evaluatorVersion: version,
      status: QualityReportStatus.queued,
      evaluatedAtMs: now.millisecondsSinceEpoch,
    );
    reportStore.upsertReport(record);
    final job = (
      record: record,
      prose: prose,
      recentSceneTexts: List<String>.unmodifiable(recentSceneTexts),
      canonMemories: canon,
      modelRelease: modelRelease,
      platformTrack: platformTrack,
    );
    if (existingQueue != null) {
      existingQueue.pending = job;
    } else {
      final queue = _SceneQualityQueue(contentHash: hash, pending: job);
      _queues[queueKey] = queue;
      queue.worker = Future<void>(() => _runQueue(queueKey, queue));
      unawaited(queue.worker);
    }
    return record;
  }

  void onDraftContentChanged(String sceneScopeId, String prose) =>
      _observeContent(sceneScopeId, ReviewAnchor.hashDocument(prose));

  void _observeContent(
    String sceneScopeId,
    String contentHash, {
    String? evaluatorVersion,
    PublishingPlatformTrack? platformTrack,
  }) {
    for (final entry in _queues.entries) {
      if (entry.key.$1 != sceneScopeId) continue;
      if (platformTrack != null && entry.key.$2 != platformTrack) continue;
      final queue = entry.value;
      queue.contentHash = contentHash;
      final dropped = queue.pending;
      if (dropped != null &&
          (dropped.record.contentHash != contentHash ||
              (evaluatorVersion != null &&
                  dropped.record.evaluatorVersion != evaluatorVersion))) {
        reportStore.removeReport(sceneScopeId, dropped.record.id);
        queue.pending = null;
      }
    }
    reportStore.markStaleIfContentChanged(
      contentHash,
      sceneScopeId: sceneScopeId,
    );
  }

  Future<void> _runQueue(
    (String, PublishingPlatformTrack) queueKey,
    _SceneQualityQueue queue,
  ) async {
    final (sceneScopeId, platformTrack) = queueKey;
    try {
      while (queue.pending != null) {
        final job = queue.pending!;
        queue.pending = null;
        final record = job.record;
        final running = record.copyWith(
          status: QualityReportStatus.running,
          evaluatedAtMs: DateTime.now().millisecondsSinceEpoch,
        );
        queue.running = running;
        try {
          if (!reportStore.upsertReport(running, requireExisting: true)) {
            continue;
          }
          var streamedChars = 0;
          final outcome = await _evaluator.evaluateWithMetadata(
            buildWorkbenchEvaluationInput(
              projectId: record.projectId,
              sceneScopeId: sceneScopeId,
              chapterKey: record.chapterKey,
              prose: job.prose,
              recentSceneTexts: job.recentSceneTexts,
              canonMemories: job.canonMemories,
              modelRelease: job.modelRelease,
              platformTrack: job.platformTrack,
            ),
            standaloneWorkbenchReview: true,
            onPartialText: (chunk) {
              streamedChars += chunk.length;
              reportStore.updateStreamingProgress(
                sceneScopeId,
                streamedChars,
                platformTrack: platformTrack,
              );
            },
          );
          final result = outcome.result;
          final usage = outcome.tokenUsage;
          reportStore.upsertReport(
            record.copyWith(
              status: queue.contentHash == record.contentHash
                  ? QualityReportStatus.ready
                  : QualityReportStatus.stale,
              overallScore: result.craft.craftOverall,
              layeredResult: result,
              tokenUsage: usage == null
                  ? null
                  : ChapterQualityTokenUsage(
                      promptTokens: usage.promptTokens,
                      completionTokens: usage.completionTokens,
                      totalTokens: usage.totalTokens,
                      providerModel: outcome.providerModel,
                    ),
              evaluatedAtMs: DateTime.now().millisecondsSinceEpoch,
            ),
            requireExisting: true,
          );
        } catch (error) {
          final failed = record.copyWith(
            status: QualityReportStatus.failed,
            errorSummary: error.toString(),
            evaluatedAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          try {
            reportStore.upsertReport(failed, requireExisting: true);
          } catch (writeError) {
            AppLog.e(
              'Could not save failed quality report ${record.id} after $error',
              tag: 'ChapterQualityEngine',
              error: writeError,
            );
            reportStore.publishUnsavedFailure(
              failed.copyWith(errorSummary: '评分状态未能保存，请重新评分。'),
            );
          }
        } finally {
          reportStore.updateStreamingProgress(
            sceneScopeId,
            0,
            platformTrack: platformTrack,
          );
          queue.running = null;
        }
      }
    } finally {
      _queues.remove(queueKey);
    }
  }

  Future<void> waitForIdle() async {
    while (_queues.isNotEmpty) {
      await Future.wait([for (final queue in _queues.values) queue.worker]);
    }
  }
}

typedef _ChapterQualityJob = ({
  ChapterQualityReportRecord record,
  String prose,
  List<String> recentSceneTexts,
  List<StoryMemoryChunk> canonMemories,
  String modelRelease,
  PublishingPlatformTrack platformTrack,
});

final class _SceneQualityQueue {
  _SceneQualityQueue({required this.contentHash, required this.pending});

  String contentHash;
  _ChapterQualityJob? pending;
  ChapterQualityReportRecord? running;
  late final Future<void> worker;
}

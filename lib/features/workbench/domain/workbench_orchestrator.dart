import '../../../app/logging/app_event_log.dart';
import '../../../app/logging/app_event_log_privacy.dart';
import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_scene_context_store.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_simulation_store.dart';
import '../../../app/state/app_store_listenable.dart';
import '../../../app/state/app_version_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../author_feedback/data/author_feedback_store.dart';
import '../../author_feedback/domain/author_feedback_models.dart';
import '../../review_tasks/data/review_task_store.dart';
import '../data/workbench_ai_controller.dart';
import '../presentation/workbench_ai_revision_helpers.dart';
import '../presentation/workbench_types.dart';

// --- AI flow command results ---

sealed class AiGenerationCommand {}

class ShowAiNotReady extends AiGenerationCommand {}

class ShowAiOverlappingSelections extends AiGenerationCommand {}

/// The normal workbench action has started (and finished) a scene pipeline
/// run. Its candidate is rendered from [StoryGenerationRunStore], rather than
/// from a one-off chat completion review dialog.
class ShowAiSceneRunResult extends AiGenerationCommand {
  ShowAiSceneRunResult({required this.snapshot});

  final StoryGenerationRunSnapshot snapshot;
}

enum WorkbenchCandidateActionState {
  idle,
  accepting,
  rejecting,
  accepted,
  rejected,
  conflict,
  unavailable,
  cancelled,
  failed,
}

class WorkbenchCandidateActionFeedback {
  const WorkbenchCandidateActionFeedback({
    required this.state,
    this.message = '',
  });

  final WorkbenchCandidateActionState state;
  final String message;

  bool get isBusy =>
      state == WorkbenchCandidateActionState.accepting ||
      state == WorkbenchCandidateActionState.rejecting;

  bool get isError =>
      state == WorkbenchCandidateActionState.conflict ||
      state == WorkbenchCandidateActionState.unavailable ||
      state == WorkbenchCandidateActionState.cancelled ||
      state == WorkbenchCandidateActionState.failed;
}

class ShowAiReview extends AiGenerationCommand {
  ShowAiReview({
    required this.reviewTitle,
    required this.historyPrompt,
    required this.blocks,
    required this.metadata,
    required this.continueMode,
    required this.clearSelectionsOnAccept,
    required this.correlationId,
  });

  final String reviewTitle;
  final String historyPrompt;
  final List<WorkbenchAiReviewBlock> blocks;
  final AiRequestMetadata metadata;
  final bool continueMode;
  final bool clearSelectionsOnAccept;
  final String correlationId;
}

sealed class AiReplayCommand {}

class ShowAiReplayReview extends AiReplayCommand {
  ShowAiReplayReview({
    required this.reviewTitle,
    required this.historyPrompt,
    required this.blocks,
    required this.metadata,
    required this.continueMode,
    required this.correlationId,
  });

  final String reviewTitle;
  final String historyPrompt;
  final List<WorkbenchAiReviewBlock> blocks;
  final AiRequestMetadata metadata;
  final bool continueMode;
  final String correlationId;
}

// --- Orchestrator ---

class WorkbenchOrchestrator extends AppStoreListenable {
  WorkbenchOrchestrator({
    required this.draftStore,
    required this.versionStore,
    required this.settingsStore,
    required this.workspaceStore,
    required this.historyStore,
    required this.sceneContextStore,
    this.simulationStore,
    required this.authorFeedbackStore,
    required this.reviewTaskStore,
    this.storyRunStore,
    required this.eventLog,
  });

  // Data layer
  final AppDraftStore draftStore;
  final AppVersionStore versionStore;
  final AppSettingsStore settingsStore;
  final AppWorkspaceStore workspaceStore;
  final AppAiHistoryStore historyStore;
  final AppSceneContextStore sceneContextStore;
  final AppSimulationStore? simulationStore;
  final AuthorFeedbackStore authorFeedbackStore;
  final ReviewTaskStore reviewTaskStore;
  final StoryGenerationRunStore? storyRunStore;
  final AppEventLog eventLog;

  late final WorkbenchAiController aiController = WorkbenchAiController(
    settingsStore: settingsStore,
    workspaceStore: workspaceStore,
    eventLog: eventLog,
  );

  // --- UI State ---

  WorkbenchToolPanel? _activeToolPanel;
  AiToolMode _aiToolMode = AiToolMode.rewrite;
  bool _isGeneratingAi = false;
  bool _showContextSyncedBanner = false;
  final List<WorkbenchAiSelectionDraft> _aiSelections = [];
  bool _isChapterListOpen = false;
  late FocusTier _focusTier = settingsStore.snapshot.defaultFocusTier == 'deep'
      ? FocusTier.deep
      : FocusTier.standard;
  bool _isFindBarOpen = false;
  bool _isReplaceMode = false;
  bool _isSnapshotDrawerOpen = false;
  String? _activePluginPanelId;

  WorkbenchToolPanel? get activeToolPanel => _activeToolPanel;
  AiToolMode get aiToolMode => _aiToolMode;
  bool get isGeneratingAi => _isGeneratingAi;
  bool get showContextSyncedBanner => _showContextSyncedBanner;
  List<WorkbenchAiSelectionDraft> get aiSelections =>
      List.unmodifiable(_aiSelections);
  bool get isChapterListOpen => _isChapterListOpen;
  bool get isChapterDrawerOpen => _isChapterListOpen;
  FocusTier get focusTier => _focusTier;
  WorkbenchView get view =>
      _isSnapshotDrawerOpen ? WorkbenchView.compare : WorkbenchView.writing;
  bool get isFindBarOpen => _isFindBarOpen;
  bool get isReplaceMode => _isReplaceMode;
  bool get isSnapshotDrawerOpen => _isSnapshotDrawerOpen;
  String? get activePluginPanelId => _activePluginPanelId;

  bool get canGenerateAi =>
      settingsStore.hasAnyReadyConfiguration &&
      !settingsStore.hasPersistenceIssue;
  String get draftText => draftStore.snapshot.text;
  bool get canDeleteCurrentScene => workspaceStore.canDeleteCurrentScene;

  // --- Simple actions ---

  void toggleToolPanel(WorkbenchToolPanel panel) {
    _activeToolPanel = _activeToolPanel == panel ? null : panel;
    _activePluginPanelId = null;
    _isSnapshotDrawerOpen = false;
    notifyListeners();
  }

  void closeToolPanel() {
    _activeToolPanel = null;
    notifyListeners();
  }

  void selectAiMode(AiToolMode mode) {
    _aiToolMode = mode;
    notifyListeners();
  }

  void toggleChapterList() {
    _isChapterListOpen = !_isChapterListOpen;
    notifyListeners();
  }

  void toggleChapterDrawer() => toggleChapterList();

  void toggleDeepFocus() => setFocusTier(
    _focusTier == FocusTier.deep ? FocusTier.standard : FocusTier.deep,
  );

  void setFocusTier(FocusTier tier) {
    if (_focusTier == tier) return;
    _focusTier = tier;
    notifyListeners();
  }

  void openFindBar({bool replace = false}) {
    if (_isFindBarOpen && _isReplaceMode == replace) return;
    _isFindBarOpen = true;
    _isReplaceMode = replace;
    notifyListeners();
  }

  void closeFindBar() {
    _isFindBarOpen = false;
    _isReplaceMode = false;
    notifyListeners();
  }

  void toggleSnapshotDrawer() {
    _isSnapshotDrawerOpen = !_isSnapshotDrawerOpen;
    _activeToolPanel = null;
    _activePluginPanelId = null;
    notifyListeners();
  }

  void closeSnapshotDrawer() {
    _isSnapshotDrawerOpen = false;
    notifyListeners();
  }

  void togglePluginPanel(String panelId) {
    _activePluginPanelId = _activePluginPanelId == panelId ? null : panelId;
    _activeToolPanel = null;
    _isSnapshotDrawerOpen = false;
    notifyListeners();
  }

  // --- Context sync ---

  void syncContext() {
    sceneContextStore.syncContext();
    _showContextSyncedBanner = true;
    notifyListeners();
  }

  // --- Selection management ---

  void addSelection(WorkbenchAiSelectionDraft selection) {
    _aiSelections.add(selection);
    notifyListeners();
  }

  void updateSelectionPrompt(int index, String prompt) {
    if (index >= 0 && index < _aiSelections.length) {
      _aiSelections[index] = _aiSelections[index].copyWith(prompt: prompt);
      notifyListeners();
    }
  }

  void removeSelection(int index) {
    if (index >= 0 && index < _aiSelections.length) {
      _aiSelections.removeAt(index);
      notifyListeners();
    }
  }

  void clearSelections() {
    _aiSelections.clear();
    notifyListeners();
  }

  void clearSelectionsIfNotEmpty() {
    if (_aiSelections.isNotEmpty) {
      _aiSelections.clear();
      notifyListeners();
    }
  }

  bool hasOverlappingSelections() =>
      _aiSelections.isNotEmpty &&
      WorkbenchAiRevisionHelpers.hasOverlappingSelections(_aiSelections);

  // --- AI generation flow ---

  AiRequestMetadata buildRequestMetadata() => aiController.buildRequestMetadata(
    settings: settingsStore.snapshot,
    sceneContext: sceneContextStore.snapshot,
    simulation: simulationStore?.snapshot,
  );

  Future<AiGenerationCommand?> prepareAiGeneration(String prompt) async {
    if (!settingsStore.hasReadyConfiguration ||
        settingsStore.hasPersistenceIssue) {
      return ShowAiNotReady();
    }

    if (_isGeneratingAi) return null;
    final mode = _aiToolMode;
    if (mode == AiToolMode.rewrite && hasOverlappingSelections()) {
      return ShowAiOverlappingSelections();
    }

    final original = draftStore.snapshot.text;
    final selections = aiSelections;
    final continueMode = mode == AiToolMode.continueWriting;
    final effectivePrompt = prompt.isEmpty
        ? WorkbenchAiRevisionHelpers.defaultIntent(continueMode: continueMode)
        : prompt;
    final metadata = buildRequestMetadata();
    final correlationId = eventLog.newCorrelationId('ai-generate');
    _isGeneratingAi = true;
    notifyListeners();

    try {
      await aiController.logEvent(
        category: AppEventLogCategory.ui,
        action: 'ui.ai.generate.started',
        status: AppEventLogStatus.started,
        message: 'Started AI generate flow.',
        correlationId: correlationId,
        metadata: {
          'mode': mode.name,
          'selectionCount': selections.length,
          ...AppEventLogPrivacy.textMetadata(
            field: 'prompt',
            value: effectivePrompt,
          ),
        },
      );
      if (mode == AiToolMode.rewrite && selections.isNotEmpty) {
        final selectionPrompt = '多选区改写（${selections.length}段）';
        final blocks = await aiController.requestSelectionReviewBlocks(
          original,
          selections,
          metadata,
          correlationId,
        );
        return ShowAiReview(
          reviewTitle: 'AI 修改确认',
          historyPrompt: selectionPrompt,
          blocks: blocks,
          metadata: metadata,
          continueMode: false,
          clearSelectionsOnAccept: true,
          correlationId: correlationId,
        );
      }

      final runStore = storyRunStore;
      if (runStore == null) {
        final blocks = await aiController.requestFallbackReviewBlocks(
          original: original,
          prompt: effectivePrompt,
          continueMode: continueMode,
          metadata: metadata,
          correlationId: correlationId,
        );
        return ShowAiReview(
          reviewTitle: continueMode ? 'AI 续写确认' : 'AI 修改确认',
          historyPrompt: effectivePrompt,
          blocks: blocks,
          metadata: metadata,
          continueMode: continueMode,
          clearSelectionsOnAccept: false,
          correlationId: correlationId,
        );
      }

      await runStore.runCurrentScene(rulesOverride: effectivePrompt);
      final snapshot = runStore.snapshot;
      await aiController.logEvent(
        category: AppEventLogCategory.ai,
        action: 'ai.scene_pipeline.completed',
        status: snapshot.candidatePresentation.canAccept
            ? AppEventLogStatus.succeeded
            : AppEventLogStatus.failed,
        message: snapshot.candidatePresentation.canAccept
            ? 'Scene pipeline generated a recoverable candidate.'
            : 'Scene pipeline did not produce a candidate.',
        correlationId: correlationId,
        metadata: {
          'runStatus': snapshot.status.name,
          'candidatePresentation': snapshot.candidatePresentation.state.name,
        },
      );
      return ShowAiSceneRunResult(snapshot: snapshot);
    } finally {
      _isGeneratingAi = false;
      notifyListeners();
    }
  }

  // --- AI replay flow ---

  Future<AiReplayCommand?> prepareAiReplay(AiHistoryEntry entry) async {
    if (_isGeneratingAi) return null;
    final original = draftStore.snapshot.text;
    final continueMode = entry.mode == '续写';
    final metadata = buildRequestMetadata();
    final correlationId = eventLog.newCorrelationId('ai-replay');

    _isGeneratingAi = true;
    notifyListeners();

    try {
      await aiController.logEvent(
        category: AppEventLogCategory.ui,
        action: 'ui.ai.replay.started',
        status: AppEventLogStatus.started,
        message: 'Started AI history replay.',
        correlationId: correlationId,
        metadata: {
          'mode': entry.mode,
          ...AppEventLogPrivacy.textMetadata(
            field: 'prompt',
            value: entry.prompt,
          ),
        },
      );
      final blocks = await aiController.requestFallbackReviewBlocks(
        original: original,
        prompt: entry.prompt,
        continueMode: continueMode,
        metadata: metadata,
        correlationId: correlationId,
      );
      return ShowAiReplayReview(
        reviewTitle: continueMode ? 'AI 续写确认' : 'AI 修改确认',
        historyPrompt: entry.prompt,
        blocks: blocks,
        metadata: metadata,
        continueMode: continueMode,
        correlationId: correlationId,
      );
    } finally {
      _isGeneratingAi = false;
      notifyListeners();
    }
  }

  // --- Feedback recording ---

  void recordAiReviewDecision({
    required AuthorFeedbackStatus status,
    required String historyPrompt,
    String? correlationId,
  }) {
    final workspace = workspaceStore;
    final runSnapshot = storyRunStore?.snapshot;
    final promptText = historyPrompt.trim().isEmpty
        ? WorkbenchAiRevisionHelpers.defaultIntent(continueMode: false)
        : historyPrompt;
    final promptPreview = WorkbenchAiRevisionHelpers.previewText(
      promptText,
      120,
    );
    authorFeedbackStore.createFeedback(
      chapterId: workspace.currentScene.chapterLabel,
      sceneId: workspace.currentScene.id,
      sceneLabel: workspace.currentScene.displayLocation,
      note: status == AuthorFeedbackStatus.accepted
          ? '已采纳 AI 建议：$promptPreview'
          : '未采纳 AI 建议：$promptPreview',
      priority: AuthorFeedbackPriority.normal,
      status: status,
      sourceRunId: _sourceRunId(workspace.currentProject.id, runSnapshot),
      sourceRunLabel: _sourceRunLabel(runSnapshot),
      sourceReviewId: correlationId,
    );
  }

  // --- Scene management ---

  void selectScene(String sceneId, String recentLocation) {
    workspaceStore.updateCurrentScene(
      sceneId: sceneId,
      recentLocation: recentLocation,
    );
  }

  void createScene(String title) => workspaceStore.createScene(title);

  void renameCurrentScene(String title) =>
      workspaceStore.renameCurrentScene(title);

  void deleteCurrentScene() => workspaceStore.deleteCurrentScene();

  // --- History ---

  void addHistoryEntry({required String mode, required String prompt}) {
    historyStore.addEntry(mode: mode, prompt: prompt);
  }

  void removeHistoryEntry(int sequence) => historyStore.removeEntry(sequence);

  void clearHistory() => historyStore.clear();

  // --- Private helpers ---

  static String? _sourceRunId(
    String projectId,
    StoryGenerationRunSnapshot? snapshot,
  ) {
    if (snapshot == null || !snapshot.hasRun) return null;
    return '$projectId::${snapshot.sceneId}::${snapshot.status.name}';
  }

  static String? _sourceRunLabel(StoryGenerationRunSnapshot? snapshot) {
    if (snapshot == null || !snapshot.hasRun) return null;
    final stage = snapshot.stageSummary.trim();
    if (stage.isEmpty) return snapshot.headline;
    return '${snapshot.headline} · $stage';
  }
}

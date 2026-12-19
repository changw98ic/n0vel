import 'dart:async';

import '../../../app/llm/pi/learning_loop_store.dart';
import '../../../app/llm/pi/pi_sidecar_client.dart';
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
import '../data/workbench_ai_controller.dart';
import '../presentation/workbench_ai_revision_helpers.dart';
import '../presentation/workbench_types.dart';

sealed class AiGenerationCommand {}

class ShowAiNotReady extends AiGenerationCommand {}

class ShowAiOverlappingSelections extends AiGenerationCommand {}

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
    this.storyRunStore,
    this.piSidecarClient,
    this.learningLoopStore,
    required this.eventLog,
  }) {
    _bootstrapPiSidecar();
  }

  // Data layer
  final AppDraftStore draftStore;
  final AppVersionStore versionStore;
  final AppSettingsStore settingsStore;
  final AppWorkspaceStore workspaceStore;
  final AppAiHistoryStore historyStore;
  final AppSceneContextStore sceneContextStore;
  final AppSimulationStore? simulationStore;
  final AuthorFeedbackStore authorFeedbackStore;
  final StoryGenerationRunStore? storyRunStore;
  final PiSidecarClient? piSidecarClient;
  final LearningLoopStore? learningLoopStore;
  final AppEventLog eventLog;

  late final WorkbenchAiController aiController = WorkbenchAiController(
    settingsStore: settingsStore,
    workspaceStore: workspaceStore,
    eventLog: eventLog,
    piSidecarClient: piSidecarClient,
    learningLoopStore: learningLoopStore,
  );

  late WorkbenchToolPanel? _activeToolPanel = settingsStore.hasConfiguredAi
      ? WorkbenchToolPanel.ai
      : null;
  AiToolMode _aiToolMode = AiToolMode.rewrite;
  bool _isGeneratingAi = false;
  final List<WorkbenchAiSelectionDraft> _aiSelections = [];
  final Map<String, List<EditorialChatMessage>> _chatMessagesByScope = {};
  final Map<String, String?> _chatErrorByScope = {};
  final Map<String, String?> _chatFailedPromptByScope = {};
  final Map<String, String> _chatDraftInputByScope = {};
  final Map<String, String> _chatStreamingByScope = {};
  final Map<String, String> _chatStatusByScope = {};
  final Map<String, List<String>> _chatStepsByScope = {};
  final Set<String> _chatBusyScopes = {};
  List<String> _piAvailableModels = const [];

  void _bootstrapPiSidecar() {
    final client = piSidecarClient;
    if (client == null || !client.isSupported) return;
    final projectId = workspaceStore.currentProjectId;
    unawaited(
      client.health(projectId: projectId.isEmpty ? null : projectId).then((h) {
        if (!h.available) return;
        _piAvailableModels = List.unmodifiable(h.availableModels);
        if (projectId.isNotEmpty) {
          learningLoopStore?.setRules(projectId, h.learnedRules);
        }
        notifyListeners();
      }),
    );
  }

  bool _isChapterDrawerOpen = false;
  late FocusTier _focusTier = settingsStore.snapshot.defaultFocusTier == 'deep'
      ? FocusTier.deep
      : FocusTier.standard;
  bool _isFindBarOpen = false;
  bool _isReplaceMode = false;
  bool _isSnapshotDrawerOpen = false;
  String? _activePluginPanelId;

  WorkbenchToolPanel? get activeToolPanel => _activeToolPanel;
  bool get isDialogueModeActive =>
      _activeToolPanel == WorkbenchToolPanel.dialogue;
  AiToolMode get aiToolMode => _aiToolMode;
  bool get isGeneratingAi =>
      _isGeneratingAi || _chatBusyScopes.contains(draftStore.activeProjectId);
  List<WorkbenchAiSelectionDraft> get aiSelections =>
      List.unmodifiable(_aiSelections);
  List<EditorialChatMessage> get chatMessages => List.unmodifiable(
    _chatMessagesByScope[draftStore.activeProjectId] ?? const [],
  );
  String? get chatError => _chatErrorByScope[draftStore.activeProjectId];
  String? get chatFailedPrompt =>
      _chatFailedPromptByScope[draftStore.activeProjectId];
  String get chatStreamingReply =>
      _chatStreamingByScope[draftStore.activeProjectId] ?? '';
  String get chatActivityStatus =>
      _chatStatusByScope[draftStore.activeProjectId] ?? '';
  List<String> get chatActivitySteps => List.unmodifiable(
    _chatStepsByScope[draftStore.activeProjectId] ?? const [],
  );
  bool get isPiSidecarActive => aiController.isPiSidecarActive;
  bool get hasPiAuthModels => _piAvailableModels.isNotEmpty;
  bool get isPiAuthorizedForCurrentMode =>
      aiController.isPiAuthorized(hasPiAuthModels: hasPiAuthModels);
  List<String> get piAvailableModels => _piAvailableModels;
  List<String> get learnedRules =>
      learningLoopStore?.rulesForProject(workspaceStore.currentProjectId) ??
      const [];
  int get pendingLearningSampleCount =>
      learningLoopStore
          ?.pendingSamplesForProject(workspaceStore.currentProjectId)
          .length ??
      0;
  bool get isLearningDistilling => learningLoopStore?.isDistilling ?? false;

  Future<void> triggerLearningDistillation() async {
    final store = learningLoopStore;
    if (store == null || !isPiAuthorizedForCurrentMode) return;
    await store.distillNow(
      projectId: workspaceStore.currentProjectId,
      providerConfig: aiController.buildPiProviderConfig(
        hasPiAuthModels: hasPiAuthModels,
      ),
    );
    notifyListeners();
  }

  Future<void> addManualLearnedRule(String rule) async {
    await learningLoopStore?.addManualRule(
      workspaceStore.currentProjectId,
      rule,
    );
    notifyListeners();
  }

  Future<void> removeLearnedRule(String rule) async {
    await learningLoopStore?.removeRule(workspaceStore.currentProjectId, rule);
    notifyListeners();
  }

  void saveChatDraftInput(String scope, String text) {
    if (scope.isEmpty) return;
    _chatDraftInputByScope[scope] = text;
  }

  String chatDraftInputFor(String scope) => _chatDraftInputByScope[scope] ?? '';
  bool get isChapterDrawerOpen => _isChapterDrawerOpen;
  FocusTier get focusTier => _focusTier;
  bool get isFindBarOpen => _isFindBarOpen;
  bool get isReplaceMode => _isReplaceMode;
  bool get isSnapshotDrawerOpen => _isSnapshotDrawerOpen;
  String? get activePluginPanelId => _activePluginPanelId;

  bool get canGenerateAi =>
      (settingsStore.hasAnyReadyConfiguration &&
          !settingsStore.hasPersistenceIssue) ||
      isPiAuthorizedForCurrentMode;
  String get draftText => draftStore.snapshot.text;
  bool get canDeleteCurrentScene => workspaceStore.canDeleteCurrentScene;

  void clearChatMessages() {
    final scope = draftStore.activeProjectId;
    final list = _chatMessagesByScope[scope];
    if ((list == null || list.isEmpty) &&
        _chatErrorByScope[scope] == null &&
        _chatFailedPromptByScope[scope] == null) {
      return;
    }
    _chatMessagesByScope.remove(scope);
    _chatErrorByScope.remove(scope);
    _chatFailedPromptByScope.remove(scope);
    _chatStreamingByScope.remove(scope);
    _chatStatusByScope.remove(scope);
    _chatStepsByScope.remove(scope);
    if (piSidecarClient != null && piSidecarClient!.isSupported) {
      unawaited(piSidecarClient!.resetSession(scope));
    }
    notifyListeners();
  }

  Future<bool> sendEditorialChatMessage(
    String input, {
    required int openMarkCount,
    bool enableWebSearch = false,
  }) async {
    final trimmed = input.trim();
    final scope = draftStore.activeProjectId;
    if (trimmed.isEmpty || _chatBusyScopes.contains(scope) || !canGenerateAi) {
      return false;
    }
    final messages = _chatMessagesByScope.putIfAbsent(scope, () => []);
    final pendingMessage = EditorialChatMessage(isUser: true, text: trimmed);
    messages.add(pendingMessage);
    _chatErrorByScope.remove(scope);
    _chatFailedPromptByScope.remove(scope);
    _chatBusyScopes.add(scope);
    final snapshotText = draftStore.snapshot.text;
    final snapshotMetadata = buildRequestMetadata();
    final requestHistory = List<EditorialChatMessage>.unmodifiable(messages);
    notifyListeners();
    void recordStep(String label) {
      _chatStatusByScope[scope] = label;
      final steps = _chatStepsByScope.putIfAbsent(scope, () => []);
      if (steps.isEmpty || steps.last != label) {
        steps.add(label);
      }
      notifyListeners();
    }

    try {
      _chatStreamingByScope[scope] = '';
      _chatStepsByScope[scope] = [];
      recordStep('连接模型');
      final reply = await aiController.requestEditorialChatReply(
        history: requestHistory,
        metadata: snapshotMetadata,
        draftText: snapshotText,
        openMarkCount: openMarkCount,
        hasPiAuthModels: hasPiAuthModels,
        enableWebSearch: enableWebSearch,
        sessionKey: scope,
        onStatus: recordStep,
        onDelta: (delta) {
          recordStep('正在生成回复…');
          _chatStreamingByScope[scope] =
              '${_chatStreamingByScope[scope] ?? ''}$delta';
          notifyListeners();
        },
        correlationId: eventLog.newCorrelationId('ai-chat'),
      );
      _chatStreamingByScope.remove(scope);
      _chatStatusByScope.remove(scope);
      _chatStepsByScope.remove(scope);
      _chatMessagesByScope
          .putIfAbsent(scope, () => [])
          .add(EditorialChatMessage(isUser: false, text: reply));
      return true;
    } on AiRequestException catch (error) {
      _chatStreamingByScope.remove(scope);
      _chatStatusByScope.remove(scope);
      _chatStepsByScope.remove(scope);
      _chatMessagesByScope[scope]?.remove(pendingMessage);
      _chatErrorByScope[scope] = error.message;
      _chatFailedPromptByScope[scope] = trimmed;
      return false;
    } catch (error) {
      _chatStreamingByScope.remove(scope);
      _chatStatusByScope.remove(scope);
      _chatStepsByScope.remove(scope);
      _chatMessagesByScope[scope]?.remove(pendingMessage);
      _chatErrorByScope[scope] = error.toString();
      _chatFailedPromptByScope[scope] = trimmed;
      return false;
    } finally {
      _chatBusyScopes.remove(scope);
      _chatStatusByScope.remove(scope);
      _chatStepsByScope.remove(scope);
      notifyListeners();
    }
  }

  void toggleToolPanel(WorkbenchToolPanel panel) {
    _activeToolPanel = _activeToolPanel == panel ? null : panel;
    _activePluginPanelId = null;
    _isSnapshotDrawerOpen = false;
    notifyListeners();
  }

  void toggleDialogueMode() => toggleToolPanel(WorkbenchToolPanel.dialogue);

  void closeToolPanel() {
    if (_activeToolPanel == null) return;
    _activeToolPanel = null;
    notifyListeners();
  }

  void selectAiMode(AiToolMode mode) {
    _aiToolMode = mode;
    notifyListeners();
  }

  void toggleChapterDrawer() {
    _isChapterDrawerOpen = !_isChapterDrawerOpen;
    notifyListeners();
  }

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
    if (!_isFindBarOpen) return;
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
    if (!_isSnapshotDrawerOpen) return;
    _isSnapshotDrawerOpen = false;
    notifyListeners();
  }

  void togglePluginPanel(String panelId) {
    _activePluginPanelId = _activePluginPanelId == panelId ? null : panelId;
    _activeToolPanel = null;
    _isSnapshotDrawerOpen = false;
    notifyListeners();
  }

  void syncContext() {
    sceneContextStore.syncContext();
  }

  void addSelection(WorkbenchAiSelectionDraft selection) {
    _aiSelections.add(selection);
    notifyListeners();
  }

  void removeSelection(int index) {
    if (index >= 0 && index < _aiSelections.length) {
      _aiSelections.removeAt(index);
      notifyListeners();
    }
  }

  void clearSelections() {
    if (_aiSelections.isEmpty) return;
    _aiSelections.clear();
    notifyListeners();
  }

  bool hasOverlappingSelections() =>
      _aiSelections.isNotEmpty &&
      WorkbenchAiRevisionHelpers.hasOverlappingSelections(_aiSelections);

  AiRequestMetadata buildRequestMetadata() => aiController.buildRequestMetadata(
    settings: settingsStore.snapshot,
    sceneContext: sceneContextStore.snapshot,
    simulation: simulationStore?.snapshot,
  );

  Future<AiGenerationCommand?> prepareAiGeneration(String prompt) async {
    if (!canGenerateAi) {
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
          effectivePrompt: effectivePrompt,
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
      return null;
    } finally {
      _isGeneratingAi = false;
      notifyListeners();
    }
  }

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
        effectivePrompt: entry.prompt.isEmpty
            ? WorkbenchAiRevisionHelpers.defaultIntent(
                continueMode: continueMode,
              )
            : entry.prompt,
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

  void selectScene(String sceneId, String recentLocation) {
    workspaceStore.updateCurrentScene(
      sceneId: sceneId,
      recentLocation: recentLocation,
    );
  }

  void createScene(
    String title, {
    String? volumeTitle,
    String? outlineNodeId,
    bool matchOutline = true,
    bool pinMatchedOutline = true,
    bool reusePlaceholder = true,
  }) => workspaceStore.createScene(
    title,
    volumeTitle: volumeTitle,
    outlineNodeId: outlineNodeId,
    matchOutline: matchOutline,
    pinMatchedOutline: pinMatchedOutline,
    reusePlaceholder: reusePlaceholder,
  );

  void renameCurrentScene(String title) =>
      workspaceStore.renameCurrentScene(title);

  void deleteCurrentScene() => workspaceStore.deleteCurrentScene();

  void addHistoryEntry({required String mode, required String prompt}) {
    historyStore.addEntry(mode: mode, prompt: prompt);
  }

  void removeHistoryEntry(int sequence) => historyStore.removeEntry(sequence);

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

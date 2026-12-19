import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/llm/pi/learning_loop_store.dart';
import '../../../app/llm/pi/pi_sidecar_client.dart';
import '../../../app/events/app_domain_events.dart';
import '../../../app/keyboard/app_shortcuts.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/navigation/reading_route_data.dart';
import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/state/app_version_store.dart';
import '../../../app/state/fulltext_search_service.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/state/story_outline_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../domain/chapter_outline_matcher.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../account/data/account_session_store.dart';
import '../../account/presentation/account_auth_sheet.dart';
import '../../author_feedback/domain/author_feedback_models.dart';
import '../../characters/data/character_relation_storage.dart';
import '../../scenes/presentation/scene_management_dialogs.dart';
import '../../story_generation/data/generation_ledger.dart';
import '../../story_generation/data/narrative_continuity_verifier.dart';
import '../../story_generation/domain/contracts/memory_policy.dart';
import '../../story_generation/domain/literary_quality_models.dart';
import '../../story_generation/domain/memory_models.dart';
import '../../story_generation/domain/story_pipeline_interfaces.dart';
import '../../story_generation/plugin/multi_agent_story_studio_plugin.dart';
import '../../story_generation/presentation/chapter_batch_dialog.dart';
import '../domain/publishing_platform_rubric.dart';
import '../../../app/state/story_arc_store.dart';
import '../data/chapter_quality_engine.dart';
import '../data/quick_mark_store.dart';
import '../domain/chapter_quality_report_models.dart';
import '../domain/chapter_sub_scene_models.dart';
import '../domain/dialogue_parser.dart';
import '../domain/local_fast_proofreader.dart';
import '../domain/quick_mark_models.dart';
import '../domain/review_anchor.dart';
import '../domain/review_anchor_relocator.dart';
import '../domain/story_context_models.dart';
import '../editor/workbench_editor_controller.dart';
import '../editor/workbench_editor_models.dart';
import '../editor/workbench_editor_view.dart';
import 'workbench_command_palette.dart';
import 'workbench_find_replace_bar.dart';
import 'workbench_dialogue_panel.dart';
import 'workbench_entity_hover_card.dart';
import 'workbench_onboarding_tour.dart';
import 'workbench_quick_mark_menu.dart';
import 'workbench_reference_chapter_pane.dart';
import 'workbench_revision_studio_drawer.dart';
import 'workbench_story_context_drawer.dart';
import 'workbench_sub_scene_drawer.dart';
import 'workbench_snapshot_drawer.dart';

import 'workbench_ai_revision_helpers.dart';
import 'workbench_editor_helpers.dart';
import 'workbench_text_helpers.dart';
import 'workbench_tool_window_panel.dart';
import 'workbench_types.dart';
import '../data/workbench_ai_controller.dart';
import 'workbench_ai_review_dialog.dart';
import 'workbench_editor_pane.dart';
import '../domain/workbench_orchestrator.dart';

export 'workbench_types.dart';

part 'workbench_shell_actions.dart';
part 'workbench_shell_builders.dart';
part 'workbench_shell_components.dart';

class WorkbenchShellPage extends ConsumerStatefulWidget {
  const WorkbenchShellPage({
    super.key,
    this.uiState = WorkbenchUiState.defaultHidden,
  });

  static const menuDrawerPanelKey = ValueKey<String>(
    'workbench-menu-drawer-panel',
  );
  static const editorPaneKey = ValueKey<String>('workbench-editor-pane');
  static const editorSurfaceHeaderKey = ValueKey<String>(
    'workbench-editor-surface-header',
  );
  static const editorSurfaceMetaKey = ValueKey<String>(
    'workbench-editor-surface-meta',
  );
  static const editorTextFieldKey = ValueKey<String>(
    'workbench-editor-text-field',
  );
  static const pinnedOutlineCardKey = ValueKey<String>(
    'workbench-pinned-outline-card',
  );
  static const pinnedOutlineToggleKey = ValueKey<String>(
    'workbench-pinned-outline-toggle',
  );
  static const chapterListToggleKey = ValueKey<String>(
    'workbench-chapter-list-toggle',
  );
  static const toolWindowKey = ValueKey<String>('workbench-tool-window');
  static const runRecoveryPromptKey = ValueKey<String>(
    'workbench-run-recovery-prompt',
  );
  static const runRecoveryRetryButtonKey = ValueKey<String>(
    'workbench-run-recovery-retry-button',
  );
  static const runRecoveryDiscardButtonKey = ValueKey<String>(
    'workbench-run-recovery-discard-button',
  );
  static const openVersionsButtonKey = ValueKey<String>(
    'workbench-open-versions-button',
  );
  static const sceneTitleFieldKey = ValueKey<String>(
    'workbench-scene-title-field',
  );
  static const aiToolButtonKey = ValueKey<String>('workbench-tool-button-ai');
  static const aiGenerateButtonKey = ValueKey<String>(
    'workbench-ai-generate-button',
  );
  static const aiPromptFieldKey = ValueKey<String>('workbench-ai-prompt-field');
  static const readingToolButtonKey = ValueKey<String>(
    'workbench-tool-button-reading',
  );
  static const aiRetrySecureStoreButtonKey = ValueKey<String>(
    'workbench-ai-retry-secure-store-button',
  );
  static const aiCopyDiagnosticButtonKey = ValueKey<String>(
    'workbench-ai-copy-diagnostic-button',
  );
  static const settingsRetrySecureStoreButtonKey = ValueKey<String>(
    'workbench-settings-retry-secure-store-button',
  );
  static const settingsCopyDiagnosticButtonKey = ValueKey<String>(
    'workbench-settings-copy-diagnostic-button',
  );

  final WorkbenchUiState uiState;

  @override
  ConsumerState<WorkbenchShellPage> createState() => _WorkbenchShellPageState();
}

class _WorkbenchShellPageState extends ConsumerState<WorkbenchShellPage> {
  late final WorkbenchOrchestrator _orb;
  final TextEditingController _aiPromptController = TextEditingController();
  final FocusNode _aiPromptFocusNode = FocusNode();
  final FocusNode _draftFocusNode = FocusNode();
  final FocusNode _findFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();
  var _editorKey = GlobalKey<WorkbenchEditorState>();
  final _previousSceneTails = <String, Future<String>>{};
  late final WorkbenchTextEditingController _draftController;
  late final AppDraftStore _draftStore;
  var _undoController = UndoHistoryController();
  TextSelection _lastEditorSelection = const TextSelection.collapsed(offset: 0);
  late String _lastDraftText;
  late String _activeDraftScopeId;
  WorkbenchEditorReturnAnchor? _pendingReturnAnchor;
  bool _pendingOpeningPosition = true;
  bool _openingPositionScheduled = false;
  ModalRoute<dynamic>? _route;
  bool _draftOperationInProgress = false;
  bool _syncingDraft = false;
  bool _savingManualSnapshot = false;
  late final bool _revisionToolsAvailable;
  late final QuickMarkStore _quickMarkStore;
  late final ChapterQualityEngine _chapterQualityEngine;
  bool _revisionAiBusy = false;
  int _revisionCompletedCount = 0;
  int _revisionTotalCount = 0;
  PublishingPlatformTrack _selectedPlatformTrack =
      PublishingPlatformTrack.qidian;
  ({String? speaker})? _dialogueSpeakerFilter;
  String? _referenceSceneId;
  bool _decorationsScheduled = false;
  static const _draftReviewDelay = Duration(milliseconds: 300);
  StreamSubscription<DraftUpdatedEvent>? _draftUpdateSubscription;
  ({String scopeId, String previousText})? _pendingDownstreamDraft;
  Timer? _draftReviewTimer;
  Timer? _ratingDraftTimer;
  Timer? _writingPositionTimer;
  bool _restoringEditorPosition = false;
  static const _writingPositionDelay = Duration(milliseconds: 300);
  DraftUpdatedEvent? _pendingRatingDraft;
  String? _pendingQuickMarkRestoreScope;
  int _dialogueOverridesRevision = 0;
  ({
    String text,
    List<String> names,
    int overridesRevision,
    List<DialogueSegment> segments,
    List<DialogueDiagnostic> diagnostics,
  })?
  _dialogueCache;
  ({
    (String, LocalProofreadReport?, ChapterQualityReportRecord?) key,
    List<({String id, TextRange range, bool isError})> ranges,
  })?
  _findingCache;
  ({
    (String, String, PointInTimeStoryContext) key,
    List<ForeshadowingTriggerHint> hints,
  })?
  _foreshadowingCache;
  Set<String> _selectedAnnotationIds = {};
  LocalProofreadReport? _localProofreadReport;
  Set<LocalProofreadCategory> _localProofreadCategories = {
    ...LocalProofreadCategory.values,
  };
  final _dismissedLocalFindingIds = <String>{};
  ({List<String> recentSceneTexts, List<StoryMemoryChunk> canonMemories})?
  _localProofreadInputs;
  String? _activeSubSceneId;
  int _showReviewRequest = 0;
  int? _activeDialogueIndex;
  PointInTimeStoryContext? _storyContext;
  String? _focusedStoryEntityId;
  int _storyFocusRequest = 0;
  final _dismissedForeshadowingScopes = <String>{};
  ContextEntityHoverMatch? _hoverMatch;
  Timer? _hoverExitTimer;
  bool _pointerInHoverCard = false;
  Future<
    ({List<ChapterSummary> summaries, List<CharacterRelationRecord> relations})
  >?
  _storySources;
  String? _storySourcesProjectId;

  bool get _isEditorDirty =>
      _draftStore.persistenceStatus != DraftPersistenceStatus.saved ||
      _draftController.text != _draftStore.snapshot.text;

  void _openOnboardingTutorial() {
    showOnboardingCarouselDialog(
      context,
      onFinished: () => unawaited(
        ref.read(appSettingsStoreProvider).setOnboardingCompleted(true),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _draftStore = ref.read(appDraftStoreProvider);
    _editorScrollController.addListener(_handleEditorScrollChanged);
    _revisionToolsAvailable = ref
        .read(serviceRegistryProvider)
        .isRegistered<QuickMarkStore>();
    _lastDraftText = _draftStore.snapshot.text;
    _activeDraftScopeId = _draftStore.activeProjectId;
    final workspace = ref.read(appWorkspaceStoreProvider);
    final openingScene = workspace.currentSceneOrNull;
    final openingSaved = openingScene == null
        ? null
        : workspace.writingPositionForScene(openingScene.id);
    final openingCaret = openingSaved == null
        ? 0
        : openingSaved.caretOffset.clamp(0, _lastDraftText.length).toInt();
    _lastEditorSelection = TextSelection.collapsed(offset: openingCaret);
    _draftController = WorkbenchTextEditingController(text: _lastDraftText)
      ..selection = _lastEditorSelection
      ..addListener(_onEditorChanged);
    _draftFocusNode.addListener(_handleDraftFocusChanged);
    if (_revisionToolsAvailable) {
      _quickMarkStore = ref.read(quickMarkStoreProvider);
      ref.read(dialogueSpeakerStoreProvider);
      _chapterQualityEngine = ref.read(chapterQualityEngineProvider);
    }
    _draftUpdateSubscription = ref
        .read(appEventBusProvider)
        .listen<DraftUpdatedEvent>((event) {
          if (event.previousText == event.currentText) return;
          if (event.sceneScopeId == _activeDraftScopeId) {
            _pendingDownstreamDraft ??= (
              scopeId: event.sceneScopeId,
              previousText: event.previousText,
            );
          }
          if (!_revisionToolsAvailable) return;
          if (event.sceneScopeId == _activeDraftScopeId &&
              event.currentText == _draftController.text) {
            _pendingRatingDraft = event;
            _ratingDraftTimer?.cancel();
            _ratingDraftTimer = Timer(_draftReviewDelay, _flushRatingDraft);
          } else {
            _flushRatingDraft();
            _chapterQualityEngine.onDraftContentChanged(
              event.sceneScopeId,
              event.currentText,
            );
          }
        });
    final registry = ref.read(serviceRegistryProvider);
    _orb = WorkbenchOrchestrator(
      draftStore: _draftStore,
      versionStore: ref.read(appVersionStoreProvider),
      settingsStore: ref.read(appSettingsStoreProvider),
      workspaceStore: ref.read(appWorkspaceStoreProvider),
      historyStore: ref.read(appAiHistoryStoreProvider),
      sceneContextStore: ref.read(appSceneContextStoreProvider),
      authorFeedbackStore: ref.read(authorFeedbackStoreProvider),
      piSidecarClient: registry.isRegistered<PiSidecarClient>()
          ? registry.resolve<PiSidecarClient>()
          : null,
      learningLoopStore: registry.isRegistered<LearningLoopStore>()
          ? registry.resolve<LearningLoopStore>()
          : null,
      eventLog: ref.read(appEventLogProvider),
    )..addListener(_onOrchestratorChanged);
    _draftStore.addListener(_syncDraftFromStore);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        _draftFocusNode.requestFocus();
        _scheduleOpeningPosition();
      }
      if (mounted && _revisionToolsAvailable) {
        _refreshReviewForDraft();
        unawaited(_refreshStoryContext());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _route?.animation?.removeStatusListener(_handleRouteAnimationStatus);
      _route = route;
      route?.animation?.addStatusListener(_handleRouteAnimationStatus);
    }
    if (_revisionToolsAvailable) _scheduleReviewDecorations();
  }

  bool get _isRouteReadyForOpeningPosition {
    final route = _route;
    if (route == null) return true;
    if (!route.isCurrent) return false;
    final animation = route.animation;
    return animation == null || animation.status == AnimationStatus.completed;
  }

  void _handleRouteAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed ||
        !mounted ||
        !_pendingOpeningPosition) {
      return;
    }
    final route = _route;
    if (route == null || !route.isCurrent) return;
    _draftFocusNode.requestFocus();
    _scheduleOpeningPosition();
  }

  void _handleDraftFocusChanged() {
    if (_draftFocusNode.hasFocus) _scheduleOpeningPosition();
  }

  void _handleEditorScrollChanged() {
    _dismissEntityHover();
    _scheduleWritingPositionSave();
  }

  void _scheduleWritingPositionSave() {
    if (!mounted ||
        _syncingDraft ||
        _restoringEditorPosition ||
        _pendingOpeningPosition ||
        _pendingReturnAnchor != null) {
      return;
    }
    _writingPositionTimer?.cancel();
    _writingPositionTimer = Timer(_writingPositionDelay, () {
      _writingPositionTimer = null;
      if (!mounted) return;
      _persistWritingPositionForScope(_activeDraftScopeId);
    });
  }

  void _flushWritingPosition({String? scopeId}) {
    _writingPositionTimer?.cancel();
    _writingPositionTimer = null;
    _persistWritingPositionForScope(scopeId ?? _activeDraftScopeId);
  }

  void _persistWritingPositionForScope(String scopeId) {
    final separator = scopeId.indexOf('::');
    if (separator <= 0 || separator + 2 > scopeId.length) return;
    final projectId = scopeId.substring(0, separator);
    final sceneId = scopeId.substring(separator + 2);
    if (sceneId.isEmpty) return;
    final textLength = _draftController.text.length;
    final selection = _draftController.selection;
    final caret = selection.isValid
        ? selection.extentOffset.clamp(0, textLength).toInt()
        : 0;
    final scrollOffset = _editorScrollController.hasClients
        ? _editorScrollController.offset
        : 0.0;
    ref
        .read(appWorkspaceStoreProvider)
        .saveWritingPosition(
          projectId: projectId,
          sceneId: sceneId,
          caretOffset: caret,
          scrollOffset: scrollOffset,
        );
  }

  void _scheduleOpeningPosition() {
    if (!_pendingOpeningPosition ||
        _openingPositionScheduled ||
        !_isRouteReadyForOpeningPosition) {
      return;
    }
    _openingPositionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openingPositionScheduled = false;
      if (!mounted || !_pendingOpeningPosition) return;
      if (!_isRouteReadyForOpeningPosition) return;
      if (_pendingReturnAnchor != null) {
        _pendingOpeningPosition = false;
        return;
      }
      final workspace = ref.read(appWorkspaceStoreProvider);
      final scene = workspace.currentSceneOrNull;
      final saved = scene == null
          ? null
          : workspace.writingPositionForScene(scene.id);
      final textLength = _draftController.text.length;
      final caret = saved == null
          ? 0
          : saved.caretOffset.clamp(0, textLength).toInt();
      final selection = TextSelection.collapsed(offset: caret);
      _restoringEditorPosition = true;
      try {
        _draftController.selection = selection;
        _lastEditorSelection = selection;
        if (_editorScrollController.hasClients) {
          final position = _editorScrollController.position;
          final target = saved == null
              ? 0.0
              : saved.scrollOffset
                    .clamp(0.0, position.maxScrollExtent)
                    .toDouble();
          _editorScrollController.jumpTo(target);
          if (saved != null &&
              position.maxScrollExtent < saved.scrollOffset - 0.5) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _pendingReturnAnchor != null) return;
              if (ref.read(appWorkspaceStoreProvider).currentSceneOrNull?.id !=
                  scene?.id) {
                return;
              }
              if (!_editorScrollController.hasClients) return;
              final maxOffset =
                  _editorScrollController.position.maxScrollExtent;
              final nextTarget = saved.scrollOffset
                  .clamp(0.0, maxOffset)
                  .toDouble();
              _restoringEditorPosition = true;
              try {
                if ((_editorScrollController.offset - nextTarget).abs() > 0.5) {
                  _editorScrollController.jumpTo(nextTarget);
                }
              } finally {
                _restoringEditorPosition = false;
              }
            });
          }
        }
      } finally {
        _restoringEditorPosition = false;
      }
      _pendingOpeningPosition = false;
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _scheduleScrollToStartIfAtStart() {
    final selection = _draftController.selection;
    if (!selection.isCollapsed || selection.baseOffset != 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = _draftController.selection;
      if (!current.isCollapsed || current.baseOffset != 0) return;
      if (_editorScrollController.hasClients) {
        _editorScrollController.jumpTo(0);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _onOrchestratorChanged() {
    setState(() {});
    if (_revisionToolsAvailable) _scheduleReviewDecorations();
  }

  void _updateView(VoidCallback change) => setState(change);

  void _setDraftOperationInProgress(bool inProgress) =>
      setState(() => _draftOperationInProgress = inProgress);

  void _onEditorChanged() {
    if (_pendingReturnAnchor == null) {
      _lastEditorSelection = _draftController.selection;
    }
    if (_syncingDraft) return;
    if (_lastDraftText == _draftController.text) {
      _scheduleWritingPositionSave();
      return;
    }
    _pendingOpeningPosition = false;
    _lastDraftText = _draftController.text;
    _dismissedLocalFindingIds.clear();
    _findingCache = null;
    _orb.clearSelections();
    _draftStore.updateText(_lastDraftText);
    _inferSceneStatusAfterAuthorEdit(_lastDraftText);
    if (_revisionToolsAvailable) _refreshReviewForDraft(defer: true);
    _scheduleWritingPositionSave();
  }

  void _inferSceneStatusAfterAuthorEdit(String text) {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final scene = workspace.currentSceneOrNull;
    if (scene == null) return;
    final hasProse = text.trim().isNotEmpty;
    final nextStatus = !hasProse
        ? SceneWritingStatus.outline
        : switch (scene.writingStatus) {
            SceneWritingStatus.outline => SceneWritingStatus.drafting,
            SceneWritingStatus.aiDraft ||
            SceneWritingStatus.completed => SceneWritingStatus.revising,
            SceneWritingStatus.drafting ||
            SceneWritingStatus.revising => scene.writingStatus,
          };
    if (nextStatus != scene.writingStatus) {
      workspace.updateSceneWritingStatus(sceneId: scene.id, status: nextStatus);
    }
  }

  void _syncDraftFromStore() {
    final scopeId = _draftStore.activeProjectId;
    final text = _draftStore.snapshot.text;
    final changedScene = scopeId != _activeDraftScopeId;
    if (changedScene) {
      _pendingDownstreamDraft = null;
    } else if (_pendingDownstreamDraft case final edit?
        when _draftStore.persistenceStatus == DraftPersistenceStatus.saved) {
      _pendingDownstreamDraft = null;
      if (edit.scopeId == scopeId && edit.previousText != text) {
        final workspace = ref.read(appWorkspaceStoreProvider);
        if (workspace.currentSceneOrNull case final scene?) {
          unawaited(
            ref
                .read(storyGenerationStoreProvider)
                .markFollowingScenesForReview(
                  projectId: workspace.currentProjectId,
                  scenes: workspace.scenes,
                  changedSceneId: scene.id,
                  draftStore: _draftStore,
                ),
          );
        }
      }
    }
    if (!changedScene && text == _draftController.text) return;

    _syncingDraft = true;
    try {
      if (changedScene) {
        _writingPositionTimer?.cancel();
        _writingPositionTimer = null;
        if (!_pendingOpeningPosition && !_restoringEditorPosition) {
          _persistWritingPositionForScope(_activeDraftScopeId);
        }
        _pendingOpeningPosition = true;
        _openingPositionScheduled = false;
        _orb.saveChatDraftInput(_activeDraftScopeId, _aiPromptController.text);
        if (_revisionToolsAvailable) {
          _flushDraftReview(refreshHints: false);
          _pendingQuickMarkRestoreScope = scopeId;
        }
        _activeDraftScopeId = scopeId;
        final restoredChatDraft = _orb.chatDraftInputFor(scopeId);
        _aiPromptController.value = TextEditingValue(
          text: restoredChatDraft,
          selection: TextSelection.collapsed(offset: restoredChatDraft.length),
        );
        _dialogueCache = null;
        _findingCache = null;
        _foreshadowingCache = null;
        _selectedAnnotationIds = {};
        _localProofreadReport = null;
        _dismissedLocalFindingIds.clear();
        _localProofreadInputs = null;
        _activeSubSceneId = null;
        _focusedStoryEntityId = null;
        _storyContext = null;
        _dismissEntityHover();
        _previousSceneTails.remove(scopeId);
        final oldUndo = _undoController;
        _undoController = UndoHistoryController();
        _editorKey = GlobalKey<WorkbenchEditorState>();
        WidgetsBinding.instance.addPostFrameCallback((_) => oldUndo.dispose());
        _pendingReturnAnchor = null;
        _orb.closeFindBar();
        _draftController.clearAllDecorations();
      }
      _orb.clearSelections();
      _lastDraftText = text;
      final keepCaretAtStart = changedScene || _pendingOpeningPosition;
      if (keepCaretAtStart) {
        _lastEditorSelection = const TextSelection.collapsed(offset: 0);
      }
      _draftController.value = TextEditingValue(
        text: text,
        selection: keepCaretAtStart
            ? const TextSelection.collapsed(offset: 0)
            : clampWorkbenchEditorSelection(_lastEditorSelection, text.length),
      );
      if (changedScene) {
        _scheduleOpeningPosition();
      } else {
        _scheduleScrollToStartIfAtStart();
      }
      if (_revisionToolsAvailable) {
        _refreshReviewForDraft();
        if (changedScene) unawaited(_refreshStoryContext());
      }
      if (_pendingReturnAnchor != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _maybeApplyPendingReturnAnchor(),
        );
      }
    } finally {
      _syncingDraft = false;
    }
  }

  @override
  void dispose() {
    _writingPositionTimer?.cancel();
    if (_revisionToolsAvailable) _flushDraftReview(refreshHints: false);
    _hoverExitTimer?.cancel();
    unawaited(_draftUpdateSubscription?.cancel());
    _draftStore.removeListener(_syncDraftFromStore);
    _orb.removeListener(_onOrchestratorChanged);
    _orb.dispose();
    _route?.animation?.removeStatusListener(_handleRouteAnimationStatus);
    _draftFocusNode.removeListener(_handleDraftFocusChanged);
    _aiPromptController.dispose();
    _aiPromptFocusNode.dispose();
    _draftFocusNode.dispose();
    _findFocusNode.dispose();
    _editorScrollController
      ..removeListener(_handleEditorScrollChanged)
      ..dispose();
    _draftController.dispose();
    _undoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorkbenchShortcutActions(
    onSaveVersion: _saveSnapshot,
    onToggleChapterDrawer: _toggleChapterDrawer,
    onToggleResourcesPanel: _toggleStoryContext,
    onToggleAiPanel: () => _toggleToolPanel(WorkbenchToolPanel.ai),
    onToggleSettingsPanel: () => _toggleToolPanel(WorkbenchToolPanel.settings),
    onOpenReadingMode: _openReadingMode,
    onCreateScene: _createScene,
    onCloseActivePanel: _dismissOverlay,
    onSelectPreviousScene: () => _selectRelativeScene(-1),
    onSelectNextScene: () => _selectRelativeScene(1),
    onOpenCommandPalette: _openCommandPalette,
    onToggleDeepFocus: _toggleDeepFocus,
    onFindInChapter: _openFindBar,
    onReplaceInChapter: () => _openFindBar(replace: true),
    onOpenVersionHistory: _toggleSnapshotDrawer,
    onToggleDialogueMode: _revisionToolsAvailable ? _toggleDialogueMode : null,
    onNextDialogue: _orb.isDialogueModeActive ? () => _jumpDialogue(1) : null,
    onPrevDialogue: _orb.isDialogueModeActive ? () => _jumpDialogue(-1) : null,
    onNextReviewIssue: _revisionToolsAvailable
        ? () => _jumpReviewIssue(1)
        : null,
    onPrevReviewIssue: _revisionToolsAvailable
        ? () => _jumpReviewIssue(-1)
        : null,
    onQuickMark: _revisionToolsAvailable ? _openQuickMarkPicker : null,
    onToggleRevisionStudio: _revisionToolsAvailable
        ? () => _toggleToolPanel(WorkbenchToolPanel.revision)
        : null,
    child: Focus(
      autofocus: true,
      skipTraversal: true,
      child: _buildShellBody(this, context),
    ),
  );
}

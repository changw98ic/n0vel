import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/keyboard/app_shortcuts.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/navigation/reading_route_data.dart';
import '../../../app/plugins/n0vel_plugin.dart';
import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/app_workspace_store.dart';
import '../../../app/state/app_version_store.dart';
import '../../../app/state/story_outline_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../author_feedback/domain/author_feedback_models.dart';
import '../editor/workbench_editor_controller.dart';
import '../editor/workbench_editor_models.dart';
import '../editor/workbench_editor_view.dart';
import 'workbench_command_palette.dart';
import 'workbench_context_peek_bar.dart';
import 'workbench_find_replace_bar.dart';
import 'workbench_snapshot_drawer.dart';

import 'workbench_ai_revision_helpers.dart';
import 'workbench_editor_helpers.dart';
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

  static const menuDrawerHandleKey = ValueKey<String>(
    'workbench-menu-drawer-handle',
  );
  static const menuDrawerPanelKey = ValueKey<String>(
    'workbench-menu-drawer-panel',
  );
  static const breadcrumbKey = ValueKey<String>('workbench-breadcrumb');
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
  static const toolRailKey = ValueKey<String>('workbench-tool-rail');
  static const chapterListToggleKey = ValueKey<String>(
    'workbench-chapter-list-toggle',
  );
  static const toolWindowKey = ValueKey<String>('workbench-tool-window');
  static const statusBarKey = ValueKey<String>('workbench-status-bar');
  static const runSimulationButtonKey = ValueKey<String>(
    'workbench-run-simulation-button',
  );
  static const failSimulationButtonKey = ValueKey<String>(
    'workbench-fail-simulation-button',
  );
  static const cancelRunButtonKey = ValueKey<String>(
    'workbench-cancel-run-button',
  );
  static const runSnapshotPanelKey = ValueKey<String>(
    'workbench-run-snapshot-panel',
  );
  static const runSnapshotHeadlineKey = ValueKey<String>(
    'workbench-run-snapshot-headline',
  );
  static const runSnapshotStageKey = ValueKey<String>(
    'workbench-run-snapshot-stage',
  );
  static const runRecoveryPromptKey = ValueKey<String>(
    'workbench-run-recovery-prompt',
  );
  static const runRecoveryRetryButtonKey = ValueKey<String>(
    'workbench-run-recovery-retry-button',
  );
  static const runRecoveryDiscardButtonKey = ValueKey<String>(
    'workbench-run-recovery-discard-button',
  );
  static const saveVersionButtonKey = ValueKey<String>(
    'workbench-save-version-button',
  );
  static const openVersionsButtonKey = ValueKey<String>(
    'workbench-open-versions-button',
  );
  static const resourcesToolButtonKey = ValueKey<String>(
    'workbench-tool-button-resources',
  );
  static const sceneTitleFieldKey = ValueKey<String>(
    'workbench-scene-title-field',
  );
  static const aiToolButtonKey = ValueKey<String>('workbench-tool-button-ai');
  static const settingsToolButtonKey = ValueKey<String>(
    'workbench-tool-button-settings',
  );
  static const feedbackToolButtonKey = ValueKey<String>(
    'workbench-tool-button-feedback',
  );
  static const reviewTasksToolButtonKey = ValueKey<String>(
    'workbench-tool-button-review-tasks',
  );
  static const mapReviewTasksButtonKey = ValueKey<String>(
    'workbench-map-review-tasks-button',
  );
  static const aiGenerateButtonKey = ValueKey<String>(
    'workbench-ai-generate-button',
  );
  static const aiPromptFieldKey = ValueKey<String>('workbench-ai-prompt-field');
  static const aiClearPromptButtonKey = ValueKey<String>(
    'workbench-ai-clear-prompt-button',
  );
  static const aiClearHistoryButtonKey = ValueKey<String>(
    'workbench-ai-clear-history-button',
  );
  static const aiRewriteModeButtonKey = ValueKey<String>(
    'workbench-ai-mode-rewrite',
  );
  static const aiContinueModeButtonKey = ValueKey<String>(
    'workbench-ai-mode-continue',
  );
  static const aiAddSelectionButtonKey = ValueKey<String>(
    'workbench-ai-add-selection-button',
  );
  static const aiSelectionListKey = ValueKey<String>(
    'workbench-ai-selection-list',
  );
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

  static ValueKey<String> aiHistoryReplayButtonKey(int sequence) =>
      ValueKey<String>('workbench-ai-history-replay-$sequence');

  static ValueKey<String> aiHistoryDeleteButtonKey(int sequence) =>
      ValueKey<String>('workbench-ai-history-delete-$sequence');

  static ValueKey<String> aiHistoryPromptKey(int sequence) =>
      ValueKey<String>('workbench-ai-history-prompt-$sequence');

  static ValueKey<String> aiSelectionSummaryKey(int index) =>
      ValueKey<String>('workbench-ai-selection-summary-$index');

  static ValueKey<String> aiSelectionEditButtonKey(int index) =>
      ValueKey<String>('workbench-ai-selection-edit-$index');

  static ValueKey<String> aiSelectionRemoveButtonKey(int index) =>
      ValueKey<String>('workbench-ai-selection-remove-$index');

  final WorkbenchUiState uiState;

  @override
  ConsumerState<WorkbenchShellPage> createState() => _WorkbenchShellPageState();
}

class _WorkbenchShellPageState extends ConsumerState<WorkbenchShellPage> {
  late final WorkbenchOrchestrator _orb;
  final TextEditingController _aiPromptController = TextEditingController();
  final FocusNode _draftFocusNode = FocusNode();
  final FocusNode _findFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();
  final _peekKey = GlobalKey<WorkbenchContextPeekBarState>();
  final _peekFocusNode = FocusNode(skipTraversal: true);
  var _editorKey = GlobalKey<WorkbenchEditorState>();
  final _previousSceneTails = <String, Future<String>>{};
  late final WorkbenchTextEditingController _draftController;
  late final AppDraftStore _draftStore;
  var _undoController = UndoHistoryController();
  TextSelection _lastEditorSelection = const TextSelection.collapsed(offset: 0);
  late String _lastDraftText;
  late String _activeDraftScopeId;
  WorkbenchEditorReturnAnchor? _pendingReturnAnchor;
  bool _draftOperationInProgress = false;
  bool _syncingDraft = false;
  bool _savingManualSnapshot = false;

  bool get _isEditorDirty =>
      _draftStore.persistenceStatus != DraftPersistenceStatus.saved ||
      _draftController.text != _draftStore.snapshot.text;

  @override
  void initState() {
    super.initState();
    _draftStore = ref.read(appDraftStoreProvider);
    _orb = WorkbenchOrchestrator(
      draftStore: _draftStore,
      versionStore: ref.read(appVersionStoreProvider),
      settingsStore: ref.read(appSettingsStoreProvider),
      workspaceStore: ref.read(appWorkspaceStoreProvider),
      historyStore: ref.read(appAiHistoryStoreProvider),
      sceneContextStore: ref.read(appSceneContextStoreProvider),
      authorFeedbackStore: ref.read(authorFeedbackStoreProvider),
      reviewTaskStore: ref.read(reviewTaskStoreProvider),
      eventLog: ref.read(appEventLogProvider),
    )..addListener(_onOrchestratorChanged);
    _lastDraftText = _draftStore.snapshot.text;
    _activeDraftScopeId = _draftStore.activeProjectId;
    _draftController = WorkbenchTextEditingController(text: _lastDraftText)
      ..addListener(_onEditorChanged);
    _draftStore.addListener(_syncDraftFromStore);
    FocusManager.instance.addEarlyKeyEventHandler(_onPeekEscape);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        _draftFocusNode.requestFocus();
      }
    });
  }

  void _onOrchestratorChanged() => setState(() {});

  void _setDraftOperationInProgress(bool inProgress) =>
      setState(() => _draftOperationInProgress = inProgress);

  void _onEditorChanged() {
    if (_pendingReturnAnchor == null) {
      _lastEditorSelection = _draftController.selection;
    }
    if (_syncingDraft || _lastDraftText == _draftController.text) return;
    _lastDraftText = _draftController.text;
    _orb.clearSelectionsIfNotEmpty();
    _draftStore.updateText(_lastDraftText);
  }

  void _syncDraftFromStore() {
    final scopeId = _draftStore.activeProjectId;
    final text = _draftStore.snapshot.text;
    final changedScene = scopeId != _activeDraftScopeId;
    if (!changedScene && text == _draftController.text) return;

    _syncingDraft = true;
    try {
      if (changedScene) {
        _activeDraftScopeId = scopeId;
        _previousSceneTails.remove(scopeId);
        final oldUndo = _undoController;
        _undoController = UndoHistoryController();
        _editorKey = GlobalKey<WorkbenchEditorState>();
        WidgetsBinding.instance.addPostFrameCallback((_) => oldUndo.dispose());
        _pendingReturnAnchor = null;
        _orb.closeFindBar();
        _peekKey.currentState?.collapse();
        _draftController.clearAllDecorations();
      }
      _orb.clearSelectionsIfNotEmpty();
      _lastDraftText = text;
      _draftController.value = TextEditingValue(
        text: text,
        selection: changedScene
            ? TextSelection.collapsed(offset: text.length)
            : clampWorkbenchEditorSelection(_lastEditorSelection, text.length),
      );
      if (_pendingReturnAnchor != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _maybeApplyPendingReturnAnchor(),
        );
      }
    } finally {
      _syncingDraft = false;
    }
  }

  KeyEventResult _onPeekEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !_peekFocusNode.hasFocus ||
        ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    _dismissOverlay();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onPeekEscape);
    _draftStore.removeListener(_syncDraftFromStore);
    _orb.removeListener(_onOrchestratorChanged);
    _orb.dispose();
    _aiPromptController.dispose();
    _draftFocusNode.dispose();
    _findFocusNode.dispose();
    _peekFocusNode.dispose();
    _editorScrollController.dispose();
    _draftController.dispose();
    _undoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorkbenchShortcutActions(
    onSaveVersion: _saveSnapshot,
    onToggleMenuDrawer: _toggleChapterDrawer,
    onToggleChapterDrawer: _toggleChapterDrawer,
    onToggleResourcesPanel: () =>
        _toggleToolPanel(WorkbenchToolPanel.resources),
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
    child: Focus(
      autofocus: true,
      skipTraversal: true,
      child: _buildShellBody(this, context),
    ),
  );
}

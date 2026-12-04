part of 'workbench_shell_page.dart';

Widget _buildShellBody(_WorkbenchShellPageState state, BuildContext context) {
  final ref = state.ref;
  final workspace = ref.watch(appWorkspaceStoreProvider);
  final draftStore = ref.watch(appDraftStoreProvider);
  final versionStore = ref.watch(appVersionStoreProvider);
  final settingsStore = ref.watch(appSettingsStoreProvider);
  final pluginHost = ref.watch(workbenchPluginHostProvider);
  final orb = state._orb;
  final scene = workspace.currentSceneOrNull;
  final reviewAvailable = state._revisionToolsAvailable;
  final registry = ref.read(serviceRegistryProvider);
  final hasAccount = registry.isRegistered<AccountSessionStore>();
  if (reviewAvailable) {
    ref.listen(quickMarkStoreProvider, (_, store) {
      if (store.activeProjectId == draftStore.activeProjectId) {
        if (state._pendingQuickMarkRestoreScope == store.activeProjectId) {
          state._relocateQuickMarks();
        }
        state._scheduleReviewDecorations();
      }
    });
    ref.listen(dialogueSpeakerStoreProvider, (_, _) {
      state._dialogueOverridesRevision++;
      state._scheduleReviewDecorations();
    });
    ref.listen(chapterQualityReportStoreProvider, (_, _) {
      state._scheduleReviewDecorations();
    });
    ref.listen(appWorkspaceStoreProvider, (_, _) {
      state._scheduleReviewDecorations();
      unawaited(state._refreshStoryContext());
    });
    if (registry.isRegistered<StoryArcStore>()) {
      ref.listen(storyArcStoreProvider, (_, _) {
        unawaited(state._refreshStoryContext());
      });
    }
  }
  final hints =
      state._dismissedForeshadowingScopes.contains(draftStore.activeProjectId)
      ? const <ForeshadowingTriggerHint>[]
      : state._foreshadowingCache?.hints ?? const <ForeshadowingTriggerHint>[];
  final isDeep = orb.focusTier == FocusTier.deep;
  final settings = settingsStore.snapshot;
  final pluginPanel = pluginHost
      .activeWorkbenchPanels()
      .where((panel) => panel.id == orb.activePluginPanelId)
      .firstOrNull;
  final banners = pluginHost.buildWorkbenchOverlayBanners(context, ref);
  ref.listen(workbenchPluginHostProvider, (_, host) {
    final activeId = orb.activePluginPanelId;
    if (activeId != null &&
        !host.activeWorkbenchPanels().any((panel) => panel.id == activeId)) {
      state._togglePluginPanel(activeId);
    }
  });
  final palette = desktopPalette(context);
  final toolDrawer = pluginPanel != null || orb.activeToolPanel != null
      ? _buildRightDrawer(state, context, pluginPanel, settingsStore)
      : null;

  final hasRevisionBadge =
      reviewAvailable &&
      (ref.watch(quickMarkStoreProvider).openAnnotations.isNotEmpty ||
          ref.watch(chapterQualityReportStoreProvider).latestReadyReport !=
              null);
  final activeRightDrawer = orb.isSnapshotDrawerOpen
      ? WorkbenchSnapshotDrawer(
          key: ValueKey(('snapshot', draftStore.activeProjectId)),
          entries: versionStore.entries,
          currentText: state._draftController.text,
          onSaveSnapshot: state._saveSnapshot,
          onRestoreSnapshot: (entry) {
            if (state._isActiveScope(draftStore.activeProjectId)) {
              state._restoreSnapshot(entry);
            }
          },
          onClose: state._closeRightDrawer,
        )
      : toolDrawer;
  final isRightDrawerOpen = activeRightDrawer != null;
  final isRightDrawerVisible = isRightDrawerOpen && !isDeep;

  return PopScope(
    canPop: !state._isEditorDirty && !state._draftOperationInProgress,
    onPopInvokedWithResult: (didPop, _) {
      final route = ModalRoute.of(context);
      if (didPop || route == null || route.isFirst) return;
      state._navigateAfterSaving(() => Navigator.of(context).pop());
    },
    child: Scaffold(
      backgroundColor: palette.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final viewportWidth = outerConstraints.maxWidth;
            final dockRightPane = viewportWidth >= 960;
            final dockedRightWidth = math.min(
              420.0,
              math.max(340.0, viewportWidth * 0.34),
            );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final drawerWidth = math.min(
                        constraints.maxWidth,
                        DesktopLayoutTokens.workbenchToolWindowWidth,
                      );
                      final chapterWidth = math.min(
                        constraints.maxWidth,
                        DesktopLayoutTokens.workbenchChapterSidebarWidth,
                      );
                      final sceneScopeId = draftStore.activeProjectId;
                      final rightInset =
                          (!dockRightPane && isRightDrawerVisible)
                          ? drawerWidth
                          : 0.0;
                      final leftInset = orb.isChapterDrawerOpen
                          ? chapterWidth
                          : 0.0;
                      final canvasWidth = math.max(
                        0.0,
                        constraints.maxWidth - leftInset - rightInset,
                      );
                      final findBesideDrawer =
                          constraints.maxWidth - rightInset >=
                          AppDesignTokens.space48 * 4 +
                              AppDesignTokens.space12 +
                              AppDesignTokens.space8 * 2;
                      final findRight = findBesideDrawer ? rightInset : 0.0;
                      return WorkbenchEditorPane(
                        scene: scene,
                        projectTitle:
                            workspace.currentProjectOrNull?.title ?? '',
                        onOpenShelf: state._openShelf,
                        onOpenReadingMode: state._openReadingMode,
                        persistenceStatus: draftStore.persistenceStatus,
                        draftController: state._draftController,
                        focusNode: state._draftFocusNode,
                        scrollController: state._editorScrollController,
                        undoController: state._undoController,
                        editorKey: state._editorKey,
                        typography: EditorTypographyConfig(
                          fontSize: settings.editorFontSize,
                          lineHeight: settings.editorLineHeight,
                          maxWidth: settings.editorMaxWidth,
                        ),
                        focusTier: orb.focusTier,
                        isDirty: state._isEditorDirty,
                        readOnly: state._draftOperationInProgress,
                        isChapterDrawerOpen: orb.isChapterDrawerOpen,
                        isAiOpen: orb.activeToolPanel == WorkbenchToolPanel.ai,
                        isRightPaneOpen: isRightDrawerVisible,
                        onToggleChapterDrawer: state._toggleChapterDrawer,
                        onCreateFirstChapter: state._createScene,
                        onChangeWritingStatus: scene == null
                            ? null
                            : (status) =>
                                  state._changeWritingStatus(scene, status),
                        onFind: state._openFindBar,
                        onReplace: () => state._openFindBar(replace: true),
                        onOpenSnapshots: state._toggleSnapshotDrawer,
                        onOpenCommandPalette: state._openCommandPalette,
                        onToggleDeepFocus: state._toggleDeepFocus,
                        onToggleAi: () =>
                            state._toggleToolPanel(WorkbenchToolPanel.ai),
                        onAutoFormat: state._autoFormatManuscript,
                        moreActions: {
                          '大纲与分场管理': () => state._openRoute(AppRoutes.scenes),
                          '作品资料与设定': () =>
                              state._openRoute(AppRoutes.workSettingsHub),
                          '新手教程': state._reopenOnboardingTour,
                          if (hasAccount) '免费 AI 账号': state._openFreeAiAccount,
                          '设置': () => state._openSettingsAndRestoreAnchor(
                            closeToolPanel: false,
                          ),
                        },
                        onQuickMarkTrigger:
                            reviewAvailable && !state._draftOperationInProgress
                            ? state._handleQuickMarkPointer
                            : null,
                        contextMenuBuilder:
                            reviewAvailable && !state._draftOperationInProgress
                            ? state._buildSelectionMenu
                            : null,
                        onHoverChanged: reviewAvailable
                            ? state._handleEntityHover
                            : null,
                        topEdgeBanner: hints.isEmpty
                            ? null
                            : WorkbenchForeshadowingHintBanner(
                                hints: hints,
                                onInspect: () => state._openStoryContext(
                                  hints.first.foreshadowingId,
                                ),
                                onDismiss: () => state._updateView(
                                  () => state._dismissedForeshadowingScopes.add(
                                    sceneScopeId,
                                  ),
                                ),
                              ),
                        canvasOverlays: [
                          Positioned.fill(
                            child: IgnorePointer(
                              ignoring: !orb.isChapterDrawerOpen,
                              child: GestureDetector(
                                onTap: state._toggleChapterDrawer,
                                child: AnimatedOpacity(
                                  opacity: orb.isChapterDrawerOpen ? 1.0 : 0.0,
                                  duration: const Duration(milliseconds: 240),
                                  curve: Curves.easeOutCubic,
                                  child: ColoredBox(
                                    color: palette.shadowBase.withValues(
                                      alpha: 0.16,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _SmoothSlidingDrawerHost(
                            edge: _DrawerEdge.left,
                            isOpen: orb.isChapterDrawerOpen,
                            width: chapterWidth,
                            child: orb.isChapterDrawerOpen
                                ? SizedBox(
                                    key: WorkbenchShellPage.menuDrawerPanelKey,
                                    width: chapterWidth,
                                    child: _ChapterListPanel(
                                      scenes: workspace.scenes,
                                      currentSceneId: scene?.id ?? '',
                                      onSelectScene: state._selectScene,
                                      onCreateScene: state._createScene,
                                      onCollapse: state._toggleChapterDrawer,
                                      onCompareScene:
                                          state._openReferenceChapter,
                                      onOpenOutline: () {
                                        state._toggleChapterDrawer();
                                        state._openRoute(AppRoutes.scenes);
                                      },
                                      onOpenWorkSettings: () {
                                        state._toggleChapterDrawer();
                                        state._openRoute(
                                          AppRoutes.workSettingsHub,
                                        );
                                      },
                                    ),
                                  )
                                : null,
                          ),
                          if (banners.isNotEmpty)
                            Positioned(
                              top: 0,
                              left: AppDesignTokens.space12,
                              right:
                                  (isRightDrawerOpen &&
                                      constraints.maxWidth - drawerWidth >=
                                          chapterWidth)
                                  ? drawerWidth + AppDesignTokens.space12
                                  : AppDesignTokens.space12,
                              child: Column(children: banners),
                            ),
                          if (!dockRightPane)
                            _SmoothSlidingDrawerHost(
                              edge: _DrawerEdge.right,
                              isOpen: isRightDrawerVisible,
                              width: drawerWidth,
                              child: isRightDrawerVisible
                                  ? activeRightDrawer
                                  : null,
                            ),
                          if (state._hoverMatch case final match?
                              when canvasWidth >= AppDesignTokens.space48 * 3)
                            Positioned.fill(
                              child: _buildEntityHoverOverlay(
                                state,
                                match,
                                leftInset: leftInset,
                                rightInset: rightInset,
                              ),
                            ),
                          if (orb.isFindBarOpen)
                            Positioned(
                              top: rightInset > 0 && !findBesideDrawer
                                  ? AppDesignTokens.space48
                                  : 0,
                              right: findRight,
                              width: math.min(
                                constraints.maxWidth - findRight,
                                WorkbenchFindReplaceBar.maxWidth +
                                    AppDesignTokens.space12,
                              ),
                              child: IgnorePointer(
                                ignoring: state._draftOperationInProgress,
                                child: WorkbenchFindReplaceBar(
                                  key: ValueKey(sceneScopeId),
                                  controller: state._draftController,
                                  focusNode: state._findFocusNode,
                                  showReplace: orb.isReplaceMode,
                                  onShowReplaceChanged: (replace) =>
                                      orb.openFindBar(replace: replace),
                                  onClose: state._closeFindBar,
                                  onDecorationsChanged: (spans) {
                                    if (orb.isFindBarOpen) {
                                      state._draftController
                                          .setLayerDecorations(
                                            DecorationLayer.searchHit,
                                            spans,
                                          );
                                    }
                                  },
                                  onActiveMatchChanged: (range) => state
                                      ._editorKey
                                      .currentState
                                      ?.scrollToOffset(range.start),
                                  onBeforeReplaceAll:
                                      state._captureBeforeReplaceAll,
                                ),
                              ),
                            ),
                          if (!isDeep &&
                              !state._tourDismissedForSession &&
                              !settings.onboardingCompleted)
                            Positioned(
                              right: 16,
                              bottom: 16,
                              child: WorkbenchOnboardingTour(
                                onDismiss: state._completeOnboardingTour,
                                onComplete: state._completeOnboardingTour,
                                onStepAction: state._handleOnboardingStepAction,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                if (dockRightPane)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    width: isRightDrawerVisible ? dockedRightWidth : 0,
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: dockedRightWidth,
                        maxWidth: dockedRightWidth,
                        child: ExcludeFocus(
                          excluding: !isRightDrawerVisible,
                          child: IgnorePointer(
                            ignoring: !isRightDrawerVisible,
                            child: activeRightDrawer == null
                                ? const SizedBox.shrink()
                                : AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 160),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    child: activeRightDrawer,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: isDeep ? 0 : _WorkbenchStudioRail.width,
                  child: ClipRect(
                    child: OverflowBox(
                      alignment: Alignment.topRight,
                      minWidth: _WorkbenchStudioRail.width,
                      maxWidth: _WorkbenchStudioRail.width,
                      child: IgnorePointer(
                        ignoring: isDeep,
                        child: _WorkbenchStudioRail(
                          activePanel: orb.activeToolPanel,
                          isSnapshotOpen: orb.isSnapshotDrawerOpen,
                          isDialogueActive: orb.isDialogueModeActive,
                          reviewAvailable: reviewAvailable && scene != null,
                          hasRevisionBadge: hasRevisionBadge,
                          onToggleRevision: () => state._toggleToolPanel(
                            WorkbenchToolPanel.revision,
                          ),
                          onToggleDialogue: state._toggleDialogueMode,
                          onToggleStoryContext: state._toggleStoryContext,
                          onToggleAi: () =>
                              state._toggleToolPanel(WorkbenchToolPanel.ai),
                          onToggleReference: () => state._toggleToolPanel(
                            WorkbenchToolPanel.reference,
                          ),
                          onToggleSnapshots: state._toggleSnapshotDrawer,
                          onRunLocalCheck: state._runLocalCheck,
                          onOpenSettings: () =>
                              state._openSettingsAndRestoreAnchor(
                                closeToolPanel: false,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

Widget _buildStoryContextDrawer(
  _WorkbenchShellPageState state,
  AppWorkspaceStore workspace,
  SceneRecord? scene,
) {
  final registry = state.ref.read(serviceRegistryProvider);
  final outline = registry.isRegistered<StoryOutlineStore>()
      ? state.ref.watch(storyOutlineStoreProvider).snapshot
      : null;
  final beats = [
    if (scene != null && outline?.projectId == workspace.currentProjectId)
      for (final plan in outline!.scenePlans)
        if (plan.id == scene.id)
          for (final beat in plan.beats) beat.content,
  ];
  Widget buildDrawer(String tail) => WorkbenchStoryContextDrawer(
    contextData: state._storyContext,
    sceneGoal: scene?.summary ?? '',
    beatSummaries: beats,
    previousSceneTail: tail,
    onUpdateSceneGoal: scene == null
        ? null
        : (goal) =>
              workspace.updateSceneSummary(sceneId: scene.id, summary: goal),
    initialFocusedEntityId: state._focusedStoryEntityId,
    focusRequest: state._storyFocusRequest,
    onOpenCharacters: () => state._openRoute(AppRoutes.characters),
    onClose: state._closeRightDrawer,
  );
  if (scene == null) return buildDrawer('');
  final index = workspace.scenes.indexWhere((item) => item.id == scene.id);
  if (index <= 0) return buildDrawer('');
  final previousId = workspace.scenes[index - 1].id;
  final scopeId = '${workspace.currentProjectId}::$previousId';
  final tail = state._previousSceneTails.putIfAbsent(scopeId, () {
    late final Future<String> loading;
    loading = state._draftStore.readTextForScope(scopeId).then((text) {
      final tail = text
          .trimRight()
          .characters
          .takeLast(300)
          .toString()
          .trimLeft();
      if (identical(state._previousSceneTails[scopeId], loading)) {
        state._previousSceneTails[scopeId] = SynchronousFuture(tail);
      }
      return tail;
    });
    return loading;
  });
  return FutureBuilder(
    key: ValueKey(scopeId),
    future: tail,
    builder: (_, snapshot) =>
        buildDrawer(snapshot.hasError ? '' : snapshot.data ?? ''),
  );
}

Widget _buildRightDrawer(
  _WorkbenchShellPageState state,
  BuildContext context,
  WorkbenchPluginPanelSpec? pluginPanel,
  AppSettingsStore settingsStore,
) {
  final ref = state.ref;
  final orb = state._orb;
  final activePanel = orb.activeToolPanel;
  final draftScope = state._draftStore.activeProjectId;
  final workspace = ref.watch(appWorkspaceStoreProvider);
  final Widget? drawer = switch (activePanel) {
    WorkbenchToolPanel.revision => _buildRevisionStudio(state),
    WorkbenchToolPanel.dialogue => _buildDialogueDrawer(state),
    WorkbenchToolPanel.reference => WorkbenchReferenceChapterPane(
      scenes: workspace.scenes,
      currentEditingSceneId: workspace.currentSceneOrNull?.id ?? '',
      selectedSceneId: state._referenceSceneId,
      readSceneText: (sceneId) => state._draftStore.readTextForScope(
        '${workspace.currentProjectId}::$sceneId',
      ),
      onSelectScene: (sceneId) =>
          state._updateView(() => state._referenceSceneId = sceneId),
      onSwitchToEdit: state._selectScene,
      onClose: state._closeRightDrawer,
    ),
    WorkbenchToolPanel.resources => _buildStoryContextDrawer(
      state,
      workspace,
      workspace.currentSceneOrNull,
    ),
    _ => null,
  };
  if (drawer != null) {
    return KeyedSubtree(
      key: ValueKey((activePanel, draftScope)),
      child: KeyedSubtree(key: WorkbenchShellPage.toolWindowKey, child: drawer),
    );
  }

  final title =
      pluginPanel?.label ??
      switch (activePanel!) {
        WorkbenchToolPanel.ai => 'AI 对话',
        WorkbenchToolPanel.settings => '设置快捷面板',
        _ => throw StateError('Unexpected workbench panel: $activePanel'),
      };
  final palette = desktopPalette(context);
  return KeyedSubtree(
    key: ValueKey(pluginPanel?.id ?? activePanel),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: palette.sidebar,
        border: Border(left: BorderSide(color: palette.border)),
      ),
      child: Material(
        key: WorkbenchShellPage.toolWindowKey,
        color: palette.sidebar,
        child: Padding(
          padding: const EdgeInsets.all(AppDesignTokens.space12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: palette.foregroundPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭侧栏',
                    color: palette.tertiaryText,
                    onPressed: state._closeRightDrawer,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Expanded(
                child: pluginPanel != null
                    ? pluginPanel.builder(context, ref)
                    : ToolWindowPanel(
                        activePanel: activePanel!,
                        settings: settingsStore.snapshot,
                        settingsFeedback: settingsStore.feedback,
                        settingsHasPersistenceIssue:
                            settingsStore.hasPersistenceIssue,
                        canGenerateAi: orb.canGenerateAi,
                        isGeneratingAi: orb.isGeneratingAi,
                        diagnosticReport: settingsStore.diagnosticReport,
                        aiToolMode: orb.aiToolMode,
                        historyEntries: ref
                            .watch(appAiHistoryStoreProvider)
                            .entries,
                        aiPromptController: state._aiPromptController,
                        onRetrySecureStore:
                            settingsStore.retrySecureStoreAccess,
                        draftText: state._draftController.text,
                        selectionDrafts: orb.aiSelections,
                        onSelectAiMode: orb.selectAiMode,
                        onGenerateAiSuggestion: state._generateAiSuggestion,
                        onReplayAiHistory: state._replayAiHistory,
                        onDeleteAiHistoryEntry: (entry) =>
                            orb.removeHistoryEntry(entry.sequence),
                        onOpenSettings: () =>
                            state._openSettingsAndRestoreAnchor(
                              closeToolPanel: true,
                            ),
                        onAddCurrentSelection:
                            state._addCurrentSelectionFromEditor,
                        onRemoveSelection: state._removeSelection,
                        aiPromptFocusNode: state._aiPromptFocusNode,
                        chatMessages: orb.chatMessages,
                        chatStreamingReply: orb.chatStreamingReply,
                        chatActivityStatus: orb.chatActivityStatus,
                        chatActivitySteps: orb.chatActivitySteps,
                        chatError: orb.chatError,
                        chatFailedPrompt: orb.chatFailedPrompt,
                        isPiSidecarActive: orb.isPiSidecarActive,
                        learnedRules: orb.learnedRules,
                        pendingLearningSampleCount:
                            orb.pendingLearningSampleCount,
                        isLearningDistilling: orb.isLearningDistilling,
                        onTriggerLearningDistillation:
                            orb.isPiAuthorizedForCurrentMode
                            ? () => unawaited(orb.triggerLearningDistillation())
                            : null,
                        onRemoveLearnedRule: (rule) =>
                            unawaited(orb.removeLearnedRule(rule)),
                        openMarkCount: state._revisionToolsAvailable
                            ? ref
                                  .watch(quickMarkStoreProvider)
                                  .openAnnotations
                                  .length
                            : 0,
                        onSendChatMessage:
                            (prompt, {enableWebSearch = false}) =>
                                state._sendEditorialChatMessage(
                                  prompt,
                                  enableWebSearch,
                                ),
                        onClearChat: orb.clearChatMessages,
                        onOpenRevisionStudio: state._revisionToolsAvailable
                            ? () => state._toggleToolPanel(
                                WorkbenchToolPanel.revision,
                              )
                            : null,
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _buildDialogueDrawer(_WorkbenchShellPageState state) {
  state.ref.watch(dialogueSpeakerStoreProvider);
  final segments = state._dialogueSegments;
  return WorkbenchDialoguePanel(
    segments: segments,
    diagnostics: state._dialogueCache!.diagnostics,
    knownCharacterNames: state._dialogueCache!.names,
    activeSegmentIndex: state._activeDialogueIndex,
    onSelectSegment: state._selectDialogue,
    onAssignSpeaker: state._assignSpeaker,
    onClearManualSpeaker: state._clearManualSpeaker,
    onSelectDiagnostic: (diagnostic) =>
        state._selectDialogue(segments[diagnostic.segmentIndex - 1]),
    onClose: state._closeRightDrawer,
    onSpeakerFilterChanged: (filter) {
      state._dialogueSpeakerFilter = filter;
      state._scheduleReviewDecorations();
    },
  );
}

Widget _buildRevisionStudio(_WorkbenchShellPageState state) {
  final marks = state.ref.watch(quickMarkStoreProvider);
  final rating = state.ref.watch(chapterQualityReportStoreProvider);
  return WorkbenchRevisionStudioDrawer(
    annotations: marks.annotations,
    selectedAnnotationIds: state._selectedAnnotationIds,
    localReport: state._localProofreadReport,
    qualityReport: rating.latestReport,
    readyReport: rating.latestReadyReport,
    isProseEmpty: state._draftController.text.trim().isEmpty,
    comparison: rating.comparison,
    canGenerateAi: state._orb.canGenerateAi,
    isGeneratingAi: state._revisionAiBusy,
    completedCount: state._revisionCompletedCount,
    totalCount: state._revisionTotalCount,
    onSelectionChanged: (selection) =>
        state._updateView(() => state._selectedAnnotationIds = selection),
    onBatchRevise: state._batchReviseQuickMarks,
    onJumpToAnchor: state._jumpToAnchor,
    onRepairAnchor: state._repairQuickMark,
    onEditNote: state._editQuickMarkNote,
    onToggleResolved: state._toggleQuickMarkResolved,
    onDelete: state._deleteQuickMark,
    onRunLocalCheck: state._runLocalCheck,
    onTriggerQualityRating: state._triggerChapterRating,
    onJumpToEvidence: state._jumpToQualityEvidence,
    onClose: state._closeRightDrawer,
    showReviewRequest: state._showReviewRequest,
  );
}

Widget _buildEntityHoverOverlay(
  _WorkbenchShellPageState state,
  ContextEntityHoverMatch match, {
  required double leftInset,
  required double rightInset,
}) => Builder(
  builder: (context) {
    final range = TextRange(start: match.startOffset, end: match.endOffset);
    final bounds = state._editorKey.currentState?.boundingBoxForRange(range);
    final viewport =
        state._editorKey.currentContext?.findRenderObject() as RenderBox?;
    if (bounds == null || viewport == null || !viewport.hasSize) {
      return const SizedBox.shrink();
    }
    return CustomSingleChildLayout(
      delegate: _EntityHoverLayout(
        Rect.fromPoints(
          viewport.globalToLocal(bounds.topLeft),
          viewport.globalToLocal(bounds.bottomRight),
        ),
        leftInset: leftInset,
        rightInset: rightInset,
      ),
      child: MouseRegion(
        onEnter: (_) {
          state._pointerInHoverCard = true;
          state._hoverExitTimer?.cancel();
        },
        onExit: (_) {
          state._pointerInHoverCard = false;
          state._hoverExitTimer?.cancel();
          state._hoverExitTimer = Timer(
            AppDesignTokens.durationNormal,
            state._dismissEntityHover,
          );
        },
        child: WorkbenchEntityHoverCard(
          card: match.card,
          onOpenDrawer: () => state._openStoryContext(match.card.id),
          onDismiss: state._dismissEntityHover,
        ),
      ),
    );
  },
);

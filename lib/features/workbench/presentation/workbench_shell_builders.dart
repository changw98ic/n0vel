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
  final contextPeek = isDeep || scene == null
      ? const SizedBox.shrink()
      : _buildContextPeek(state, workspace, scene);
  final toolDrawer = pluginPanel != null || orb.activeToolPanel != null
      ? _buildRightDrawer(state, context, pluginPanel, settingsStore)
      : null;

  return PopScope(
    canPop: !state._isEditorDirty && !state._draftOperationInProgress,
    onPopInvokedWithResult: (didPop, _) {
      final route = ModalRoute.of(context);
      if (didPop || route == null || route.isFirst) return;
      state._navigateAfterSaving(() => Navigator.of(context).pop());
    },
    child: DesktopShellFrame(
      header: AnimatedSize(
        duration: AppDesignTokens.durationFast,
        alignment: Alignment.topCenter,
        child: isDeep
            ? const SizedBox(width: double.infinity)
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: math.max(
                    MediaQuery.sizeOf(context).width,
                    AppDesignTokens.breakpointNarrow,
                  ),
                  child: DesktopHeaderBar(
                    tabs: const ['书架', '作品资料', '大纲', '正文'],
                    activeTabIndex: 3,
                    onTabChanged: (index) {
                      if (index == 0) state._openShelf();
                      if (index == 1) {
                        state._openRoute(AppRoutes.workSettingsHub);
                      }
                      if (index == 2) state._openRoute(AppRoutes.scenes);
                    },
                    actions: [
                      TextButton.icon(
                        onPressed: state._openReadingMode,
                        icon: const Icon(Icons.menu_book_outlined, size: 18),
                        label: const Text('阅读模式'),
                        key: WorkbenchShellPage.readingToolButtonKey,
                      ),
                    ],
                  ),
                ),
              ),
      ),
      body: LayoutBuilder(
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
          return WorkbenchEditorPane(
            scene: scene,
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
            contextPeek: contextPeek,
            isDirty: state._isEditorDirty,
            readOnly: state._draftOperationInProgress,
            isChapterDrawerOpen: orb.isChapterDrawerOpen,
            isAiOpen: orb.activeToolPanel == WorkbenchToolPanel.ai,
            onToggleChapterDrawer: state._toggleChapterDrawer,
            onCreateFirstChapter: state._createScene,
            onChangeWritingStatus: scene == null
                ? null
                : (status) {
                    workspace.updateSceneWritingStatus(
                      sceneId: scene.id,
                      status: status,
                    );
                    state._draftFocusNode.requestFocus();
                  },
            onFind: state._openFindBar,
            onReplace: () => state._openFindBar(replace: true),
            onOpenSnapshots: state._toggleSnapshotDrawer,
            onOpenCommandPalette: state._openCommandPalette,
            onToggleDeepFocus: state._toggleDeepFocus,
            onToggleAi: () => state._toggleToolPanel(WorkbenchToolPanel.ai),
            canvasOverlays: [
              if (orb.isChapterDrawerOpen)
                Positioned.fill(
                  child: GestureDetector(
                    onTap: state._toggleChapterDrawer,
                    child: ColoredBox(
                      color: palette.shadowBase.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                bottom: 0,
                left: 0,
                child: AnimatedSwitcher(
                  duration: AppDesignTokens.durationFast,
                  transitionBuilder: (child, animation) => _drawerTransition(
                    child,
                    animation,
                    from: const Offset(-1, 0),
                  ),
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
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
              if (banners.isNotEmpty)
                Positioned(
                  top: 0,
                  left: AppDesignTokens.space12,
                  right:
                      ((toolDrawer != null || orb.isSnapshotDrawerOpen) &&
                          constraints.maxWidth - drawerWidth >= chapterWidth)
                      ? drawerWidth + AppDesignTokens.space12
                      : AppDesignTokens.space12,
                  child: Column(children: banners),
                ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: drawerWidth,
                child: AnimatedSwitcher(
                  duration: AppDesignTokens.durationFast,
                  transitionBuilder: (child, animation) => _drawerTransition(
                    child,
                    animation,
                    from: const Offset(1, 0),
                  ),
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final child in previous) IgnorePointer(child: child),
                      ?current,
                    ],
                  ),
                  child: orb.isSnapshotDrawerOpen
                      ? WorkbenchSnapshotDrawer(
                          key: ValueKey(sceneScopeId),
                          entries: versionStore.entries,
                          currentText: state._draftController.text,
                          onSaveSnapshot: state._saveSnapshot,
                          onRestoreSnapshot: (entry) {
                            if (state._isActiveScope(sceneScopeId)) {
                              state._restoreSnapshot(entry);
                            }
                          },
                          onClose: state._closeRightDrawer,
                        )
                      : toolDrawer,
                ),
              ),
              if (orb.isFindBarOpen)
                Positioned(
                  top: 0,
                  right: 0,
                  width: math.min(
                    constraints.maxWidth,
                    WorkbenchFindReplaceBar.maxWidth + AppDesignTokens.space12,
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
                          state._draftController.setLayerDecorations(
                            DecorationLayer.searchHit,
                            spans,
                          );
                        }
                      },
                      onActiveMatchChanged: (range) => state
                          ._editorKey
                          .currentState
                          ?.scrollToOffset(range.start),
                      onBeforeReplaceAll: state._captureBeforeReplaceAll,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

Widget _buildContextPeek(
  _WorkbenchShellPageState state,
  AppWorkspaceStore workspace,
  SceneRecord scene,
) {
  final registry = state.ref.read(serviceRegistryProvider);
  final outline = registry.isRegistered<StoryOutlineStore>()
      ? state.ref.watch(storyOutlineStoreProvider).snapshot
      : null;
  final beats = [
    if (outline?.projectId == workspace.currentProjectId)
      for (final plan in outline!.scenePlans)
        if (plan.id == scene.id)
          for (final beat in plan.beats) beat.content,
  ];
  Widget peek(String tail) => WorkbenchContextPeekBar(
    key: state._peekKey,
    previousSceneTail: tail,
    sceneGoal: scene.summary,
    beatSummaries: beats,
  );
  final index = workspace.scenes.indexWhere((item) => item.id == scene.id);
  if (index <= 0) return peek('');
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
        peek(snapshot.hasError ? '上一场正文暂不可用' : snapshot.data ?? ''),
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
  final isAi = activePanel == WorkbenchToolPanel.ai;
  final title =
      pluginPanel?.label ??
      switch (activePanel!) {
        WorkbenchToolPanel.ai => 'AI 写作助手',
        WorkbenchToolPanel.resources => '章节资料',
        WorkbenchToolPanel.settings => '设置快捷面板',
      };
  final palette = desktopPalette(context);
  return KeyedSubtree(
    key: ValueKey(pluginPanel?.id ?? activePanel),
    child: Material(
      key: WorkbenchShellPage.toolWindowKey,
      color: isAi ? palette.darkPanel : palette.surface,
      shape: Border(
        left: BorderSide(
          color: isAi ? palette.darkPanelBorder : palette.border,
        ),
      ),
      elevation: AppDesignTokens.elevationMedium,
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
                      color: isAi
                          ? palette.darkPanelForeground
                          : palette.foregroundPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭侧栏',
                  color: isAi
                      ? palette.darkPanelForeground
                      : palette.tertiaryText,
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
                      sceneContext: ref
                          .watch(appSceneContextStoreProvider)
                          .snapshot,
                      uiState: state.widget.uiState,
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
                      onRetrySecureStore: settingsStore.retrySecureStoreAccess,
                      draftText: state._draftController.text,
                      selectionDrafts: orb.aiSelections,
                      onSelectAiMode: orb.selectAiMode,
                      onGenerateAiSuggestion: state._generateAiSuggestion,
                      onReplayAiHistory: state._replayAiHistory,
                      onDeleteAiHistoryEntry: (entry) =>
                          orb.removeHistoryEntry(entry.sequence),
                      onSyncContext: orb.syncContext,
                      onOpenSettings: () => state._openSettingsAndRestoreAnchor(
                        closeToolPanel: true,
                      ),
                      onAddCurrentSelection:
                          state._addCurrentSelectionFromEditor,
                      onRemoveSelection: state._removeSelection,
                    ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _drawerTransition(
  Widget child,
  Animation<double> animation, {
  required Offset from,
}) => FadeTransition(
  opacity: animation,
  child: SlideTransition(
    position: Tween(begin: from, end: Offset.zero).animate(animation),
    child: child,
  ),
);

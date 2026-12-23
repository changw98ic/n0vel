part of 'workbench_shell_page.dart';

enum _DraftRecovery { retry, discard }

class _StoryContextUiState {
  bool isLoading = false;
  String? error;
  int requestVersion = 0;
}

final _storyContextUiStates = Expando<_StoryContextUiState>(
  'workbenchStoryContextUiState',
);

extension _WorkbenchStoryContextUi on _WorkbenchShellPageState {
  _StoryContextUiState get _storyContextUi =>
      _storyContextUiStates[this] ??= _StoryContextUiState();
}

extension _WorkbenchShellActions on _WorkbenchShellPageState {
  void _toggleChapterDrawer() {
    _orb.toggleChapterDrawer();
    if (!_orb.isChapterDrawerOpen) _draftFocusNode.requestFocus();
  }

  void _openReferenceChapter(SceneRecord scene) {
    _updateView(() => _referenceSceneId = scene.id);
    if (_orb.activeToolPanel != WorkbenchToolPanel.reference) {
      _orb.toggleToolPanel(WorkbenchToolPanel.reference);
    }
    if (_orb.isChapterDrawerOpen) {
      _orb.toggleChapterDrawer();
    }
  }

  void _toggleDeepFocus() {
    _orb.toggleDeepFocus();
    if (_revisionToolsAvailable) _scheduleReviewDecorations();
    _draftFocusNode.requestFocus();
  }

  void _autoFormatManuscript() {
    if (_draftOperationInProgress) return;
    final original = _draftController.text;
    if (original.trim().isEmpty) return;
    final currentOffset = _draftController.selection.isValid
        ? _draftController.selection.extentOffset
        : original.length;
    final formatted = WorkbenchTextHelpers.formatChineseManuscriptWithSelection(
      original,
      currentOffset,
    );
    if (formatted.text == original) {
      _showWorkbenchMessage('正文排版已是标准格式');
      return;
    }
    _draftController.value = TextEditingValue(
      text: formatted.text,
      selection: TextSelection.collapsed(offset: formatted.cursorOffset),
    );
    _draftFocusNode.requestFocus();
    _showWorkbenchMessage('已完成自动排版');
  }

  void _toggleToolPanel(WorkbenchToolPanel panel) {
    final wasDialogue = _orb.isDialogueModeActive;
    _orb.toggleToolPanel(panel);
    if (wasDialogue && !_orb.isDialogueModeActive) {
      _dialogueSpeakerFilter = null;
    }
    if (_orb.activeToolPanel == null) _draftFocusNode.requestFocus();
  }

  void _toggleSnapshotDrawer() {
    _orb.toggleSnapshotDrawer();
    if (!_orb.isSnapshotDrawerOpen) _draftFocusNode.requestFocus();
  }

  void _toggleStudioPanel() {
    _orb.togglePluginPanel(MultiAgentStoryStudioPlugin.panelId);
    if (_orb.activePluginPanelId == null) _draftFocusNode.requestFocus();
  }

  bool _closeRightDrawer() {
    if (_orb.isSnapshotDrawerOpen) {
      _orb.closeSnapshotDrawer();
    } else if (_orb.activePluginPanelId case final panelId?) {
      _orb.togglePluginPanel(panelId);
    } else if (_orb.activeToolPanel != null) {
      if (_orb.isDialogueModeActive) _dialogueSpeakerFilter = null;
      _orb.closeToolPanel();
    } else {
      return false;
    }
    _draftFocusNode.requestFocus();
    return true;
  }

  void _openFindBar({bool replace = false}) {
    if (ref.read(appWorkspaceStoreProvider).currentSceneOrNull == null) return;
    _orb.openFindBar(replace: replace);
    _findFocusNode.requestFocus();
  }

  void _closeFindBar() {
    _orb.closeFindBar();
    _draftController.clearLayer(DecorationLayer.searchHit);
    _draftFocusNode.requestFocus();
  }

  void _dismissOverlay() {
    if (_hoverMatch != null) {
      _dismissEntityHover();
    } else if (_orb.isFindBarOpen) {
      _closeFindBar();
    } else if (_orb.focusTier == FocusTier.deep) {
      _toggleDeepFocus();
    } else if (_closeRightDrawer()) {
      return;
    } else if (_orb.isChapterDrawerOpen) {
      _toggleChapterDrawer();
    }
  }

  Future<void> _runDraftOperation(Future<void> Function() action) async {
    if (_draftOperationInProgress) return;
    _setDraftOperationInProgress(true);
    try {
      await action();
    } finally {
      if (mounted) _setDraftOperationInProgress(false);
    }
  }

  Future<Object?> _flushPendingDraft() async {
    if (_draftStore.persistenceStatus != DraftPersistenceStatus.saving) {
      return null;
    }
    final completion = Completer<void>();
    void onStatusChanged() {
      if (!completion.isCompleted &&
          _draftStore.persistenceStatus != DraftPersistenceStatus.saving) {
        completion.complete();
      }
    }

    _draftStore.addListener(onStatusChanged);
    try {
      await _draftStore.flushPersistence();
      onStatusChanged();
      await completion.future;
      return null;
    } catch (error) {
      return error;
    } finally {
      _draftStore.removeListener(onStatusChanged);
    }
  }

  Future<bool> _confirmDraftNavigation() async {
    if (!_isEditorDirty) return true;
    if (_draftController.text != _draftStore.snapshot.text) {
      _draftStore.updateText(_draftController.text);
    }
    while (mounted) {
      final flushError = await _flushPendingDraft();
      if (!mounted) return false;
      if (!_isEditorDirty && flushError == null) return true;

      final choice = await showDialog<_DraftRecovery>(
        context: context,
        barrierLabel: '留在本章',
        builder: (dialogContext) {
          final palette = desktopPalette(dialogContext);
          return DesktopModalDialog(
            title: '正文保存失败',
            description: flushError == null
                ? '最新正文仍在编辑器中。请选择留在本章、重试保存，或不保存并离开。'
                : '最新正文仍在编辑器中。保存失败：$flushError',
            body: null,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('留在本章'),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: palette.danger),
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_DraftRecovery.discard),
                child: const Text('不保存，仍然离开'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_DraftRecovery.retry),
                child: const Text('重试保存'),
              ),
            ],
          );
        },
      );
      if (!mounted) return false;
      if (choice == _DraftRecovery.discard) return true;
      if (choice == null) {
        _draftFocusNode.requestFocus();
        return false;
      }
      _draftStore.updateText(_draftController.text);
    }
    return false;
  }

  Future<void> _navigateAfterSaving(FutureOr<void> Function() navigate) =>
      _runDraftOperation(() async {
        final scopeId = _draftStore.activeProjectId;
        if (await _confirmDraftNavigation() && _isActiveScope(scopeId)) {
          if (_revisionToolsAvailable) _flushDraftReview();
          _flushWritingPosition();
          await navigate();
        }
      });

  void _selectScene(SceneRecord scene) {
    final workspace = ref.read(appWorkspaceStoreProvider);
    if (workspace.currentSceneOrNull?.id == scene.id) {
      if (_orb.isChapterDrawerOpen) _toggleChapterDrawer();
      return;
    }
    _navigateAfterSaving(() {
      _orb.selectScene(scene.id, scene.displayLocation);
      if (_orb.isChapterDrawerOpen) _toggleChapterDrawer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _draftFocusNode.requestFocus();
      });
    });
  }

  void _selectRelativeScene(int offset) {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final index = workspace.scenes.indexWhere(
      (scene) => scene.id == workspace.currentSceneOrNull?.id,
    );
    final target = index + offset;
    if (index == -1 || target < 0 || target >= workspace.scenes.length) return;
    _selectScene(workspace.scenes[target]);
  }

  Future<void> _createScene() async {
    await _navigateAfterSaving(() async {
      if (!mounted) return;
      final workspace = _orb.workspaceStore;
      final reusePlaceholder = _draftController.text.trim().isEmpty;
      final result = await showNewSceneDialog(
        context,
        volumeOptions: workspace.availableVolumeTitles,
        initialVolume: workspace.currentSceneOrNull?.volumeTitle ?? '',
        matchOutlineCandidates: workspace.matchOutlineCandidatesForTitle,
        validateNewScene:
            (title, volumeTitle, associateOutline, outlineNodeId) =>
                workspace.findNewSceneLocationConflict(
                  title: title,
                  volumeTitle: volumeTitle,
                  associateOutline: associateOutline,
                  outlineNodeId: outlineNodeId,
                  reusePlaceholder: reusePlaceholder,
                ),
        autofocus: true,
        fieldKey: WorkbenchShellPage.sceneTitleFieldKey,
      );
      if (result == null || !mounted) return;
      _orb.createScene(
        result.title,
        volumeTitle: result.volumeTitle,
        matchOutline: result.associateOutline,
        pinMatchedOutline: result.pinOutline,
        reusePlaceholder: reusePlaceholder,
        outlineNodeId: result.outlineNodeId,
      );
      if (_orb.isChapterDrawerOpen) _toggleChapterDrawer();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _draftFocusNode.requestFocus();
      });
    });
  }

  void _openShelf() => _navigateAfterSaving(() {
    if (ModalRoute.of(context)?.isFirst == true) {
      unawaited(AppNavigator.push(context, AppRoutes.shelf));
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  });

  void _openRoute(String route) => _navigateAfterSaving(() {
    final anchor = _captureReturnAnchor();
    unawaited(
      AppNavigator.push(context, route).then((_) async {
        if (!mounted) return;
        if (_revisionToolsAvailable &&
            (route == AppRoutes.workSettingsHub ||
                route == AppRoutes.characters ||
                route == AppRoutes.scenes)) {
          _storySources = null;
          unawaited(_refreshStoryContext());
        }
        await _restoreReturnAnchor(anchor);
      }),
    );
  });

  void _openSettingsAndRestoreAnchor({bool closeToolPanel = false}) {
    if (closeToolPanel) _closeRightDrawer();
    _openRoute(AppRoutes.settings);
  }

  Future<void> _openReadingMode() => _navigateAfterSaving(() async {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final project = workspace.currentProjectOrNull;
    if (project == null) return;
    final anchor = _captureReturnAnchor();
    final documents = <ReadingSceneDocument>[];
    for (final scene in workspace.scenes) {
      final text = await _draftStore.readTextForScope(
        '${project.id}::${scene.id}',
      );
      documents.add(
        ReadingSceneDocument(
          sceneId: scene.id,
          locationLabel: scene.displayLocation,
          text: text,
        ),
      );
    }
    if (!mounted) return;
    unawaited(
      AppNavigator.push(
        context,
        AppRoutes.reading,
        arguments: ReadingSessionData(
          projectTitle: project.title,
          initialSceneId: project.sceneId,
          documents: documents,
        ),
      ).then((_) async {
        if (mounted) await _restoreReturnAnchor(anchor);
      }),
    );
  });

  Future<void> _saveSnapshot() async {
    if (_savingManualSnapshot ||
        _draftOperationInProgress ||
        ref.read(appWorkspaceStoreProvider).currentSceneOrNull == null) {
      return;
    }

    final versions = _orb.versionStore;
    final text = _draftController.text;
    _savingManualSnapshot = true;
    try {
      final saved = await versions.captureSnapshotAndPersist(
        label: '手动快照',
        content: text,
        kind: VersionSnapshotKind.manual,
      );
      if (mounted) {
        _showWorkbenchMessage(saved ? '已保存快照' : '当前正文与最近快照一致');
      }
    } catch (error) {
      if (mounted) _showWorkbenchMessage('保存快照失败：$error');
    } finally {
      _savingManualSnapshot = false;
    }
  }

  void _showWorkbenchMessage(String message) {
    final palette = desktopPalette(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          width: 320,
          duration: const Duration(milliseconds: 2400),
          backgroundColor: palette.surfaceInverse,
          shape: RoundedRectangleBorder(
            borderRadius: AppDesignTokens.borderRadiusMedium,
          ),
          content: Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.foregroundInverse),
          ),
        ),
      );
  }

  Future<void> _captureBeforeReplaceAll() async {
    if (_draftOperationInProgress) {
      throw StateError('请等待当前正文操作完成');
    }
    final scopeId = _draftStore.activeProjectId;
    await _orb.versionStore.captureSnapshotAndPersist(
      label: '批量替换前快照',
      content: _draftController.text,
      kind: VersionSnapshotKind.restore,
      force: true,
    );
    if (!mounted ||
        _draftOperationInProgress ||
        _draftStore.activeProjectId != scopeId) {
      throw StateError('正文已切换，请重新查找');
    }
  }

  bool _isActiveScope(String scopeId) =>
      mounted && _draftStore.activeProjectId == scopeId;

  Future<void> _restoreSnapshot(VersionEntry entry) =>
      _runDraftOperation(() async {
        final scopeId = _draftStore.activeProjectId;
        final original = _draftController.text;
        if (entry.content == original) {
          _showWorkbenchMessage('正文已与此快照一致');
          return;
        }

        try {
          final flushError = await _flushPendingDraft();
          if (!_isActiveScope(scopeId)) return;
          if (flushError != null) {
            _showWorkbenchMessage('恢复版本失败：$flushError');
            return;
          }
          await _orb.versionStore.captureSnapshotAndPersist(
            label: '恢复前保护',
            content: original,
            kind: VersionSnapshotKind.restore,
            force: true,
          );
          if (!_isActiveScope(scopeId)) return;
          if (_draftController.text != original) {
            _showWorkbenchMessage('正文已变化，请重新确认快照');
            return;
          }
          await _draftStore.updateTextAndPersist(entry.content);
          if (!_isActiveScope(scopeId)) return;
          _showWorkbenchMessage('已恢复此版本');
          _draftFocusNode.requestFocus();
        } catch (error) {
          if (mounted) _showWorkbenchMessage('恢复版本失败：$error');
        }
      });

  Future<void> _openCommandPalette() async {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final currentScene = workspace.currentSceneOrNull;
    final studioEnabled = ref.read(multiAgentStoryStudioEnabledProvider);
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? '⌘'
        : 'Ctrl+';

    WorkbenchPaletteAction command(
      String id,
      String title,
      IconData icon,
      VoidCallback callback, {
      String? keys,
      String group = '写作',
    }) => WorkbenchPaletteAction(
      id: id,
      title: title,
      subtitle: '',
      group: group,
      icon: icon,
      shortcutHint: keys == null ? null : '$modifier$keys',
      onSelect: callback,
    );

    await showWorkbenchCommandPalette(
      context: context,
      actions: [
        command(
          'focus',
          _orb.focusTier == FocusTier.deep ? '退出极致专注' : '进入极致专注',
          Icons.fullscreen,
          _toggleDeepFocus,
          keys: 'Shift+F',
        ),
        command(
          'chapters',
          '切换章节抽屉',
          Icons.view_sidebar_outlined,
          _toggleChapterDrawer,
          keys: r'\',
        ),
        command('new-scene', '新建章节', Icons.add, _createScene, keys: 'N'),
        command('save', '保存快照', Icons.save_outlined, _saveSnapshot, keys: 'S'),
        if (currentScene != null)
          command(
            'complete-scene',
            '标为已精校定稿',
            Icons.task_alt,
            () => _changeWritingStatus(
              currentScene,
              SceneWritingStatus.completed,
            ),
          ),
        command(
          'versions',
          '版本快照',
          Icons.history,
          _toggleSnapshotDrawer,
          keys: 'Shift+H',
        ),
        if (!_draftOperationInProgress && _undoController.value.canUndo)
          command('undo', '撤销', Icons.undo, _undoController.undo, keys: 'Z'),
        if (!_draftOperationInProgress && _undoController.value.canRedo)
          command(
            'redo',
            '重做',
            Icons.redo,
            _undoController.redo,
            keys: 'Shift+Z',
          ),
        command('find', '查找正文', Icons.search, _openFindBar, keys: 'F'),
        command(
          'replace',
          '查找并替换',
          Icons.find_replace,
          () => _openFindBar(replace: true),
          keys: 'H',
        ),
        command(
          'copy',
          '复制纯文本正文',
          Icons.copy,
          () => Clipboard.setData(ClipboardData(text: _draftController.text)),
        ),
        command(
          'ai',
          '切换 AI 写作助手',
          Icons.auto_awesome_outlined,
          () => _toggleToolPanel(WorkbenchToolPanel.ai),
          keys: 'Shift+A',
        ),
        command(
          'resources',
          '打开故事上下文',
          Icons.inventory_2_outlined,
          _openStoryContext,
          keys: 'Shift+P',
        ),
        if (_revisionToolsAvailable) ...[
          command(
            'dialogue',
            '切换对白模式',
            Icons.chat_bubble_outline,
            _toggleDialogueMode,
            keys: 'Shift+D',
          ),
          command(
            'revision',
            '打开批改',
            Icons.fact_check_outlined,
            () => _openWorkbenchPanel(WorkbenchToolPanel.revision),
            keys: 'Shift+J',
          ),
          command(
            'local-proofread',
            '运行本地快检（0 Token）',
            Icons.spellcheck,
            _runLocalCheck,
          ),
        ],
        if (ref
            .read(serviceRegistryProvider)
            .isRegistered<AccountSessionStore>())
          command(
            'free-ai-account',
            '账号与免费 AI 登录',
            Icons.account_circle_outlined,
            _openFreeAiAccount,
          ),
        command(
          'quick-settings',
          '切换快捷设置',
          Icons.tune,
          () => _toggleToolPanel(WorkbenchToolPanel.settings),
          keys: 'Shift+,',
        ),
        command(
          'reading',
          '打开阅读模式',
          Icons.menu_book_outlined,
          _openReadingMode,
          keys: 'Shift+R',
          group: '导航',
        ),
        command(
          'shelf',
          '返回书架',
          Icons.library_books_outlined,
          _openShelf,
          group: '导航',
        ),
        command(
          'work',
          '打开作品资料',
          Icons.folder_outlined,
          () => _openRoute(AppRoutes.workSettingsHub),
          group: '导航',
        ),
        command(
          'outline',
          '打开大纲',
          Icons.list_alt_outlined,
          () => _openRoute(AppRoutes.scenes),
          group: '导航',
        ),
        command(
          'fulltext',
          '打开全文搜索',
          Icons.manage_search,
          () => _openRoute(AppRoutes.fulltextSearch),
          group: '导航',
        ),
        command(
          'settings',
          'AI 连接与模型设置',
          Icons.settings_outlined,
          () => _openRoute(AppRoutes.settings),
          group: '导航',
        ),
        if (studioEnabled)
          command(
            'panel/${MultiAgentStoryStudioPlugin.panelId}',
            '在右侧打开 ${MultiAgentStoryStudioPlugin.panelLabel}',
            Icons.groups_outlined,
            _toggleStudioPanel,
            group: '插件',
          ),
        for (final scene in workspace.scenes)
          WorkbenchPaletteAction(
            id: scene.id,
            title: scene.title,
            subtitle: scene.displayLocation,
            group: '跳转章节',
            icon: Icons.article_outlined,
            onSelect: () => _selectScene(scene),
          ),
      ],
    );
    if (mounted &&
        !_orb.isFindBarOpen &&
        ModalRoute.of(context)?.isCurrent == true) {
      _draftFocusNode.requestFocus();
    }
  }

  WorkbenchEditorReturnAnchor _captureReturnAnchor() {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final selection = clampWorkbenchEditorSelection(
      _draftController.selection,
      _draftController.text.length,
    );
    final scrollOffset = _editorScrollController.hasClients
        ? _editorScrollController.offset
        : 0.0;
    return WorkbenchEditorReturnAnchor(
      sceneId: workspace.currentProjectOrNull?.sceneId ?? '',
      selection: selection,
      scrollOffset: scrollOffset,
      expectedText: _draftController.text,
    );
  }

  Future<void> _restoreReturnAnchor(WorkbenchEditorReturnAnchor anchor) async {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final draftStore = ref.read(appDraftStoreProvider);
    var pendingAnchor = anchor;
    final projectId = workspace.currentProjectOrNull?.id ?? '';
    final sceneId = workspace.currentProjectOrNull?.sceneId ?? '';
    if (projectId.isEmpty || sceneId != anchor.sceneId) {
      final targetScene = workspace.scenes.where(
        (scene) => scene.id == anchor.sceneId,
      );
      if (targetScene.isNotEmpty && projectId.isNotEmpty) {
        final scene = targetScene.first;
        final targetScopeId = '$projectId::${scene.id}';
        pendingAnchor = WorkbenchEditorReturnAnchor(
          sceneId: anchor.sceneId,
          selection: anchor.selection,
          scrollOffset: anchor.scrollOffset,
          expectedText: await draftStore.readTextForScope(targetScopeId),
        );
        workspace.updateCurrentScene(
          sceneId: scene.id,
          recentLocation: scene.displayLocation,
        );
      }
    }
    _pendingReturnAnchor = pendingAnchor;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _maybeApplyPendingReturnAnchor(),
    );
  }

  void _maybeApplyPendingReturnAnchor() {
    final pendingAnchor = _pendingReturnAnchor;
    if (!mounted || pendingAnchor == null) {
      return;
    }
    final workspace = ref.read(appWorkspaceStoreProvider);
    if ((workspace.currentProjectOrNull?.sceneId ?? '') !=
        pendingAnchor.sceneId) {
      _pendingReturnAnchor = null;
      return;
    }
    final controller = _draftController;
    if (controller.text != pendingAnchor.expectedText) {
      if (!_draftStore.isRestoring &&
          controller.text == _draftStore.snapshot.text) {
        _pendingReturnAnchor = null;
        _scheduleWritingPositionSave();
      }
      return;
    }
    final clampedSelection = clampWorkbenchEditorSelection(
      pendingAnchor.selection,
      controller.text.length,
    );
    _restoringEditorPosition = true;
    try {
      controller.selection = clampedSelection;
      _lastEditorSelection = clampedSelection;
      if (_editorScrollController.hasClients) {
        final maxOffset = _editorScrollController.position.maxScrollExtent;
        final targetOffset = pendingAnchor.scrollOffset
            .clamp(0.0, maxOffset)
            .toDouble();
        _editorScrollController.jumpTo(targetOffset);
      }
    } finally {
      _restoringEditorPosition = false;
    }
    _draftFocusNode.requestFocus();
    _pendingReturnAnchor = null;
    _pendingOpeningPosition = false;
    _scheduleWritingPositionSave();
  }

  Future<void> _addCurrentSelectionFromEditor() async {
    final selection = normalizedWorkbenchEditorSelection(
      selection: _draftController.selection,
      text: _draftController.text,
    );
    if (selection == null) {
      await _showMessageDialog(
        title: '请先选中正文片段',
        message: '在正文中框选一段内容后，再把它加入多处改写列表。',
      );
      return;
    }
    final prompt = _aiPromptController.text.trim().isEmpty
        ? '调整语气与节奏'
        : _aiPromptController.text.trim();
    _orb.addSelection(
      WorkbenchAiSelectionDraft(
        start: selection.start,
        end: selection.end,
        prompt: prompt,
      ),
    );
    _aiPromptController.clear();
    _draftFocusNode.requestFocus();
  }

  void _removeSelection(int index) {
    _orb.removeSelection(index);
  }

  Future<void> _showMessageDialog({
    required String title,
    required String message,
    bool offerSettings = false,
  }) async {
    final openSettings = await showDialog<bool>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) {
        return DesktopModalDialog(
          title: title,
          width: 460,
          description: message,
          body: null,
          actions: [
            if (offerSettings) ...[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('返回正文'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('前往设置'),
              ),
            ] else
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('返回正文'),
              ),
          ],
        );
      },
    );
    if (openSettings == true && mounted) _openSettingsAndRestoreAnchor();
  }

  Future<void> _showOverlappingSelectionsDialog() async {
    await _showMessageDialog(
      title: '多处选区重叠',
      message: '当前请求未发出。请取消或合并重叠选区后再继续生成改写建议。',
    );
  }

  Future<void> _generateAiSuggestion() {
    final prompt = _aiPromptController.text.trim();
    return _prepareAndShowAiReview(() => _orb.prepareAiGeneration(prompt));
  }

  Future<void> _replayAiHistory(AiHistoryEntry entry) {
    _aiPromptController.text = entry.prompt;
    _aiPromptController.selection = TextSelection.collapsed(
      offset: entry.prompt.length,
    );
    return _prepareAndShowAiReview(() async {
      return switch (await _orb.prepareAiReplay(entry)) {
        final ShowAiReplayReview command => ShowAiReview(
          reviewTitle: command.reviewTitle,
          historyPrompt: command.historyPrompt,
          blocks: command.blocks,
          metadata: command.metadata,
          continueMode: command.continueMode,
          clearSelectionsOnAccept: false,
          correlationId: command.correlationId,
        ),
        null => null,
      };
    });
  }

  Future<void> _prepareAndShowAiReview(
    Future<AiGenerationCommand?> Function() prepare,
  ) async {
    final scopeId = _draftStore.activeProjectId;
    final text = _draftController.text;
    if (_revisionToolsAvailable) _flushDraftReview();
    try {
      final command = await prepare();
      if (command == null ||
          !mounted ||
          _draftStore.activeProjectId != scopeId ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (_draftController.text != text) {
        await _showMessageDialog(title: '正文已变化', message: '请用当前正文重新生成 AI 建议。');
        return;
      }
      switch (command) {
        case ShowAiNotReady():
          await _showMessageDialog(
            title: '生成候选稿前需要连接模型服务',
            message: '请在设置中连接可用的模型服务，或检查配置异常。',
            offerSettings: true,
          );
        case ShowAiOverlappingSelections():
          await _showOverlappingSelectionsDialog();
        case ShowAiReview():
          await showAiReviewDialog(
            context: context,
            reviewTitle: command.reviewTitle,
            historyPrompt: command.historyPrompt,
            blocks: command.blocks,
            metadata: command.metadata,
            continueMode: command.continueMode,
            draftStore: ref.read(appDraftStoreProvider),
            versionStore: ref.read(appVersionStoreProvider),
            historyStore: ref.read(appAiHistoryStoreProvider),
            aiController: _orb.aiController,
            correlationId: command.correlationId,
            onAccepted: () {
              _orb.recordAiReviewDecision(
                status: AuthorFeedbackStatus.accepted,
                historyPrompt: command.historyPrompt,
                correlationId: command.correlationId,
              );
              if (command.clearSelectionsOnAccept) {
                _orb.clearSelections();
              }
              _draftFocusNode.requestFocus();
            },
            onRejected: () {
              _orb.recordAiReviewDecision(
                status: AuthorFeedbackStatus.rejected,
                historyPrompt: command.historyPrompt,
                correlationId: command.correlationId,
              );
            },
          );
      }
    } on AiRequestException catch (error) {
      if (mounted && _draftStore.activeProjectId == scopeId) {
        await _showMessageDialog(title: error.title, message: error.message);
      }
    }
  }

  void _toggleDialogueMode() {
    _activeDialogueIndex = null;
    _orb.toggleDialogueMode();
    _draftFocusNode.requestFocus();
  }

  void _openWorkbenchPanel(WorkbenchToolPanel panel) {
    if (_orb.activeToolPanel != panel) _toggleToolPanel(panel);
  }

  void _openFreeAiAccount() {
    showAccountAuthDialog(
      context,
      sessionStore: ref.read(accountSessionStoreProvider),
      onSwitchConnectionMode: _openSettingsAndRestoreAnchor,
    );
  }

  void _refreshReviewForDraft({bool defer = false}) {
    _activeDialogueIndex = null;
    _dismissEntityHover();
    _draftReviewTimer?.cancel();
    if (defer) {
      _draftReviewTimer = Timer(_WorkbenchShellPageState._draftReviewDelay, () {
        _draftReviewTimer = null;
        _relocateQuickMarks();
        _updateView(_refreshForeshadowingHints);
        if (_orb.activeToolPanel == WorkbenchToolPanel.resources) {
          unawaited(_refreshStoryContext());
        }
      });
    } else {
      _draftReviewTimer = null;
      _relocateQuickMarks();
      _refreshForeshadowingHints();
    }
    _scheduleReviewDecorations();
  }

  void _relocateQuickMarks() {
    if (_quickMarkStore.activeProjectId != _activeDraftScopeId) return;
    _pendingQuickMarkRestoreScope = null;
    _quickMarkStore.relocateForText(_draftController.text);
    final subScenes = ref.read(subSceneStoreProvider);
    if (subScenes.activeProjectId == _activeDraftScopeId) {
      subScenes.relocateForText(_draftController.text);
    }
  }

  void _flushRatingDraft() {
    _ratingDraftTimer?.cancel();
    _ratingDraftTimer = null;
    if (_pendingRatingDraft case final event?) {
      _pendingRatingDraft = null;
      _chapterQualityEngine.onDraftContentChanged(
        event.sceneScopeId,
        event.currentText,
      );
    }
  }

  void _flushDraftReview({bool refreshHints = true}) {
    if (_draftReviewTimer != null) {
      _draftReviewTimer!.cancel();
      _draftReviewTimer = null;
      _relocateQuickMarks();
      if (refreshHints) {
        _updateView(_refreshForeshadowingHints);
        _scheduleReviewDecorations();
      }
    }
    _flushRatingDraft();
  }

  void _scheduleReviewDecorations() {
    if (_decorationsScheduled) return;
    _decorationsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _decorationsScheduled = false;
      if (mounted) _refreshReviewDecorations();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  List<String> get _knownCharacterNames => [
    for (final character in _orb.workspaceStore.characters) character.name,
  ];

  List<DialogueSegment> get _dialogueSegments {
    if (!_orb.isDialogueModeActive) return const [];
    final text = _draftController.text;
    final names = _knownCharacterNames;
    final revision = _dialogueOverridesRevision;
    final cached = _dialogueCache;
    if (cached != null &&
        cached.text == text &&
        cached.overridesRevision == revision &&
        listEquals(cached.names, names)) {
      return cached.segments;
    }
    const parser = DialogueParser();
    final segments = parser.parse(
      text,
      knownCharacterNames: names,
      manualOverrides: ref.read(dialogueSpeakerStoreProvider).overrides,
    );
    _dialogueCache = (
      text: text,
      names: names,
      overridesRevision: revision,
      segments: segments,
      diagnostics: parser.detectIssues(segments),
    );
    return segments;
  }

  List<QuickMarkAnnotation> get _openAnchoredAnnotations => [
    for (final mark in ref.read(quickMarkStoreProvider).openAnnotations)
      if (mark.anchor.isResolved &&
          mark.anchor.effectiveStart! >= 0 &&
          mark.anchor.effectiveStart! < mark.anchor.effectiveEnd! &&
          mark.anchor.effectiveEnd! <= _draftController.text.length)
        mark,
  ];

  List<({String id, TextRange range, bool isError})> _findingRanges() {
    final text = _draftController.text;
    final quality = ref
        .read(chapterQualityReportStoreProvider)
        .latestReadyReport;
    final result = quality?.layeredResult;
    final local = _localProofreadReport;
    final key = (text, local, quality);
    final cached = _findingCache;
    if (cached != null && cached.key == key) return cached.ranges;
    final visibleLocalFindings =
        local?.findings
            .where(
              (finding) =>
                  _localProofreadCategories.contains(finding.category) &&
                  !_dismissedLocalFindingIds.contains(finding.id),
            )
            .toList() ??
        const <LocalProofreadFinding>[];
    final localAnchors = local == null
        ? const <String, ReviewAnchor>{}
        : {
            for (final relocation in const ReviewAnchorRelocator().relocateAll([
              for (final finding in visibleLocalFindings) ?finding.anchor,
            ], currentText: text))
              relocation.anchor.id: relocation.anchor,
          };
    final ranges = <({String id, TextRange range, bool isError})>[
      if (local != null)
        for (final finding in visibleLocalFindings)
          if (localAnchors[finding.id] case final anchor?
              when anchor.isResolved)
            (
              id: 'local:${finding.id}',
              range: TextRange(
                start: anchor.effectiveStart!,
                end: anchor.effectiveEnd!,
              ),
              isError: finding.severity == LocalProofreadSeverity.error,
            ),
      if (result != null)
        for (final finding in result.findings)
          for (final (index, span) in finding.evidence.indexed)
            if (_qualityEvidenceRange(span) case final range?)
              (
                id: 'quality:${finding.findingId}:$index',
                range: range,
                isError: finding.findingClass == QualityFindingClass.hardError,
              ),
    ];
    _findingCache = (key: key, ranges: ranges);
    return ranges;
  }

  void _refreshReviewDecorations() {
    final palette = desktopPalette(context);
    final isDeep = _orb.focusTier == FocusTier.deep;
    _draftController.setLayerDecorations(DecorationLayer.annotation, [
      if (!isDeep)
        for (final mark in _openAnchoredAnnotations)
          TextDecorationSpan(
            id: mark.id,
            layer: DecorationLayer.annotation,
            start: mark.anchor.effectiveStart!,
            end: mark.anchor.effectiveEnd!,
            style: TextStyle(
              backgroundColor: quickMarkCategoryAccent(
                mark.category,
                palette,
              ).withValues(alpha: 0.14),
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.dotted,
              decorationColor: quickMarkCategoryAccent(mark.category, palette),
            ),
          ),
    ]);
    _draftController.setLayerDecorations(DecorationLayer.finding, [
      if (!isDeep)
        for (final finding in _findingRanges())
          TextDecorationSpan(
            id: finding.id,
            layer: DecorationLayer.finding,
            start: finding.range.start,
            end: finding.range.end,
            style: TextStyle(
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.wavy,
              decorationColor: finding.isError ? palette.danger : palette.info,
            ),
          ),
    ]);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogueSegments = _dialogueSegments;
    final speakerFilter = _dialogueSpeakerFilter;
    final highlightedSegments = speakerFilter == null
        ? dialogueSegments
        : const DialogueParser().filterBySpeaker(
            dialogueSegments,
            speakerFilter.speaker,
          );
    final dialogueBaseHighlight = isDark
        ? const Color(0xFF2B4A3E)
        : const Color(0xFFDCEAD8);
    final dialogueActiveHighlight = isDark
        ? const Color(0xFF7A3118)
        : const Color(0xFFF6C9B2);
    final dialogueSpans = <TextDecorationSpan>[
      if (dialogueSegments.isNotEmpty && _draftController.text.isNotEmpty)
        TextDecorationSpan(
          id: 'dialogue:dim-narration',
          layer: DecorationLayer.dialogue,
          start: 0,
          end: _draftController.text.length,
          priority: 0,
          style: TextStyle(
            color: isDark ? const Color(0xFFB5A99F) : const Color(0xFF6B625B),
          ),
        ),
      for (final segment in highlightedSegments)
        TextDecorationSpan(
          id: 'dialogue:${segment.index}',
          layer: DecorationLayer.dialogue,
          start: segment.startOffset,
          end: segment.endOffset,
          priority: 1,
          style: TextStyle(
            color: palette.foregroundPrimary,
            backgroundColor: segment.index == _activeDialogueIndex
                ? dialogueActiveHighlight
                : dialogueBaseHighlight,
          ),
        ),
    ];
    _draftController.setLayerDecorations(
      DecorationLayer.dialogue,
      dialogueSpans,
    );
  }

  void _jumpDialogue(int step) {
    final allSegments = _dialogueSegments;
    final filter = _dialogueSpeakerFilter;
    final segments = filter == null
        ? allSegments
        : const DialogueParser().filterBySpeaker(allSegments, filter.speaker);
    if (segments.isEmpty) return;
    final active = segments.indexWhere(
      (segment) => segment.index == _activeDialogueIndex,
    );
    final index = active == -1
        ? (step > 0 ? 0 : segments.length - 1)
        : (active + step) % segments.length;
    _selectDialogue(segments[index]);
  }

  void _selectDialogue(DialogueSegment segment) {
    _updateView(() => _activeDialogueIndex = segment.index);
    _scheduleReviewDecorations();
    _jumpToRange(segment.startOffset, segment.endOffset);
  }

  Future<void> _assignSpeaker(DialogueSegment segment, String speaker) async {
    try {
      await ref
          .read(dialogueSpeakerStoreProvider)
          .setManualSpeaker(
            speakerName: speaker,
            documentText: _draftController.text,
            startOffset: segment.startOffset,
            endOffset: segment.endOffset,
          );
    } catch (error) {
      if (mounted) _showWorkbenchMessage('说话人保存失败：$error');
    }
    if (mounted) _draftFocusNode.requestFocus();
  }

  Future<void> _classifyDialogueSegment(
    DialogueSegment segment,
    DialogueClassification classification,
  ) async {
    try {
      await ref
          .read(dialogueSpeakerStoreProvider)
          .setClassification(
            classification: classification,
            documentText: _draftController.text,
            startOffset: segment.startOffset,
            endOffset: segment.endOffset,
          );
    } catch (error) {
      if (mounted) _showWorkbenchMessage('对白类型保存失败：$error');
    }
    if (mounted) _draftFocusNode.requestFocus();
  }

  Future<void> _clearManualSpeaker(DialogueSegment segment) async {
    try {
      await ref
          .read(dialogueSpeakerStoreProvider)
          .clearManualSpeaker(segment.speakerOverrideId!);
    } catch (error) {
      if (mounted) _showWorkbenchMessage('说话人清除失败：$error');
    }
    if (mounted) _draftFocusNode.requestFocus();
  }

  void _jumpReviewIssue(int step) {
    _flushDraftReview();
    final ranges =
        {
          for (final mark in _openAnchoredAnnotations)
            TextRange(
              start: mark.anchor.effectiveStart!,
              end: mark.anchor.effectiveEnd!,
            ),
          for (final finding in _findingRanges()) finding.range,
        }.toList()..sort((left, right) {
          final order = left.start.compareTo(right.start);
          return order == 0 ? left.end.compareTo(right.end) : order;
        });
    if (ranges.isEmpty) return;
    final selection = _draftController.selection;
    final current = ranges.indexWhere(
      (range) => range.start == selection.start && range.end == selection.end,
    );
    final target = current == -1
        ? (step > 0
              ? ranges
                        .where((range) => range.start >= selection.end)
                        .firstOrNull ??
                    ranges.first
              : ranges
                        .where((range) => range.end <= selection.start)
                        .lastOrNull ??
                    ranges.last)
        : ranges[(current + step) % ranges.length];
    _jumpToRange(target.start, target.end);
  }

  void _jumpToAnchor(ReviewAnchor anchor) {
    final relocated = const ReviewAnchorRelocator()
        .relocate(anchor, currentText: _draftController.text)
        .anchor;
    if (relocated.isResolved) {
      _jumpToRange(relocated.effectiveStart!, relocated.effectiveEnd!);
    } else {
      _showWorkbenchMessage('这段正文已变化，无法定位。');
    }
  }

  TextRange? _qualityEvidenceRange(TextEvidenceSpan span) {
    final text = _draftController.text;
    final excerpt = span.localExcerpt;
    if (span.startOffset >= 0 &&
        span.startOffset <= span.endOffset &&
        span.endOffset <= text.length &&
        text.substring(span.startOffset, span.endOffset) == excerpt) {
      return TextRange(start: span.startOffset, end: span.endOffset);
    }
    if (excerpt.isEmpty) return null;
    final start = text.indexOf(excerpt);
    if (start == -1 || text.indexOf(excerpt, start + 1) != -1) return null;
    return TextRange(start: start, end: start + excerpt.length);
  }

  void _jumpToQualityEvidence(TextEvidenceSpan span) {
    if (_qualityEvidenceRange(span) case final range?) {
      _jumpToRange(range.start, range.end);
    } else {
      _showWorkbenchMessage('评分引用的正文已变化，请重新评分。');
    }
  }

  void _jumpToRange(int start, int end) {
    _draftController.selection = TextSelection(
      baseOffset: start,
      extentOffset: end,
    );
    _draftFocusNode.requestFocus();
    unawaited(_editorKey.currentState?.scrollToOffset(start));
  }

  void _handleQuickMarkPointer(QuickMarkPointerTrigger trigger) {
    if (trigger.hitOffset == null && trigger.selection.isCollapsed) return;
    _openQuickMarkPicker(
      selection: trigger.selection,
      hitOffset: trigger.hitOffset,
      position: trigger.globalPosition,
    );
  }

  Future<void> _openQuickMarkPicker({
    TextSelection? selection,
    int? hitOffset,
    Offset? position,
  }) async {
    final scope = _draftStore.activeProjectId;
    final text = _draftController.text;
    final selected = selection ?? _draftController.selection;
    if (text.isEmpty || (hitOffset == null && !selected.isValid)) return;
    final range = selected.isValid && !selected.isCollapsed
        ? selected
        : _quickMarkClause(text, hitOffset ?? selected.extentOffset);
    if (range == null) {
      _showWorkbenchMessage('请先选中要标注的正文。');
      return;
    }
    _draftController.selection = TextSelection(
      baseOffset: range.start,
      extentOffset: range.end,
    );
    final editor = _editorKey.currentState;
    final anchor = editor?.boundingBoxForRange(range);
    final picked = await showQuickMarkPickerPopover(
      context,
      anchor: position ?? anchor?.bottomLeft,
      quotedText: text.substring(range.start, range.end),
    );
    if (picked != null) {
      await _saveQuickMark(scope, text, range, picked.category, picked.note);
    }
    if (mounted) _draftFocusNode.requestFocus();
  }

  TextRange? _quickMarkClause(String text, int offset) {
    final point = offset.clamp(0, text.length);
    final lineBreak = RegExp(r'[\r\n]');
    final lineStart = point == 0
        ? 0
        : text.lastIndexOf(lineBreak, point - 1) + 1;
    final lineEnd = text.indexOf(lineBreak, point);
    final line = text.substring(
      lineStart,
      lineEnd == -1 ? text.length : lineEnd,
    );
    TextRange? preceding;
    final clauses = RegExp(r'[^，。！？；、,.!?;]+[，。！？；、,.!?;]*');
    for (final match in clauses.allMatches(line)) {
      final raw = match.group(0)!;
      final start =
          lineStart + match.start + raw.length - raw.trimLeft().length;
      final end = lineStart + match.start + raw.trimRight().length;
      if (start >= end) continue;
      if (point < start && preceding != null) return preceding;
      final range = TextRange(start: start, end: end);
      if (point <= lineStart + match.end) return range;
      preceding = range;
    }
    return preceding;
  }

  Widget _buildSelectionMenu(BuildContext context, EditableTextState editor) {
    final scope = _draftStore.activeProjectId;
    final text = editor.textEditingValue.text;
    final selection = editor.textEditingValue.selection;
    return buildWorkbenchSelectionContextMenu(
      context,
      editor,
      onQuickMark: (category, note) =>
          _saveQuickMark(scope, text, selection, category, note),
      onSaveAsSubScene: () => _saveSelectionAsSubScene(scope, text, selection),
      onAskAiAboutSelection: () => _askAiAboutSelection(selection, text),
    );
  }

  void _askAiAboutSelection(TextSelection selection, String text) =>
      _appendSelectionPrompt(selection, text, label: '关于这段');

  void _appendSelectionPrompt(
    TextSelection selection,
    String text, {
    required String label,
  }) {
    if (!selection.isValid ||
        selection.isCollapsed ||
        selection.end > text.length) {
      return;
    }
    final excerpt = text.substring(selection.start, selection.end);
    if (excerpt.trim().isEmpty) return;
    final quote = excerpt;
    final existing = _aiPromptController.text.trimRight();
    final nextText = existing.isEmpty
        ? '$label：「$quote」\n'
        : '$existing\n$label：「$quote」\n';
    _aiPromptController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _updateView(() {});
    if (_orb.activeToolPanel != WorkbenchToolPanel.ai) {
      _orb.toggleToolPanel(WorkbenchToolPanel.ai);
    }
    if (_orb.canGenerateAi) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _aiPromptFocusNode.requestFocus();
      });
    }
  }

  Future<void> _saveSelectionAsSubScene(
    String scope,
    String text,
    TextSelection selection,
  ) async {
    if (!_isActiveScope(scope)) return;
    if (_draftController.text != text) {
      _showWorkbenchMessage('正文已变化，请重新选择分场范围。');
      return;
    }
    final range = _trimmedSelectionRange(text, selection);
    if (range == null) {
      _showWorkbenchMessage('请先选中要保存为分场的正文。');
      return;
    }
    final suggested = _suggestSubSceneTitle(
      text.substring(range.start, range.end),
    );
    final title = await showSubSceneTitleDialog(
      context,
      initialTitle: suggested,
    );
    if (title == null || !_isActiveScope(scope)) return;
    if (_draftController.text != text) {
      _showWorkbenchMessage('正文已变化，请重新选择分场范围。');
      return;
    }
    try {
      final created = await ref
          .read(subSceneStoreProvider)
          .addSubScene(
            title: title,
            documentText: text,
            startOffset: range.start,
            endOffset: range.end,
          );
      if (!_isActiveScope(scope)) return;
      _updateView(() => _activeSubSceneId = created.id);
      _openWorkbenchPanel(WorkbenchToolPanel.subScenes);
      _selectSubScene(created);
    } catch (error) {
      if (mounted) _showWorkbenchMessage('分场保存失败：$error');
    }
  }

  TextRange? _trimmedSelectionRange(String text, TextSelection selection) {
    if (!selection.isValid) return null;
    final start = selection.start.clamp(0, text.length);
    final end = selection.end.clamp(0, text.length);
    if (start >= end) return null;
    var trimmedStart = start;
    var trimmedEnd = end;
    while (trimmedStart < trimmedEnd &&
        _isWhitespaceCodeUnit(text.codeUnitAt(trimmedStart))) {
      trimmedStart++;
    }
    while (trimmedEnd > trimmedStart &&
        _isWhitespaceCodeUnit(text.codeUnitAt(trimmedEnd - 1))) {
      trimmedEnd--;
    }
    if (trimmedStart >= trimmedEnd) return null;
    return TextRange(start: trimmedStart, end: trimmedEnd);
  }

  static bool _isWhitespaceCodeUnit(int codeUnit) =>
      codeUnit == 0x20 ||
      codeUnit == 0x09 ||
      codeUnit == 0x0a ||
      codeUnit == 0x0d ||
      codeUnit == 0x3000 ||
      codeUnit == 0xa0;

  String _suggestSubSceneTitle(String excerpt) {
    final lines = excerpt
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty);
    final firstLine = lines.isEmpty ? excerpt.trim() : lines.first;
    final runes = firstLine.runes.toList();
    if (runes.isEmpty) return '新分场';
    if (runes.length <= 16) return firstLine;
    return '${String.fromCharCodes(runes.take(16))}…';
  }

  void _selectSubScene(ChapterSubScene subScene) {
    if (_activeSubSceneId != subScene.id) {
      _updateView(() => _activeSubSceneId = subScene.id);
    }
    final text = _draftController.text;
    final anchor = const ReviewAnchorRelocator()
        .relocate(subScene.anchor, currentText: text)
        .anchor;
    if (anchor.isResolved) {
      final start = anchor.effectiveStart!;
      final end = anchor.effectiveEnd!;
      if (start >= 0 && end <= text.length && start < end) {
        _jumpToRange(start, end);
        return;
      }
    }
    _showWorkbenchMessage('这场戏的正文位置已变化，请用当前选区重新定位。');
  }

  void _askAiAboutSubScene(ChapterSubScene subScene) {
    final text = _draftController.text;
    final anchor = const ReviewAnchorRelocator()
        .relocate(subScene.anchor, currentText: text)
        .anchor;
    if (!anchor.isResolved) {
      _showWorkbenchMessage('这场戏的正文位置已变化，请用当前选区重新定位。');
      return;
    }
    final start = anchor.effectiveStart!;
    final end = anchor.effectiveEnd!;
    if (start < 0 || end > text.length || start >= end) {
      _showWorkbenchMessage('这场戏的正文位置已变化，请用当前选区重新定位。');
      return;
    }
    final selection = TextSelection(baseOffset: start, extentOffset: end);
    _draftController.selection = selection;
    _appendSelectionPrompt(selection, text, label: '关于分场“${subScene.title}”');
  }

  Future<bool> _persistSubScene(
    String errorMessage,
    Future<void> Function() action,
  ) async {
    try {
      await action();
      return true;
    } catch (error) {
      if (mounted) _showWorkbenchMessage('$errorMessage：$error');
      return false;
    }
  }

  Future<void> _renameSubScene(ChapterSubScene subScene, String title) async {
    await _persistSubScene(
      '分场标题保存失败',
      () => ref
          .read(subSceneStoreProvider)
          .updateSubSceneTitle(id: subScene.id, title: title),
    );
  }

  Future<void> _repairSubScene(ChapterSubScene subScene) async {
    final text = _draftController.text;
    final range = _trimmedSelectionRange(text, _draftController.selection);
    if (range == null) {
      _showWorkbenchMessage('请先在正文中选中分场的新范围。');
      return;
    }
    await _persistSubScene(
      '分场位置保存失败',
      () => ref
          .read(subSceneStoreProvider)
          .manuallyRelocateSubScene(
            id: subScene.id,
            documentText: text,
            startOffset: range.start,
            endOffset: range.end,
          ),
    );
  }

  Future<void> _deleteSubScene(ChapterSubScene subScene) async {
    final deleted = await _persistSubScene(
      '分场删除失败',
      () => ref.read(subSceneStoreProvider).removeSubScene(subScene.id),
    );
    if (deleted && mounted && _activeSubSceneId == subScene.id) {
      _updateView(() => _activeSubSceneId = null);
    }
  }

  Future<void> _addSubSceneReview({
    required ChapterSubScene subScene,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
  }) async {
    await _persistSubScene(
      '审阅记录保存失败',
      () => ref
          .read(subSceneStoreProvider)
          .addReviewEntry(
            subSceneId: subScene.id,
            category: category,
            reviewer: reviewer,
            content: content,
          ),
    );
  }

  Future<void> _updateSubSceneReview({
    required ChapterSubScene subScene,
    required SubSceneReviewEntry entry,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
  }) async {
    await _persistSubScene(
      '审阅记录保存失败',
      () => ref
          .read(subSceneStoreProvider)
          .updateReviewEntry(
            id: entry.id,
            category: category,
            reviewer: reviewer,
            content: content,
          ),
    );
  }

  Future<void> _deleteSubSceneReview(SubSceneReviewEntry entry) async {
    await _persistSubScene(
      '审阅记录删除失败',
      () => ref.read(subSceneStoreProvider).removeReviewEntry(entry.id),
    );
  }

  void _setLocalProofreadCategories(Set<LocalProofreadCategory> categories) {
    if (setEquals(_localProofreadCategories, categories)) return;
    _updateView(() => _localProofreadCategories = {...categories});
    final recentSceneTexts = _localProofreadRecentSceneTexts;
    if (_localProofreadReport != null && recentSceneTexts != null) {
      _recomputeLocalReport(recentSceneTexts, switchToReview: false);
    } else {
      _scheduleReviewDecorations();
    }
  }

  void _dismissLocalFinding(LocalProofreadFinding finding) {
    if (!_dismissedLocalFindingIds.add(finding.id)) return;
    _findingCache = null;
    _updateView(() {});
    _scheduleReviewDecorations();
  }

  Future<void> _createQuickMarkFromFinding(
    LocalProofreadFinding finding,
  ) async {
    final anchor = finding.anchor;
    if (anchor == null) return;
    final text = _draftController.text;
    final relocated = const ReviewAnchorRelocator()
        .relocate(anchor, currentText: text)
        .anchor;
    if (!relocated.isResolved) {
      _showWorkbenchMessage('这段正文已变化，无法转为标注。');
      return;
    }
    final start = relocated.effectiveStart!;
    final end = relocated.effectiveEnd!;
    if (start < 0 || end > text.length || start >= end) {
      _showWorkbenchMessage('这段正文已变化，无法转为标注。');
      return;
    }
    final created = await _persistQuickMark('转为标注失败', () async {
      await ref
          .read(quickMarkStoreProvider)
          .addAnnotation(
            category: _quickMarkCategoryFor(finding.category),
            documentText: text,
            startOffset: start,
            endOffset: end,
            note: '${finding.title}：${finding.message}',
          );
    });
    if (created && mounted) _showWorkbenchMessage('已转为标注');
  }

  static QuickMarkCategory _quickMarkCategoryFor(
    LocalProofreadCategory category,
  ) => switch (category) {
    LocalProofreadCategory.typo ||
    LocalProofreadCategory.punctuation => QuickMarkCategory.typo,
    LocalProofreadCategory.collocation ||
    LocalProofreadCategory.style => QuickMarkCategory.unnaturalExpression,
    LocalProofreadCategory.characterVoice => QuickMarkCategory.characterOoc,
    LocalProofreadCategory.actionLogic ||
    LocalProofreadCategory.continuity ||
    LocalProofreadCategory.structure => QuickMarkCategory.plotLogic,
    LocalProofreadCategory.repetition => QuickMarkCategory.trimRedundancy,
  };

  Future<void> _sendEditorialChatMessage([
    String? presetPrompt,
    bool enableWebSearch = false,
  ]) async {
    final prompt = (presetPrompt ?? _aiPromptController.text).trim();
    if (prompt.isEmpty) return;
    final scope = _draftStore.activeProjectId;
    final openMarkCount = _revisionToolsAvailable
        ? ref.read(quickMarkStoreProvider).openAnnotations.length
        : 0;
    final succeeded = await _orb.sendEditorialChatMessage(
      prompt,
      openMarkCount: openMarkCount,
      enableWebSearch: enableWebSearch,
    );
    if (!mounted) return;
    if (succeeded &&
        presetPrompt == null &&
        _draftStore.activeProjectId == scope &&
        _aiPromptController.text.trim() == prompt) {
      _aiPromptController.clear();
      _orb.saveChatDraftInput(scope, '');
    }
  }

  Future<void> _saveQuickMark(
    String scope,
    String text,
    TextRange range,
    QuickMarkCategory category,
    String note,
  ) async {
    if (!_isActiveScope(scope)) return;
    if (_draftController.text != text) {
      _showWorkbenchMessage('正文已变化，请重新选择标注位置。');
      return;
    }
    await _persistQuickMark('标注保存失败', () async {
      await ref
          .read(quickMarkStoreProvider)
          .addAnnotation(
            category: category,
            documentText: text,
            startOffset: range.start,
            endOffset: range.end,
            note: note,
          );
    });
  }

  Future<bool> _persistQuickMark(
    String errorMessage,
    Future<void> Function() persist,
  ) async {
    try {
      await persist();
      return true;
    } catch (error) {
      if (mounted) _showWorkbenchMessage('$errorMessage：$error');
      return false;
    }
  }

  Future<void> _repairQuickMark(QuickMarkAnnotation mark) async {
    final text = _draftController.text;
    final selection = _draftController.selection;
    if (!selection.isValid || selection.isCollapsed) {
      _showWorkbenchMessage('请先选中标注要关联的正文。');
      return;
    }
    await _persistQuickMark('标注位置保存失败', () async {
      await ref
          .read(quickMarkStoreProvider)
          .manuallyRelocate(
            id: mark.id,
            documentText: text,
            startOffset: selection.start,
            endOffset: selection.end,
          );
    });
  }

  Future<void> _editQuickMarkNote(QuickMarkAnnotation mark) async {
    final note = await showQuickMarkNoteDialog(
      context,
      initialNote: mark.note,
      requireNonEmpty: mark.category == QuickMarkCategory.custom,
    );
    if (note == null || !_isActiveScope(mark.sceneScopeId)) return;
    await _persistQuickMark('说明保存失败', () async {
      await ref
          .read(quickMarkStoreProvider)
          .updateAnnotation(id: mark.id, note: note);
    });
  }

  Future<void> _toggleQuickMarkResolved(QuickMarkAnnotation mark) async {
    await _persistQuickMark('标注状态保存失败', () async {
      await ref
          .read(quickMarkStoreProvider)
          .updateAnnotation(
            id: mark.id,
            status: mark.status == QuickMarkStatus.open
                ? QuickMarkStatus.resolved
                : QuickMarkStatus.open,
          );
    });
  }

  Future<void> _deleteQuickMark(QuickMarkAnnotation mark) async {
    await _persistQuickMark(
      '标注删除失败',
      () => ref.read(quickMarkStoreProvider).removeAnnotation(mark.id),
    );
  }

  Future<void> _runRevisionAi(
    String errorMessage,
    Future<void> Function() action,
  ) async {
    if (_revisionAiBusy || _orb.isGeneratingAi || _draftOperationInProgress) {
      _showWorkbenchMessage('请等待当前操作完成。');
      return;
    }
    _updateView(() => _revisionAiBusy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) _showWorkbenchMessage('$errorMessage：$error');
    } finally {
      if (mounted) {
        _updateView(() {
          _revisionAiBusy = false;
          _revisionCompletedCount = 0;
          _revisionTotalCount = 0;
        });
      }
    }
  }

  AiRequestMetadata get _revisionAiMetadata =>
      _orb.aiController.buildRequestMetadata(
        settings: _orb.settingsStore.snapshot,
        sceneContext: _orb.sceneContextStore.snapshot,
      );

  void _syncDraftForRevision() {
    if (_draftController.text != _draftStore.snapshot.text) {
      _draftStore.updateText(_draftController.text);
    }
    _flushDraftReview();
  }

  Future<void> _batchReviseQuickMarks(
    List<QuickMarkAnnotation> annotations,
  ) => _runRevisionAi('批量修订失败', () async {
    _syncDraftForRevision();
    final scope = _draftStore.activeProjectId;
    final original = _draftStore.snapshot.text;
    final selectedIds = {for (final mark in annotations) mark.id};
    final sorted =
        _openAnchoredAnnotations
            .where((mark) => selectedIds.contains(mark.id))
            .toList()
          ..sort(
            (a, b) =>
                a.anchor.effectiveStart!.compareTo(b.anchor.effectiveStart!),
          );
    if (sorted.length != annotations.length) {
      _showWorkbenchMessage('所选标注的位置已变化，请重新定位后再修订。');
      return;
    }
    final selections = [
      for (final mark in sorted)
        WorkbenchAiSelectionDraft(
          start: mark.anchor.effectiveStart!,
          end: mark.anchor.effectiveEnd!,
          prompt: mark.note.trim().isNotEmpty
              ? mark.note.trim()
              : mark.category.label,
        ),
    ];
    if (WorkbenchAiRevisionHelpers.hasOverlappingSelections(selections)) {
      _showWorkbenchMessage('所选标注的正文有重叠，请调整选择后再修订。');
      return;
    }
    final metadata = _revisionAiMetadata;
    _updateView(() {
      _revisionCompletedCount = 0;
      _revisionTotalCount = selections.length;
    });
    final blocks = await _orb.aiController.requestSelectionReviewBlocks(
      original,
      selections,
      metadata,
      null,
      hasPiAuthModels: _orb.hasPiAuthModels,
      onProgress: (completed, total) {
        if (!mounted) return;
        _updateView(() {
          _revisionCompletedCount = completed;
          _revisionTotalCount = total;
        });
      },
    );
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!_isActiveScope(scope) || _draftStore.snapshot.text != original) {
      _showWorkbenchMessage('正文已变化，请重新生成批量修订。');
      return;
    }
    List<int> acceptedIndices = const [];
    var reviewSubmitted = false;
    await showAiReviewDialog(
      context: context,
      reviewTitle: 'AI 批量修订',
      historyPrompt: selections.map((selection) => selection.prompt).join('\n'),
      blocks: blocks,
      metadata: metadata,
      continueMode: false,
      draftStore: _draftStore,
      versionStore: _orb.versionStore,
      historyStore: _orb.historyStore,
      aiController: _orb.aiController,
      onBeforeAccept: () async {
        try {
          await _orb.versionStore.captureSnapshotAndPersist(
            label: 'AI 批量修订前快照',
            content: original,
            kind: VersionSnapshotKind.preAiBatch,
            force: true,
          );
        } catch (error) {
          return '批量修订前快照保存失败：$error';
        }
        return null;
      },
      onAcceptedBlockIndices: (indices) {
        acceptedIndices = indices;
        reviewSubmitted = true;
      },
      onAccepted: () {
        reviewSubmitted = true;
        _syncDraftFromStore();
        _updateView(() => _selectedAnnotationIds = {});
        _draftFocusNode.requestFocus();
      },
    );
    if (acceptedIndices.isNotEmpty && _isActiveScope(scope)) {
      final orderedAccepted = [...acceptedIndices]
        ..sort(
          (left, right) => blocks[left].selection!.start.compareTo(
            blocks[right].selection!.start,
          ),
        );
      final finalSpans = <int, (int, int)>{};
      var shift = 0;
      for (final index in orderedAccepted) {
        final selection = blocks[index].selection!;
        final suggestion = blocks[index].suggestionText;
        final start = selection.start + shift;
        final end = start + suggestion.length;
        finalSpans[index] = (start, end);
        shift += suggestion.length - selection.length;
      }
      final revisedText = _draftStore.snapshot.text;
      await _persistQuickMark('正文已保存，标注状态更新失败', () async {
        for (final index in acceptedIndices) {
          if (!_isActiveScope(scope)) break;
          final mark = sorted[index];
          final suggestion = blocks[index].suggestionText;
          final (start, end) = finalSpans[index]!;
          final changed = suggestion != mark.anchor.quotedText;
          await _quickMarkStore.updateAnnotation(
            id: mark.id,
            status: QuickMarkStatus.resolved,
            anchor: mark.anchor.withResolvedRange(
              documentText: revisedText,
              startOffset: start,
              endOffset: end,
              resolvedText: changed ? suggestion : null,
            ),
          );
        }
      });
    }
    final learningStore = _orb.learningLoopStore;
    if (reviewSubmitted && learningStore != null && blocks.isNotEmpty) {
      final acceptedSet = acceptedIndices.toSet();
      final samples = <PiLearningSample>[
        for (var i = 0; i < blocks.length; i++)
          PiLearningSample(
            quoted: blocks[i].originalText,
            suggested: blocks[i].suggestionText,
            finalText: acceptedSet.contains(i)
                ? blocks[i].suggestionText
                : blocks[i].originalText,
            outcome: acceptedSet.contains(i) ? 'accepted' : 'rejected',
            note: i < sorted.length ? sorted[i].note : '',
          ),
      ];
      final projectId = _orb.workspaceStore.currentProjectId;
      learningStore.recordRevisionSamples(projectId, samples);
      if (learningStore.pendingSamplesForProject(projectId).length >= 3 &&
          _orb.isPiAuthorizedForCurrentMode) {
        unawaited(_orb.triggerLearningDistillation());
      }
    }
  });

  List<StoryMemoryChunk> _canonMemories(
    AppWorkspaceStore workspace,
    SceneRecord scene,
    String sceneText,
  ) {
    final projectId = workspace.currentProjectId;
    final worldNodeRecords = workspace.worldNodes;
    final relevance = SceneContextRelevance(
      scene: scene,
      sceneText: sceneText,
      worldNodes: worldNodeRecords,
      pinnedOutlineNodeId: workspace.pinnedOutlineNodeIdForScene(scene.id),
    );
    final sentenceEnds = RegExp(r'[……。！？!?;；\r\n]+|\.(?!\d)');
    return [
      for (final (id, kind, fields) in [
        for (final character in workspace.characters.where(
          relevance.includesCharacter,
        ))
          (
            character.id,
            MemorySourceKind.characterProfile,
            [character.summary, character.note, character.need],
          ),
        for (final node in worldNodeRecords.where(relevance.includesWorldNode))
          (
            node.id,
            MemorySourceKind.worldFact,
            [node.summary, node.detail, node.ruleSummary],
          ),
      ])
        for (final (index, fact) in {
          for (final field in fields)
            for (final clause in field.split(sentenceEnds))
              if (clause.trim().isNotEmpty) clause.trim(),
        }.indexed)
          StoryMemoryChunk(
            id: '${kind.name}:$id:$index',
            projectId: projectId,
            scopeId: projectId,
            kind: kind,
            content: fact,
            tier: MemoryTier.canon,
          ),
    ];
  }

  Future<void> _runLocalCheck() async {
    final workspace = _orb.workspaceStore;
    final scene = workspace.currentSceneOrNull;
    if (scene == null) return;
    final scope = _draftStore.activeProjectId;
    _flushDraftReview();
    final recent = await _readRecentSceneTexts(workspace, scene);
    if (!_isActiveScope(scope)) return;
    _flushDraftReview();
    _updateView(() {
      _localProofreadRecentSceneTexts = recent;
      _dismissedLocalFindingIds.clear();
    });
    _recomputeLocalReport(recent, switchToReview: true);
    _openWorkbenchPanel(WorkbenchToolPanel.revision);
  }

  void _recomputeLocalReport(
    List<String> recentSceneTexts, {
    required bool switchToReview,
  }) {
    final scope = _draftStore.activeProjectId;
    final workspace = _orb.workspaceStore;
    final scene = workspace.currentSceneOrNull;
    final canonMemories = scene == null
        ? const <StoryMemoryChunk>[]
        : _canonMemories(workspace, scene, _draftController.text);
    final report = ref
        .read(localFastProofreaderProvider)
        .check(
          sceneScopeId: scope,
          documentText: _draftController.text,
          recentSceneTexts: recentSceneTexts,
          canonMemories: canonMemories,
          categories: _localProofreadCategories,
          characterNames: _knownCharacterNames,
          dialogueOverrides: ref.read(dialogueSpeakerStoreProvider).overrides,
        );
    _updateView(() {
      _localProofreadReport = report;
      if (switchToReview) _showReviewRequest++;
    });
    _findingCache = null;
    _scheduleReviewDecorations();
  }

  void _changeWritingStatus(SceneRecord scene, SceneWritingStatus status) {
    final workspace = _orb.workspaceStore;
    workspace.updateSceneWritingStatus(sceneId: scene.id, status: status);
    _draftFocusNode.requestFocus();
    if (status == SceneWritingStatus.completed) {
      unawaited(
        ref
            .read(storyGenerationStoreProvider)
            .clearDownstreamReview(workspace.currentProjectId, scene.id),
      );
    }
    if (status == SceneWritingStatus.completed && _revisionToolsAvailable) {
      ref
          .read(chapterQualityEngineProvider)
          .onSceneMarkedCompleted(
            projectId: workspace.currentProjectId,
            sceneScopeId: _draftStore.activeProjectId,
            chapterKey: scene.chapterOnlyLabel,
            prose: _draftController.text,
            canonMemories: _canonMemories(
              workspace,
              scene,
              _draftController.text,
            ),
            platformTrack: _selectedPlatformTrack,
          );
    }
  }

  Future<List<String>> _readRecentSceneTexts(
    AppWorkspaceStore workspace,
    SceneRecord scene,
  ) async {
    final index = workspace.scenes.indexWhere((item) => item.id == scene.id);
    if (index <= 0) return const [];
    final previous = await _draftStore.readTextForScope(
      '${workspace.currentProjectId}::${workspace.scenes[index - 1].id}',
    );
    return previous.trim().isEmpty ? const [] : [previous];
  }

  Future<void> _triggerChapterRating() async {
    final workspace = _orb.workspaceStore;
    final scene = workspace.currentSceneOrNull;
    if (scene == null) return;
    if (_draftController.text.trim().isEmpty) {
      _showWorkbenchMessage('请先写入正文再评分。');
      return;
    }
    final scope = _draftStore.activeProjectId;
    final recent = await _readRecentSceneTexts(workspace, scene);
    if (!_isActiveScope(scope)) return;
    final text = _draftController.text;
    if (text.trim().isEmpty) {
      _showWorkbenchMessage('请先写入正文再评分。');
      return;
    }
    _flushDraftReview();
    _chapterQualityEngine.enqueueEvaluation(
      projectId: workspace.currentProjectId,
      sceneScopeId: scope,
      chapterKey: scene.chapterOnlyLabel,
      prose: text,
      recentSceneTexts: recent,
      canonMemories: _canonMemories(workspace, scene, text),
      platformTrack: _selectedPlatformTrack,
      force: true,
    );
  }

  Future<void> _refreshStoryContext() async {
    final ui = _storyContextUi;
    final request = ++ui.requestVersion;
    final workspace = _orb.workspaceStore;
    final scene = workspace.currentSceneOrNull;
    if (scene == null) {
      if (_storyContext != null || ui.isLoading || ui.error != null) {
        _updateView(() {
          _storyContext = null;
          _foreshadowingCache = null;
          ui.isLoading = false;
          ui.error = null;
        });
      }
      return;
    }
    final scope = _draftStore.activeProjectId;
    final projectId = workspace.currentProjectId;
    final registry = ref.read(serviceRegistryProvider);
    final service = ref.read(storyContextIndexServiceProvider);
    if (!ui.isLoading || ui.error != null) {
      _updateView(() {
        ui.isLoading = true;
        ui.error = null;
      });
    }
    try {
      final loading = _loadStorySources(projectId);
      final sources = await loading;
      if (!_isActiveScope(scope) ||
          request != ui.requestVersion ||
          !identical(_storySources, loading) ||
          workspace.currentSceneOrNull?.id != scene.id) {
        return;
      }
      final arc = registry.isRegistered<StoryArcStore>()
          ? ref.read(storyArcStoreProvider).snapshot
          : null;
      final scenes = workspace.scenes;
      final committedProps =
          registry.isRegistered<GenerationLedgerSqliteStore>()
          ? registry
                .resolve<GenerationLedgerSqliteStore>()
                .loadCommittedContinuityLedger(
                  projectId: projectId,
                  sourceSceneIds: [
                    for (final item in scenes.takeWhile(
                      (item) => item.id != scene.id,
                    ))
                      item.id,
                    scene.id,
                  ],
                )
          : const <Map<String, Object?>>[];
      final next = service.buildPointInTimeContext(
        orderedScenes: scenes,
        targetSceneId: scene.id,
        characters: workspace.characters,
        relations: sources.relations,
        worldNodes: workspace.worldNodes,
        committedPropsUpToScene: [
          for (final prop in committedProps)
            NarrativeContinuityLedgerEntry(
              entityId: prop['entityId'] as String,
              aliases: List<String>.from(prop['aliases'] as List),
              holder: prop['holder'] as String,
              location: prop['location'] as String? ?? '',
              status: prop['status'] as String,
              sourceSceneId: prop['sourceSceneId'] as String,
            ),
        ],
        committedMemoriesUpToScene: const [],
        foreshadowings: arc?.projectId == projectId
            ? arc!.narrativeArcState.pendingForeshadowing
            : const [],
        priorSummaries: sources.summaries,
        currentSceneText: _draftController.text,
      );
      _updateView(() {
        _storyContext = next;
        ui.isLoading = false;
        ui.error = null;
        _refreshForeshadowingHints();
      });
    } catch (error) {
      if (_isActiveScope(scope) && request == ui.requestVersion) {
        _updateView(() {
          _storyContext = null;
          _foreshadowingCache = null;
          ui.isLoading = false;
          ui.error = '$error';
        });
        _showWorkbenchMessage('故事上下文读取失败：$error');
      }
    }
  }

  void _retryStoryContextDrawer(String? previousScopeId) {
    _storySources = null;
    if (previousScopeId != null) {
      _previousSceneTails.remove(previousScopeId);
    }
    final ui = _storyContextUi;
    ui.error = null;
    ui.isLoading = true;
    _updateView(() {});
    unawaited(_refreshStoryContext());
  }

  Future<
    ({List<ChapterSummary> summaries, List<CharacterRelationRecord> relations})
  >
  _loadStorySources(String projectId) {
    if (_storySourcesProjectId != projectId) {
      _storySourcesProjectId = projectId;
      _storySources = null;
    }
    final registry = ref.read(serviceRegistryProvider);
    if (_storySources case final cached?) return cached;
    late final Future<
      ({
        List<ChapterSummary> summaries,
        List<CharacterRelationRecord> relations,
      })
    >
    loading;
    loading =
        (
          registry.isRegistered<ChapterContextBridgeService>()
              ? registry
                    .resolve<ChapterContextBridgeService>()
                    .loadChapterSummaries(projectId)
              : Future.value(const <ChapterSummary>[]),
          registry.isRegistered<CharacterRelationStorage>()
              ? registry.resolve<CharacterRelationStorage>().loadByProject(
                  projectId,
                )
              : Future.value(const <CharacterRelationRecord>[]),
        ).wait.then(
          (sources) => (summaries: sources.$1, relations: sources.$2),
          onError: (Object error, StackTrace stackTrace) {
            if (identical(_storySources, loading)) _storySources = null;
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    return _storySources = loading;
  }

  void _toggleStoryContext() {
    if (_orb.activeToolPanel == WorkbenchToolPanel.resources) {
      _closeRightDrawer();
    } else {
      _openStoryContext();
    }
  }

  void _openStoryContext([String? focusedEntityId]) {
    _dismissEntityHover();
    _updateView(() {
      _focusedStoryEntityId = focusedEntityId;
      if (focusedEntityId != null) _storyFocusRequest++;
    });
    _openWorkbenchPanel(WorkbenchToolPanel.resources);
    if (_revisionToolsAvailable) {
      _storySources = null;
      unawaited(_refreshStoryContext());
    }
  }

  void _refreshForeshadowingHints() {
    final data = _storyContext;
    if (data == null) return;
    final scope = _activeDraftScopeId;
    if (_dismissedForeshadowingScopes.contains(scope)) return;
    final text = _draftController.text;
    final key = (scope, text, data);
    if (_foreshadowingCache?.key == key) return;
    final hints = ref
        .read(storyContextIndexServiceProvider)
        .detectForeshadowingTriggers(currentText: text, context: data);
    _foreshadowingCache = (key: key, hints: hints);
  }

  void _handleEntityHover(EditorHoverHit? hit) {
    _hoverExitTimer?.cancel();
    final data = _storyContext;
    if (hit == null ||
        data == null ||
        (_orb.settingsStore.snapshot.hoverCardRequiresAlt &&
            !HardwareKeyboard.instance.isAltPressed)) {
      if (_hoverMatch != null && !_pointerInHoverCard) {
        _hoverExitTimer = Timer(
          AppDesignTokens.durationNormal,
          _dismissEntityHover,
        );
      }
      return;
    }
    final match = ref
        .read(storyContextIndexServiceProvider)
        .findEntityHitAtOffset(
          text: _draftController.text,
          offset: hit.offset,
          context: data,
        );
    if (match == null) {
      _dismissEntityHover();
      return;
    }
    final palette = desktopPalette(context);
    _updateView(() => _hoverMatch = match);
    _draftController.setLayerDecorations(DecorationLayer.entityHover, [
      TextDecorationSpan(
        id: match.card.id,
        layer: DecorationLayer.entityHover,
        start: match.startOffset,
        end: match.endOffset,
        style: TextStyle(
          backgroundColor: palette.info.withValues(
            alpha: AppDesignTokens.shadowMdAlpha,
          ),
        ),
      ),
    ]);
  }

  void _dismissEntityHover() {
    _hoverExitTimer?.cancel();
    _pointerInHoverCard = false;
    if (_hoverMatch == null) return;
    _updateView(() => _hoverMatch = null);
    _draftController.clearLayer(DecorationLayer.entityHover);
  }
}

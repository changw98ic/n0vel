part of 'workbench_shell_page.dart';

enum _DraftRecovery { retry, discard }

extension _WorkbenchShellActions on _WorkbenchShellPageState {
  void _toggleChapterDrawer() {
    _orb.toggleChapterDrawer();
    if (!_orb.isChapterDrawerOpen) _draftFocusNode.requestFocus();
  }

  void _toggleDeepFocus() {
    _peekKey.currentState?.collapse();
    _orb.toggleDeepFocus();
    _draftFocusNode.requestFocus();
  }

  void _toggleToolPanel(WorkbenchToolPanel panel) {
    _orb.toggleToolPanel(panel);
    if (_orb.activeToolPanel == null) _draftFocusNode.requestFocus();
  }

  void _toggleSnapshotDrawer() {
    _orb.toggleSnapshotDrawer();
    if (!_orb.isSnapshotDrawerOpen) _draftFocusNode.requestFocus();
  }

  void _togglePluginPanel(String panelId) {
    _orb.togglePluginPanel(panelId);
    if (_orb.activePluginPanelId == null) _draftFocusNode.requestFocus();
  }

  bool _closeRightDrawer() {
    if (_orb.isSnapshotDrawerOpen) {
      _orb.closeSnapshotDrawer();
    } else if (_orb.activePluginPanelId case final panelId?) {
      _orb.togglePluginPanel(panelId);
    } else if (_orb.activeToolPanel != null) {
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
    if (_orb.isFindBarOpen) {
      _closeFindBar();
    } else if (_peekKey.currentState?.collapse() == true) {
      _draftFocusNode.requestFocus();
    } else if (_closeRightDrawer()) {
      return;
    } else if (_orb.isChapterDrawerOpen) {
      _toggleChapterDrawer();
    } else if (_orb.focusTier == FocusTier.deep) {
      _toggleDeepFocus();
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

  Future<void> _flushPendingDraft() async {
    if (_draftStore.persistenceStatus != DraftPersistenceStatus.saving) return;
    final completion = Completer<void>();
    void onStatusChanged() {
      if (!completion.isCompleted &&
          _draftStore.persistenceStatus != DraftPersistenceStatus.saving) {
        completion.complete();
      }
    }

    _draftStore.addListener(onStatusChanged);
    try {
      try {
        await _draftStore.flushPersistence();
      } catch (error) {
        // The draft store publishes its final status after its own retry.
        debugPrint('Draft storage flush failed: $error');
      }
      onStatusChanged();
      await completion.future;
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
      await _flushPendingDraft();
      if (!mounted) return false;
      if (!_isEditorDirty) return true;

      final choice = await showDialog<_DraftRecovery>(
        context: context,
        barrierLabel: '取消',
        builder: (dialogContext) => DesktopModalDialog(
          title: '正文保存失败',
          description: '最新正文仍在编辑器中。请选择是否重试保存。',
          body: const SizedBox.shrink(),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_DraftRecovery.discard),
              child: const Text('放弃离开'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_DraftRecovery.retry),
              child: const Text('重试保存'),
            ),
          ],
        ),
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
        if (await _confirmDraftNavigation() &&
            mounted &&
            _draftStore.activeProjectId == scopeId) {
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
    var title = '';
    final result = await showDialog<String>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) => DesktopModalDialog(
        title: '新建章节',
        body: _WorkbenchDialogField(
          label: '章节标题',
          child: TextField(
            key: WorkbenchShellPage.sceneTitleFieldKey,
            autofocus: true,
            onChanged: (value) => title = value.trim(),
            decoration: const InputDecoration(hintText: '输入章节标题'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(title),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    await _navigateAfterSaving(() {
      _orb.createScene(result);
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
      AppNavigator.push(context, route).then((_) {
        if (mounted) return _restoreReturnAnchor(anchor);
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
    if (versions.entries.firstOrNull?.contentHash ==
        VersionEntry.hashContent(text)) {
      _showSnapshotFeedback('当前正文与最近快照一致');
      return;
    }
    _savingManualSnapshot = true;
    try {
      await versions.captureSnapshotAndPersist(
        label: '手动恢复点',
        content: text,
        kind: VersionSnapshotKind.manual,
      );
      if (mounted) _showSnapshotFeedback('已保存恢复点');
    } catch (error) {
      if (mounted) _showSnapshotFeedback('保存恢复点失败：$error');
    } finally {
      _savingManualSnapshot = false;
    }
  }

  void _showSnapshotFeedback(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _captureBeforeReplaceAll() async {
    if (_draftOperationInProgress) {
      throw StateError('请等待当前正文操作完成');
    }
    final scopeId = _draftStore.activeProjectId;
    await _orb.versionStore.captureSnapshotAndPersist(
      label: '批量替换前恢复点',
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

  Future<void> _restoreSnapshot(VersionEntry entry) =>
      _runDraftOperation(() async {
        final scopeId = _draftStore.activeProjectId;
        final original = _draftController.text;
        if (entry.content == original) {
          _showSnapshotFeedback('正文已与此恢复点一致');
          return;
        }

        try {
          await _flushPendingDraft();
          if (!mounted || _draftStore.activeProjectId != scopeId) return;
          await _orb.versionStore.captureSnapshotAndPersist(
            label: '恢复前保护',
            content: original,
            kind: VersionSnapshotKind.restore,
            force: true,
          );
          if (!mounted || _draftStore.activeProjectId != scopeId) return;
          if (_draftController.text != original) {
            _showSnapshotFeedback('正文已变化，请重新确认恢复点');
            return;
          }
          await _draftStore.updateTextAndPersist(entry.content);
          if (!mounted || _draftStore.activeProjectId != scopeId) return;
          _showSnapshotFeedback('已恢复此版本');
          _draftFocusNode.requestFocus();
        } catch (error) {
          if (mounted) _showSnapshotFeedback('恢复版本失败：$error');
        }
      });

  Future<void> _openCommandPalette() async {
    final workspace = ref.read(appWorkspaceStoreProvider);
    final host = ref.read(workbenchPluginHostProvider);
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
        ),
        command('new-scene', '新建章节', Icons.add, _createScene, keys: 'N'),
        command('save', '保存恢复点', Icons.save_outlined, _saveSnapshot, keys: 'S'),
        command(
          'versions',
          _orb.view == WorkbenchView.compare ? '返回写作视图' : '打开版本对比与恢复点',
          Icons.history,
          _toggleSnapshotDrawer,
          keys: 'Shift+H',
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
          '切换章节资料',
          Icons.inventory_2_outlined,
          () => _toggleToolPanel(WorkbenchToolPanel.resources),
          keys: 'Shift+P',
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
          '打开设置与插件管理',
          Icons.settings_outlined,
          () => _openRoute(AppRoutes.settings),
          group: '导航',
        ),
        for (final plugin in host.activeCommandPaletteEntries(context, ref))
          WorkbenchPaletteAction(
            id: plugin.id,
            title: plugin.title,
            subtitle: plugin.subtitle,
            group: '插件',
            icon: plugin.icon,
            onSelect: () => _navigateAfterSaving(plugin.onExecute),
          ),
        for (final panel in host.activeWorkbenchPanels())
          command(
            'panel/${panel.id}',
            '在右侧打开${panel.label}',
            panel.icon,
            () => _togglePluginPanel(panel.id),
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
      return;
    }
    final controller = _draftController;
    if (controller.text != pendingAnchor.expectedText) {
      return;
    }
    final clampedSelection = clampWorkbenchEditorSelection(
      pendingAnchor.selection,
      controller.text.length,
    );
    controller.selection = clampedSelection;
    _lastEditorSelection = clampedSelection;
    if (_editorScrollController.hasClients) {
      final maxOffset = _editorScrollController.position.maxScrollExtent;
      final targetOffset = pendingAnchor.scrollOffset
          .clamp(0.0, maxOffset)
          .toDouble();
      _editorScrollController.jumpTo(targetOffset);
    }
    _draftFocusNode.requestFocus();
    _pendingReturnAnchor = null;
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

  Future<void> _editSelectionPrompt(int index) async {
    final current = _orb.aiSelections[index];
    final controller = TextEditingController(text: current.prompt);
    final nextPrompt = await showDialog<String>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) {
        return DesktopModalDialog(
          title: '编辑该段修改意图',
          width: 520,
          body: TextField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(hintText: '输入这段的单独修改要求'),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
    if (nextPrompt == null || nextPrompt.isEmpty) {
      return;
    }
    _orb.updateSelectionPrompt(index, nextPrompt);
  }

  void _removeSelection(int index) {
    _orb.removeSelection(index);
  }

  Future<void> _showMessageDialog({
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      barrierLabel: '关闭',
      builder: (dialogContext) {
        return DesktopModalDialog(
          title: title,
          width: 460,
          body: Text(message),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('返回正文'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showOverlappingSelectionsDialog() async {
    await _showMessageDialog(
      title: '多处选区重叠',
      message: '当前请求未发出。请取消或合并重叠选区后再继续生成改写建议。',
    );
  }

  Future<void> _generateAiSuggestion() async {
    final prompt = _aiPromptController.text.trim();
    final scopeId = _draftStore.activeProjectId;
    final text = _draftController.text;
    try {
      final command = await _orb.prepareAiGeneration(prompt);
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
            message: '当前章节仍可继续编辑；需要 AI 候选稿时，请先连接可用的模型服务并处理配置异常。',
          );
        case ShowAiOverlappingSelections():
          await _showOverlappingSelectionsDialog();
        case ShowAiSceneRunResult(:final snapshot):
          final presentation = snapshot.candidatePresentation;
          await _showMessageDialog(
            title: presentation.headline.isEmpty
                ? '本场生成未完成'
                : presentation.headline,
            message: presentation.message.isEmpty
                ? '章节生成流水线没有产出可验证候选，请在运行记录中查看详情后重试。'
                : presentation.message,
          );
        case ShowAiReview():
          await showAiReviewDialog(
            context: context,
            reviewTitle: command.reviewTitle,
            historyPrompt: command.historyPrompt,
            blocks: command.blocks,
            metadata: command.metadata,
            continueMode: command.continueMode,
            clearSelectionsOnAccept: command.clearSelectionsOnAccept,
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

  Future<void> _replayAiHistory(AiHistoryEntry entry) async {
    final scopeId = _draftStore.activeProjectId;
    final text = _draftController.text;
    _aiPromptController.text = entry.prompt;
    _aiPromptController.selection = TextSelection.collapsed(
      offset: entry.prompt.length,
    );
    try {
      final command = await _orb.prepareAiReplay(entry);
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
        case ShowAiReplayReview():
          await showAiReviewDialog(
            context: context,
            reviewTitle: command.reviewTitle,
            historyPrompt: command.historyPrompt,
            blocks: command.blocks,
            metadata: command.metadata,
            continueMode: command.continueMode,
            clearSelectionsOnAccept: false,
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
}

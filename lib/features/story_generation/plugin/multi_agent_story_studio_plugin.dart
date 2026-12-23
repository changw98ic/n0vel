import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../../workbench/domain/workbench_orchestrator.dart';
import '../../workbench/presentation/workbench_candidate_panel.dart';
import '../../workbench/presentation/workbench_shell_page.dart';
import '../presentation/chapter_batch_dialog.dart';

final multiAgentStoryStudioProvider = Provider(
  (ref) => MultiAgentStoryStudioPlugin(),
);

final multiAgentStoryStudioEnabledProvider = Provider(
  (ref) => MultiAgentStoryStudioPlugin.isEnabled(
    ref.watch(appSettingsStoreProvider),
  ),
);

class MultiAgentStoryStudioPlugin {
  static const String pluginId = 'multi_agent_story_studio';
  static const String panelId = 'multi_agent_studio';
  static const String panelLabel = 'AI 试写';

  static const panelBodyKey = ValueKey<String>('ai-story-studio-panel');
  static const runningIndicatorKey = ValueKey<String>(
    'ai-story-studio-running',
  );
  static const runningStageKey = ValueKey<String>(
    'ai-story-studio-running-stage',
  );
  static const startButtonKey = ValueKey<String>('ai-story-studio-start');
  static const cancelButtonKey = ValueKey<String>('ai-story-studio-cancel');
  static const runErrorKey = ValueKey<String>('ai-story-studio-run-error');
  static const retryButtonKey = ValueKey<String>('ai-story-studio-retry');
  static const configureButtonKey = ValueKey<String>(
    'ai-story-studio-configure',
  );
  static const errorSettingsButtonKey = ValueKey<String>(
    'ai-story-studio-error-settings',
  );

  static bool isEnabled(AppSettingsStore settings) =>
      settings.isReady &&
      settings.snapshot.enabledPluginIds.contains(pluginId) &&
      !settings.snapshot.disabledPluginIds.contains(pluginId);

  final Map<String, Object> _runningScopes = {};
  final Map<String, _StudioRetryContext> _retryContexts = {};

  _StudioRetryContext? _retryFor(String scope) => _retryContexts[scope];

  void _setRetry(String scope, _StudioRetryContext context) {
    _retryContexts[scope] = context;
  }

  void _clearRetry(String scope) {
    _retryContexts.remove(scope);
  }

  Widget? buildRecoveryBanner(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storyGenerationRunStoreProvider);
    final snapshot = store.snapshot;
    if (snapshot.status != StoryGenerationRunStatus.running ||
        store.isCurrentSceneBatchRun ||
        snapshot.phase == StoryGenerationRunPhase.cancel ||
        _runningScopes.containsKey(store.activeSceneScopeId)) {
      return null;
    }
    final detail = [
      snapshot.sceneLabel.trim(),
      snapshot.stageSummary.trim(),
    ].where((text) => text.isNotEmpty).join(' · ');
    final palette = desktopPalette(context);
    return Container(
      key: WorkbenchShellPage.runRecoveryPromptKey,
      padding: const EdgeInsets.all(AppDesignTokens.space16),
      decoration: BoxDecoration(
        color: palette.elevated,
        border: Border.all(color: palette.border),
        borderRadius: AppDesignTokens.borderRadiusLarge,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('检测到未完成的 AI 试写', style: Theme.of(context).textTheme.titleSmall),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(detail),
          ],
          const SizedBox(height: AppDesignTokens.space12),
          Wrap(
            spacing: AppDesignTokens.space8,
            runSpacing: AppDesignTokens.space8,
            children: [
              TextButton(
                key: WorkbenchShellPage.runRecoveryDiscardButtonKey,
                onPressed: () =>
                    _runAction(context, '无法丢弃试写记录', () => _discardRun(store)),
                child: const Text('丢弃'),
              ),
              FilledButton(
                key: WorkbenchShellPage.runRecoveryRetryButtonKey,
                onPressed: () =>
                    _runAction(context, '无法重新开始试写', () => _startRun(store)),
                child: const Text('重新开始'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget buildStudioPanel(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storyGenerationRunStoreProvider);
    return _MultiAgentStudioPanel(
      key: ValueKey(store.activeSceneScopeId),
      plugin: this,
      store: store,
    );
  }

  Future<void> _startRun(
    StoryGenerationRunStore store, {
    String? editedProse,
  }) async {
    final scope = store.activeSceneScopeId;
    if (_runningScopes.containsKey(scope)) return;
    final token = Object();
    _runningScopes[scope] = token;
    try {
      if (editedProse != null) {
        await store.beginEditedCandidateRevision(editedProse);
      }
      if (store.activeSceneScopeId == scope) await store.runCurrentScene();
    } finally {
      if (identical(_runningScopes[scope], token)) _runningScopes.remove(scope);
    }
  }

  Future<void> _cancelRun(StoryGenerationRunStore store) async {
    final scope = store.activeSceneScopeId;
    final token = _runningScopes[scope];
    if (token == null ||
        store.snapshot.status != StoryGenerationRunStatus.running) {
      return;
    }
    if (await store.cancelCurrentRun() &&
        identical(_runningScopes[scope], token)) {
      _runningScopes.remove(scope);
    }
  }

  Future<void> _discardRun(StoryGenerationRunStore store) async {
    if (await store.cancelCurrentRun()) return;
    // Older snapshots can represent a running scene without a lifecycle ID.
    final transition = await store.transitionCurrentPhase(
      StoryGenerationRunPhase.cancel,
    );
    if (!transition.accepted) throw StateError(transition.message);
  }

  Future<void> _runAction(
    BuildContext context,
    String errorMessage,
    Future<void> Function() action, {
    ValueChanged<String>? onError,
  }) async {
    try {
      await action();
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
      final detail = error is StateError ? error.message : error.toString();
      final message = '$errorMessage：$detail';
      if (onError != null) {
        onError(message);
      } else if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }
}

class _MultiAgentStudioPanel extends ConsumerStatefulWidget {
  const _MultiAgentStudioPanel({
    required super.key,
    required this.plugin,
    required this.store,
  });

  final MultiAgentStoryStudioPlugin plugin;
  final StoryGenerationRunStore store;

  @override
  ConsumerState<_MultiAgentStudioPanel> createState() =>
      _MultiAgentStudioPanelState();
}

enum _StudioRetryKind { start, cancel }

class _StudioRetryContext {
  const _StudioRetryContext({
    required this.kind,
    this.editedProse,
    this.errorMessage = '无法启动试写',
  });

  final _StudioRetryKind kind;
  final String? editedProse;
  final String errorMessage;
}

bool _hasBlockedRunStatus(StoryGenerationRunStatus status) => switch (status) {
  StoryGenerationRunStatus.preliminaryReviewBlocked ||
  StoryGenerationRunStatus.finalReviewBlocked ||
  StoryGenerationRunStatus.qualityBlocked ||
  StoryGenerationRunStatus.budgetBlocked ||
  StoryGenerationRunStatus.conflict ||
  StoryGenerationRunStatus.failed => true,
  _ => false,
};

class _MultiAgentStudioPanelState
    extends ConsumerState<_MultiAgentStudioPanel> {
  static const _idleFeedback = WorkbenchCandidateActionFeedback(
    state: WorkbenchCandidateActionState.idle,
  );

  WorkbenchCandidateActionFeedback _actionFeedback = _idleFeedback;
  String _candidateFeedbackIdentity = '';
  bool _startPending = false;
  bool _cancelPending = false;
  String? _runError;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_handleStoreChanged);
    _candidateFeedbackIdentity = _feedbackIdentity(widget.store.snapshot);
    _clearSettledRetry();
  }

  @override
  void didUpdateWidget(covariant _MultiAgentStudioPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeListener(_handleStoreChanged);
      widget.store.addListener(_handleStoreChanged);
      _candidateFeedbackIdentity = _feedbackIdentity(widget.store.snapshot);
      _actionFeedback = _idleFeedback;
      return;
    }
    final nextIdentity = _feedbackIdentity(widget.store.snapshot);
    if (nextIdentity != _candidateFeedbackIdentity) {
      _candidateFeedbackIdentity = nextIdentity;
      _actionFeedback = _idleFeedback;
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreChanged);
    super.dispose();
  }

  static String _feedbackIdentity(StoryGenerationRunSnapshot snapshot) =>
      '${snapshot.runId}:${snapshot.candidateRevision}:${snapshot.candidateHash}';

  void _clearSettledRetry() {
    final scope = widget.store.activeSceneScopeId;
    final retry = widget.plugin._retryFor(scope);
    if (retry != null && _shouldClearRetry(retry)) {
      widget.plugin._clearRetry(scope);
    }
  }

  bool _shouldClearRetry(_StudioRetryContext retry) {
    if (retry.kind == _StudioRetryKind.cancel) return !_isCurrentRunActive;
    return switch (widget.store.snapshot.status) {
      StoryGenerationRunStatus.idle ||
      StoryGenerationRunStatus.completed ||
      StoryGenerationRunStatus.cancelled => true,
      _ => false,
    };
  }

  void _handleStoreChanged() {
    if (!mounted) return;
    final scope = widget.store.activeSceneScopeId;
    final retry = widget.plugin._retryFor(scope);
    if (retry == null || !_shouldClearRetry(retry)) return;
    setState(() {
      widget.plugin._clearRetry(scope);
      if (retry.kind == _StudioRetryKind.cancel) _runError = null;
    });
  }

  bool get _isCurrentRunActive {
    final store = widget.store;
    return store.snapshot.status == StoryGenerationRunStatus.running &&
        widget.plugin._runningScopes.containsKey(store.activeSceneScopeId);
  }

  bool _canStartRun() {
    final settings = ref.read(appSettingsStoreProvider);
    final workspace = ref.read(appWorkspaceStoreProvider);
    final store = widget.store;
    return workspace.currentSceneOrNull != null &&
        settings.hasAnyReadyConfiguration &&
        !settings.hasPersistenceIssue &&
        !store.isBatchRunning &&
        !_actionFeedback.isBusy &&
        !_startPending &&
        !_cancelPending;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final settings = ref.watch(appSettingsStoreProvider);
    ref.watch(appWorkspaceStoreProvider);
    final store = widget.store;
    final plugin = widget.plugin;
    final snapshot = store.snapshot;
    final candidate = snapshot.candidatePresentation;
    if (store.isCurrentSceneBatchRun &&
        (store.isBatchRunning || store.batchJob?.canResume == true)) {
      return OutlinedButton(
        onPressed: () => showChapterBatchDialog(context),
        child: const Text('查看批量生成进度'),
      );
    }
    final isRunning =
        snapshot.status == StoryGenerationRunStatus.running &&
        plugin._runningScopes.containsKey(store.activeSceneScopeId);
    final canStart = _canStartRun();
    final retry = plugin._retryFor(store.activeSceneScopeId);
    final retryKind = retry?.kind;
    final startRetry = retryKind == _StudioRetryKind.start ? retry : null;
    final hasBlockedStatus = _hasBlockedRunStatus(snapshot.status);
    final snapshotError =
        !isRunning && hasBlockedStatus && snapshot.errorDetail.trim().isNotEmpty
        ? snapshot.errorDetail.trim()
        : null;
    final cancelErrorVisible =
        retryKind == _StudioRetryKind.cancel && isRunning && _runError != null;
    final startErrorVisible =
        retryKind == _StudioRetryKind.start && _runError != null;
    final visibleError =
        (cancelErrorVisible || startErrorVisible ? _runError : null) ??
        snapshotError;
    final showCancelRetry = cancelErrorVisible;
    final showRetry =
        visibleError != null && (showCancelRetry ? isRunning : canStart);
    final startBusy = _startPending && !_cancelPending;
    final stageSummary = snapshot.stageSummary.trim();

    return SingleChildScrollView(
      key: MultiAgentStoryStudioPlugin.panelBodyKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            snapshot.headline,
            style: theme.textTheme.titleMedium?.copyWith(
              color: palette.foregroundPrimary,
            ),
          ),
          if (stageSummary.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(
              snapshot.stageSummary,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
              ),
            ),
          ],
          if (snapshot.summary.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(
              snapshot.summary,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
              ),
            ),
          ],
          if (!settings.hasAnyReadyConfiguration ||
              settings.hasPersistenceIssue) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppDesignTokens.space8,
              runSpacing: AppDesignTokens.space4,
              children: [
                Text(
                  !settings.hasAnyReadyConfiguration
                      ? '请先配置可用的模型服务。'
                      : '模型配置尚未保存成功，请先完成设置。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.secondaryText,
                  ),
                ),
                TextButton(
                  key: MultiAgentStoryStudioPlugin.configureButtonKey,
                  onPressed: () => _openSettings(context),
                  child: const Text('打开设置'),
                ),
              ],
            ),
          ],
          if (visibleError != null) ...[
            const SizedBox(height: AppDesignTokens.space8),
            Container(
              key: MultiAgentStoryStudioPlugin.runErrorKey,
              width: double.infinity,
              padding: const EdgeInsets.all(AppDesignTokens.space12),
              decoration: BoxDecoration(
                color: palette.danger.withValues(alpha: 0.08),
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(
                  color: palette.danger.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    visibleError,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.danger,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                  Wrap(
                    spacing: AppDesignTokens.space8,
                    runSpacing: AppDesignTokens.space4,
                    children: [
                      if (showRetry)
                        TextButton(
                          key: MultiAgentStoryStudioPlugin.retryButtonKey,
                          onPressed: showCancelRetry
                              ? (_cancelPending ? null : _cancelRun)
                              : (_startPending || _cancelPending)
                              ? null
                              : () => _startRun(
                                  editedProse: startRetry?.editedProse,
                                  errorMessage:
                                      startRetry?.errorMessage ?? '无法启动试写',
                                ),
                          child: const Text('重试'),
                        ),
                      TextButton(
                        key: MultiAgentStoryStudioPlugin.errorSettingsButtonKey,
                        onPressed: () => _openSettings(context),
                        child: const Text('打开设置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppDesignTokens.space12),
          if (isRunning) ...[
            Container(
              key: MultiAgentStoryStudioPlugin.runningIndicatorKey,
              width: double.infinity,
              padding: const EdgeInsets.all(AppDesignTokens.space12),
              decoration: BoxDecoration(
                color: palette.subtle,
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(color: palette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: AppDesignTokens.iconSmall,
                        height: AppDesignTokens.iconSmall,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.primary,
                        ),
                      ),
                      const SizedBox(width: AppDesignTokens.space8),
                      Expanded(
                        child: Text(
                          '当前阶段：${stageSummary.isEmpty ? 'AI 试写进行中' : stageSummary}',
                          key: MultiAgentStoryStudioPlugin.runningStageKey,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: palette.foregroundPrimary,
                            fontWeight: AppDesignTokens.weightSemibold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppDesignTokens.radiusFull,
                    ),
                    child: LinearProgressIndicator(
                      minHeight: 4,
                      color: palette.primary,
                      backgroundColor: palette.border,
                    ),
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                  Text(
                    'AI 试写可能需要几十秒，完成后会显示候选稿供你审阅。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppDesignTokens.space8),
            OutlinedButton.icon(
              key: MultiAgentStoryStudioPlugin.cancelButtonKey,
              onPressed: _cancelPending ? null : _cancelRun,
              icon: _cancelPending
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.secondaryText,
                      ),
                    )
                  : const Icon(
                      Icons.stop_circle_outlined,
                      size: AppDesignTokens.iconSmall,
                    ),
              label: Text(_cancelPending ? '正在取消…' : '取消试写'),
            ),
          ] else
            _buildStartButton(
              canStart: canStart,
              startBusy: startBusy,
              candidateCanAccept: candidate.canAccept,
            ),

          if (candidate.state !=
              StoryGenerationCandidatePresentationState.none) ...[
            const SizedBox(height: AppDesignTokens.space12),
            WorkbenchCandidatePanel(
              presentation: candidate,
              actionFeedback: _actionFeedback,
              onAccept: () => _resolveCandidate(
                WorkbenchCandidateActionState.accepting,
                '无法采纳候选稿',
                () async {
                  await store.acceptCurrentCandidate();
                },
              ),
              onReject: () => _resolveCandidate(
                WorkbenchCandidateActionState.rejecting,
                '无法拒绝候选稿',
                () async {
                  if (!await store.rejectCurrentCandidate()) {
                    throw StateError('候选稿已不可用。');
                  }
                },
              ),
              onEdit: candidate.canAccept ? _editCandidate : null,
              editEnabled: canStart,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStartButton({
    required bool canStart,
    required bool startBusy,
    required bool candidateCanAccept,
  }) {
    final palette = desktopPalette(context);
    final Widget icon = startBusy
        ? SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: palette.secondaryText,
            ),
          )
        : const Icon(Icons.play_arrow, size: AppDesignTokens.iconMedium);
    final Widget label = Text(
      startBusy ? '正在启动…' : (candidateCanAccept ? '重新试写' : '启动 AI 试写'),
    );
    final VoidCallback? onPressed = canStart ? _startRun : null;
    if (candidateCanAccept) {
      return OutlinedButton.icon(
        key: MultiAgentStoryStudioPlugin.startButtonKey,
        onPressed: onPressed,
        icon: icon,
        label: label,
      );
    }
    return FilledButton.icon(
      key: MultiAgentStoryStudioPlugin.startButtonKey,
      onPressed: onPressed,
      icon: icon,
      label: label,
    );
  }

  void _openSettings(BuildContext context) {
    AppNavigator.push(context, AppRoutes.settings);
  }

  Future<void> _startRun({
    String? editedProse,
    String errorMessage = '无法启动试写',
  }) async {
    if (!_canStartRun()) return;
    final scope = widget.store.activeSceneScopeId;
    setState(() {
      _startPending = true;
      _runError = null;
      widget.plugin._setRetry(
        scope,
        _StudioRetryContext(
          kind: _StudioRetryKind.start,
          editedProse: editedProse,
          errorMessage: errorMessage,
        ),
      );
    });
    await widget.plugin._runAction(
      context,
      errorMessage,
      () => widget.plugin._startRun(widget.store, editedProse: editedProse),
      onError: (message) {
        if (mounted) setState(() => _runError = message);
      },
    );
    if (!mounted) return;
    final snapshot = widget.store.snapshot;
    final failedSnapshot =
        _hasBlockedRunStatus(snapshot.status) &&
        snapshot.errorDetail.trim().isNotEmpty;
    setState(() {
      _startPending = false;
      if (_runError == null && !failedSnapshot) {
        widget.plugin._clearRetry(scope);
      }
    });
  }

  Future<void> _cancelRun() async {
    if (_cancelPending || !_isCurrentRunActive) return;
    final scope = widget.store.activeSceneScopeId;
    setState(() {
      _cancelPending = true;
      _runError = null;
      widget.plugin._setRetry(
        scope,
        const _StudioRetryContext(kind: _StudioRetryKind.cancel),
      );
    });
    await widget.plugin._runAction(
      context,
      '无法取消试写',
      () => widget.plugin._cancelRun(widget.store),
      onError: (message) {
        if (mounted) setState(() => _runError = message);
      },
    );
    if (!mounted) return;
    setState(() {
      _cancelPending = false;
      final retry = widget.plugin._retryFor(scope);
      if (_runError == null && retry?.kind == _StudioRetryKind.cancel) {
        widget.plugin._clearRetry(scope);
      }
    });
  }

  Future<void> _editCandidate() async {
    final store = widget.store;
    final scope = store.activeSceneScopeId;
    final candidate = store.snapshot;
    var prose = candidate.candidateProse;
    final edited = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => DesktopModalDialog(
          title: '修改候选稿并重新复审',
          width: 720,
          body: TextFormField(
            initialValue: prose,
            autofocus: true,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(labelText: '候选稿正文'),
            onChanged: (value) => update(() => prose = value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed:
                  prose.trim().isEmpty ||
                      prose.replaceAll('\r\n', '\n').trim() ==
                          candidate.candidateProse
                              .replaceAll('\r\n', '\n')
                              .trim()
                  ? null
                  : () => Navigator.of(dialogContext).pop(prose),
              child: const Text('提交复审'),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        edited == null ||
        store.activeSceneScopeId != scope ||
        store.snapshot.candidateHash != candidate.candidateHash) {
      return;
    }
    await _startRun(editedProse: edited, errorMessage: '无法提交候选稿复审');
  }

  Future<void> _resolveCandidate(
    WorkbenchCandidateActionState state,
    String errorMessage,
    Future<void> Function() action,
  ) async {
    setState(
      () => _actionFeedback = WorkbenchCandidateActionFeedback(state: state),
    );
    var feedback = _idleFeedback;
    await widget.plugin._runAction(
      context,
      errorMessage,
      action,
      onError: (message) {
        feedback = WorkbenchCandidateActionFeedback(
          state: WorkbenchCandidateActionState.failed,
          message: message,
        );
      },
    );
    if (mounted) setState(() => _actionFeedback = feedback);
  }
}

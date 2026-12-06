import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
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
  static const String panelLabel = '多 Agent 试写';

  static bool isEnabled(AppSettingsStore settings) =>
      settings.isReady &&
      settings.snapshot.enabledPluginIds.contains(pluginId) &&
      !settings.snapshot.disabledPluginIds.contains(pluginId);

  final Map<String, Object> _runningScopes = {};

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
    final snapshot = store.snapshot;
    return _MultiAgentStudioPanel(
      key: ValueKey((
        store.activeSceneScopeId,
        snapshot.runId,
        snapshot.candidateRevision,
      )),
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

class _MultiAgentStudioPanelState
    extends ConsumerState<_MultiAgentStudioPanel> {
  static const _idleFeedback = WorkbenchCandidateActionFeedback(
    state: WorkbenchCandidateActionState.idle,
  );

  WorkbenchCandidateActionFeedback _actionFeedback = _idleFeedback;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsStoreProvider);
    final workspace = ref.watch(appWorkspaceStoreProvider);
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
    final canStart =
        workspace.currentSceneOrNull != null &&
        settings.hasAnyReadyConfiguration &&
        !settings.hasPersistenceIssue &&
        !store.isBatchRunning &&
        !_actionFeedback.isBusy;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            snapshot.headline,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (snapshot.stageSummary.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(snapshot.stageSummary),
          ],
          if (snapshot.summary.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space4),
            Text(snapshot.summary),
          ],
          if (!settings.hasAnyReadyConfiguration) ...[
            const SizedBox(height: AppDesignTokens.space4),
            const Text('请先配置可用的模型服务。'),
          ],
          const SizedBox(height: AppDesignTokens.space12),
          if (isRunning)
            OutlinedButton(
              onPressed: () => plugin._runAction(
                context,
                '无法取消试写',
                () => plugin._cancelRun(store),
              ),
              child: const Text('取消试写'),
            )
          else
            FilledButton.icon(
              onPressed: canStart
                  ? () => plugin._runAction(
                      context,
                      '无法启动试写',
                      () => plugin._startRun(store),
                    )
                  : null,
              icon: const Icon(
                Icons.play_arrow,
                size: AppDesignTokens.iconMedium,
              ),
              label: Text(candidate.canAccept ? '重新试写' : '启动多 Agent 试写'),
            ),
          if (candidate.state !=
              StoryGenerationCandidatePresentationState.none) ...[
            const SizedBox(height: AppDesignTokens.space12),
            Material(
              color: desktopPalette(context).darkPanel,
              borderRadius: AppDesignTokens.borderRadiusLarge,
              child: WorkbenchCandidatePanel(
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
              ),
            ),
            if (candidate.canAccept)
              TextButton(
                onPressed: canStart ? _editCandidate : null,
                child: const Text('修改候选稿并重新复审'),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _editCandidate() async {
    final store = widget.store;
    final plugin = widget.plugin;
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
    await plugin._runAction(
      context,
      '无法提交候选稿复审',
      () => plugin._startRun(store, editedProse: edited),
    );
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

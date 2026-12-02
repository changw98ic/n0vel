import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/plugins/n0vel_plugin.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../../workbench/domain/workbench_orchestrator.dart';
import '../../workbench/presentation/workbench_candidate_panel.dart';
import '../../workbench/presentation/workbench_shell_page.dart';

class MultiAgentStoryStudioPlugin extends N0velPlugin {
  static const String pluginId = 'multi_agent_story_studio';
  static const String panelId = 'multi_agent_studio';
  static const String _panelLabel = '多 Agent 试写';
  static const String _commandCategory = 'ai_orchestration';

  final Map<String, Object> _runningScopes = {};

  @override
  String get id => pluginId;

  @override
  String get displayName => '多 Agent 角色扮演与试写工作室';

  @override
  String get description => '模拟角色对话，生成场景试写稿并审阅候选稿。';

  @override
  bool get defaultEnabled => false;

  @override
  List<WorkbenchPluginPanelSpec> workbenchPanels() => [
    WorkbenchPluginPanelSpec(
      id: panelId,
      label: _panelLabel,
      icon: Icons.groups_outlined,
      builder: _buildStudioPanel,
    ),
  ];

  @override
  List<WorkbenchPluginCommand> commandPaletteEntries(
    BuildContext context,
    WidgetRef ref,
  ) => [
    WorkbenchPluginCommand(
      id: '$pluginId.open_sandbox',
      title: '打开沙盒监控',
      subtitle: '查看角色模拟与对话记录',
      category: _commandCategory,
      icon: Icons.monitor_heart_outlined,
      onExecute: () => AppNavigator.push(context, AppRoutes.sandbox),
    ),
  ];

  @override
  Widget? buildWorkbenchOverlayBanner(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storyGenerationRunStoreProvider);
    final snapshot = store.snapshot;
    if (snapshot.status != StoryGenerationRunStatus.running ||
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

  Widget _buildStudioPanel(BuildContext context, WidgetRef ref) {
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

  Future<void> _startRun(StoryGenerationRunStore store) async {
    final scope = store.activeSceneScopeId;
    if (_runningScopes.containsKey(scope)) return;
    final token = Object();
    _runningScopes[scope] = token;
    try {
      await store.runCurrentScene();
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
    final isRunning =
        snapshot.status == StoryGenerationRunStatus.running &&
        plugin._runningScopes.containsKey(store.activeSceneScopeId);
    final canStart =
        workspace.currentSceneOrNull != null &&
        settings.hasAnyReadyConfiguration &&
        !settings.hasPersistenceIssue &&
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
          ],
        ],
      ),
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

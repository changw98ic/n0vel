import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/di/service_registry.dart';
import '../../../app/navigation/app_navigator.dart';
import '../../../app/plugins/n0vel_plugin.dart';
import '../../../app/state/story_generation_run_store.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../workbench/domain/workbench_orchestrator.dart';
import '../../workbench/presentation/workbench_candidate_panel.dart';
import '../../workbench/presentation/workbench_shell_page.dart';

class MultiAgentStoryStudioPlugin implements N0velPlugin {
  static const String pluginId = 'multi_agent_story_studio';
  static const String panelId = 'multi_agent_studio';
  static const String _panelLabel = '多 Agent 试写';

  final Map<String, Object> _runningScopes = {};

  @override
  String get id => pluginId;

  @override
  String get displayName => '多 Agent 角色扮演与试写工作室';

  @override
  String get description =>
      '启用 13 阶段场景生成、多角色扮演、认知与意图推演、候选审阅与沙盒监控（默认关闭以保持纯净写作体验）。';

  @override
  String get category => 'ai_orchestration';

  @override
  bool get defaultEnabled => false;

  @override
  void registerServices(ServiceRegistry registry) {
    // The app registers the shared run and simulation stores as lazy services.
  }

  @override
  void registerRoutes() {
    // AppRoutes.sandbox is shared with the existing sandbox entry points.
  }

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
      category: category,
      icon: Icons.monitor_heart_outlined,
      onExecute: () => AppNavigator.push(context, AppRoutes.sandbox),
    ),
    WorkbenchPluginCommand(
      id: '$pluginId.open_panel',
      title: '打开多 Agent 试写面板',
      subtitle: '启动试写并审阅候选稿',
      category: category,
      icon: Icons.groups_outlined,
      onExecute: () => showAppSheet<void>(
        context: context,
        title: _panelLabel,
        child: Consumer(
          builder: (context, ref, _) {
            final route = ModalRoute.of(context)!;
            ref.listen(
              workbenchPluginHostProvider.select(
                (host) => host.isEnabled(pluginId),
              ),
              (_, enabled) {
                if (!enabled && route.isActive) {
                  route.navigator!.removeRoute(route);
                }
              },
            );
            return _buildStudioPanel(context, ref);
          },
        ),
      ),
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
    return Card(
      key: WorkbenchShellPage.runRecoveryPromptKey,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '检测到未完成的 AI 试写',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (detail.isNotEmpty) Text(detail),
            Wrap(
              spacing: 8,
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
      ),
    );
  }

  Widget _buildStudioPanel(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsStoreProvider);
    final workspace = ref.watch(appWorkspaceStoreProvider);
    final store = ref.watch(storyGenerationRunStoreProvider);
    final snapshot = store.snapshot;
    final candidate = snapshot.candidatePresentation;
    final isRunning =
        snapshot.status == StoryGenerationRunStatus.running &&
        _runningScopes.containsKey(store.activeSceneScopeId);
    final canStart =
        workspace.currentSceneOrNull != null &&
        settings.hasAnyReadyConfiguration &&
        !settings.hasPersistenceIssue;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            snapshot.headline,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (snapshot.stageSummary.isNotEmpty) Text(snapshot.stageSummary),
          if (snapshot.summary.isNotEmpty) Text(snapshot.summary),
          if (!settings.hasAnyReadyConfiguration) const Text('请先配置可用的模型服务。'),
          const SizedBox(height: 12),
          if (isRunning)
            OutlinedButton(
              onPressed: () =>
                  _runAction(context, '无法取消试写', () => _cancelRun(store)),
              child: const Text('取消试写'),
            )
          else
            FilledButton.icon(
              onPressed: canStart
                  ? () => _runAction(context, '无法启动试写', () => _startRun(store))
                  : null,
              icon: const Icon(Icons.play_arrow),
              label: Text(candidate.canAccept ? '重新试写' : '启动多 Agent 试写'),
            ),
          if (candidate.state !=
              StoryGenerationCandidatePresentationState.none) ...[
            const SizedBox(height: 12),
            Container(
              decoration: darkAiPanelDecoration(context),
              padding: const EdgeInsets.all(12),
              child: WorkbenchCandidatePanel(
                presentation: candidate,
                actionFeedback: const WorkbenchCandidateActionFeedback(
                  state: WorkbenchCandidateActionState.idle,
                ),
                onAccept: () => _runAction(context, '无法采纳候选稿', () async {
                  await store.acceptCurrentCandidate();
                }),
                onReject: () => _runAction(context, '无法拒绝候选稿', () async {
                  if (!await store.rejectCurrentCandidate()) {
                    throw StateError('候选稿已不可用。');
                  }
                }),
              ),
            ),
          ],
        ],
      ),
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
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stackTrace),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage)));
      }
    }
  }
}

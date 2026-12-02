import 'package:flutter/material.dart';

import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_scene_context_store.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import 'workbench_ai_revision_helpers.dart';
import 'workbench_shell_page.dart';

part 'workbench_tool_window_ai_panel.dart';

class ToolWindowPanel extends StatelessWidget {
  const ToolWindowPanel({
    required this.activePanel,
    required this.sceneContext,
    required this.uiState,
    required this.settings,
    required this.settingsFeedback,
    required this.settingsHasPersistenceIssue,
    required this.canGenerateAi,
    required this.isGeneratingAi,
    required this.diagnosticReport,
    required this.aiToolMode,
    required this.historyEntries,
    required this.aiPromptController,
    required this.onRetrySecureStore,
    required this.draftText,
    required this.selectionDrafts,
    required this.onSelectAiMode,
    required this.onAddCurrentSelection,
    required this.onRemoveSelection,
    required this.onGenerateAiSuggestion,
    required this.onReplayAiHistory,
    required this.onDeleteAiHistoryEntry,
    required this.onSyncContext,
    required this.onOpenSettings,
    super.key,
  });

  final WorkbenchToolPanel activePanel;
  final AppSceneContextSnapshot sceneContext;
  final WorkbenchUiState uiState;
  final AppSettingsSnapshot settings;
  final AppSettingsFeedback settingsFeedback;
  final bool settingsHasPersistenceIssue;
  final bool canGenerateAi;
  final bool isGeneratingAi;
  final String? diagnosticReport;
  final AiToolMode aiToolMode;
  final List<AiHistoryEntry> historyEntries;
  final TextEditingController aiPromptController;
  final Future<void> Function() onRetrySecureStore;
  final String draftText;
  final List<WorkbenchAiSelectionDraft> selectionDrafts;
  final ValueChanged<AiToolMode> onSelectAiMode;
  final VoidCallback onAddCurrentSelection;
  final ValueChanged<int> onRemoveSelection;
  final VoidCallback onGenerateAiSuggestion;
  final ValueChanged<AiHistoryEntry> onReplayAiHistory;
  final ValueChanged<AiHistoryEntry> onDeleteAiHistoryEntry;
  final VoidCallback onSyncContext;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final diagnosticText = diagnosticReport;

    if (activePanel == WorkbenchToolPanel.settings) {
      return ListView(
        padding: EdgeInsets.zero,
        children: [
          Container(
            padding: const EdgeInsets.all(AppDesignTokens.space12),
            decoration: BoxDecoration(
              color: palette.elevated,
              borderRadius: AppDesignTokens.borderRadiusLarge,
              border: Border.all(color: palette.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('模型服务', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppDesignTokens.space8),
                Text(
                  settings.model.isEmpty
                      ? '尚未配置模型'
                      : '${settings.providerName} · ${settings.model}',
                  style: theme.textTheme.bodySmall,
                ),
                if (settingsFeedback.message != null &&
                    settingsFeedback.message!.trim().isNotEmpty) ...[
                  const SizedBox(height: AppDesignTokens.space8),
                  Text(
                    settingsFeedback.message!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: settingsHasPersistenceIssue
                          ? palette.danger
                          : null,
                    ),
                  ),
                ],
                const SizedBox(height: AppDesignTokens.space12),
                Wrap(
                  spacing: AppDesignTokens.space8,
                  runSpacing: AppDesignTokens.space8,
                  children: [
                    FilledButton(
                      onPressed: onOpenSettings,
                      child: const Text('打开完整设置'),
                    ),
                    TextButton(
                      key: WorkbenchShellPage.settingsRetrySecureStoreButtonKey,
                      onPressed: () => onRetrySecureStore(),
                      child: const Text('重试配置'),
                    ),
                    if (diagnosticText != null)
                      TextButton(
                        key: WorkbenchShellPage.settingsCopyDiagnosticButtonKey,
                        onPressed: () =>
                            copyDiagnosticToClipboard(context, diagnosticText),
                        child: const Text('复制诊断'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (activePanel == WorkbenchToolPanel.ai) {
      return _buildAiPanel(this, context);
    }

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (uiState == WorkbenchUiState.missingCharacterReference)
          Text(
            '出场人物需要重新确认',
            style: theme.textTheme.titleSmall?.copyWith(color: palette.danger),
          ),
        if (uiState == WorkbenchUiState.missingWorldReference)
          Text(
            '世界观资料需要重新确认',
            style: theme.textTheme.titleSmall?.copyWith(color: palette.danger),
          ),
        for (final (icon, label, summary) in [
          (Icons.people_outline, '出场人物', sceneContext.characterSummary),
          (Icons.public_outlined, '世界观', sceneContext.worldSummary),
          (Icons.summarize_outlined, '章节目标', sceneContext.sceneSummary),
        ])
          if (summary.trim().isNotEmpty) ...[
            Row(
              children: [
                Icon(
                  icon,
                  size: AppDesignTokens.iconSmall,
                  color: palette.primary,
                ),
                const SizedBox(width: AppDesignTokens.space8),
                Text(label, style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space4),
            Container(
              padding: const EdgeInsets.all(AppDesignTokens.space8),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: AppDesignTokens.borderRadiusSmall,
                border: Border.all(color: palette.border),
              ),
              child: Text(
                summary,
                style: theme.textTheme.bodySmall,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: AppDesignTokens.space12),
          ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onSyncContext,
            icon: const Icon(
              Icons.refresh_outlined,
              size: AppDesignTokens.iconSmall,
            ),
            label: const Text('刷新当前章节资料'),
          ),
        ),
      ],
    );
  }
}

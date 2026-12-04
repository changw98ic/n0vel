import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_settings_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../data/workbench_ai_controller.dart';
import 'workbench_ai_revision_helpers.dart';
import 'workbench_shell_page.dart';

part 'workbench_tool_window_ai_panel.dart';

class ToolWindowPanel extends StatelessWidget {
  const ToolWindowPanel({
    required this.activePanel,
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
    required this.onOpenSettings,
    this.aiPromptFocusNode,
    this.chatMessages = const [],
    this.chatStreamingReply = '',
    this.chatActivityStatus = '',
    this.chatActivitySteps = const [],
    this.chatError,
    this.chatFailedPrompt,
    this.openMarkCount = 0,
    this.isPiSidecarActive = false,
    this.learnedRules = const [],
    this.pendingLearningSampleCount = 0,
    this.isLearningDistilling = false,
    this.onTriggerLearningDistillation,
    this.onRemoveLearnedRule,
    this.onSendChatMessage,
    this.onClearChat,
    this.onOpenRevisionStudio,
    super.key,
  });

  final WorkbenchToolPanel activePanel;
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
  final VoidCallback onOpenSettings;
  final FocusNode? aiPromptFocusNode;
  final List<EditorialChatMessage> chatMessages;
  final String chatStreamingReply;
  final String chatActivityStatus;
  final List<String> chatActivitySteps;
  final String? chatError;
  final String? chatFailedPrompt;
  final int openMarkCount;
  final bool isPiSidecarActive;
  final List<String> learnedRules;
  final int pendingLearningSampleCount;
  final bool isLearningDistilling;
  final VoidCallback? onTriggerLearningDistillation;
  final ValueChanged<String>? onRemoveLearnedRule;
  final void Function(String? prompt, {bool enableWebSearch})?
  onSendChatMessage;
  final VoidCallback? onClearChat;
  final VoidCallback? onOpenRevisionStudio;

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
                  _activeConnectionSummary(settings),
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

    return _buildAiPanel(this, context);
  }
}

String _activeConnectionSummary(AppSettingsSnapshot settings) {
  final acpModel = settings.acpModel.trim();
  return switch (settings.aiConnectionMode) {
    AiConnectionMode.byok =>
      settings.model.isEmpty
          ? '尚未配置模型'
          : '${settings.providerName} · ${settings.model}',
    AiConnectionMode.acp =>
      '${settings.acpAgent.label} ACP · ${acpModel.isEmpty ? '默认模型' : acpModel}',
    AiConnectionMode.n0velAccountFree => 'n0vel 免费账号',
  };
}

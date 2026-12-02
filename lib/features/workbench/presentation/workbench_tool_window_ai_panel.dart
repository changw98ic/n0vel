part of 'workbench_tool_window_panel.dart';

Widget _buildAiPanel(ToolWindowPanel panel, BuildContext context) {
  final theme = Theme.of(context);
  final palette = desktopPalette(context);
  final foreground = palette.darkPanelForeground;
  final muted = palette.darkPanelMuted;
  final diagnosticText = panel.diagnosticReport;
  final warning = panel.settingsHasPersistenceIssue
      ? panel.settingsFeedback.title
      : null;
  final rewrite = panel.aiToolMode == AiToolMode.rewrite;
  final generate = panel.isGeneratingAi ? null : panel.onGenerateAiSuggestion;
  final cardDecoration = BoxDecoration(
    border: Border.all(color: palette.darkPanelBorder),
    borderRadius: AppDesignTokens.borderRadiusLarge,
  );
  final controlShape = RoundedRectangleBorder(
    borderRadius: AppDesignTokens.borderRadiusMedium,
  );
  final controlBorder = OutlineInputBorder(
    borderSide: BorderSide(color: palette.darkPanelControlBorder),
    borderRadius: AppDesignTokens.borderRadiusMedium,
  );
  final caption = theme.textTheme.labelMedium?.copyWith(color: muted);
  final body = theme.textTheme.bodySmall?.copyWith(color: foreground);

  return TextButtonTheme(
    data: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: foreground,
        disabledForegroundColor: muted.withValues(alpha: 0.5),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppDesignTokens.space8),
        SegmentedButton<AiToolMode>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            foregroundColor: foreground,
            selectedForegroundColor: palette.darkPanel,
            selectedBackgroundColor: palette.darkPanelControlFill,
            side: BorderSide(color: palette.darkPanelControlBorder),
            shape: controlShape,
          ),
          segments: const [
            ButtonSegment(
              value: AiToolMode.rewrite,
              tooltip: '改写正文',
              label: Text('改写', key: WorkbenchShellPage.aiRewriteModeButtonKey),
            ),
            ButtonSegment(
              value: AiToolMode.continueWriting,
              tooltip: '续写正文',
              label: Text(
                '续写',
                key: WorkbenchShellPage.aiContinueModeButtonKey,
              ),
            ),
          ],
          selected: {panel.aiToolMode},
          onSelectionChanged: (modes) => panel.onSelectAiMode(modes.single),
        ),
        const SizedBox(height: AppDesignTokens.space12),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: AppDesignTokens.space8),
            children: [
              Container(
                padding: const EdgeInsets.all(AppDesignTokens.space12),
                decoration: cardDecoration,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      warning ?? (panel.canGenerateAi ? 'AI 已就绪' : 'AI 暂不可用'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: warning == null
                            ? foreground
                            : palette.darkPanelDanger,
                      ),
                    ),
                    if (warning != null) ...[
                      if (panel.settingsFeedback.message
                          case final message?) ...[
                        const SizedBox(height: AppDesignTokens.space4),
                        Text(
                          message,
                          style: body?.copyWith(color: palette.darkPanelDanger),
                        ),
                      ],
                      Wrap(
                        spacing: AppDesignTokens.space4,
                        children: [
                          TextButton(
                            key: WorkbenchShellPage.aiRetrySecureStoreButtonKey,
                            onPressed: panel.onRetrySecureStore,
                            child: const Text('重试配置'),
                          ),
                          TextButton(
                            onPressed: panel.onOpenSettings,
                            child: const Text('前往设置'),
                          ),
                          if (diagnosticText != null)
                            TextButton(
                              key: WorkbenchShellPage.aiCopyDiagnosticButtonKey,
                              onPressed: () => copyDiagnosticToClipboard(
                                context,
                                diagnosticText,
                              ),
                              child: const Text('复制诊断'),
                            ),
                        ],
                      ),
                    ] else if (panel.canGenerateAi) ...[
                      if (panel.settings.model.isNotEmpty) ...[
                        const SizedBox(height: AppDesignTokens.space4),
                        Text(panel.settings.model, style: caption),
                      ],
                    ] else
                      TextButton(
                        onPressed: panel.onOpenSettings,
                        child: const Text('前往设置'),
                      ),
                  ],
                ),
              ),
              if (panel.canGenerateAi) ...[
                for (final (index, selection)
                    in panel.selectionDrafts.indexed) ...[
                  const SizedBox(height: AppDesignTokens.space8),
                  Container(
                    padding: const EdgeInsets.only(
                      left: AppDesignTokens.space12,
                      right: AppDesignTokens.space4,
                    ),
                    decoration: cardDecoration,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('片段 ${index + 1}', style: caption),
                              Text(
                                WorkbenchAiRevisionHelpers.selectionPreview(
                                  panel.draftText,
                                  TextSelection(
                                    baseOffset: selection.start,
                                    extentOffset: selection.end,
                                  ),
                                ),
                                style: body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '移除片段 ${index + 1}',
                          color: foreground,
                          onPressed: () => panel.onRemoveSelection(index),
                          icon: const Icon(
                            Icons.close,
                            size: AppDesignTokens.iconSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                for (final entry in panel.historyEntries) ...[
                  const SizedBox(height: AppDesignTokens.space8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDesignTokens.space8,
                      vertical: AppDesignTokens.space4,
                    ),
                    decoration: cardDecoration,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppDesignTokens.space8,
                          ),
                          child: Text(
                            '${entry.mode} · 第 ${entry.sequence} 次',
                            style: caption,
                          ),
                        ),
                        Tooltip(
                          message: '将提示填入输入框',
                          child: TextButton(
                            key: WorkbenchShellPage.aiHistoryPromptKey(
                              entry.sequence,
                            ),
                            onPressed: () => panel.aiPromptController.value =
                                TextEditingValue(
                                  text: entry.prompt,
                                  selection: TextSelection.collapsed(
                                    offset: entry.prompt.length,
                                  ),
                                ),
                            child: Text(entry.prompt),
                          ),
                        ),
                        Wrap(
                          children: [
                            Tooltip(
                              message: '再次执行此请求',
                              child: TextButton(
                                key:
                                    WorkbenchShellPage.aiHistoryReplayButtonKey(
                                      entry.sequence,
                                    ),
                                onPressed: panel.isGeneratingAi
                                    ? null
                                    : () => panel.onReplayAiHistory(entry),
                                child: const Text('再次执行'),
                              ),
                            ),
                            Tooltip(
                              message: '删除此历史记录',
                              child: TextButton(
                                key:
                                    WorkbenchShellPage.aiHistoryDeleteButtonKey(
                                      entry.sequence,
                                    ),
                                onPressed: () =>
                                    panel.onDeleteAiHistoryEntry(entry),
                                child: const Text('删除'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        if (rewrite)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: WorkbenchShellPage.aiAddSelectionButtonKey,
              onPressed: panel.isGeneratingAi
                  ? null
                  : panel.onAddCurrentSelection,
              icon: const Icon(Icons.playlist_add),
              label: const Text('添加当前选区'),
            ),
          ),
        if (panel.canGenerateAi) ...[
          TextField(
            key: WorkbenchShellPage.aiPromptFieldKey,
            controller: panel.aiPromptController,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => generate?.call(),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.darkPanel,
            ),
            cursorColor: palette.darkPanel,
            decoration: InputDecoration(
              hintText: rewrite ? '输入改写要求…' : '输入续写方向…',
              hintStyle: theme.textTheme.bodySmall?.copyWith(
                color: palette.darkPanel,
              ),
              border: controlBorder,
              enabledBorder: controlBorder,
              focusedBorder: controlBorder.copyWith(
                borderSide: BorderSide(color: palette.darkPanel),
              ),
              filled: true,
              fillColor: palette.darkPanelControlFill,
              isDense: true,
              contentPadding: const EdgeInsets.all(AppDesignTokens.space12),
            ),
          ),
          const SizedBox(height: AppDesignTokens.space8),
          FilledButton(
            key: WorkbenchShellPage.aiGenerateButtonKey,
            style: FilledButton.styleFrom(
              backgroundColor: palette.darkPanelControlFill,
              foregroundColor: palette.darkPanel,
              disabledForegroundColor: palette.darkPanelForeground,
              disabledBackgroundColor: palette.darkPanelBorder,
            ),
            onPressed: generate,
            child: Text(panel.isGeneratingAi ? '正在生成…' : '生成候选稿'),
          ),
        ],
      ],
    ),
  );
}

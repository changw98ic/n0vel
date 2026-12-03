part of 'workbench_tool_window_panel.dart';

Widget _buildAiPanel(ToolWindowPanel panel, BuildContext context) =>
    _EditorialAiChatPanel(panel: panel);

class _EditorialAiChatPanel extends StatefulWidget {
  const _EditorialAiChatPanel({required this.panel});

  final ToolWindowPanel panel;

  @override
  State<_EditorialAiChatPanel> createState() => _EditorialAiChatPanelState();
}

class _EditorialAiChatPanelState extends State<_EditorialAiChatPanel> {
  final ScrollController _scrollController = ScrollController();
  bool _showJumpToLatest = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void didUpdateWidget(_EditorialAiChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldCount = oldWidget.panel.chatMessages.length;
    final newCount = widget.panel.chatMessages.length;
    final errorAppeared =
        widget.panel.chatError != null &&
        widget.panel.chatError != oldWidget.panel.chatError;
    if (newCount > oldCount || errorAppeared) {
      final userJustSent =
          newCount > oldCount && widget.panel.chatMessages.last.isUser;
      if (userJustSent || !_showJumpToLatest) {
        _scrollToBottom();
      }
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final awayFromBottom = pos.maxScrollExtent - pos.pixels > 48;
    if (awayFromBottom != _showJumpToLatest) {
      setState(() => _showJumpToLatest = awayFromBottom);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final target = _scrollController.position.maxScrollExtent;
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
      if (_showJumpToLatest) {
        setState(() => _showJumpToLatest = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final panel = widget.panel;
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final foreground = palette.foregroundPrimary;
    final muted = palette.secondaryText;
    final diagnosticText = panel.diagnosticReport;
    final warning = panel.settingsHasPersistenceIssue
        ? panel.settingsFeedback.title
        : null;
    final send = panel.isGeneratingAi
        ? null
        : () => panel.onSendChatMessage?.call(null);
    final cardDecoration = BoxDecoration(
      color: palette.elevated,
      border: Border.all(color: palette.border),
      borderRadius: AppDesignTokens.borderRadiusMedium,
    );
    final controlBorder = OutlineInputBorder(
      borderSide: BorderSide(color: palette.borderStrong),
      borderRadius: AppDesignTokens.borderRadiusMedium,
    );
    final caption = theme.textTheme.labelMedium?.copyWith(color: muted);
    final body = theme.textTheme.bodySmall?.copyWith(
      color: foreground,
      height: 1.55,
    );
    const starterPrompts = [
      '核对本场人物言行与已有设定是否一致',
      '帮我看看这一段的节奏和逻辑漏洞',
      '结合当前章节，给我几条可落地的修改建议',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppDesignTokens.space8),
        if (panel.openMarkCount > 0 && panel.onOpenRevisionStudio != null) ...[
          InkWell(
            borderRadius: AppDesignTokens.borderRadiusMedium,
            onTap: panel.onOpenRevisionStudio,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDesignTokens.space12,
                vertical: AppDesignTokens.space8,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border.all(
                  color: appImpastoVermilion.withValues(alpha: 0.55),
                ),
                borderRadius: AppDesignTokens.borderRadiusMedium,
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: appImpastoVermilion,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '当前章节有 ${panel.openMarkCount} 条标注待处理',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: foreground,
                        fontWeight: AppDesignTokens.weightSemibold,
                      ),
                    ),
                  ),
                  Text(
                    '去批量修改 →',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: palette.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppDesignTokens.space8),
        ],
        Expanded(
          child: Stack(
            children: [
              ListView(
                controller: _scrollController,
                padding: const EdgeInsets.only(bottom: AppDesignTokens.space12),
                children: [
                  if (warning != null || !panel.canGenerateAi)
                    Container(
                      padding: const EdgeInsets.all(AppDesignTokens.space12),
                      decoration: cardDecoration,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            warning ?? '尚未连接 AI 模型',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: warning == null
                                  ? foreground
                                  : palette.danger,
                            ),
                          ),
                          const SizedBox(height: AppDesignTokens.space4),
                          Text(
                            warning != null
                                ? (panel.settingsFeedback.message ??
                                    _activeConnectionSummary(panel.settings))
                                : '配置 AI 后可随时在这里查设定、聊剧情、要修改建议；未配置时左侧写作、标注与本地快检均可正常使用。',
                            style: caption,
                          ),
                          const SizedBox(height: AppDesignTokens.space8),
                          Wrap(
                            spacing: AppDesignTokens.space4,
                            children: [
                              if (warning != null)
                                TextButton(
                                  key: WorkbenchShellPage
                                      .aiRetrySecureStoreButtonKey,
                                  onPressed: panel.onRetrySecureStore,
                                  child: const Text('重试配置'),
                                ),
                              FilledButton(
                                onPressed: panel.onOpenSettings,
                                child: const Text('前往配置 AI'),
                              ),
                              if (diagnosticText != null)
                                TextButton(
                                  key: WorkbenchShellPage
                                      .aiCopyDiagnosticButtonKey,
                                  onPressed: () => copyDiagnosticToClipboard(
                                    context,
                                    diagnosticText,
                                  ),
                                  child: const Text('复制诊断'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else if (panel.chatMessages.isEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(AppDesignTokens.space12),
                      decoration: cardDecoration,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 3,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: appImpastoVermilion,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '编辑搭档已就绪',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: foreground,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${_activeConnectionSummary(panel.settings)} · 随时查设定、问逻辑、聊修改思路；需要改正文时在左侧划词打标注即可批量修改。',
                            style: caption?.copyWith(height: 1.5),
                          ),
                          const SizedBox(height: AppDesignTokens.space12),
                          for (final prompt in starterPrompts) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: InkWell(
                                borderRadius:
                                    AppDesignTokens.borderRadiusMedium,
                                onTap: panel.isGeneratingAi
                                    ? null
                                    : () =>
                                        panel.onSendChatMessage?.call(prompt),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.canvas,
                                    borderRadius:
                                        AppDesignTokens.borderRadiusMedium,
                                    border: Border.all(color: palette.border),
                                  ),
                                  child: Text(prompt, style: body),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ] else ...[
                    for (final message in panel.chatMessages) ...[
                      Align(
                        alignment: message.isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(
                            bottom: AppDesignTokens.space8,
                          ),
                          padding: const EdgeInsets.all(
                            AppDesignTokens.space12,
                          ),
                          constraints: const BoxConstraints(maxWidth: 320),
                          decoration: BoxDecoration(
                            color: message.isUser
                                ? palette.surfaceInverse
                                : palette.elevated,
                            borderRadius: AppDesignTokens.borderRadiusMedium,
                            border: message.isUser
                                ? null
                                : Border.all(color: palette.border),
                          ),
                          child: SelectableText(
                            message.text,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: message.isUser
                                  ? palette.foregroundInverse
                                  : foreground,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (panel.chatError case final error?) ...[
                    const SizedBox(height: AppDesignTokens.space8),
                    Container(
                      padding: const EdgeInsets.all(AppDesignTokens.space12),
                      decoration: BoxDecoration(
                        color: palette.elevated,
                        borderRadius: AppDesignTokens.borderRadiusMedium,
                        border: Border.all(color: palette.danger),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '请求失败：$error',
                            style: body?.copyWith(color: palette.danger),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              if (panel.chatFailedPrompt case final retryPrompt?)
                                OutlinedButton(
                                  onPressed: panel.isGeneratingAi
                                      ? null
                                      : () => panel.onSendChatMessage?.call(
                                          retryPrompt,
                                        ),
                                  child: const Text('重试'),
                                ),
                              TextButton(
                                onPressed: panel.onOpenSettings,
                                child: const Text('检查 AI 配置'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              if (_showJumpToLatest)
                Positioned(
                  right: 4,
                  bottom: 8,
                  child: FilledButton.tonalIcon(
                    onPressed: _scrollToBottom,
                    icon: const Icon(Icons.arrow_downward, size: 14),
                    label: const Text('最新'),
                  ),
                ),
            ],
          ),
        ),
        if (panel.canGenerateAi) ...[
          if (panel.chatMessages.isNotEmpty && panel.onClearChat != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: panel.isGeneratingAi ? null : panel.onClearChat,
                child: const Text('清空对话'),
              ),
            ),
          TextField(
            key: WorkbenchShellPage.aiPromptFieldKey,
            controller: panel.aiPromptController,
            focusNode: panel.aiPromptFocusNode,
            minLines: 2,
            maxLines: 4,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => send?.call(),
            style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            cursorColor: palette.primary,
            decoration: InputDecoration(
              hintText: '随时问设定、聊剧情、要修改建议…',
              hintStyle: theme.textTheme.bodySmall?.copyWith(color: muted),
              border: controlBorder,
              enabledBorder: controlBorder,
              focusedBorder: controlBorder.copyWith(
                borderSide: BorderSide(color: palette.primary, width: 1.5),
              ),
              filled: true,
              fillColor: palette.elevated,
              isDense: true,
              contentPadding: const EdgeInsets.all(AppDesignTokens.space12),
            ),
          ),
          const SizedBox(height: AppDesignTokens.space8),
          FilledButton(
            key: WorkbenchShellPage.aiGenerateButtonKey,
            onPressed: send,
            child: Text(panel.isGeneratingAi ? '思考中…' : '发送'),
          ),
        ],
      ],
    );
  }
}

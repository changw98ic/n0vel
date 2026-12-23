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
  bool _showSkillsDrawer = false;
  bool _webSearchEnabled = false;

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
    final streamed =
        widget.panel.chatStreamingReply.length >
        oldWidget.panel.chatStreamingReply.length;
    final statusChanged =
        widget.panel.chatActivityStatus != oldWidget.panel.chatActivityStatus ||
        (widget.panel.isGeneratingAi && !oldWidget.panel.isGeneratingAi);
    if (newCount > oldCount || errorAppeared || streamed || statusChanged) {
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
    final send =
        panel.isGeneratingAi ||
            !panel.canGenerateAi ||
            panel.onSendChatMessage == null
        ? null
        : () => panel.onSendChatMessage!.call(
            null,
            enableWebSearch: _webSearchEnabled,
          );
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
    const starterPrompts = ['核对本场人物设定', '分析这段节奏与逻辑', '联网查证背景资料'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (panel.canGenerateAi) ...[
          const SizedBox(height: AppDesignTokens.space8),
          InkWell(
            borderRadius: AppDesignTokens.borderRadiusMedium,
            onTap: () => setState(() => _showSkillsDrawer = !_showSkillsDrawer),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDesignTokens.space12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: palette.canvas,
                border: Border.all(color: palette.border),
                borderRadius: AppDesignTokens.borderRadiusMedium,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.hub_outlined,
                    size: 14,
                    color: panel.isPiSidecarActive
                        ? palette.primary
                        : palette.tertiaryText,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_activeConnectionSummary(panel.settings)} · ${panel.learnedRules.isEmpty ? '风格学习' : '已学 ${panel.learnedRules.length} 条风格'}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.secondaryText,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    _showSkillsDrawer
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 16,
                    color: palette.tertiaryText,
                  ),
                ],
              ),
            ),
          ),
          if (_showSkillsDrawer) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: cardDecoration,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (panel.learnedRules.isEmpty)
                    Text('暂无已学习偏好', style: caption)
                  else
                    for (final rule in panel.learnedRules)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            Expanded(child: Text('· $rule', style: body)),
                            if (panel.onRemoveLearnedRule != null)
                              IconButton(
                                tooltip: '移除此偏好',
                                visualDensity: VisualDensity.compact,
                                iconSize: 14,
                                onPressed: () =>
                                    panel.onRemoveLearnedRule!(rule),
                                icon: const Icon(Icons.close),
                              ),
                          ],
                        ),
                      ),
                  if (panel.pendingLearningSampleCount > 0 &&
                      panel.onTriggerLearningDistillation != null) ...[
                    const SizedBox(height: 6),
                    OutlinedButton(
                      onPressed: panel.isLearningDistilling
                          ? null
                          : panel.onTriggerLearningDistillation,
                      child: Text(
                        panel.isLearningDistilling
                            ? '正在提炼…'
                            : '提炼偏好（${panel.pendingLearningSampleCount}）',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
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
                            warning ?? '未连接 AI',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: warning == null
                                  ? foreground
                                  : palette.danger,
                            ),
                          ),
                          if (warning != null &&
                              panel.settingsFeedback.message != null) ...[
                            const SizedBox(height: AppDesignTokens.space4),
                            Text(
                              panel.settingsFeedback.message!,
                              style: caption,
                            ),
                          ],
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
                                child: const Text('配置 AI'),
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
                  else if (panel.chatMessages.isEmpty &&
                      !panel.isGeneratingAi) ...[
                    const SizedBox(height: AppDesignTokens.space8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final prompt in starterPrompts)
                          ActionChip(
                            label: Text(
                              prompt,
                              style: theme.textTheme.labelMedium,
                            ),
                            backgroundColor: palette.elevated,
                            side: BorderSide(color: palette.border),
                            onPressed:
                                panel.isGeneratingAi ||
                                    panel.onSendChatMessage == null
                                ? null
                                : () {
                                    final enableWebSearch =
                                        _webSearchEnabled ||
                                        prompt == '联网查证背景资料';
                                    if (enableWebSearch && !_webSearchEnabled) {
                                      setState(() => _webSearchEnabled = true);
                                    }
                                    panel.onSendChatMessage!.call(
                                      prompt,
                                      enableWebSearch: enableWebSearch,
                                    );
                                  },
                          ),
                      ],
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
                    if (panel.chatStreamingReply.isNotEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(
                            bottom: AppDesignTokens.space8,
                          ),
                          padding: const EdgeInsets.all(
                            AppDesignTokens.space12,
                          ),
                          constraints: const BoxConstraints(maxWidth: 320),
                          decoration: BoxDecoration(
                            color: palette.elevated,
                            borderRadius: AppDesignTokens.borderRadiusMedium,
                            border: Border.all(
                              color: palette.primary.withValues(alpha: 0.45),
                            ),
                          ),
                          child: SelectableText(
                            panel.chatStreamingReply,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: foreground,
                              height: 1.55,
                            ),
                          ),
                        ),
                      ),
                    if (panel.isGeneratingAi)
                      _AiWorkingStatusCard(
                        status: panel.chatActivityStatus.isEmpty
                            ? '正在思考…'
                            : panel.chatActivityStatus,
                        steps: panel.chatActivitySteps,
                      ),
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
                              if (panel.chatFailedPrompt
                                  case final retryPrompt?)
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
          TextField(
            key: WorkbenchShellPage.aiPromptFieldKey,
            controller: panel.aiPromptController,
            focusNode: panel.aiPromptFocusNode,
            minLines: 2,
            maxLines: 4,
            textInputAction: TextInputAction.send,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => send?.call(),
            style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            cursorColor: palette.primary,
            decoration: InputDecoration(
              hintText: '输入问题…',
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
          Row(
            children: [
              FilterChip(
                selected: _webSearchEnabled,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  Icons.public,
                  size: 14,
                  color: _webSearchEnabled
                      ? palette.primary
                      : palette.secondaryText,
                ),
                label: Text(
                  '联网',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: _webSearchEnabled
                        ? palette.primary
                        : palette.secondaryText,
                  ),
                ),
                backgroundColor: palette.elevated,
                selectedColor: palette.subtle,
                side: BorderSide(
                  color: _webSearchEnabled ? palette.primary : palette.border,
                ),
                onSelected:
                    panel.isGeneratingAi || panel.onSendChatMessage == null
                    ? null
                    : (value) => setState(() => _webSearchEnabled = value),
              ),
              if (panel.chatMessages.isNotEmpty && panel.onClearChat != null)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDesignTokens.space8,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: panel.isGeneratingAi ? null : panel.onClearChat,
                  child: const Text('清空对话'),
                ),
              const Spacer(),
              FilledButton(
                key: WorkbenchShellPage.aiGenerateButtonKey,
                onPressed:
                    send == null || panel.aiPromptController.text.trim().isEmpty
                    ? null
                    : send,
                child: Text(
                  panel.isGeneratingAi
                      ? (panel.chatActivityStatus.isEmpty
                            ? '处理中…'
                            : panel.chatActivityStatus)
                      : '发送',
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _AiWorkingStatusCard extends StatefulWidget {
  const _AiWorkingStatusCard({required this.status, this.steps = const []});

  final String status;
  final List<String> steps;

  @override
  State<_AiWorkingStatusCard> createState() => _AiWorkingStatusCardState();
}

class _AiWorkingStatusCardState extends State<_AiWorkingStatusCard> {
  Timer? _timer;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) {
        setState(() => _ticks++);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _resolvedStatus() {
    if (widget.status == '连接模型') return '等待模型响应…';
    return widget.status;
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final elapsedSeconds = _ticks ~/ 2;
    final pulse = _ticks.isEven ? 1.0 : 0.35;
    final completedSteps = widget.steps.length > 1
        ? widget.steps.sublist(0, widget.steps.length - 1)
        : const <String>[];

    return Container(
      margin: const EdgeInsets.only(bottom: AppDesignTokens.space8),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDesignTokens.space12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: appImpastoVermilion.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final step in completedSteps)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(Icons.check, size: 12, color: palette.success),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      step,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              AnimatedOpacity(
                opacity: pulse,
                duration: const Duration(milliseconds: 350),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: appImpastoVermilion,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _resolvedStatus(),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.foregroundPrimary,
                    fontWeight: AppDesignTokens.weightMedium,
                  ),
                ),
              ),
              Text(
                '${elapsedSeconds}s',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: palette.tertiaryText,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

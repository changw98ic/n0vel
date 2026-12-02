import 'package:flutter/material.dart';

import '../../../app/logging/app_event_log.dart';
import '../../../app/logging/app_event_log_privacy.dart';
import '../../../app/state/app_ai_history_store.dart';
import '../../../app/state/app_draft_store.dart';
import '../../../app/state/app_version_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../data/workbench_ai_controller.dart';
import 'workbench_ai_diff_dialog.dart';
import 'workbench_ai_revision_helpers.dart';

class WorkbenchAiReviewDialog extends StatefulWidget {
  const WorkbenchAiReviewDialog({
    required this.reviewTitle,
    required this.blocks,
    required this.metadata,
    required this.original,
    required this.continueMode,
    required this.onAccept,
    required this.onReject,
    super.key,
  });

  final String reviewTitle;
  final List<WorkbenchAiReviewBlock> blocks;
  final AiRequestMetadata metadata;
  final String original;
  final bool continueMode;
  final Future<String?> Function(String acceptedText, List<int> indices)
  onAccept;
  final VoidCallback onReject;

  @override
  State<WorkbenchAiReviewDialog> createState() =>
      _WorkbenchAiReviewDialogState();
}

class _WorkbenchAiReviewDialogState extends State<WorkbenchAiReviewDialog> {
  late final List<bool> _included;
  bool _isSaving = false;
  String? _saveErrorMessage;

  @override
  void initState() {
    super.initState();
    _included = List<bool>.filled(widget.blocks.length, true);
  }

  Future<void> _accept() async {
    setState(() {
      _isSaving = true;
      _saveErrorMessage = null;
    });
    try {
      final acceptedText = WorkbenchAiRevisionHelpers.acceptedTextForBlocks(
        widget.original,
        widget.blocks,
        _included,
        continueMode: widget.continueMode,
      );
      final error = await widget.onAccept(acceptedText, [
        for (var i = 0; i < _included.length; i++)
          if (_included[i]) i,
      ]);
      if (mounted) setState(() => _saveErrorMessage = error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final metadata = widget.metadata;
    final keptCount = _included.where((included) => included).length;
    final prompts = <String, List<String>>{};
    for (final block in widget.blocks) {
      final prompt = block.authorPrompt.trim();
      if (prompt.isNotEmpty) {
        prompts.putIfAbsent(prompt, () => []).add(block.blockLabel);
      }
    }

    return PopScope(
      canPop: !_isSaving,
      child: DesktopModalDialog(
        title: widget.reviewTitle,
        width: 760,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_saveErrorMessage case final message?) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.danger,
                  ),
                ),
              ),
              const SizedBox(height: AppDesignTokens.space12),
            ],
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (prompts.isNotEmpty) ...[
                      Text(
                        widget.continueMode ? '续写方向' : '修改意图',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: AppDesignTokens.space4),
                      for (final MapEntry(key: prompt, value: labels)
                          in prompts.entries)
                        Text(
                          prompts.length == 1
                              ? prompt
                              : '${labels.join('、')} · $prompt',
                          style: theme.textTheme.bodyMedium,
                        ),
                      const SizedBox(height: AppDesignTokens.space12),
                    ],
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(
                        bottom: AppDesignTokens.space8,
                      ),
                      title: const Text('请求详情'),
                      textColor: palette.foregroundPrimary,
                      collapsedTextColor: palette.tertiaryText,
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      expandedAlignment: Alignment.centerLeft,
                      children: [
                        for (final detail in [
                          if (metadata.providerSummary.isNotEmpty)
                            '模型服务 · ${metadata.providerSummary}',
                          if (metadata.endpointLabel.isNotEmpty)
                            '接口 · ${metadata.endpointLabel}',
                          if (metadata.styleSummary.isNotEmpty)
                            '风格 · ${metadata.styleSummary}',
                          if (metadata.sceneSummary.isNotEmpty)
                            '章节 · ${metadata.sceneSummary}',
                          metadata.characterSummary,
                          metadata.worldSummary,
                          if (metadata.simulationSummary.trim().isNotEmpty)
                            '模拟摘要 · ${metadata.simulationSummary}',
                        ])
                          if (detail.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppDesignTokens.space4,
                              ),
                              child: Text(
                                detail,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                      ],
                    ),
                    const SizedBox(height: AppDesignTokens.space8),
                    Text(
                      keptCount == 0
                          ? '至少保留 1 个修改块'
                          : '保留 $keptCount / ${widget.blocks.length} 个修改块',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                    for (final (index, block) in widget.blocks.indexed) ...[
                      const SizedBox(height: AppDesignTokens.space12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              block.blockLabel,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                          Checkbox(
                            value: _included[index],
                            semanticLabel: '保留${block.blockLabel}',
                            onChanged: _isSaving
                                ? null
                                : (value) => setState(() {
                                    _included[index] = value!;
                                  }),
                          ),
                        ],
                      ),
                      SemanticDiffView(
                        original: widget.continueMode ? '' : block.originalText,
                        revised: block.suggestionText,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            onPressed: _isSaving ? null : widget.onReject,
            child: const Text('拒绝变更'),
          ),
          FilledButton(
            onPressed: keptCount > 0 && !_isSaving ? _accept : null,
            child: Text(_isSaving ? '正在保存…' : '接受变更'),
          ),
        ],
      ),
    );
  }
}

Future<void> showAiReviewDialog({
  required BuildContext context,
  required String reviewTitle,
  required String historyPrompt,
  required List<WorkbenchAiReviewBlock> blocks,
  required AiRequestMetadata metadata,
  required bool continueMode,
  required AppDraftStore draftStore,
  required AppVersionStore versionStore,
  required AppAiHistoryStore historyStore,
  required WorkbenchAiController aiController,
  required VoidCallback onAccepted,
  Future<String?> Function()? onBeforeAccept,
  ValueChanged<List<int>>? onAcceptedBlockIndices,
  VoidCallback? onRejected,
  String? correlationId,
}) async {
  historyStore.addEntry(
    mode: continueMode ? '续写' : '改写',
    prompt: historyPrompt,
  );
  final original = draftStore.snapshot.text;
  final scopeId = draftStore.activeProjectId;
  bool hasOriginalDraft() =>
      draftStore.activeProjectId == scopeId &&
      draftStore.snapshot.text == original;
  const staleDraft = '正文内容已变更，请重新打开 AI 审阅并重新生成后再接受。';
  await aiController.logEvent(
    category: AppEventLogCategory.ui,
    action: 'ui.ai.review_opened.succeeded',
    status: AppEventLogStatus.succeeded,
    message: 'Opened AI review dialog.',
    correlationId: correlationId,
    metadata: {
      'reviewTitle': reviewTitle,
      'blockCount': blocks.length,
      'continueMode': continueMode,
      ...AppEventLogPrivacy.textMetadata(
        field: 'historyPrompt',
        value: historyPrompt,
      ),
    },
  );
  if (!context.mounted ||
      !hasOriginalDraft() ||
      ModalRoute.of(context)?.isCurrent == false) {
    return;
  }

  await showDialog<void>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) => WorkbenchAiReviewDialog(
      reviewTitle: reviewTitle,
      blocks: blocks,
      metadata: metadata,
      original: original,
      continueMode: continueMode,
      onReject: () {
        onRejected?.call();
        if (dialogContext.mounted) Navigator.of(dialogContext).pop();
      },
      onAccept: (acceptedText, indices) async {
        if (!hasOriginalDraft()) return staleDraft;
        if (onBeforeAccept != null) {
          final error = await onBeforeAccept();
          if (error != null) return error;
          if (!hasOriginalDraft()) return staleDraft;
        }
        try {
          await draftStore.updateTextAndPersist(acceptedText);
        } catch (error) {
          return '正文保存失败：$error';
        }
        if (draftStore.activeProjectId != scopeId) {
          return '正文已保存。章节已切换，未创建恢复点。';
        }
        try {
          await versionStore.captureSnapshotAndPersist(
            label: continueMode ? 'AI 接受变更（续写）' : 'AI 接受变更',
            content: acceptedText,
          );
        } catch (saveError) {
          if (draftStore.activeProjectId != scopeId ||
              draftStore.snapshot.text != acceptedText) {
            return '恢复点保存失败，正文已变化，请核对正文：$saveError';
          }
          try {
            await draftStore.updateTextAndPersist(original);
          } catch (rollbackError) {
            return '恢复点保存失败：$saveError。正文恢复失败：$rollbackError';
          }
          return '恢复点保存失败，已恢复原正文：$saveError';
        }
        try {
          onAcceptedBlockIndices?.call(indices);
          onAccepted();
        } finally {
          if (dialogContext.mounted) Navigator.of(dialogContext).pop();
        }
        return null;
      },
    ),
  );
}

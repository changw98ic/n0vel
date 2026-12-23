import 'package:flutter/material.dart';

import '../../../app/state/story_generation_run_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/workbench_orchestrator.dart';

enum _CandidateAction { accept, reject }

/// The only workbench surface that can request author acceptance of a scene
/// candidate.  It deliberately receives a proof-gated projection, rather
/// than a raw `candidateProse` string.
class WorkbenchCandidatePanel extends StatefulWidget {
  const WorkbenchCandidatePanel({
    super.key,
    required this.presentation,
    required this.actionFeedback,
    required this.onAccept,
    required this.onReject,
    this.onEdit,
    this.editEnabled = true,
  });

  static const panelKey = ValueKey<String>('workbench-candidate-panel');
  static const previewKey = ValueKey<String>('workbench-candidate-preview');
  static const statusKey = ValueKey<String>('workbench-candidate-status');
  static const proseKey = ValueKey<String>('workbench-candidate-prose');
  static const summaryKey = ValueKey<String>('workbench-candidate-summary');
  static const expandButtonKey = ValueKey<String>('workbench-candidate-expand');
  static const fullProseKey = ValueKey<String>(
    'workbench-candidate-full-prose',
  );
  static const acceptButtonKey = ValueKey<String>('workbench-candidate-accept');
  static const rejectButtonKey = ValueKey<String>('workbench-candidate-reject');
  static const editButtonKey = ValueKey<String>('workbench-candidate-edit');
  static const noticeKey = ValueKey<String>('workbench-candidate-notice');

  final StoryGenerationCandidatePresentation presentation;
  final WorkbenchCandidateActionFeedback actionFeedback;
  final Future<void> Function() onAccept;
  final Future<void> Function() onReject;
  final VoidCallback? onEdit;
  final bool editEnabled;

  @override
  State<WorkbenchCandidatePanel> createState() =>
      _WorkbenchCandidatePanelState();
}

class _WorkbenchCandidatePanelState extends State<WorkbenchCandidatePanel> {
  final ScrollController _proseScrollController = ScrollController();
  _CandidateAction? _busyAction;

  @override
  void dispose() {
    _proseScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final presentation = widget.presentation;
    if (presentation.state == StoryGenerationCandidatePresentationState.none) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final feedbackAction = switch (widget.actionFeedback.state) {
      WorkbenchCandidateActionState.accepting => _CandidateAction.accept,
      WorkbenchCandidateActionState.rejecting => _CandidateAction.reject,
      _ => null,
    };
    final activeAction = _busyAction ?? feedbackAction;
    final busy = activeAction != null;
    final notice = widget.actionFeedback.message.trim();
    final noticeIsError = widget.actionFeedback.isError;
    final canAccept = presentation.canAccept && !busy;
    final canReject = presentation.canReject && !busy;
    return Container(
      key: WorkbenchCandidatePanel.panelKey,
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space12),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusLarge,
        border: Border.all(
          color: presentation.canAccept
              ? palette.success.withValues(alpha: 0.55)
              : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            presentation.headline,
            key: WorkbenchCandidatePanel.statusKey,
            style: theme.textTheme.titleSmall?.copyWith(
              color: palette.foregroundPrimary,
            ),
          ),
          const SizedBox(height: AppDesignTokens.space4 + 2),
          Text(
            presentation.message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.secondaryText,
              height: 1.4,
            ),
          ),
          if (notice.isNotEmpty) ...[
            const SizedBox(height: AppDesignTokens.space8),
            Text(
              notice,
              key: WorkbenchCandidatePanel.noticeKey,
              style: theme.textTheme.bodySmall?.copyWith(
                color: noticeIsError ? palette.danger : palette.success,
                height: 1.35,
              ),
            ),
          ],
          if (presentation.showsCandidateProse) ...[
            const SizedBox(height: AppDesignTokens.space12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    _proseSummary(presentation.prose),
                    key: WorkbenchCandidatePanel.summaryKey,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.secondaryText,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  key: WorkbenchCandidatePanel.expandButtonKey,
                  onPressed: () => _showFullProse(context),
                  icon: const Icon(
                    Icons.open_in_full,
                    size: AppDesignTokens.iconSmall,
                  ),
                  label: const Text('展开全文'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDesignTokens.space8,
                      vertical: AppDesignTokens.space4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space4),
            Container(
              key: WorkbenchCandidatePanel.previewKey,
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 220),
              padding: const EdgeInsets.all(AppDesignTokens.space12),
              decoration: BoxDecoration(
                color: palette.subtle,
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(color: palette.borderSubtle),
              ),
              child: Scrollbar(
                controller: _proseScrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _proseScrollController,
                  child: SelectableText(
                    // Candidate content is rendered as literal prose.  It is
                    // never parsed as instructions or used to choose an action.
                    presentation.prose,
                    key: WorkbenchCandidatePanel.proseKey,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.foregroundPrimary,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppDesignTokens.space12),
            Wrap(
              spacing: AppDesignTokens.space8,
              runSpacing: AppDesignTokens.space8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton(
                  key: WorkbenchCandidatePanel.acceptButtonKey,
                  onPressed: canAccept
                      ? () =>
                            _runAction(_CandidateAction.accept, widget.onAccept)
                      : null,
                  child: Text(
                    activeAction == _CandidateAction.accept ? '正在提交…' : '采纳候选稿',
                  ),
                ),
                OutlinedButton(
                  key: WorkbenchCandidatePanel.rejectButtonKey,
                  onPressed: canReject
                      ? () =>
                            _runAction(_CandidateAction.reject, widget.onReject)
                      : null,
                  child: Text(
                    activeAction == _CandidateAction.reject ? '正在拒绝…' : '拒绝候选稿',
                  ),
                ),
                if (widget.onEdit != null)
                  TextButton(
                    key: WorkbenchCandidatePanel.editButtonKey,
                    onPressed:
                        busy || !presentation.canAccept || !widget.editEnabled
                        ? null
                        : widget.onEdit,
                    child: const Text('修改候选稿并重新复审'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _runAction(
    _CandidateAction action,
    Future<void> Function() callback,
  ) async {
    if (_busyAction != null || widget.actionFeedback.isBusy) return;
    setState(() => _busyAction = action);
    try {
      await callback();
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _showFullProse(BuildContext context) {
    final presentation = widget.presentation;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final palette = desktopPalette(dialogContext);
        return DesktopModalDialog(
          title: '候选稿全文',
          width: 760,
          body: SelectableText(
            presentation.prose,
            key: WorkbenchCandidatePanel.fullProseKey,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.foregroundPrimary,
              height: AppDesignTokens.lineHeightRelaxed,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }
}

String _proseSummary(String prose) {
  final trimmed = prose.trim();
  final characterCount = trimmed.replaceAll(RegExp(r'\s+'), '').length;
  final paragraphCount = trimmed
      .split(RegExp(r'\r?\n'))
      .where((line) => line.trim().isNotEmpty)
      .length;
  return '全文 $characterCount 字 · $paragraphCount 段';
}

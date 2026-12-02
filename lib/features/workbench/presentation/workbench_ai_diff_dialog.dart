import 'package:diff_match_patch/diff_match_patch.dart';
import 'package:flutter/material.dart';

import '../../../app/state/app_version_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../editor/workbench_word_counter.dart';
import 'workbench_ai_revision_helpers.dart';

String formatVersionSnapshotTime(int createdAtMs) {
  if (createdAtMs == 0) return '早期快照';
  final timestamp = DateTime.fromMillisecondsSinceEpoch(createdAtMs);
  final withSeconds = timestamp.toString().split('.').first;
  return withSeconds.substring(0, withSeconds.length - 3);
}

class WorkbenchSnapshotKindBadge extends StatelessWidget {
  const WorkbenchSnapshotKindBadge({super.key, required this.kind});

  final VersionSnapshotKind kind;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final label = switch (kind) {
      VersionSnapshotKind.manual => '手动',
      VersionSnapshotKind.auto => '自动',
      VersionSnapshotKind.preAiBatch => 'AI 改前',
      VersionSnapshotKind.aiCommit => 'AI 采纳',
      VersionSnapshotKind.restore => '恢复前保护',
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusSmall,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDesignTokens.space8,
          vertical: 2,
        ),
        child: Text(label, style: Theme.of(context).textTheme.labelMedium),
      ),
    );
  }
}

class WorkbenchAiDiffDialog extends StatelessWidget {
  const WorkbenchAiDiffDialog({required this.blocks, super.key});

  final List<WorkbenchAiReviewBlock> blocks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return DesktopModalDialog(
      title: '版本对比',
      width: 760,
      body: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: blocks.isEmpty
            ? const Center(child: Text('暂无已生成的 AI 建议进行比对。'))
            : ListView.separated(
                shrinkWrap: true,
                itemCount: blocks.length,
                separatorBuilder: (context, index) => Divider(
                  height: AppDesignTokens.space24,
                  color: palette.border,
                ),
                itemBuilder: (context, index) {
                  final block = blocks[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(block.blockLabel, style: theme.textTheme.titleSmall),
                      if (block.authorPrompt.isNotEmpty) ...[
                        const SizedBox(height: AppDesignTokens.space4),
                        Text(
                          '修改意图：${block.authorPrompt}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: AppDesignTokens.space12),
                      SemanticDiffView(
                        original: block.originalText,
                        revised: block.suggestionText,
                      ),
                    ],
                  );
                },
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('返回'),
        ),
      ],
    );
  }
}

Future<void> showAiDiffDialog({
  required BuildContext context,
  required List<WorkbenchAiReviewBlock> blocks,
}) {
  return showDialog<void>(
    context: context,
    barrierLabel: '关闭',
    builder: (context) => WorkbenchAiDiffDialog(blocks: blocks),
  );
}

Future<void> showVersionDiffDialog({
  required BuildContext context,
  required VersionEntry snapshot,
  required String currentText,
  VoidCallback? onRestore,
}) async {
  final before = countEffectiveWords(snapshot.content);
  final after = countEffectiveWords(currentText);
  final delta = after - before;
  final restore = await showDialog<bool>(
    context: context,
    barrierLabel: '关闭版本对比',
    builder: (context) => DesktopModalDialog(
      title: '版本对比',
      width: 760,
      body: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              snapshot.label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppDesignTokens.space8),
            Wrap(
              spacing: AppDesignTokens.space12,
              runSpacing: AppDesignTokens.space4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                WorkbenchSnapshotKindBadge(kind: snapshot.kind),
                Text(formatVersionSnapshotTime(snapshot.createdAtMs)),
                Text('有效字数变化 ${delta > 0 ? '+' : ''}$delta 字'),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space12),
            const Text('快照 → 当前正文'),
            const SizedBox(height: AppDesignTokens.space8),
            Flexible(
              child: SingleChildScrollView(
                child: SemanticDiffView(
                  original: snapshot.content,
                  revised: currentText,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('返回'),
        ),
        if (onRestore != null)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('恢复此版本'),
          ),
      ],
    ),
  );
  if (restore == true) onRestore?.call();
}

class SemanticDiffView extends StatefulWidget {
  const SemanticDiffView({
    super.key,
    required this.original,
    required this.revised,
  });

  final String original;
  final String revised;

  @override
  State<SemanticDiffView> createState() => _SemanticDiffViewState();
}

class _SemanticDiffViewState extends State<SemanticDiffView> {
  late List<Diff> _diffs;

  @override
  void initState() {
    super.initState();
    _computeDiff();
  }

  @override
  void didUpdateWidget(SemanticDiffView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.original != widget.original ||
        oldWidget.revised != widget.revised) {
      _computeDiff();
    }
  }

  void _computeDiff() {
    final matcher = DiffMatchPatch();
    _diffs = matcher.diff(widget.original, widget.revised);
    matcher.diffCleanupSemantic(_diffs);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final dark = theme.brightness == Brightness.dark;

    TextStyle changeStyle(Color color) => TextStyle(
      color: Color.lerp(color, palette.foregroundPrimary, dark ? 0.34 : 0.22),
      backgroundColor: Color.alphaBlend(
        color.withValues(alpha: dark ? 0.16 : 0.12),
        palette.elevated,
      ),
    );

    final insertion = changeStyle(
      palette.success,
    ).copyWith(fontWeight: FontWeight.w600);
    final deletion = changeStyle(
      palette.danger,
    ).copyWith(decoration: TextDecoration.lineThrough);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDesignTokens.space16),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: palette.border),
      ),
      child: SelectableText.rich(
        TextSpan(
          style: theme.textTheme.bodyMedium?.copyWith(
            color: palette.foregroundPrimary,
          ),
          children: [
            for (final diff in _diffs)
              TextSpan(
                text: diff.text,
                style: switch (diff.operation) {
                  DIFF_INSERT => insertion,
                  DIFF_DELETE => deletion,
                  _ => null,
                },
              ),
          ],
        ),
      ),
    );
  }
}

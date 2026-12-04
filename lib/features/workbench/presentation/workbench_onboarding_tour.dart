import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';

class OnboardingTourStep {
  const OnboardingTourStep({
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.icon,
  });

  final String title;
  final String description;
  final String actionLabel;
  final IconData icon;
}

const kWorkbenchOnboardingSteps = <OnboardingTourStep>[
  OnboardingTourStep(
    title: '写作与一键排版',
    description: '正文自动按中文小说首行空两格排版。写完或粘贴外部文本后，点顶部「排版」可一键整理缩进与段落空行。',
    actionLabel: '试一下：一键排版',
    icon: Icons.format_align_left,
  ),
  OnboardingTourStep(
    title: '划词标注与 AI 批改',
    description: '选中任意文本后右键或按 ⌘+点击即可写下批注；在右侧「批注与改稿」里可批量交给 AI 修订并逐条对比采纳。',
    actionLabel: '打开批注与改稿',
    icon: Icons.edit_note_outlined,
  ),
  OnboardingTourStep(
    title: '多章对照与本场目标',
    description: '在右侧切到「对照」可同时查看前文任意章节；「设定与目标」可随时编辑本场目标、人物与世界观设定。',
    actionLabel: '打开多章对照',
    icon: Icons.vertical_split_outlined,
  ),
  OnboardingTourStep(
    title: '对白模式与 AI 助手',
    description: '「对白」自动提取全章台词并按角色筛选；右侧「AI」支持续写与改写，需要查资料时可手动开启「联网查证」。',
    actionLabel: '打开 AI 助手',
    icon: Icons.auto_awesome_outlined,
  ),
];

class WorkbenchOnboardingTour extends StatefulWidget {
  const WorkbenchOnboardingTour({
    required this.onDismiss,
    required this.onComplete,
    required this.onStepAction,
    super.key,
  });

  static const cardKey = ValueKey<String>('workbench-onboarding-tour-card');

  final VoidCallback onDismiss;
  final VoidCallback onComplete;
  final ValueChanged<int> onStepAction;

  @override
  State<WorkbenchOnboardingTour> createState() =>
      _WorkbenchOnboardingTourState();
}

class _WorkbenchOnboardingTourState extends State<WorkbenchOnboardingTour> {
  int _stepIndex = 0;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final step = kWorkbenchOnboardingSteps[_stepIndex];
    final isFirst = _stepIndex == 0;
    final isLast = _stepIndex == kWorkbenchOnboardingSteps.length - 1;

    return Material(
      key: WorkbenchOnboardingTour.cardKey,
      color: Colors.transparent,
      child: Container(
        width: 348,
        padding: const EdgeInsets.all(AppDesignTokens.space16),
        decoration: BoxDecoration(
          color: palette.elevated,
          borderRadius: AppDesignTokens.borderRadiusLarge,
          border: Border.all(color: palette.borderStrong),
          boxShadow: [
            BoxShadow(
              color: palette.shadowBase.withValues(alpha: 0.14),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: appImpastoVermilion.withValues(alpha: 0.12),
                    borderRadius: AppDesignTokens.borderRadiusSmall,
                  ),
                  child: Text(
                    '新手教程 ${_stepIndex + 1} / ${kWorkbenchOnboardingSteps.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: appImpastoVermilion,
                      fontWeight: AppDesignTokens.weightSemibold,
                    ),
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: widget.onDismiss,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('跳过'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(step.icon, size: 18, color: palette.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    step.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: AppDesignTokens.weightBold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              step.description,
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => widget.onStepAction(_stepIndex),
              icon: Icon(step.icon, size: 15),
              label: Text(step.actionLabel),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: (_stepIndex + 1) / kWorkbenchOnboardingSteps.length,
                minHeight: 3,
                color: appImpastoVermilion,
                backgroundColor: palette.border,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (!isFirst)
                  OutlinedButton(
                    onPressed: () => setState(() => _stepIndex--),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('上一步'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    if (isLast) {
                      widget.onComplete();
                    } else {
                      setState(() => _stepIndex++);
                    }
                  },
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(isLast ? '完成教程' : '下一步'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showBookshelfOnboardingDialog(
  BuildContext context, {
  required VoidCallback onTrySampleWithTour,
  required VoidCallback onCreateWork,
}) {
  final palette = desktopPalette(context);
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    barrierLabel: '关闭新手教程',
    builder: (dialogContext) => DesktopModalDialog(
      title: 'n0vel 快速上手教程',
      description: '4 步掌握长篇创作工作流，也可以直接载入示例书在工作台里边看边试。',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < kWorkbenchOnboardingSteps.length; i++) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: palette.subtle,
                borderRadius: AppDesignTokens.borderRadiusMedium,
                border: Border.all(color: palette.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: appImpastoVermilion.withValues(alpha: 0.12),
                      borderRadius: AppDesignTokens.borderRadiusSmall,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: appImpastoVermilion,
                        fontWeight: AppDesignTokens.weightBold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kWorkbenchOnboardingSteps[i].title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: AppDesignTokens.weightSemibold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          kWorkbenchOnboardingSteps[i].description,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: palette.secondaryText,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (i < kWorkbenchOnboardingSteps.length - 1)
              const SizedBox(height: 8),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('稍后再看'),
        ),
        OutlinedButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            onCreateWork();
          },
          child: const Text('直接新建作品'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            onTrySampleWithTour();
          },
          child: const Text('用示例书开始互动教程'),
        ),
      ],
    ),
  );
}

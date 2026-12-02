import 'package:flutter/material.dart';

import '../../../app/state/app_version_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../editor/workbench_word_counter.dart';
import 'workbench_ai_diff_dialog.dart';

class WorkbenchSnapshotDrawer extends StatelessWidget {
  const WorkbenchSnapshotDrawer({
    super.key,
    required this.entries,
    required this.currentText,
    required this.onSaveSnapshot,
    required this.onRestoreSnapshot,
    required this.onClose,
  });

  final List<VersionEntry> entries;
  final String currentText;
  final VoidCallback onSaveSnapshot;
  final ValueChanged<VersionEntry> onRestoreSnapshot;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return SizedBox(
      width: DesktopLayoutTokens.workbenchToolWindowWidth,
      child: Material(
        color: palette.surface,
        elevation: AppDesignTokens.elevationMedium,
        child: Padding(
          padding: const EdgeInsets.all(AppDesignTokens.space16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('版本恢复点', style: theme.textTheme.titleMedium),
                  ),
                  IconButton(
                    tooltip: '关闭版本恢复点',
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: onSaveSnapshot,
                style: FilledButton.styleFrom(
                  foregroundColor: palette.foregroundInverse,
                ),
                icon: const Icon(Icons.save_outlined),
                label: const Text('立即保存快照'),
              ),
              const SizedBox(height: AppDesignTokens.space12),
              Expanded(
                child: entries.isEmpty
                    ? const Center(child: Text('暂无版本恢复点'))
                    : ListView.separated(
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final words = countEffectiveManuscriptWords(
                            entry.content,
                          ).effectiveWords;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.label,
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: AppDesignTokens.space4),
                              Wrap(
                                spacing: AppDesignTokens.space8,
                                runSpacing: AppDesignTokens.space4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  WorkbenchSnapshotKindBadge(kind: entry.kind),
                                  Text(
                                    formatVersionSnapshotTime(
                                      entry.createdAtMs,
                                    ),
                                    style: theme.textTheme.labelMedium,
                                  ),
                                  Text(
                                    '$words 字',
                                    style: theme.textTheme.labelMedium,
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: AppDesignTokens.space8,
                                children: [
                                  TextButton(
                                    onPressed: () => showVersionDiffDialog(
                                      context: context,
                                      snapshot: entry,
                                      currentText: currentText,
                                      onRestore: () => onRestoreSnapshot(entry),
                                    ),
                                    child: const Text('对比 Diff'),
                                  ),
                                  TextButton(
                                    onPressed: () => onRestoreSnapshot(entry),
                                    child: const Text('恢复'),
                                  ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

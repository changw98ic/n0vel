import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/state/app_version_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_dialog.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../workbench/presentation/workbench_ai_diff_dialog.dart';

class VersionHistoryPage extends ConsumerStatefulWidget {
  const VersionHistoryPage({super.key});

  static const versionListKey = ValueKey<String>('version-history-list');

  @override
  ConsumerState<VersionHistoryPage> createState() => _VersionHistoryPageState();
}

class _VersionHistoryPageState extends ConsumerState<VersionHistoryPage> {
  int _selectedIndex = 0;
  final ScrollController _listScrollController = ScrollController();
  final ScrollController _detailScrollController = ScrollController();

  @override
  void dispose() {
    _listScrollController.dispose();
    _detailScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final versionStore = ref.watch(appVersionStoreProvider);
    final entries = versionStore.entries;
    if (entries.isEmpty) {
      return const DesktopShellFrame(
        header: DesktopHeaderBar(
          title: '章节版本',
          subtitle: '查看当前章节的本地版本池并恢复较早版本',
          showBackButton: true,
        ),
        body: Center(child: Text('暂无版本记录')),
      );
    }
    final selectedIndex = _selectedIndex.clamp(0, entries.length - 1);
    final selectedEntry = entries[selectedIndex];
    final hasRestorableHistory = entries.length > 1;

    Future<void> restoreSelected() async {
      final confirmed = await showAppConfirmDialog(
        context: context,
        title: '恢复版本',
        description: '确定要恢复到此版本吗？当前草稿内容会被替换。',
        body: const SizedBox.shrink(),
        confirmText: '恢复',
      );
      if (!confirmed || !context.mounted) return;

      ref.read(appDraftStoreProvider).updateText(selectedEntry.content);
      versionStore.restoreEntry(selectedEntry);
      setState(() => _selectedIndex = 0);
      _detailScrollController.jumpTo(0);
    }

    return DesktopShellFrame(
      header: const DesktopHeaderBar(
        title: '章节版本',
        subtitle: '查看当前章节的本地版本池并恢复较早版本',
        showBackButton: true,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxWidth < AppDesignTokens.breakpointMedium;
          final listPanel = Container(
            key: VersionHistoryPage.versionListKey,
            padding: const EdgeInsets.all(AppDesignTokens.space16),
            decoration: appPanelDecoration(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('版本池', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: AppDesignTokens.space12),
                Expanded(
                  child: AppPremiumScrollbar(
                    controller: _listScrollController,
                    child: ListView.separated(
                      controller: _listScrollController,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppDesignTokens.space8),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final isSelected = index == selectedIndex;
                        final palette = desktopPalette(context);
                        return TextButton(
                          onPressed: () {
                            setState(() {
                              _selectedIndex = index;
                            });
                            _detailScrollController.jumpTo(0);
                          },
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppDesignTokens.space12,
                              vertical: 10,
                            ),
                            backgroundColor: isSelected
                                ? palette.subtle
                                : palette.elevated,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppDesignTokens.radiusMedium,
                              ),
                              side: BorderSide(color: palette.border),
                            ),
                            alignment: Alignment.centerLeft,
                          ),
                          child: Text(
                            entry.label,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          );

          final detailPanel = Container(
            padding: const EdgeInsets.all(AppDesignTokens.space16),
            decoration: appPanelDecoration(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AppPremiumScrollbar(
                    controller: _detailScrollController,
                    child: ListView(
                      controller: _detailScrollController,
                      padding: EdgeInsets.zero,
                      children: [
                        Text(
                          '版本信息',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppDesignTokens.space12),
                        Text(
                          '来源：${selectedEntry.label}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: AppDesignTokens.space4),
                        Wrap(
                          spacing: AppDesignTokens.space8,
                          runSpacing: AppDesignTokens.space4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            WorkbenchSnapshotKindBadge(
                              kind: selectedEntry.kind,
                            ),
                            Text(
                              formatVersionSnapshotTime(
                                selectedEntry.createdAtMs,
                              ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppDesignTokens.space12),
                        if (!hasRestorableHistory) ...[
                          Text(
                            '当前章节只有 1 个版本',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: AppDesignTokens.space4),
                          Text(
                            '保存更多版本后可以恢复历史版本。',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: AppDesignTokens.space12),
                        ],
                        Container(
                          padding: const EdgeInsets.all(
                            AppDesignTokens.space16,
                          ),
                          decoration: appPanelDecoration(
                            context,
                            color: desktopPalette(context).elevated,
                          ),
                          child: Text(
                            selectedEntry.content,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppDesignTokens.space12),
                Wrap(
                  spacing: AppDesignTokens.space8,
                  runSpacing: AppDesignTokens.space4,
                  children: [
                    OutlinedButton(
                      onPressed: () => showVersionDiffDialog(
                        context: context,
                        snapshot: selectedEntry,
                        currentText: ref
                            .read(appDraftStoreProvider)
                            .snapshot
                            .text,
                        onRestore: hasRestorableHistory
                            ? restoreSelected
                            : null,
                      ),
                      child: const Text('与当前正文对比 Diff'),
                    ),
                    if (hasRestorableHistory)
                      FilledButton(
                        onPressed: restoreSelected,
                        child: const Text('恢复此版本'),
                      )
                    else
                      const OutlinedButton(
                        onPressed: null,
                        child: Text('暂不可恢复'),
                      ),
                  ],
                ),
              ],
            ),
          );

          if (compact) {
            return Column(
              children: [
                SizedBox(
                  height: constraints.maxHeight * 0.35,
                  child: listPanel,
                ),
                const SizedBox(height: AppDesignTokens.space16),
                Expanded(child: detailPanel),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 280, child: listPanel),
              const SizedBox(width: AppDesignTokens.space16),
              Expanded(child: detailPanel),
            ],
          );
        },
      ),
      statusBar: const DesktopStatusStrip(
        leftText: '每场最多保留 ${AppVersionStore.maxEntriesPerScene} 个恢复点',
        rightText: '本地恢复不会自动覆盖未保存草稿',
      ),
    );
  }
}

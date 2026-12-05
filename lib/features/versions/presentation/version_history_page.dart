import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/di/app_providers.dart';
import '../../../app/state/app_version_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/app_dialog.dart';
import '../../../app/widgets/app_scrollbar.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../../workbench/editor/workbench_word_counter.dart';
import '../../workbench/presentation/workbench_ai_diff_dialog.dart';

class VersionHistoryPage extends ConsumerStatefulWidget {
  const VersionHistoryPage({super.key});

  static const versionListKey = ValueKey<String>('version-history-list');

  @override
  ConsumerState<VersionHistoryPage> createState() => _VersionHistoryPageState();
}

class _VersionHistoryPageState extends ConsumerState<VersionHistoryPage> {
  int _selectedIndex = 0;
  bool _isRestoring = false;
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
    final draftStore = ref.watch(appDraftStoreProvider);
    final scopeId = draftStore.activeProjectId;
    final currentDraftText = draftStore.snapshot.text;
    final canRestore =
        !_isRestoring && selectedEntry.content != currentDraftText;

    Future<void> restoreSelected() async {
      final confirmed = await showAppConfirmDialog(
        context: context,
        title: '恢复版本',
        description: '确定要恢复到此版本吗？当前草稿内容会被替换。',
        confirmText: '恢复',
      );
      if (!confirmed || !mounted || draftStore.activeProjectId != scopeId) {
        return;
      }
      final previousDraft = draftStore.snapshot.text;
      if (_isRestoring || previousDraft == selectedEntry.content) return;

      setState(() => _isRestoring = true);
      try {
        await versionStore.captureSnapshotAndPersist(
          label: '恢复前保护',
          content: previousDraft,
          kind: VersionSnapshotKind.restore,
          force: true,
        );
        if (!context.mounted || draftStore.activeProjectId != scopeId) return;
        if (draftStore.snapshot.text != previousDraft) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('草稿已变化，请重新确认要恢复的版本。')));
          return;
        }
        await draftStore.updateTextAndPersist(selectedEntry.content);
        if (!mounted || draftStore.activeProjectId != scopeId) return;
        setState(
          () => _selectedIndex = versionStore.entries.indexOf(selectedEntry),
        );
        _detailScrollController.jumpTo(0);
      } finally {
        if (mounted) setState(() => _isRestoring = false);
      }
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
                              vertical: AppDesignTokens.space8,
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.label,
                                style: Theme.of(context).textTheme.bodyMedium,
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
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  Text(
                                    '${countEffectiveWords(entry.content)} 字',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ],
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
                          '版本预览',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppDesignTokens.space12),
                        SelectableText(
                          selectedEntry.content,
                          style: Theme.of(context).textTheme.bodyMedium,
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
                        currentText: currentDraftText,
                        onRestore: canRestore ? restoreSelected : null,
                      ),
                      child: const Text('对比当前正文'),
                    ),
                    FilledButton(
                      onPressed: canRestore ? restoreSelected : null,
                      child: Text(_isRestoring ? '正在恢复…' : '恢复此版本'),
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
        rightText: '恢复前会自动保存当前草稿的保护快照',
      ),
    );
  }
}

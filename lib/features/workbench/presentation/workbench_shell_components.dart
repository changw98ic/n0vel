part of 'workbench_shell_page.dart';

class _ChapterListPanel extends StatelessWidget {
  const _ChapterListPanel({
    required this.scenes,
    required this.currentSceneId,
    required this.onSelectScene,
    required this.onCreateScene,
    required this.onCollapse,
  });

  final List<SceneRecord> scenes;
  final String currentSceneId;
  final ValueChanged<SceneRecord> onSelectScene;
  final VoidCallback onCreateScene;
  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final groups = <String, List<SceneRecord>>{};
    for (final scene in scenes) {
      final chapter = chapterLabelOnly(scene.chapterLabel);
      groups.putIfAbsent(chapter, () => []).add(scene);
    }
    return Material(
      color: palette.surface,
      shape: Border(right: BorderSide(color: palette.border)),
      elevation: AppDesignTokens.elevationMedium,
      child: Padding(
        padding: const EdgeInsets.all(AppDesignTokens.space12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('正文章节', style: theme.textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: '关闭章节抽屉',
                  onPressed: onCollapse,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: AppDesignTokens.space12),
            OutlinedButton.icon(
              onPressed: onCreateScene,
              icon: const Icon(Icons.add),
              label: const Text('新建章节'),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final group in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppDesignTokens.space12,
                        AppDesignTokens.space16,
                        AppDesignTokens.space12,
                        AppDesignTokens.space4,
                      ),
                      child: Text(group.key, style: theme.textTheme.titleSmall),
                    ),
                    for (final scene in group.value)
                      ListTile(
                        dense: true,
                        minLeadingWidth: AppDesignTokens.space8,
                        horizontalTitleGap: AppDesignTokens.space8,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDesignTokens.borderRadiusMedium,
                        ),
                        selected: scene.id == currentSceneId,
                        selectedTileColor: palette.subtle,
                        leading: Icon(
                          Icons.circle,
                          size: AppDesignTokens.space8,
                          color: switch (scene.writingStatus) {
                            SceneWritingStatus.outline => palette.tertiaryText,
                            SceneWritingStatus.drafting => palette.info,
                            SceneWritingStatus.revising => palette.primary,
                            SceneWritingStatus.completed => palette.success,
                          },
                        ),
                        title: Text(
                          scene.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(scene.writingStatus.workbenchLabel),
                        onTap: () => onSelectScene(scene),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

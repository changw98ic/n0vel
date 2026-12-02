part of 'workbench_shell_page.dart';

class _WorkbenchDialogField extends StatelessWidget {
  const _WorkbenchDialogField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: glassCardDecoration(
        context,
        color: desktopPalette(context).glassCard,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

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
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
                      child: Text(group.key, style: theme.textTheme.titleSmall),
                    ),
                    for (final scene in group.value)
                      ListTile(
                        dense: true,
                        selected: scene.id == currentSceneId,
                        selectedTileColor: palette.subtle,
                        leading: Icon(
                          Icons.circle,
                          size: 8,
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

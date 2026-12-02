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

class _EntityHoverLayout extends SingleChildLayoutDelegate {
  const _EntityHoverLayout(
    this.anchor, {
    required this.leftInset,
    required this.rightInset,
  });

  final Rect anchor;
  final double leftInset;
  final double rightInset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        Size(
          math.min(
            math.max(0.0, constraints.maxWidth - leftInset - rightInset),
            DesktopLayoutTokens.projectDetailWidth,
          ),
          constraints.maxHeight,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = anchor.bottom + AppDesignTokens.space4;
    final preferredY = below + childSize.height <= size.height
        ? below
        : anchor.top - childSize.height - AppDesignTokens.space4;
    return Offset(
      anchor.left.clamp(
        leftInset,
        leftInset +
            math.max(
              0.0,
              size.width - leftInset - rightInset - childSize.width,
            ),
      ),
      preferredY.clamp(0.0, math.max(0.0, size.height - childSize.height)),
    );
  }

  @override
  bool shouldRelayout(_EntityHoverLayout oldDelegate) =>
      oldDelegate.anchor != anchor ||
      oldDelegate.leftInset != leftInset ||
      oldDelegate.rightInset != rightInset;
}

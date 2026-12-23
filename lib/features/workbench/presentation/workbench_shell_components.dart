part of 'workbench_shell_page.dart';

class _ChapterListPanel extends ConsumerWidget {
  const _ChapterListPanel({
    required this.scenes,
    required this.currentSceneId,
    required this.onSelectScene,
    required this.onCreateScene,
    required this.onCollapse,
    this.onCompareScene,
    this.onOpenOutline,
    this.onOpenWorkSettings,
  });

  final List<SceneRecord> scenes;
  final String currentSceneId;
  final ValueChanged<SceneRecord> onSelectScene;
  final VoidCallback onCreateScene;
  final VoidCallback onCollapse;
  final ValueChanged<SceneRecord>? onCompareScene;
  final VoidCallback? onOpenOutline;
  final VoidCallback? onOpenWorkSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final needsReview = ref
        .watch(storyGenerationStoreProvider)
        .snapshot
        .downstreamReviewSceneIds;
    final batchAvailable = ref
        .watch(serviceRegistryProvider)
        .isRegistered<StoryGenerationRunStore>();
    final batch = batchAvailable
        ? ref.watch(storyGenerationRunStoreProvider).batchJob
        : null;
    final batchLabels = {
      for (final item in batch?.items ?? const [])
        item.chapterLabel: chapterBatchStatusLabel(item.status),
    };
    final groups = <String, List<SceneRecord>>{};
    for (final scene in scenes) {
      final chapter = scene.chapterOnlyLabel;
      groups.putIfAbsent(chapter, () => []).add(scene);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.sidebar,
        border: Border(right: BorderSide(color: palette.border)),
      ),
      child: Material(
        color: Colors.transparent,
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
              if (batchAvailable)
                OutlinedButton.icon(
                  onPressed: () => showChapterBatchDialog(context),
                  icon: const Icon(Icons.playlist_play),
                  label: const Text('多章批量生成'),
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
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                group.key,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if (batchLabels[group.key] case final label?)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                label: Text(label),
                              ),
                          ],
                        ),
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
                              SceneWritingStatus.outline =>
                                palette.tertiaryText,
                              SceneWritingStatus.aiDraft => const Color(
                                0xFFB6813B,
                              ),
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
                          subtitle: Text(
                            needsReview.contains(scene.id)
                                ? '${scene.writingStatus.workbenchLabel} · 前文已改，待复核'
                                : scene.writingStatus.workbenchLabel,
                          ),
                          trailing: onCompareScene == null
                              ? null
                              : IconButton(
                                  tooltip: '分屏对照阅读',
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 16,
                                  onPressed: () => onCompareScene!(scene),
                                  icon: Icon(
                                    Icons.chrome_reader_mode_outlined,
                                    color: palette.tertiaryText,
                                  ),
                                ),
                          onTap: () => onSelectScene(scene),
                        ),
                    ],
                  ],
                ),
              ),
              if (onOpenOutline != null || onOpenWorkSettings != null) ...[
                Divider(color: palette.border, height: AppDesignTokens.space16),
                Wrap(
                  spacing: AppDesignTokens.space4,
                  runSpacing: AppDesignTokens.space4,
                  children: [
                    if (onOpenOutline != null)
                      TextButton.icon(
                        onPressed: onOpenOutline,
                        icon: const Icon(
                          Icons.account_tree_outlined,
                          size: AppDesignTokens.iconSmall,
                        ),
                        label: const Text('大纲管理'),
                      ),
                    if (onOpenWorkSettings != null)
                      TextButton.icon(
                        onPressed: onOpenWorkSettings,
                        icon: const Icon(
                          Icons.folder_outlined,
                          size: AppDesignTokens.iconSmall,
                        ),
                        label: const Text('作品资料'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

enum _DrawerEdge { left, right }

class _SmoothSlidingDrawerHost extends StatefulWidget {
  const _SmoothSlidingDrawerHost({
    required this.edge,
    required this.isOpen,
    required this.width,
    required this.child,
  });

  final _DrawerEdge edge;
  final bool isOpen;
  final double width;
  final Widget? child;

  @override
  State<_SmoothSlidingDrawerHost> createState() =>
      _SmoothSlidingDrawerHostState();
}

class _SmoothSlidingDrawerHostState extends State<_SmoothSlidingDrawerHost> {
  Widget? _renderedChild;

  @override
  void initState() {
    super.initState();
    _renderedChild = widget.child;
  }

  @override
  void didUpdateWidget(_SmoothSlidingDrawerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.child != null) {
      _renderedChild = widget.child;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeChild = widget.child ?? _renderedChild;
    final offset = widget.isOpen ? 0.0 : -widget.width;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      top: 0,
      bottom: 0,
      left: widget.edge == _DrawerEdge.left ? offset : null,
      right: widget.edge == _DrawerEdge.right ? offset : null,
      width: widget.width,
      onEnd: () {
        if (!widget.isOpen && mounted && _renderedChild != null) {
          setState(() => _renderedChild = null);
        }
      },
      child: IgnorePointer(
        ignoring: !widget.isOpen,
        child: activeChild == null
            ? const SizedBox.shrink()
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: activeChild,
              ),
      ),
    );
  }
}

class _WorkbenchStudioRail extends StatelessWidget {
  const _WorkbenchStudioRail({
    required this.activePanel,
    required this.isSnapshotOpen,
    required this.isDialogueActive,
    required this.reviewAvailable,
    required this.hasRevisionBadge,
    required this.onToggleRevision,
    required this.onToggleDialogue,
    required this.onToggleSubScenes,
    required this.onToggleStoryContext,
    required this.onToggleAi,
    required this.onToggleReference,
    required this.onToggleSnapshots,
    required this.onRunLocalCheck,
    required this.onOpenSettings,
  });

  static const double width = 56;

  final WorkbenchToolPanel? activePanel;
  final bool isSnapshotOpen;
  final bool isDialogueActive;
  final bool reviewAvailable;
  final bool hasRevisionBadge;
  final VoidCallback onToggleRevision;
  final VoidCallback onToggleDialogue;
  final VoidCallback onToggleSubScenes;
  final VoidCallback onToggleStoryContext;
  final VoidCallback onToggleAi;
  final VoidCallback onToggleReference;
  final VoidCallback onToggleSnapshots;
  final VoidCallback onRunLocalCheck;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);

    Widget railButton({
      required IconData icon,
      required String label,
      required String tooltip,
      required VoidCallback onPressed,
      Key? key,
      bool selected = false,
      bool showDot = false,
    }) {
      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 300),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: selected ? palette.subtle : Colors.transparent,
                borderRadius: AppDesignTokens.borderRadiusMedium,
                child: InkWell(
                  key: key,
                  borderRadius: AppDesignTokens.borderRadiusMedium,
                  onTap: onPressed,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 18,
                          color: selected
                              ? palette.primary
                              : palette.secondaryText,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          label,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 12,
                            height: 1.15,
                            color: selected
                                ? palette.foregroundPrimary
                                : palette.secondaryText,
                            fontWeight: selected
                                ? AppDesignTokens.weightSemibold
                                : AppDesignTokens.weightRegular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (selected)
                Positioned(
                  left: -6,
                  top: 8,
                  bottom: 8,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: appImpastoVermilion,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              if (showDot)
                Positioned(
                  top: 5,
                  right: 5,
                  child: Container(
                    key: const ValueKey('workbench-rail-revision-dot'),
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: appImpastoVermilion,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final moreSelected =
        activePanel == WorkbenchToolPanel.dialogue ||
        activePanel == WorkbenchToolPanel.subScenes ||
        activePanel == WorkbenchToolPanel.settings ||
        isDialogueActive ||
        isSnapshotOpen;

    void handleMoreAction(_RailMoreAction action) {
      switch (action) {
        case _RailMoreAction.dialogue:
          onToggleDialogue();
        case _RailMoreAction.subScenes:
          onToggleSubScenes();
        case _RailMoreAction.snapshots:
          onToggleSnapshots();
        case _RailMoreAction.localCheck:
          onRunLocalCheck();
        case _RailMoreAction.settings:
          onOpenSettings();
      }
    }

    Widget moreMenuButton() {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Material(
              color: moreSelected ? palette.subtle : Colors.transparent,
              borderRadius: AppDesignTokens.borderRadiusMedium,
              child: PopupMenuButton<_RailMoreAction>(
                key: const ValueKey('workbench-rail-more-button'),
                tooltip: '更多工具',
                onSelected: handleMoreAction,
                itemBuilder: (context) => [
                  if (reviewAvailable) ...[
                    PopupMenuItem(
                      value: _RailMoreAction.dialogue,
                      child: _railMenuItem(
                        palette,
                        icon: Icons.forum_outlined,
                        label: '对白',
                        tooltip: '对白模式',
                      ),
                    ),
                    PopupMenuItem(
                      value: _RailMoreAction.subScenes,
                      child: _railMenuItem(
                        palette,
                        icon: Icons.view_agenda_outlined,
                        label: '分场',
                        tooltip: '分场审阅',
                      ),
                    ),
                  ],
                  PopupMenuItem(
                    key: WorkbenchShellPage.openVersionsButtonKey,
                    value: _RailMoreAction.snapshots,
                    child: _railMenuItem(
                      palette,
                      icon: Icons.history,
                      label: '版本快照',
                      tooltip: '版本快照',
                    ),
                  ),
                  if (reviewAvailable)
                    PopupMenuItem(
                      value: _RailMoreAction.localCheck,
                      child: _railMenuItem(
                        palette,
                        icon: Icons.spellcheck,
                        label: '快速检查',
                        tooltip: '快速检查',
                      ),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: _RailMoreAction.settings,
                    child: _railMenuItem(
                      palette,
                      icon: Icons.tune_outlined,
                      label: '设置',
                      tooltip: 'AI 连接与设置',
                    ),
                  ),
                ],
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.more_horiz,
                        size: 18,
                        color: moreSelected
                            ? palette.primary
                            : palette.secondaryText,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '更多',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          height: 1.15,
                          color: moreSelected
                              ? palette.foregroundPrimary
                              : palette.secondaryText,
                          fontWeight: moreSelected
                              ? AppDesignTokens.weightSemibold
                              : AppDesignTokens.weightRegular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (moreSelected)
              Positioned(
                left: -6,
                top: 8,
                bottom: 8,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: appImpastoVermilion,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.sidebar,
        border: Border(left: BorderSide(color: palette.border)),
      ),
      child: SizedBox(
        width: width,
        child: Column(
          children: [
            const SizedBox(height: AppDesignTokens.space8),
            railButton(
              key: WorkbenchShellPage.aiToolButtonKey,
              icon: Icons.auto_awesome_outlined,
              label: '对话',
              tooltip: 'AI 对话',
              selected: activePanel == WorkbenchToolPanel.ai,
              onPressed: onToggleAi,
            ),
            railButton(
              icon: Icons.chrome_reader_mode_outlined,
              label: '对照',
              tooltip: '多章分屏对照',
              selected: activePanel == WorkbenchToolPanel.reference,
              onPressed: onToggleReference,
            ),
            if (reviewAvailable)
              railButton(
                icon: Icons.fact_check_outlined,
                label: '批改',
                tooltip: '批改',
                selected: activePanel == WorkbenchToolPanel.revision,
                showDot: hasRevisionBadge,
                onPressed: onToggleRevision,
              ),
            railButton(
              icon: Icons.auto_stories_outlined,
              label: '上下文',
              tooltip: '故事上下文',
              selected: activePanel == WorkbenchToolPanel.resources,
              onPressed: onToggleStoryContext,
            ),
            const Spacer(),
            moreMenuButton(),
            const SizedBox(height: AppDesignTokens.space8),
          ],
        ),
      ),
    );
  }
}

enum _RailMoreAction { dialogue, subScenes, snapshots, localCheck, settings }

Widget _railMenuItem(
  DesktopPalette palette, {
  required IconData icon,
  required String label,
  required String tooltip,
}) {
  return Tooltip(
    message: tooltip,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: palette.secondaryText),
        const SizedBox(width: AppDesignTokens.space8),
        Text(label),
      ],
    ),
  );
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

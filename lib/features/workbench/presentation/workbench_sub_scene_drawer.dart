import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/chapter_sub_scene_models.dart';
import '../domain/review_anchor.dart';

enum _SubSceneAction { rename, repair, delete }

enum _ReviewAction { edit, delete }

class WorkbenchSubSceneDrawer extends StatelessWidget {
  const WorkbenchSubSceneDrawer({
    super.key,
    required this.subScenes,
    required this.reviewsBySubSceneId,
    required this.activeSubSceneId,
    required this.onSelectSubScene,
    required this.onAskAiAboutSubScene,
    required this.onRenameSubScene,
    required this.onDeleteSubScene,
    required this.onRepairSubScene,
    required this.onAddReview,
    required this.onUpdateReview,
    required this.onDeleteReview,
    required this.onClose,
  });

  final List<ChapterSubScene> subScenes;
  final Map<String, List<SubSceneReviewEntry>> reviewsBySubSceneId;
  final String? activeSubSceneId;
  final ValueChanged<ChapterSubScene> onSelectSubScene;
  final ValueChanged<ChapterSubScene> onAskAiAboutSubScene;
  final Future<void> Function(ChapterSubScene subScene, String title)
  onRenameSubScene;
  final Future<void> Function(ChapterSubScene subScene) onDeleteSubScene;
  final Future<void> Function(ChapterSubScene subScene) onRepairSubScene;
  final Future<void> Function({
    required ChapterSubScene subScene,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
  })
  onAddReview;
  final Future<void> Function({
    required ChapterSubScene subScene,
    required SubSceneReviewEntry entry,
    required SubSceneReviewCategory category,
    required String reviewer,
    required String content,
  })
  onUpdateReview;
  final ValueChanged<SubSceneReviewEntry> onDeleteReview;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return SizedBox(
      width: DesktopLayoutTokens.workbenchToolWindowWidth,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.sidebar,
          border: Border(left: BorderSide(color: palette.border)),
        ),
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(AppDesignTokens.space16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '分场审阅（${subScenes.length}）',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭分场审阅',
                      onPressed: onClose,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: AppDesignTokens.space4),
                Text(
                  '分场只记录正文起止位置，不会拆分章节。每场可以保存独立审阅记录。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.secondaryText,
                  ),
                ),
                const SizedBox(height: AppDesignTokens.space12),
                Expanded(
                  child: subScenes.isEmpty
                      ? Center(
                          child: Text(
                            '本场还没有分场。\n在正文中选中一场戏，右键选择“保存为一场戏”。',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: palette.secondaryText,
                              height: 1.6,
                            ),
                          ),
                        )
                      : ListView(
                          children: [
                            for (final subScene in subScenes)
                              _subSceneCard(
                                context,
                                subScene,
                                reviewsBySubSceneId[subScene.id] ?? const [],
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _subSceneCard(
    BuildContext context,
    ChapterSubScene subScene,
    List<SubSceneReviewEntry> reviews,
  ) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final active = activeSubSceneId == subScene.id;
    final rangeLabel = _rangeLabel(subScene);
    final excerpt = _excerptFor(subScene);

    return Container(
      margin: const EdgeInsets.only(bottom: AppDesignTokens.space12),
      decoration: BoxDecoration(
        color: active ? palette.subtle : palette.surface,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(
          color: active ? palette.accentPrimary : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: AppDesignTokens.borderRadiusMedium,
            onTap: () => onSelectSubScene(subScene),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDesignTokens.space12,
                AppDesignTokens.space8,
                AppDesignTokens.space4,
                AppDesignTokens.space12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            subScene.title,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: palette.foregroundPrimary,
                              fontWeight: AppDesignTokens.weightSemibold,
                            ),
                          ),
                        ),
                      ),
                      PopupMenuButton<_SubSceneAction>(
                        tooltip: '分场操作',
                        padding: EdgeInsets.zero,
                        onSelected: (action) => _handleSubSceneAction(
                          context,
                          subScene,
                          reviews.length,
                          action,
                        ),
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: _SubSceneAction.rename,
                            child: Text('重命名'),
                          ),
                          const PopupMenuItem(
                            value: _SubSceneAction.repair,
                            child: Text('用当前选区重新定位'),
                          ),
                          const PopupMenuItem(
                            value: _SubSceneAction.delete,
                            child: Text('删除分场'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDesignTokens.space4),
                  Text(
                    rangeLabel,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: subScene.isResolved
                          ? palette.secondaryText
                          : palette.danger,
                    ),
                  ),
                  if (subScene.anchor.matchState ==
                          AnchorMatchState.reanchored &&
                      subScene.isResolved) ...[
                    const SizedBox(height: AppDesignTokens.space4),
                    _tag(context, '已随正文移动'),
                  ],
                  if (!subScene.isResolved) ...[
                    const SizedBox(height: AppDesignTokens.space4),
                    _tag(context, '锚点需重新定位', warning: true),
                  ],
                  const SizedBox(height: AppDesignTokens.space8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(left: 8),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: palette.borderStrong, width: 2),
                      ),
                    ),
                    child: Text(
                      excerpt,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                  Text(
                    active
                        ? '当前审阅分场 · ${reviews.length} 条记录'
                        : '${reviews.length} 条审阅记录 · 点击查看',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: active ? palette.primary : palette.tertiaryText,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (active) ...[
            Divider(color: palette.border, height: 1),
            Padding(
              padding: const EdgeInsets.all(AppDesignTokens.space12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: AppDesignTokens.space8,
                    runSpacing: AppDesignTokens.space4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _addReview(context, subScene),
                        icon: const Icon(Icons.note_add_outlined, size: 16),
                        label: const Text('添加审阅记录'),
                      ),
                      TextButton.icon(
                        onPressed: () => onAskAiAboutSubScene(subScene),
                        icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                        label: const Text('带入 AI 对话'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDesignTokens.space8),
                  if (reviews.isEmpty)
                    Text(
                      '这一场还没有审阅记录。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                      ),
                    )
                  else
                    for (final entry in reviews)
                      _reviewCard(context, subScene, entry),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _reviewCard(
    BuildContext context,
    ChapterSubScene subScene,
    SubSceneReviewEntry entry,
  ) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Container(
      margin: const EdgeInsets.only(bottom: AppDesignTokens.space8),
      padding: const EdgeInsets.fromLTRB(
        AppDesignTokens.space8,
        AppDesignTokens.space8,
        AppDesignTokens.space4,
        AppDesignTokens.space8,
      ),
      decoration: BoxDecoration(
        color: palette.canvas,
        borderRadius: AppDesignTokens.borderRadiusSmall,
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppDesignTokens.space8,
                  runSpacing: AppDesignTokens.space4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _tag(context, entry.category.label),
                    Text(
                      entry.reviewer,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: palette.foregroundPrimary,
                        fontWeight: AppDesignTokens.weightMedium,
                      ),
                    ),
                    Text(
                      _formatTimestamp(entry.updatedAtMs),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_ReviewAction>(
                tooltip: '审阅记录操作',
                padding: EdgeInsets.zero,
                onSelected: (action) =>
                    _handleReviewAction(context, subScene, entry, action),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: _ReviewAction.edit, child: Text('编辑记录')),
                  PopupMenuItem(
                    value: _ReviewAction.delete,
                    child: Text('删除记录'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppDesignTokens.space4),
          Text(
            entry.content,
            style: theme.textTheme.bodySmall?.copyWith(
              color: palette.foregroundPrimary,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tag(BuildContext context, String label, {bool warning = false}) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: warning
            ? palette.danger.withValues(alpha: 0.12)
            : palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusSmall,
        border: Border.all(
          color: warning
              ? palette.danger.withValues(alpha: 0.4)
              : palette.border,
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: warning ? palette.danger : palette.secondaryText,
        ),
      ),
    );
  }

  Future<void> _handleSubSceneAction(
    BuildContext context,
    ChapterSubScene subScene,
    int reviewCount,
    _SubSceneAction action,
  ) async {
    switch (action) {
      case _SubSceneAction.rename:
        final title = await showSubSceneTitleDialog(
          context,
          title: '重命名分场',
          initialTitle: subScene.title,
        );
        if (title == null || !context.mounted) return;
        await onRenameSubScene(subScene, title);
      case _SubSceneAction.repair:
        await onRepairSubScene(subScene);
      case _SubSceneAction.delete:
        final confirmed = await _confirmDeleteSubScene(
          context,
          subScene,
          reviewCount,
        );
        if (confirmed != true || !context.mounted) return;
        await onDeleteSubScene(subScene);
    }
  }

  Future<void> _handleReviewAction(
    BuildContext context,
    ChapterSubScene subScene,
    SubSceneReviewEntry entry,
    _ReviewAction action,
  ) async {
    switch (action) {
      case _ReviewAction.edit:
        final result = await showSubSceneReviewDialog(
          context,
          title: '编辑审阅记录',
          initialCategory: entry.category,
          initialReviewer: entry.reviewer,
          initialContent: entry.content,
        );
        if (result == null || !context.mounted) return;
        await onUpdateReview(
          subScene: subScene,
          entry: entry,
          category: result.category,
          reviewer: result.reviewer,
          content: result.content,
        );
      case _ReviewAction.delete:
        onDeleteReview(entry);
    }
  }

  Future<void> _addReview(
    BuildContext context,
    ChapterSubScene subScene,
  ) async {
    final result = await showSubSceneReviewDialog(context);
    if (result == null || !context.mounted) return;
    await onAddReview(
      subScene: subScene,
      category: result.category,
      reviewer: result.reviewer,
      content: result.content,
    );
  }

  String _excerptFor(ChapterSubScene subScene) =>
      (subScene.isResolved ? subScene.anchor.resolvedQuotedText : null) ??
      subScene.quotedText;

  String _rangeLabel(ChapterSubScene subScene) {
    final excerpt = _excerptFor(subScene);
    final paragraphs = excerpt
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .length;
    final chars = subScene.isResolved
        ? subScene.end! - subScene.start!
        : excerpt.length;
    if (!subScene.isResolved) {
      return '原覆盖 $paragraphs 段 · $chars 字';
    }
    return '位置 ${subScene.start}–${subScene.end} · 覆盖 $paragraphs 段 · $chars 字';
  }
}

Future<String?> showSubSceneTitleDialog(
  BuildContext context, {
  String title = '保存为一场戏',
  String initialTitle = '',
}) {
  var value = initialTitle.trim();
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        void confirm() {
          if (value.isNotEmpty) Navigator.of(context).pop(value);
        }

        return DesktopModalDialog(
          title: title,
          width: 420,
          body: TextFormField(
            initialValue: initialTitle,
            autofocus: true,
            decoration: const InputDecoration(hintText: '输入分场标题…'),
            onChanged: (text) => setState(() => value = text.trim()),
            onFieldSubmitted: (_) => confirm(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: value.isNotEmpty ? confirm : null,
              child: const Text('保存'),
            ),
          ],
        );
      },
    ),
  );
}

Future<({SubSceneReviewCategory category, String reviewer, String content})?>
showSubSceneReviewDialog(
  BuildContext context, {
  String title = '添加审阅记录',
  SubSceneReviewCategory initialCategory =
      SubSceneReviewCategory.sentenceChinese,
  String initialReviewer = '作者',
  String initialContent = '',
}) => showDialog(
  context: context,
  builder: (context) => _SubSceneReviewDialog(
    title: title,
    initialCategory: initialCategory,
    initialReviewer: initialReviewer,
    initialContent: initialContent,
  ),
);

class _SubSceneReviewDialog extends StatefulWidget {
  const _SubSceneReviewDialog({
    required this.title,
    required this.initialCategory,
    required this.initialReviewer,
    required this.initialContent,
  });

  final String title;
  final SubSceneReviewCategory initialCategory;
  final String initialReviewer;
  final String initialContent;

  @override
  State<_SubSceneReviewDialog> createState() => _SubSceneReviewDialogState();
}

class _SubSceneReviewDialogState extends State<_SubSceneReviewDialog> {
  late SubSceneReviewCategory _category = widget.initialCategory;
  late final _reviewerController = TextEditingController(
    text: widget.initialReviewer,
  );
  late final _contentController = TextEditingController(
    text: widget.initialContent,
  );

  @override
  void dispose() {
    _reviewerController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  bool get _canConfirm =>
      _reviewerController.text.trim().isNotEmpty &&
      _contentController.text.trim().isNotEmpty;

  void _confirm() {
    if (!_canConfirm) return;
    Navigator.of(context).pop((
      category: _category,
      reviewer: _reviewerController.text.trim(),
      content: _contentController.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return DesktopModalDialog(
      title: widget.title,
      width: 440,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InputDecorator(
            decoration: const InputDecoration(
              labelText: '审阅类别',
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<SubSceneReviewCategory>(
                isExpanded: true,
                value: _category,
                items: [
                  for (final category in SubSceneReviewCategory.values)
                    DropdownMenuItem(
                      value: category,
                      child: Text(category.label),
                    ),
                ],
                onChanged: (value) {
                  setState(() => _category = value!);
                },
              ),
            ),
          ),
          const SizedBox(height: AppDesignTokens.space12),
          TextField(
            controller: _reviewerController,
            decoration: const InputDecoration(
              labelText: '审阅者',
              hintText: '作者或模型名称',
              helperText: '不同模型请分别填写名称，便于以后比较。',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppDesignTokens.space12),
          TextField(
            controller: _contentController,
            minLines: 3,
            maxLines: 6,
            autofocus: true,
            decoration: const InputDecoration(hintText: '记录这次审阅的发现…'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _canConfirm ? _confirm : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<bool?> _confirmDeleteSubScene(
  BuildContext context,
  ChapterSubScene subScene,
  int reviewCount,
) => showDialog<bool>(
  context: context,
  builder: (context) => DesktopModalDialog(
    title: '删除分场',
    width: 420,
    body: Text(
      reviewCount == 0
          ? '删除“${subScene.title}”？分场边界会被移除，正文不会改变。'
          : '删除“${subScene.title}”及其 $reviewCount 条审阅记录？正文不会改变，审阅记录无法恢复。',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('删除'),
      ),
    ],
  ),
);

String _formatTimestamp(int ms) {
  final time = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

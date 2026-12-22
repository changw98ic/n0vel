import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/state/app_draft_store.dart';
import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../../../domain/workspace_models.dart';
import '../editor/workbench_editor_controller.dart';
import '../editor/workbench_editor_models.dart';
import '../editor/workbench_editor_view.dart';
import '../editor/workbench_word_counter.dart';
import 'workbench_shell_page.dart';

class WorkbenchEditorPane extends StatefulWidget {
  const WorkbenchEditorPane({
    super.key,
    required this.scene,
    required this.persistenceStatus,
    required this.draftController,
    required this.focusNode,
    required this.scrollController,
    required this.undoController,
    required this.editorKey,
    required this.typography,
    required this.focusTier,
    required this.canvasOverlays,
    required this.isDirty,
    required this.readOnly,
    required this.isChapterDrawerOpen,
    required this.isAiOpen,
    this.isRightPaneOpen = true,
    required this.onToggleChapterDrawer,
    required this.onCreateFirstChapter,
    required this.onChangeWritingStatus,
    required this.onFind,
    required this.onReplace,
    required this.onOpenSnapshots,
    required this.onOpenCommandPalette,
    required this.onToggleDeepFocus,
    required this.onToggleAi,
    this.onAutoFormat,
    this.projectTitle = '',
    this.onOpenShelf,
    this.onOpenReadingMode,
    this.onHoverChanged,
    this.onQuickMarkTrigger,
    this.contextMenuBuilder,
    this.topEdgeBanner,
    this.onOpenTutorial,
    this.pinnedOutlineTitle,
    this.pinnedOutlineBody,
    this.isPinnedOutline = false,
    this.onTogglePinnedOutline,
    this.moreActions = const {},
  });

  final SceneRecord? scene;
  final String projectTitle;
  final VoidCallback? onOpenShelf;
  final VoidCallback? onOpenReadingMode;
  final DraftPersistenceStatus persistenceStatus;
  final WorkbenchTextEditingController draftController;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final UndoHistoryController undoController;
  final GlobalKey<WorkbenchEditorState> editorKey;
  final EditorTypographyConfig typography;
  final FocusTier focusTier;
  final List<Widget> canvasOverlays;
  final bool isDirty;
  final bool readOnly;
  final bool isChapterDrawerOpen;
  final bool isAiOpen;
  final bool isRightPaneOpen;
  final VoidCallback onToggleChapterDrawer;
  final VoidCallback onCreateFirstChapter;
  final ValueChanged<SceneWritingStatus>? onChangeWritingStatus;
  final VoidCallback onFind;
  final VoidCallback onReplace;
  final VoidCallback onOpenSnapshots;
  final VoidCallback onOpenCommandPalette;
  final VoidCallback onToggleDeepFocus;
  final VoidCallback onToggleAi;
  final VoidCallback? onAutoFormat;
  final ValueChanged<EditorHoverHit?>? onHoverChanged;
  final ValueChanged<QuickMarkPointerTrigger>? onQuickMarkTrigger;
  final EditableTextContextMenuBuilder? contextMenuBuilder;
  final Widget? topEdgeBanner;
  final VoidCallback? onOpenTutorial;
  final String? pinnedOutlineTitle;
  final String? pinnedOutlineBody;
  final bool isPinnedOutline;
  final VoidCallback? onTogglePinnedOutline;
  final Map<String, VoidCallback> moreActions;

  @override
  State<WorkbenchEditorPane> createState() => _WorkbenchEditorPaneState();
}

class _WorkbenchEditorPaneState extends State<WorkbenchEditorPane> {
  bool _hoveringTopEdge = false;

  @override
  void didUpdateWidget(WorkbenchEditorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusTier != widget.focusTier) _hoveringTopEdge = false;
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final isDeep = widget.focusTier == FocusTier.deep;
    final scene = widget.scene;
    return Material(
      key: WorkbenchShellPage.editorPaneKey,
      color: palette.canvas,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: isDeep || scene == null
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        children: [
                          _toolbar(context, scene),
                          Divider(
                            color: palette.border.withValues(alpha: 0.65),
                            height: 1,
                          ),
                        ],
                      ),
              ),
              if (!isDeep &&
                  scene != null &&
                  widget.isPinnedOutline &&
                  (widget.pinnedOutlineTitle?.trim().isNotEmpty ?? false))
                _withinMeasure(_pinnedOutlineCard(context)),
              if (widget.topEdgeBanner case final banner?)
                _withinMeasure(banner),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (scene == null)
                      Center(
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: widget.onCreateFirstChapter,
                              icon: const Icon(Icons.add),
                              label: const Text('创建第一章'),
                            ),
                            if (widget.onOpenShelf != null)
                              OutlinedButton.icon(
                                onPressed: widget.onOpenShelf,
                                icon: const Icon(Icons.arrow_back_outlined),
                                label: const Text('返回书架'),
                              ),
                          ],
                        ),
                      )
                    else
                      _buildEditor(),
                    ...widget.canvasOverlays,
                  ],
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: isDeep || scene == null
                    ? const SizedBox(width: double.infinity)
                    : _withinMeasure(_footer(context)),
              ),
            ],
          ),
          if (isDeep)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: MouseRegion(
                onEnter: (_) => setState(() => _hoveringTopEdge = true),
                onExit: (_) => setState(() => _hoveringTopEdge = false),
                child: _hoveringTopEdge
                    ? Material(
                        color: palette.elevated,
                        shape: Border(
                          bottom: BorderSide(color: palette.border),
                        ),
                        child: _toolbar(context, scene, reveal: true),
                      )
                    : Align(
                        alignment: Alignment.topRight,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10, right: 20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: palette.subtle.withValues(alpha: 0.9),
                              borderRadius: AppDesignTokens.borderRadiusSmall,
                              border: Border.all(color: palette.border),
                            ),
                            child: Text(
                              'Esc 退出专注',
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: palette.secondaryText.withValues(
                                      alpha: 0.9,
                                    ),
                                  ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEditor() => WorkbenchEditor(
    key: widget.editorKey,
    textFieldKey: WorkbenchShellPage.editorTextFieldKey,
    controller: widget.draftController,
    focusNode: widget.focusNode,
    scrollController: widget.scrollController,
    undoController: widget.undoController,
    typography: widget.typography,
    readOnly: widget.readOnly,
    expandToFullCanvas: !widget.isRightPaneOpen,
    isDeepFocus: widget.focusTier == FocusTier.deep,
    backgroundColor: Colors.transparent,
    hintText: '开始写作…',
    onHoverChanged: widget.onHoverChanged,
    onQuickMarkTrigger: widget.onQuickMarkTrigger,
    contextMenuBuilder: widget.contextMenuBuilder,
  );

  Widget _withinMeasure(Widget child) => LayoutBuilder(
    builder: (context, constraints) {
      final expanded = !widget.isRightPaneOpen;
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: expanded ? 20.0 : 12.0),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
    },
  );

  Widget _pinnedOutlineCard(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final body = widget.pinnedOutlineBody?.trim() ?? '';
    final title = widget.pinnedOutlineTitle?.trim() ?? '';
    return Container(
      key: WorkbenchShellPage.pinnedOutlineCardKey,
      margin: const EdgeInsets.only(top: AppDesignTokens.space8),
      padding: const EdgeInsets.fromLTRB(
        AppDesignTokens.space12,
        AppDesignTokens.space8,
        AppDesignTokens.space4,
        AppDesignTokens.space8,
      ),
      decoration: BoxDecoration(
        color: palette.elevated,
        border: Border.all(color: palette.border),
        borderRadius: AppDesignTokens.borderRadiusMedium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.push_pin, size: 14, color: palette.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '本章细纲 · $title',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.foregroundPrimary,
                    fontWeight: AppDesignTokens.weightSemibold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: '取消固定显示细纲',
                iconSize: 15,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: EdgeInsets.zero,
                onPressed: widget.onTogglePinnedOutline,
                icon: Icon(Icons.close, color: palette.tertiaryText),
              ),
            ],
          ),
          if (body.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 112),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(right: AppDesignTokens.space8),
                child: SelectableText(
                  body,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: palette.foregroundPrimary,
                    height: 1.5,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _toolbar(
    BuildContext context,
    SceneRecord? scene, {
    bool reveal = false,
  }) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final modifier = isMac ? '⌘' : 'Ctrl+';
    final shift = isMac ? '⇧' : 'Shift+';

    Widget button(
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      Key? key,
      bool selected = false,
    }) => IconButton(
      key: key,
      tooltip: tooltip,
      iconSize: 18,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      padding: EdgeInsets.zero,
      isSelected: selected,
      onPressed: onPressed,
      icon: Icon(
        icon,
        color: selected ? palette.primary : palette.secondaryText,
      ),
    );

    Widget subtleAction({
      required IconData icon,
      required String label,
      required String tooltip,
      required VoidCallback onPressed,
      Key? key,
      bool selected = false,
    }) => Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        borderRadius: AppDesignTokens.borderRadiusSmall,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? palette.primary : palette.secondaryText,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: selected ? palette.primary : palette.secondaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final chapterSwitcher = Tooltip(
      message: '章节目录 ($modifier\\)',
      child: InkWell(
        key: WorkbenchShellPage.chapterListToggleKey,
        borderRadius: AppDesignTokens.borderRadiusSmall,
        onTap: widget.onToggleChapterDrawer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  scene?.title ?? '未命名章节',
                  key: WorkbenchShellPage.editorSurfaceHeaderKey,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: palette.foregroundPrimary,
                    fontWeight: AppDesignTokens.weightSemibold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                widget.isChapterDrawerOpen
                    ? Icons.keyboard_arrow_up
                    : Icons.keyboard_arrow_down,
                size: 16,
                color: widget.isChapterDrawerOpen
                    ? palette.primary
                    : palette.tertiaryText,
              ),
            ],
          ),
        ),
      ),
    );
    final shelf = widget.onOpenShelf == null
        ? null
        : Tooltip(
            message: '返回书架',
            child: InkWell(
              borderRadius: AppDesignTokens.borderRadiusSmall,
              onTap: widget.onOpenShelf,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_ios_new,
                      size: 12,
                      color: palette.tertiaryText,
                    ),
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Text(
                        widget.projectTitle.isEmpty
                            ? '书架'
                            : widget.projectTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: palette.tertiaryText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
    final hasOutline = widget.pinnedOutlineTitle?.trim().isNotEmpty ?? false;
    final ai = button(
      Icons.auto_awesome_outlined,
      'AI 对话',
      widget.onToggleAi,
      selected: widget.isAiOpen,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 460;
        return SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: reveal
                  ? [
                      TextButton(
                        onPressed: widget.onToggleDeepFocus,
                        child: const Text('退出专注 (Esc)'),
                      ),
                      const SizedBox(width: AppDesignTokens.space8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: chapterSwitcher,
                        ),
                      ),
                      ai,
                    ]
                  : [
                      if (shelf != null && !compact) ...[
                        shelf,
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            '/',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: palette.borderStrong,
                            ),
                          ),
                        ),
                      ] else if (widget.onOpenShelf != null && compact)
                        button(
                          Icons.arrow_back_ios_new,
                          '返回书架',
                          widget.onOpenShelf!,
                        ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: chapterSwitcher,
                        ),
                      ),
                      if (widget.onAutoFormat != null && !compact)
                        subtleAction(
                          icon: Icons.format_indent_increase_rounded,
                          label: '排版',
                          tooltip: '一键自动排版（首行缩进与段距）',
                          onPressed: widget.onAutoFormat!,
                        ),
                      if (hasOutline &&
                          widget.onTogglePinnedOutline != null &&
                          !compact)
                        subtleAction(
                          key: WorkbenchShellPage.pinnedOutlineToggleKey,
                          icon: widget.isPinnedOutline
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          label: widget.isPinnedOutline ? '已固定细纲' : '细纲',
                          tooltip: widget.isPinnedOutline
                              ? '取消固定显示本章细纲'
                              : '固定显示本章细纲',
                          selected: widget.isPinnedOutline,
                          onPressed: widget.onTogglePinnedOutline!,
                        ),
                      if (!compact)
                        subtleAction(
                          icon: Icons.center_focus_strong_outlined,
                          label: '专注',
                          tooltip: '专注模式 ($modifier${shift}F)',
                          onPressed: widget.onToggleDeepFocus,
                        ),
                      if (widget.onOpenTutorial != null)
                        button(
                          Icons.help_outline,
                          '新手教程',
                          widget.onOpenTutorial!,
                        ),
                      PopupMenuButton<VoidCallback>(
                        tooltip: '更多',
                        icon: Icon(
                          Icons.more_horiz,
                          size: 18,
                          color: palette.secondaryText,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 168),
                        onSelected: (action) => action(),
                        itemBuilder: (_) {
                          final undo = widget.undoController;
                          return [
                            if (compact && widget.onAutoFormat != null) ...[
                              PopupMenuItem(
                                value: widget.onAutoFormat!,
                                child: const Text('自动排版'),
                              ),
                            ],
                            if (compact &&
                                hasOutline &&
                                widget.onTogglePinnedOutline != null)
                              PopupMenuItem(
                                value: widget.onTogglePinnedOutline!,
                                child: Text(
                                  widget.isPinnedOutline ? '取消固定细纲' : '固定显示细纲',
                                ),
                              ),
                            if (widget.onOpenReadingMode != null)
                              PopupMenuItem(
                                value: widget.onOpenReadingMode!,
                                child: const Text('阅读模式'),
                              ),
                            PopupMenuItem(
                              value: undo.undo,
                              enabled: undo.value.canUndo && !widget.readOnly,
                              child: Text('撤销 (${modifier}Z)'),
                            ),
                            PopupMenuItem(
                              value: undo.redo,
                              enabled: undo.value.canRedo && !widget.readOnly,
                              child: Text('重做 ($modifier${shift}Z)'),
                            ),
                            PopupMenuItem(
                              value: widget.onFind,
                              child: Text('查找 (${modifier}F)'),
                            ),
                            PopupMenuItem(
                              value: widget.onReplace,
                              child: Text('替换 (${modifier}H)'),
                            ),
                            PopupMenuItem(
                              value: widget.onOpenCommandPalette,
                              child: Text('命令面板 (${modifier}K)'),
                            ),
                            if (compact)
                              PopupMenuItem(
                                value: widget.onToggleDeepFocus,
                                child: Text('专注模式 ($modifier${shift}F)'),
                              ),
                            if (widget.moreActions.isNotEmpty)
                              const PopupMenuDivider(),
                            for (final entry in widget.moreActions.entries)
                              PopupMenuItem(
                                value: entry.value,
                                child: Text(entry.key),
                              ),
                          ];
                        },
                      ),
                    ],
            ),
          ),
        );
      },
    );
  }

  Widget _footer(BuildContext context) {
    final stats = countEffectiveManuscriptWords(widget.draftController.text);
    final palette = desktopPalette(context);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Color.lerp(palette.tertiaryText, palette.foregroundPrimary, 0.2),
    );
    final status = switch (widget.persistenceStatus) {
      DraftPersistenceStatus.saved => widget.isDirty ? '有未保存的修改' : '已保存',
      DraftPersistenceStatus.saving => '保存中…',
      DraftPersistenceStatus.failed => '保存失败',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDesignTokens.space12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Tooltip(
            message:
                '正文 ${stats.effectiveWords} 字 · '
                '含标点 ${stats.nonWhitespaceChars} 字符 · ${stats.paragraphCount} 段',
            child: Text('${stats.effectiveWords} 字', style: style),
          ),
          Text(
            status,
            key: WorkbenchShellPage.editorSurfaceMetaKey,
            style: widget.persistenceStatus == DraftPersistenceStatus.failed
                ? style?.copyWith(color: palette.danger)
                : style,
          ),
        ],
      ),
    );
  }
}

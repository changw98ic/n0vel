import 'dart:math' as math;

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
                          Divider(color: palette.border, height: 1),
                        ],
                      ),
              ),
              if (widget.topEdgeBanner case final banner?)
                _withinMeasure(banner),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (scene == null)
                      Center(
                        child: FilledButton.icon(
                          onPressed: widget.onCreateFirstChapter,
                          icon: const Icon(Icons.add),
                          label: const Text('创建第一章'),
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
                    : const SizedBox(height: AppDesignTokens.space24),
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
    backgroundColor: Colors.transparent,
    hintText: '开始写作…',
    onHoverChanged: widget.onHoverChanged,
    onQuickMarkTrigger: widget.onQuickMarkTrigger,
    contextMenuBuilder: widget.contextMenuBuilder,
  );

  Widget _withinMeasure(Widget child) => AnimatedAlign(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    alignment: widget.isRightPaneOpen ? Alignment.topLeft : Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: widget.isRightPaneOpen
            ? widget.typography.maxWidth
            : math.max(widget.typography.maxWidth, 920.0),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.isRightPaneOpen ? 36 : 48,
          0,
          widget.isRightPaneOpen ? AppDesignTokens.space24 : 48,
          0,
        ),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );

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

    final chapters = button(
      Icons.view_sidebar_outlined,
      '章节目录 ($modifier\\)',
      widget.onToggleChapterDrawer,
      key: WorkbenchShellPage.chapterListToggleKey,
      selected: widget.isChapterDrawerOpen,
    );
    final shelf = widget.onOpenShelf == null
        ? null
        : Tooltip(
            message: '返回书架',
            child: InkWell(
              borderRadius: AppDesignTokens.borderRadiusSmall,
              onTap: widget.onOpenShelf,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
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
                          color: palette.secondaryText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
    final ai = button(
      Icons.auto_awesome_outlined,
      'AI 对话',
      widget.onToggleAi,
      selected: widget.isAiOpen,
    );
    final title = Expanded(
      child: Text(
        scene?.title ?? '',
        key: WorkbenchShellPage.editorSurfaceHeaderKey,
        style: theme.textTheme.titleSmall?.copyWith(
          color: palette.foregroundPrimary,
          fontWeight: AppDesignTokens.weightSemibold,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 460;
        return SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: reveal
                  ? [
                      TextButton(
                        onPressed: widget.onToggleDeepFocus,
                        child: const Text('退出专注 (Esc)'),
                      ),
                      const SizedBox(width: AppDesignTokens.space8),
                      title,
                      chapters,
                      ai,
                    ]
                  : [
                      if (shelf != null && !compact) ...[
                        shelf,
                        const SizedBox(width: 2),
                      ] else if (widget.onOpenShelf != null && compact)
                        button(
                          Icons.arrow_back_ios_new,
                          '返回书架',
                          widget.onOpenShelf!,
                        ),
                      chapters,
                      const SizedBox(width: 8),
                      title,
                      if (widget.onAutoFormat != null && !compact)
                        button(
                          Icons.format_indent_increase_rounded,
                          '自动排版',
                          widget.onAutoFormat!,
                        ),
                      if (!compact)
                        button(
                          Icons.center_focus_strong_outlined,
                          '专注模式 ($modifier${shift}F)',
                          widget.onToggleDeepFocus,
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
                            if (compact && widget.onAutoFormat != null)
                              PopupMenuItem(
                                value: widget.onAutoFormat!,
                                child: const Text('自动排版'),
                              ),
                            if (widget.onOpenReadingMode != null)
                              PopupMenuItem(
                                value: widget.onOpenReadingMode!,
                                child: const Text('阅读模式'),
                              ),
                            if (scene != null &&
                                widget.onChangeWritingStatus != null) ...[
                              const PopupMenuDivider(),
                              for (final status in SceneWritingStatus.values)
                                PopupMenuItem(
                                  value: () =>
                                      widget.onChangeWritingStatus!(status),
                                  child: Row(
                                    children: [
                                      Icon(
                                        scene.writingStatus == status
                                            ? Icons.check
                                            : Icons.circle_outlined,
                                        size: 14,
                                        color: scene.writingStatus == status
                                            ? palette.primary
                                            : palette.tertiaryText,
                                      ),
                                      const SizedBox(width: 8),
                                      Text('状态：${status.workbenchLabel}'),
                                    ],
                                  ),
                                ),
                              const PopupMenuDivider(),
                            ],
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

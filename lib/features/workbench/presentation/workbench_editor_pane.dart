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
    required this.contextPeek,
    required this.canvasOverlays,
    required this.isDirty,
    required this.readOnly,
    required this.isChapterDrawerOpen,
    required this.isAiOpen,
    required this.onToggleChapterDrawer,
    required this.onCreateFirstChapter,
    required this.onChangeWritingStatus,
    required this.onFind,
    required this.onOpenSnapshots,
    required this.onOpenCommandPalette,
    required this.onToggleDeepFocus,
    required this.onToggleAi,
  });

  final SceneRecord? scene;
  final DraftPersistenceStatus persistenceStatus;
  final WorkbenchTextEditingController draftController;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final UndoHistoryController undoController;
  final GlobalKey<WorkbenchEditorState> editorKey;
  final EditorTypographyConfig typography;
  final FocusTier focusTier;
  final Widget contextPeek;
  final List<Widget> canvasOverlays;
  final bool isDirty;
  final bool readOnly;
  final bool isChapterDrawerOpen;
  final bool isAiOpen;
  final VoidCallback onToggleChapterDrawer;
  final VoidCallback onCreateFirstChapter;
  final ValueChanged<SceneWritingStatus> onChangeWritingStatus;
  final VoidCallback onFind;
  final VoidCallback onOpenSnapshots;
  final VoidCallback onOpenCommandPalette;
  final VoidCallback onToggleDeepFocus;
  final VoidCallback onToggleAi;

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
      color: palette.surface,
      borderRadius: AppDesignTokens.borderRadiusLarge,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSize(
                duration: AppDesignTokens.durationFast,
                alignment: Alignment.topCenter,
                child: isDeep || scene == null
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        children: [
                          _toolbar(context, scene),
                          _withinMeasure(widget.contextPeek),
                        ],
                      ),
              ),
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
                      WorkbenchEditor(
                        key: widget.editorKey,
                        textFieldKey: WorkbenchShellPage.editorTextFieldKey,
                        controller: widget.draftController,
                        focusNode: widget.focusNode,
                        scrollController: widget.scrollController,
                        undoController: widget.undoController,
                        typography: widget.typography,
                        readOnly: widget.readOnly,
                        backgroundColor: Colors.transparent,
                        hintText: '开始书写当前章节正文…',
                      ),
                    ...widget.canvasOverlays,
                  ],
                ),
              ),
              AnimatedSize(
                duration: AppDesignTokens.durationFast,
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
                        elevation: 2,
                        color: palette.elevated,
                        child: Column(
                          children: [
                            if (scene != null) _toolbar(context, scene),
                            TextButton(
                              onPressed: widget.onToggleDeepFocus,
                              child: const Text('退出极致专注 (Esc)'),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(height: 24),
              ),
            ),
        ],
      ),
    );
  }

  Widget _withinMeasure(Widget child) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: widget.typography.maxWidth),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDesignTokens.space24,
        ),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );

  Widget _toolbar(BuildContext context, SceneRecord scene) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);

    Widget button(
      IconData icon,
      String tooltip,
      VoidCallback? onPressed, {
      Key? key,
      bool selected = false,
    }) => IconButton(
      key: key,
      tooltip: tooltip,
      iconSize: 19,
      visualDensity: VisualDensity.compact,
      isSelected: selected,
      onPressed: onPressed,
      icon: Icon(icon, color: selected ? palette.primary : null),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDesignTokens.space12),
      child: Row(
        children: [
          button(
            Icons.view_sidebar_outlined,
            '切换章节抽屉',
            widget.onToggleChapterDrawer,
            key: WorkbenchShellPage.chapterListToggleKey,
            selected: widget.isChapterDrawerOpen,
          ),
          Expanded(
            child: Text(
              scene.title,
              key: WorkbenchShellPage.editorSurfaceHeaderKey,
              style: theme.textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          PopupMenuButton<SceneWritingStatus>(
            tooltip: '修改写作状态',
            initialValue: scene.writingStatus,
            onSelected: widget.onChangeWritingStatus,
            itemBuilder: (_) => [
              for (final status in SceneWritingStatus.values)
                PopupMenuItem(
                  value: status,
                  child: Text(status.workbenchLabel),
                ),
            ],
            child: Chip(
              label: Text(scene.writingStatus.workbenchLabel),
              visualDensity: VisualDensity.compact,
            ),
          ),
          Flexible(
            child: Wrap(
              alignment: WrapAlignment.end,
              children: [
                ValueListenableBuilder<UndoHistoryValue>(
                  valueListenable: widget.undoController,
                  builder: (_, value, _) => button(
                    Icons.undo,
                    '撤销',
                    value.canUndo && !widget.readOnly
                        ? widget.undoController.undo
                        : null,
                  ),
                ),
                ValueListenableBuilder<UndoHistoryValue>(
                  valueListenable: widget.undoController,
                  builder: (_, value, _) => button(
                    Icons.redo,
                    '重做',
                    value.canRedo && !widget.readOnly
                        ? widget.undoController.redo
                        : null,
                  ),
                ),
                button(Icons.search, '查找正文', widget.onFind),
                button(
                  Icons.history,
                  '版本恢复点',
                  widget.onOpenSnapshots,
                  key: WorkbenchShellPage.openVersionsButtonKey,
                ),
                button(Icons.terminal, '命令面板', widget.onOpenCommandPalette),
                button(Icons.fullscreen, '切换极致专注', widget.onToggleDeepFocus),
                button(
                  Icons.auto_awesome_outlined,
                  'AI 写作助手',
                  widget.onToggleAi,
                  key: WorkbenchShellPage.aiToolButtonKey,
                  selected: widget.isAiOpen,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final stats = countEffectiveManuscriptWords(widget.draftController.text);
    final palette = desktopPalette(context);
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: palette.secondaryText);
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

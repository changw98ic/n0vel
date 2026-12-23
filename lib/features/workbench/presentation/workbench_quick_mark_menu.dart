import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/quick_mark_models.dart';

Color quickMarkCategoryAccent(
  QuickMarkCategory category,
  DesktopPalette palette,
) => switch (category) {
  QuickMarkCategory.typo || QuickMarkCategory.plotLogic => palette.danger,
  QuickMarkCategory.unnaturalExpression ||
  QuickMarkCategory.dialogueRevision => palette.info,
  QuickMarkCategory.characterOoc || QuickMarkCategory.pacing => palette.primary,
  QuickMarkCategory.expandDescription ||
  QuickMarkCategory.trimRedundancy => palette.success,
  QuickMarkCategory.custom => palette.foregroundPrimary,
};

Future<({QuickMarkCategory category, String note})?> showQuickMarkPickerPopover(
  BuildContext context, {
  Offset? anchor,
  String? quotedText,
}) async {
  return showDialog<({QuickMarkCategory category, String note})>(
    context: context,
    builder: (context) => _QuickMarkComposerDialog(quotedText: quotedText),
  );
}

class _QuickMarkComposerDialog extends StatefulWidget {
  const _QuickMarkComposerDialog({this.quotedText});

  final String? quotedText;

  @override
  State<_QuickMarkComposerDialog> createState() =>
      _QuickMarkComposerDialogState();
}

class _QuickMarkComposerDialogState extends State<_QuickMarkComposerDialog> {
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _noteFocusNode = FocusNode();
  QuickMarkCategory? _selectedCategory;
  final Set<QuickMarkCategory> _appliedCategories = {};

  @override
  void dispose() {
    _noteController.dispose();
    _noteFocusNode.dispose();
    super.dispose();
  }

  void _insertQuickOption(QuickMarkCategory category) {
    final current = _noteController.text;
    final trimmed = current.trimRight();
    final endsWithPunctuation =
        trimmed.isNotEmpty &&
        '。！？；，、.,;!?'.contains(trimmed[trimmed.length - 1]);
    final insertion = trimmed.isEmpty
        ? category.label
        : endsWithPunctuation
        ? '$trimmed${category.label}'
        : '$trimmed；${category.label}';
    _noteController.value = TextEditingValue(
      text: insertion,
      selection: TextSelection.collapsed(offset: insertion.length),
    );
    setState(() {
      _selectedCategory ??= category;
      _appliedCategories.add(category);
    });
    _noteFocusNode.requestFocus();
  }

  void _confirm() {
    final text = _noteController.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop((
      category: _selectedCategory ?? QuickMarkCategory.custom,
      note: text,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final presets = [
      for (final category in QuickMarkCategory.values)
        if (category != QuickMarkCategory.custom) category,
    ];
    final canConfirm = _noteController.text.trim().isNotEmpty;

    final quote = widget.quotedText?.trim() ?? '';
    return DesktopModalDialog(
      title: '添加标注',
      width: 440,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (quote.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: palette.canvas,
                borderRadius: AppDesignTokens.borderRadiusSmall,
                border: const Border(
                  left: BorderSide(color: appImpastoVermilion, width: 2.5),
                ),
              ),
              child: Text(
                quote,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.secondaryText,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: AppDesignTokens.space12),
          ],
          TextField(
            controller: _noteController,
            focusNode: _noteFocusNode,
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _confirm(),
            decoration: const InputDecoration(
              labelText: '标注意见',
              hintText: '写下你的修改意见…',
            ),
          ),
          const SizedBox(height: AppDesignTokens.space12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final category in presets)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: _appliedCategories.contains(category)
                      ? palette.subtle
                      : palette.surface,
                  side: BorderSide(
                    color: _appliedCategories.contains(category)
                        ? palette.primary
                        : palette.border,
                  ),
                  avatar: Icon(
                    Icons.circle,
                    size: 7,
                    color: quickMarkCategoryAccent(category, palette),
                  ),
                  label: Text(
                    category.label,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: _appliedCategories.contains(category)
                          ? palette.primary
                          : palette.foregroundPrimary,
                    ),
                  ),
                  onPressed: () => _insertQuickOption(category),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canConfirm ? _confirm : null,
          child: const Text('添加标注'),
        ),
      ],
    );
  }
}

Future<String?> showQuickMarkNoteDialog(
  BuildContext context, {
  String title = '编辑标注说明',
  String initialNote = '',
  bool requireNonEmpty = false,
  String fieldLabel = '标注说明',
  String hintText = '输入说明…',
}) {
  var value = initialNote.trim();
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final canConfirm = !requireNonEmpty || value.isNotEmpty;
        void confirm() {
          if (!requireNonEmpty || value.isNotEmpty) {
            Navigator.of(context).pop(value);
          }
        }

        return DesktopModalDialog(
          title: title,
          width: DesktopLayoutTokens.workbenchToolWindowWidth,
          body: TextFormField(
            initialValue: initialNote,
            autofocus: true,
            decoration: InputDecoration(
              labelText: fieldLabel,
              hintText: hintText,
            ),
            onChanged: (text) => setState(() => value = text.trim()),
            onFieldSubmitted: (_) => confirm(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: canConfirm ? confirm : null,
              child: const Text('确认'),
            ),
          ],
        );
      },
    ),
  );
}

Widget buildWorkbenchSelectionContextMenu(
  BuildContext context,
  EditableTextState editableTextState, {
  required void Function(QuickMarkCategory category, String note) onQuickMark,
  required VoidCallback onAskAiAboutSelection,
  VoidCallback? onSaveAsSubScene,
}) {
  final palette = desktopPalette(context);
  final theme = Theme.of(context);
  final editingItems = editableTextState.contextMenuButtonItems;
  final anchor = editableTextState.contextMenuAnchors.primaryAnchor;
  final hasSelection =
      !editableTextState.textEditingValue.selection.isCollapsed;
  if (editingItems.isEmpty && !hasSelection) return const SizedBox.shrink();

  Widget action(String label, VoidCallback? onPressed) =>
      DesktopTextSelectionToolbarButton(
        onPressed: onPressed,
        child: Text(label, style: TextStyle(color: palette.foregroundPrimary)),
      );

  return Theme(
    data: theme.copyWith(
      cardTheme: theme.cardTheme.copyWith(
        color: palette.elevated,
        surfaceTintColor: palette.elevated,
      ),
    ),
    child: DesktopTextSelectionToolbar(
      anchor: anchor,
      children: [
        for (final item in editingItems)
          action(switch (item.type) {
            ContextMenuButtonType.cut => '剪切',
            ContextMenuButtonType.copy => '复制',
            ContextMenuButtonType.paste => '粘贴',
            ContextMenuButtonType.selectAll => '全选',
            _ => AdaptiveTextSelectionToolbar.getButtonLabel(context, item),
          }, item.onPressed),
        if (hasSelection) ...[
          if (editingItems.isNotEmpty)
            Divider(color: palette.border, height: AppDesignTokens.space8),
          action('快速标注', () async {
            final editorContext = editableTextState.context;
            final value = editableTextState.textEditingValue;
            final selectedQuote =
                value.selection.isValid && !value.selection.isCollapsed
                ? value.selection.textInside(value.text)
                : null;
            editableTextState.hideToolbar();
            final result = await showQuickMarkPickerPopover(
              editorContext,
              anchor: anchor,
              quotedText: selectedQuote,
            );
            if (editorContext.mounted && result != null) {
              onQuickMark(result.category, result.note);
            }
          }),
          action('带入 AI 对话讨论', () {
            editableTextState.hideToolbar();
            onAskAiAboutSelection();
          }),
          if (onSaveAsSubScene != null)
            action('保存为分场', () {
              editableTextState.hideToolbar();
              onSaveAsSubScene();
            }),
        ],
      ],
    ),
  );
}

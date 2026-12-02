import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_status_modal.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/quick_mark_models.dart';
import 'workbench_inline_ai_actions.dart';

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
}) async {
  final palette = desktopPalette(context);
  final overlay =
      Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final point = anchor == null
      ? overlay.size.center(Offset.zero)
      : overlay.globalToLocal(anchor);
  final category = await showMenu<QuickMarkCategory>(
    context: context,
    position: RelativeRect.fromSize(
      Rect.fromPoints(point, point),
      overlay.size,
    ),
    color: palette.elevated,
    surfaceTintColor: palette.elevated,
    elevation: AppDesignTokens.elevationMedium,
    menuPadding: const EdgeInsets.symmetric(vertical: AppDesignTokens.space4),
    shape: RoundedRectangleBorder(
      borderRadius: AppDesignTokens.borderRadiusMedium,
      side: BorderSide(color: palette.border),
    ),
    items: [
      for (final category in QuickMarkCategory.values)
        PopupMenuItem(
          value: category,
          height: AppDesignTokens.space32,
          child: Row(
            children: [
              Icon(
                Icons.circle,
                size: AppDesignTokens.space8,
                color: quickMarkCategoryAccent(category, palette),
              ),
              const SizedBox(width: AppDesignTokens.space12),
              Flexible(
                child: Text(
                  category.label,
                  style: TextStyle(color: palette.foregroundPrimary),
                ),
              ),
            ],
          ),
        ),
    ],
  );
  if (category == null) return null;
  if (category != QuickMarkCategory.custom) {
    return (category: category, note: '');
  }
  if (!context.mounted) return null;
  final note = await showQuickMarkNoteDialog(
    context,
    title: category.label,
    requireNonEmpty: true,
  );
  return note == null ? null : (category: category, note: note);
}

Future<String?> showQuickMarkNoteDialog(
  BuildContext context, {
  String title = '编辑标注说明',
  String initialNote = '',
  bool requireNonEmpty = false,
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
            decoration: const InputDecoration(hintText: '输入说明…'),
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
  required ValueChanged<InlineAiPreset> onInlineAiPreset,
  required bool Function() canRunInlineAi,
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
            editableTextState.hideToolbar();
            final result = await showQuickMarkPickerPopover(
              editorContext,
              anchor: anchor,
            );
            if (editorContext.mounted && result != null) {
              onQuickMark(result.category, result.note);
            }
          }),
          if (canRunInlineAi())
            for (final preset in InlineAiPreset.values)
              action(preset.label, () {
                editableTextState.hideToolbar();
                onInlineAiPreset(preset);
              })
          else
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDesignTokens.space20,
                vertical: AppDesignTokens.space8,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '配置 AI 后可用',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: palette.tertiaryText,
                  ),
                ),
              ),
            ),
        ],
      ],
    ),
  );
}

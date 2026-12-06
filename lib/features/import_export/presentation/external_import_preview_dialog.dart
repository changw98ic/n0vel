import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../data/external_document_importer.dart';

Future<ExternalImportPlan?> showExternalImportPreviewDialog(
  BuildContext context, {
  required ExternalImportPlan initialPlan,
}) {
  return showDialog<ExternalImportPlan>(
    context: context,
    barrierLabel: '关闭导入预览',
    builder: (dialogContext) =>
        _ExternalImportPreviewDialog(initialPlan: initialPlan),
  );
}

class _ExternalImportPreviewDialog extends StatefulWidget {
  const _ExternalImportPreviewDialog({required this.initialPlan});

  final ExternalImportPlan initialPlan;

  @override
  State<_ExternalImportPreviewDialog> createState() =>
      _ExternalImportPreviewDialogState();
}

class _ExternalImportPreviewDialogState
    extends State<_ExternalImportPreviewDialog> {
  late final TextEditingController _titleController;
  late List<ImportedDocumentItem> _items;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.initialPlan.bookTitle,
    );
    _items = List<ImportedDocumentItem>.from(widget.initialPlan.items);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  ExternalImportPlan get _currentPlan => ExternalImportPlan(
    bookTitle: _titleController.text.trim(),
    items: _items,
    unreadableFiles: widget.initialPlan.unreadableFiles,
  );

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final plan = _currentPlan;
    final hasAnyImportable = _items.any(
      (item) => item.role != ImportedDocumentRole.ignore,
    );

    return DesktopModalDialog(
      title: '导入预览与分类确认',
      width: 780,
      description: '已按文件名与标题自动预判每个文件的用途，确认无误或手动调整分类后再导入。',
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey<String>('external-import-title-field'),
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: '作品名称',
                hintText: '输入导入后的作品名称',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: plan.unreadableFiles.length + _items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index < plan.unreadableFiles.length) {
                    return Text(
                      '未能读取文件 ${plan.unreadableFiles[index]}',
                      style: TextStyle(color: theme.colorScheme.error),
                    );
                  }
                  final itemIndex = index - plan.unreadableFiles.length;
                  final item = _items[itemIndex];
                  final chapters = item.chapters;
                  final meta = item.role == ImportedDocumentRole.manuscript
                      ? '识别到 ${chapters.length} 章 · ${item.charCount} 字'
                      : '${item.charCount} 字';
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: palette.subtle,
                      borderRadius: AppDesignTokens.borderRadiusMedium,
                      border: Border.all(color: palette.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.sourceName,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: AppDesignTokens.weightSemibold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                meta,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: palette.secondaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        DropdownButton<ImportedDocumentRole>(
                          key: ValueKey<String>(
                            'external-import-role-$itemIndex',
                          ),
                          value: item.role,
                          underline: const SizedBox.shrink(),
                          items: [
                            for (final role in ImportedDocumentRole.values)
                              DropdownMenuItem(
                                value: role,
                                child: Text(role.label),
                              ),
                          ],
                          onChanged: (next) {
                            if (next == null) return;
                            setState(() {
                              _items[itemIndex] = item.copyWith(role: next);
                            });
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '将导入：${plan.chapterCount} 章正文 · ${plan.outlineCount} 份大纲/细纲 · '
              '${plan.characterCount} 份人物设定 · ${plan.worldSettingCount} 份设定资料',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                fontWeight: AppDesignTokens.weightMedium,
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('external-import-confirm-button'),
          onPressed: hasAnyImportable
              ? () => Navigator.of(context).pop(_currentPlan)
              : null,
          child: const Text('确认导入并打开作品'),
        ),
      ],
    );
  }
}

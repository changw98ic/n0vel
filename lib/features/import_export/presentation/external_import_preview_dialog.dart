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
  final Map<String, bool> _mergeDuplicateCharacters = <String, bool>{};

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

  ExternalImportPlan get _currentPlan {
    final duplicateGroups = findDuplicateCharacterGroups(_items);
    return widget.initialPlan.copyWith(
      bookTitle: _titleController.text.trim(),
      items: _items,
      mergeDuplicateCharacters: {
        for (final group in duplicateGroups)
          if (_mergeDuplicateCharacters[group.name] ?? false) group.name,
      },
    );
  }

  String _itemMeta(ImportedDocumentItem item) {
    final textCount = '${item.charCount} 字';
    switch (item.role) {
      case ImportedDocumentRole.manuscript:
        final chapters = item.chapters;
        if (chapters.isEmpty) return '未识别到章节 · $textCount';
        final titles = [
          for (final chapter in chapters)
            if (chapter.title.trim().isNotEmpty) chapter.title.trim(),
        ];
        final previewTitles = titles.length <= 3
            ? titles.join(' / ')
            : '${titles.first} … ${titles.last}';
        return '识别到 ${chapters.length} 章 · $textCount'
            '${previewTitles.isEmpty ? '' : ' · $previewTitles'}';
      case ImportedDocumentRole.characterSetting:
        final parsed = parseCharacterDocument(
          item.content,
          fallbackName: item.fallbackName,
          declaredEntryLevel: item.declaredEntryLevel,
          singleEntryName: item.singleEntry ? item.fallbackName : null,
        );
        final entries = parsed.entries;
        final names = [
          for (final entry in entries)
            if (entry.name.trim().isNotEmpty) entry.name.trim(),
        ];
        final previewNames = names.length <= 3
            ? names.join('、')
            : '${names.take(3).join('、')} 等 ${names.length} 人';
        final supplementText = parsed.supplements.isEmpty
            ? ''
            : ' · 补充资料 ${parsed.supplements.length} 条';
        final unclassifiedText = parsed.unclassifiedRows.isEmpty
            ? ''
            : ' · 未归类 ${parsed.unclassifiedRows.length} 行';
        return '将生成 ${entries.length} 张人物卡$supplementText'
            '$unclassifiedText · $textCount'
            '${previewNames.isEmpty ? '' : ' · $previewNames'}';
      case ImportedDocumentRole.worldSetting:
      case ImportedDocumentRole.detailedOutline:
        final document = parseWorldDocument(
          item.content,
          fallbackTitle: item.fallbackName,
          declaredEntryLevel: item.declaredEntryLevel,
          singleEntryTitle:
              item.singleEntry && item.role == ImportedDocumentRole.worldSetting
              ? item.fallbackName
              : null,
          sourceFileTitle: _fileStem(item.sourceName),
          separateGroupNotes: item.role == ImportedDocumentRole.detailedOutline,
          detailedOutline: item.role == ImportedDocumentRole.detailedOutline,
        );
        final total =
            document.entries.length +
            document.groups.length +
            document.unclassifiedRows.length;
        final unclassifiedText = document.unclassifiedRows.isEmpty
            ? ''
            : ' · 未归类 ${document.unclassifiedRows.length} 行';
        return '将生成 $total 条资料$unclassifiedText · $textCount';
      case ImportedDocumentRole.outline:
        return '大纲 · $textCount';
      case ImportedDocumentRole.ignore:
        return '暂不导入 · $textCount';
    }
  }

  List<String> _unclassifiedLines(ImportedDocumentItem item) {
    switch (item.role) {
      case ImportedDocumentRole.characterSetting:
        final parsed = parseCharacterDocument(
          item.content,
          fallbackName: item.fallbackName,
          declaredEntryLevel: item.declaredEntryLevel,
          singleEntryName: item.singleEntry ? item.fallbackName : null,
        );
        return [
          for (final row in parsed.unclassifiedRows)
            '未归类第 ${row.rowNumber} 行：${row.summary.replaceAll('\n', '；')}',
        ];
      case ImportedDocumentRole.worldSetting:
      case ImportedDocumentRole.detailedOutline:
        final document = parseWorldDocument(
          item.content,
          fallbackTitle: item.fallbackName,
          declaredEntryLevel: item.declaredEntryLevel,
          singleEntryTitle:
              item.singleEntry && item.role == ImportedDocumentRole.worldSetting
              ? item.fallbackName
              : null,
          sourceFileTitle: _fileStem(item.sourceName),
          separateGroupNotes: item.role == ImportedDocumentRole.detailedOutline,
          detailedOutline: item.role == ImportedDocumentRole.detailedOutline,
        );
        return [
          for (final row in document.unclassifiedRows)
            '未归类第 ${row.rowNumber} 行：${row.summary.replaceAll('\n', '；')}',
        ];
      default:
        return const [];
    }
  }

  ({int before, int after}) _characterCardCounts(
    List<DuplicateCharacterGroup> duplicateGroups,
  ) {
    var before = 0;
    for (final item in _items) {
      if (item.role != ImportedDocumentRole.characterSetting) continue;
      before += parseCharacterDocument(
        item.content,
        fallbackName: item.fallbackName,
        declaredEntryLevel: item.declaredEntryLevel,
        singleEntryName: item.singleEntry ? item.fallbackName : null,
      ).entries.length;
    }
    var removed = 0;
    for (final group in duplicateGroups) {
      if (_mergeDuplicateCharacters[group.name] ?? false) {
        removed += group.entryCount - 1;
      }
    }
    return (before: before, after: before - removed);
  }

  int _worldEntryCount() {
    var total = 0;
    for (final item in _items) {
      switch (item.role) {
        case ImportedDocumentRole.characterSetting:
          final parsed = parseCharacterDocument(
            item.content,
            fallbackName: item.fallbackName,
            declaredEntryLevel: item.declaredEntryLevel,
            singleEntryName: item.singleEntry ? item.fallbackName : null,
          );
          total += parsed.unclassifiedRows.length + parsed.supplements.length;
        case ImportedDocumentRole.worldSetting:
        case ImportedDocumentRole.detailedOutline:
          final document = parseWorldDocument(
            item.content,
            fallbackTitle: item.fallbackName,
            declaredEntryLevel: item.declaredEntryLevel,
            singleEntryTitle:
                item.singleEntry &&
                    item.role == ImportedDocumentRole.worldSetting
                ? item.fallbackName
                : null,
            sourceFileTitle: _fileStem(item.sourceName),
            separateGroupNotes:
                item.role == ImportedDocumentRole.detailedOutline,
            detailedOutline: item.role == ImportedDocumentRole.detailedOutline,
          );
          total +=
              document.entries.length +
              document.groups.length +
              document.unclassifiedRows.length;
        case ImportedDocumentRole.manuscript:
        case ImportedDocumentRole.outline:
        case ImportedDocumentRole.ignore:
          break;
      }
    }
    return total;
  }

  String _entryLine(DuplicateCharacterEntry entry) {
    final parts = <String>[
      if (entry.role.trim().isNotEmpty) '身份：${entry.role.trim()}',
      if (entry.summary.trim().isNotEmpty)
        '经历：${entry.summary.trim().replaceAll('\n', ' ')}',
      if (entry.note.trim().isNotEmpty)
        '备注：${entry.note.trim().replaceAll('\n', ' ')}',
    ];
    final detail = parts.isEmpty ? '未填写身份与经历' : parts.join(' · ');
    return '${entry.sourceName} · $detail';
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final plan = _currentPlan;
    final duplicateGroups = findDuplicateCharacterGroups(_items);
    final characterCardCounts = _characterCardCounts(duplicateGroups);
    final mergedAwayCount =
        characterCardCounts.before - characterCardCounts.after;
    final worldEntryCount = _worldEntryCount();
    final hasAnyImportable = _items.any(
      (item) => item.role != ImportedDocumentRole.ignore,
    );
    final annotationCount = plan.annotationScenes.fold<int>(
      0,
      (total, scene) => total + scene.annotations.length,
    );
    final ambiguousAnnotationCount = findAmbiguousAnnotationPlacements(
      plan,
    ).length;
    final lossParts = <String>[
      if (plan.invalidAnnotationCount > 0) '${plan.invalidAnnotationCount} 条批注',
      if (plan.invalidSubSceneCount > 0) '${plan.invalidSubSceneCount} 个分场',
      if (plan.invalidReviewEntryCount > 0)
        '${plan.invalidReviewEntryCount} 条审阅记录',
      if (plan.invalidDialogueOverrideCount > 0)
        '${plan.invalidDialogueOverrideCount} 条对白分类',
    ];
    final hasLossNotice =
        lossParts.isNotEmpty ||
        plan.unreadableFiles.isNotEmpty ||
        plan.unresolvedStructureCount > 0;

    return DesktopModalDialog(
      title: '导入预览与分类确认',
      width: 860,
      description: '已按文件名与标题自动预判每个文件的用途，确认无误或手动调整分类后再导入。',
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 560),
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
                    final unreadable = plan.unreadableFiles[index];
                    final impact = _unreadableFileImpact(unreadable);
                    return Text(
                      impact == null
                          ? '未能读取文件 $unreadable'
                          : '未能读取文件 $unreadable：$impact。',
                      style: TextStyle(color: theme.colorScheme.error),
                    );
                  }
                  final itemIndex = index - plan.unreadableFiles.length;
                  final item = _items[itemIndex];
                  final meta = _itemMeta(item);
                  final unclassifiedLines = _unclassifiedLines(item);
                  final tocInfo = item.manuscriptTocInfo;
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
                              if (unclassifiedLines.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                for (final line in unclassifiedLines)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      line,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme.colorScheme.error,
                                          ),
                                    ),
                                  ),
                              ],
                              if (tocInfo.hasSkippedToc ||
                                  tocInfo.hasAmbiguousLeading) ...[
                                const SizedBox(height: 4),
                                if (tocInfo.hasSkippedToc) ...[
                                  Text(
                                    item.keepSkippedTocChapters
                                        ? '已保留目录条目为章节：${tocInfo.skippedTocTitles.join(' / ')}'
                                        : '已跳过 ${tocInfo.skippedTocTitles.length} 条目录条目：${tocInfo.skippedTocTitles.join(' / ')}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: palette.secondaryText,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Checkbox(
                                        key: ValueKey<String>(
                                          'external-import-keep-toc-$itemIndex',
                                        ),
                                        value: item.keepSkippedTocChapters,
                                        onChanged: (value) {
                                          setState(() {
                                            _items[itemIndex] = item.copyWith(
                                              keepSkippedTocChapters:
                                                  value ?? false,
                                            );
                                          });
                                        },
                                      ),
                                      const Expanded(
                                        child: Text('保留这些目录条目为章节'),
                                      ),
                                    ],
                                  ),
                                ],
                                if (tocInfo.hasAmbiguousLeading) ...[
                                  Text(
                                    item.skipAmbiguousLeadingTocChapters
                                        ? '已跳过开头空章节：${tocInfo.ambiguousLeadingTitles.join(' / ')}'
                                        : '开头有 ${tocInfo.ambiguousLeadingTitles.length} 个空章节，无法确定是目录还是故意留空，默认保留：${tocInfo.ambiguousLeadingTitles.join(' / ')}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: palette.secondaryText,
                                    ),
                                  ),
                                  Row(
                                    children: [
                                      Checkbox(
                                        key: ValueKey<String>(
                                          'external-import-skip-leading-blank-$itemIndex',
                                        ),
                                        value: item
                                            .skipAmbiguousLeadingTocChapters,
                                        onChanged: (value) {
                                          setState(() {
                                            _items[itemIndex] = item.copyWith(
                                              skipAmbiguousLeadingTocChapters:
                                                  value ?? false,
                                            );
                                          });
                                        },
                                      ),
                                      const Expanded(child: Text('跳过这些开头空章节')),
                                    ],
                                  ),
                                ],
                              ],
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
            if (duplicateGroups.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '发现同名人物档案',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: AppDesignTokens.weightSemibold,
                        color: palette.foregroundPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '共 ${duplicateGroups.length} 组',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                    ),
                  ),
                  TextButton(
                    key: const ValueKey<String>(
                      'external-import-merge-all-characters',
                    ),
                    onPressed: () => setState(() {
                      for (final group in duplicateGroups) {
                        _mergeDuplicateCharacters[group.name] = true;
                      }
                    }),
                    child: const Text('批量全选同名档案'),
                  ),
                  TextButton(
                    key: const ValueKey<String>(
                      'external-import-clear-merge-characters',
                    ),
                    onPressed: () => setState(() {
                      _mergeDuplicateCharacters.clear();
                    }),
                    child: const Text('取消全选'),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '勾选后归并为一张人物卡；不勾选则保留多张同名卡。下方列出每组全部档案的身份与经历，便于对照。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.secondaryText,
                ),
              ),
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final group in duplicateGroups) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Checkbox(
                                  key: ValueKey<String>(
                                    'external-import-merge-character-${group.name}',
                                  ),
                                  value:
                                      _mergeDuplicateCharacters[group.name] ??
                                      false,
                                  onChanged: (value) {
                                    setState(() {
                                      _mergeDuplicateCharacters[group.name] =
                                          value ?? false;
                                    });
                                  },
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '归并“${group.name}”（${group.entryCount} 份档案）',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: palette.foregroundPrimary,
                                            ),
                                      ),
                                      Text(
                                        group.sourceNames.join('、'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: palette.secondaryText,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            for (final entry in group.entries)
                              Padding(
                                padding: const EdgeInsets.only(
                                  left: 40,
                                  right: 4,
                                  bottom: 2,
                                ),
                                child: Text(
                                  _entryLine(entry),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: palette.secondaryText,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (group != duplicateGroups.last)
                        Divider(
                          height: 1,
                          color: palette.border.withValues(alpha: 0.5),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              '将导入：${plan.chapterCount} 章正文 · ${characterCardCounts.after} 张人物卡 · '
              '$worldEntryCount 条设定 · ${plan.outlineCount} 份大纲/细纲'
              '${annotationCount > 0 ? ' · $annotationCount 条批注' : ''}',
              key: const ValueKey<String>('external-import-importable-summary'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                fontWeight: AppDesignTokens.weightMedium,
              ),
            ),
            if (ambiguousAnnotationCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                '其中 $ambiguousAnnotationCount 条批注需要下一步确认位置。',
                key: const ValueKey<String>(
                  'external-import-ambiguous-annotation-count',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.secondaryText,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              mergedAwayCount > 0
                  ? '最终人物卡：${characterCardCounts.after} 张（归并前 ${characterCardCounts.before} 张，已选择归并 $mergedAwayCount 份重复档案）'
                  : duplicateGroups.isNotEmpty
                  ? '最终人物卡：${characterCardCounts.after} 张（未选择归并同名档案）'
                  : '最终人物卡：${characterCardCounts.after} 张',
              key: const ValueKey<String>(
                'external-import-final-character-count',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.foregroundPrimary,
                fontWeight: AppDesignTokens.weightSemibold,
              ),
            ),
            if (hasLossNotice) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey<String>('external-import-loss-notice'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.error.withValues(alpha: 0.08),
                  borderRadius: AppDesignTokens.borderRadiusMedium,
                  border: Border.all(
                    color: theme.colorScheme.error.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (lossParts.isNotEmpty)
                      Text(
                        '无法恢复：${lossParts.join('、')}。',
                        key: const ValueKey<String>(
                          'external-import-loss-counts',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                          fontWeight: AppDesignTokens.weightSemibold,
                        ),
                      ),
                    if (plan.unresolvedStructureCount > 0) ...[
                      if (lossParts.isNotEmpty) const SizedBox(height: 4),
                      Text(
                        '存在未解析的结构，需要手动处理。',
                        key: const ValueKey<String>(
                          'external-import-unresolved-structure-notice',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                          fontWeight: AppDesignTokens.weightSemibold,
                        ),
                      ),
                    ],
                    if (plan.unreadableFiles.isNotEmpty) ...[
                      if (lossParts.isNotEmpty ||
                          plan.unresolvedStructureCount > 0)
                        const SizedBox(height: 4),
                      Text(
                        '有 ${plan.unreadableFiles.length} 个文件未能读取，未导入。',
                        key: const ValueKey<String>(
                          'external-import-unreadable-summary',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                          fontWeight: AppDesignTokens.weightSemibold,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '请保留原始备份。当前版本只读取当前备份格式，不会自动转换旧版备份。',
                      key: const ValueKey<String>(
                        'external-import-backup-notice',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.foregroundPrimary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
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

String _fileStem(String name) {
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? name : name.substring(0, dot);
}

String? _unreadableFileImpact(String path) {
  final name = path.replaceAll('\\', '/').split('/').last;
  return switch (name) {
    '批注.json' => '其中的批注无法恢复',
    '工作台记录.json' => '其中的分场、审阅记录和对白分类无法恢复',
    _ => null,
  };
}

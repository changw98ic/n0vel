import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../data/external_document_importer.dart';

@visibleForTesting
int debugExternalImportPreviewParseCount = 0;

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

class _ItemPreviewData {
  const _ItemPreviewData({
    required this.meta,
    required this.unclassifiedLines,
    required this.tocInfo,
    this.characterEntries = const [],
    this.characterExtraCount = 0,
    this.worldEntryCount = 0,
  });

  final String meta;
  final List<String> unclassifiedLines;
  final ManuscriptTocInfo tocInfo;
  final List<ParsedCharacterEntry> characterEntries;
  final int characterExtraCount;
  final int worldEntryCount;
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
  static const _collapsedDetailCount = 3;

  late final TextEditingController _titleController;
  late List<ImportedDocumentItem> _items;
  final Map<String, bool> _mergeDuplicateCharacters = <String, bool>{};
  final Map<ImportedDocumentItem, _ItemPreviewData> _itemPreviewCache =
      Map<ImportedDocumentItem, _ItemPreviewData>.identity();
  List<ImportedDocumentItem>? _derivedSourceItems;
  List<DuplicateCharacterGroup> _duplicateGroups = const [];
  int _ambiguousAnnotationCount = 0;
  final Set<String> _expandedDetails = <String>{};
  final ScrollController _bodyScrollController = ScrollController();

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
    _bodyScrollController.dispose();
    super.dispose();
  }

  _ItemPreviewData _itemPreview(ImportedDocumentItem item) {
    return _itemPreviewCache.putIfAbsent(
      item,
      () => _computeItemPreviewData(item),
    );
  }

  _ItemPreviewData _computeItemPreviewData(ImportedDocumentItem item) {
    debugExternalImportPreviewParseCount += 1;
    final textCount = '${item.charCount} 字';
    switch (item.role) {
      case ImportedDocumentRole.manuscript:
        final chapters = item.chapters;
        final titles = [
          for (final chapter in chapters)
            if (chapter.title.trim().isNotEmpty) chapter.title.trim(),
        ];
        final previewTitles = titles.length <= 3
            ? titles.join(' / ')
            : '${titles.first} … ${titles.last}';
        final meta = chapters.isEmpty
            ? '未识别到章节 · $textCount'
            : '识别到 ${chapters.length} 章 · $textCount'
                  '${previewTitles.isEmpty ? '' : ' · $previewTitles'}';
        return _ItemPreviewData(
          meta: meta,
          unclassifiedLines: const [],
          tocInfo: item.manuscriptTocInfo,
        );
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
        final meta =
            '将生成 ${entries.length} 张人物卡$supplementText'
            '$unclassifiedText · $textCount'
            '${previewNames.isEmpty ? '' : ' · $previewNames'}';
        return _ItemPreviewData(
          meta: meta,
          unclassifiedLines: [
            for (final row in parsed.unclassifiedRows)
              '未归类第 ${row.rowNumber} 行：${row.summary.replaceAll('\n', '；')}',
          ],
          tocInfo: ManuscriptTocInfo.empty,
          characterEntries: entries,
          characterExtraCount:
              parsed.unclassifiedRows.length + parsed.supplements.length,
        );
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
        return _ItemPreviewData(
          meta: '将生成 $total 条资料$unclassifiedText · $textCount',
          unclassifiedLines: [
            for (final row in document.unclassifiedRows)
              '未归类第 ${row.rowNumber} 行：${row.summary.replaceAll('\n', '；')}',
          ],
          tocInfo: ManuscriptTocInfo.empty,
          worldEntryCount: total,
        );
      case ImportedDocumentRole.outline:
        return _ItemPreviewData(
          meta: '大纲 · $textCount',
          unclassifiedLines: const [],
          tocInfo: ManuscriptTocInfo.empty,
        );
      case ImportedDocumentRole.ignore:
        return _ItemPreviewData(
          meta: '暂不导入 · $textCount',
          unclassifiedLines: const [],
          tocInfo: ManuscriptTocInfo.empty,
        );
    }
  }

  void _syncDerivedCaches() {
    if (identical(_derivedSourceItems, _items)) return;
    _derivedSourceItems = _items;
    _duplicateGroups = _computeDuplicateGroups();
    _ambiguousAnnotationCount = findAmbiguousAnnotationPlacements(
      widget.initialPlan.copyWith(items: _items),
    ).length;
  }

  List<DuplicateCharacterGroup> _computeDuplicateGroups() {
    final sourceNamesByName = <String, List<String>>{};
    final entriesByName = <String, List<DuplicateCharacterEntry>>{};
    final entryCountByName = <String, int>{};
    final order = <String>[];
    for (final item in _items) {
      if (item.role != ImportedDocumentRole.characterSetting) continue;
      final preview = _itemPreview(item);
      for (final entry in preview.characterEntries) {
        final name = entry.name.trim();
        if (name.isEmpty) continue;
        final sources = sourceNamesByName.putIfAbsent(name, () {
          order.add(name);
          return <String>[];
        });
        if (!sources.contains(item.sourceName)) {
          sources.add(item.sourceName);
        }
        entriesByName
            .putIfAbsent(name, () => [])
            .add(
              DuplicateCharacterEntry(
                sourceName: item.sourceName,
                role: entry.role,
                summary: entry.summary,
                need: entry.need,
                note: entry.note,
                referenceSummary: entry.referenceSummary,
              ),
            );
        entryCountByName[name] = (entryCountByName[name] ?? 0) + 1;
      }
    }
    return [
      for (final name in order)
        if ((entryCountByName[name] ?? 0) > 1)
          DuplicateCharacterGroup(
            name: name,
            sourceNames: List.unmodifiable(sourceNamesByName[name]!),
            entryCount: entryCountByName[name]!,
            entries: List.unmodifiable(entriesByName[name]!),
          ),
    ];
  }

  ExternalImportPlan _buildPlan(List<DuplicateCharacterGroup> duplicateGroups) {
    return widget.initialPlan.copyWith(
      bookTitle: _titleController.text.trim(),
      items: _items,
      mergeDuplicateCharacters: {
        for (final group in duplicateGroups)
          if (_mergeDuplicateCharacters[group.name] ?? false) group.name,
      },
    );
  }

  void _replaceItem(int index, ImportedDocumentItem item) {
    setState(() {
      _itemPreviewCache.remove(_items[index]);
      _items = List<ImportedDocumentItem>.of(_items)..[index] = item;
    });
  }

  void _toggleDetail(String key) {
    setState(() {
      if (!_expandedDetails.remove(key)) {
        _expandedDetails.add(key);
      }
    });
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

  String _formatTitles(List<String> titles, bool expanded) {
    if (titles.length <= _collapsedDetailCount) {
      return titles.join(' / ');
    }
    if (expanded) return titles.join(' / ');
    return '${titles.take(_collapsedDetailCount).join(' / ')} 等 ${titles.length} 条';
  }

  Widget _buildCheckRow({
    required Key checkboxKey,
    required bool value,
    required ValueChanged<bool> onChanged,
    required String label,
    required Widget child,
  }) {
    return Semantics(
      container: true,
      checked: value,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Checkbox(
                  key: checkboxKey,
                  value: value,
                  onChanged: (next) => onChanged(next ?? false),
                ),
              ),
              Expanded(child: ExcludeSemantics(child: child)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailToggleButton({
    required Key key,
    required String keyName,
    required bool expanded,
    required int total,
  }) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        key: key,
        onPressed: () => _toggleDetail(keyName),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          minimumSize: const Size(0, 28),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(expanded ? '收起明细' : '展开全部 $total 条'),
      ),
    );
  }

  Widget _buildItemCard(
    BuildContext context,
    ThemeData theme,
    DesktopPalette palette,
    int itemIndex,
    ImportedDocumentItem item,
  ) {
    final preview = _itemPreview(item);
    final meta = preview.meta;
    final unclassifiedLines = preview.unclassifiedLines;
    final tocInfo = preview.tocInfo;
    final unclassifiedExpanded = _expandedDetails.contains(
      'unclassified-$itemIndex',
    );
    final tocExpanded = _expandedDetails.contains('toc-$itemIndex');
    final leadingExpanded = _expandedDetails.contains('leading-$itemIndex');
    final visibleUnclassified = unclassifiedExpanded
        ? unclassifiedLines
        : unclassifiedLines.take(_collapsedDetailCount);
    final skippedTocTitles = tocInfo.skippedTocTitles;
    final ambiguousLeadingTitles = tocInfo.ambiguousLeadingTitles;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: palette.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
                  for (final line in visibleUnclassified)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        line,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  if (unclassifiedLines.length > _collapsedDetailCount)
                    _detailToggleButton(
                      key: ValueKey<String>(
                        'external-import-toggle-unclassified-$itemIndex',
                      ),
                      keyName: 'unclassified-$itemIndex',
                      expanded: unclassifiedExpanded,
                      total: unclassifiedLines.length,
                    ),
                ],
                if (tocInfo.hasSkippedToc || tocInfo.hasAmbiguousLeading) ...[
                  const SizedBox(height: 4),
                  if (tocInfo.hasSkippedToc) ...[
                    Text(
                      item.keepSkippedTocChapters
                          ? '已保留目录条目为章节：${_formatTitles(skippedTocTitles, tocExpanded)}'
                          : '已跳过 ${skippedTocTitles.length} 条目录条目：${_formatTitles(skippedTocTitles, tocExpanded)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                      ),
                    ),
                    if (skippedTocTitles.length > _collapsedDetailCount)
                      _detailToggleButton(
                        key: ValueKey<String>(
                          'external-import-toggle-toc-$itemIndex',
                        ),
                        keyName: 'toc-$itemIndex',
                        expanded: tocExpanded,
                        total: skippedTocTitles.length,
                      ),
                    _buildCheckRow(
                      checkboxKey: ValueKey<String>(
                        'external-import-keep-toc-$itemIndex',
                      ),
                      value: item.keepSkippedTocChapters,
                      onChanged: (value) => _replaceItem(
                        itemIndex,
                        item.copyWith(keepSkippedTocChapters: value),
                      ),
                      label: '保留这些目录条目为章节',
                      child: Text(
                        '保留这些目录条目为章节',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                  if (tocInfo.hasAmbiguousLeading) ...[
                    Text(
                      item.skipAmbiguousLeadingTocChapters
                          ? '已跳过开头空章节：${_formatTitles(ambiguousLeadingTitles, leadingExpanded)}'
                          : '开头有 ${ambiguousLeadingTitles.length} 个空章节，无法确定是目录还是故意留空，默认保留：${_formatTitles(ambiguousLeadingTitles, leadingExpanded)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.secondaryText,
                      ),
                    ),
                    if (ambiguousLeadingTitles.length > _collapsedDetailCount)
                      _detailToggleButton(
                        key: ValueKey<String>(
                          'external-import-toggle-leading-$itemIndex',
                        ),
                        keyName: 'leading-$itemIndex',
                        expanded: leadingExpanded,
                        total: ambiguousLeadingTitles.length,
                      ),
                    _buildCheckRow(
                      checkboxKey: ValueKey<String>(
                        'external-import-skip-leading-blank-$itemIndex',
                      ),
                      value: item.skipAmbiguousLeadingTocChapters,
                      onChanged: (value) => _replaceItem(
                        itemIndex,
                        item.copyWith(skipAmbiguousLeadingTocChapters: value),
                      ),
                      label: '跳过这些开头空章节',
                      child: Text(
                        '跳过这些开头空章节',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          DropdownButton<ImportedDocumentRole>(
            key: ValueKey<String>('external-import-role-$itemIndex'),
            value: item.role,
            underline: const SizedBox.shrink(),
            items: [
              for (final role in ImportedDocumentRole.values)
                DropdownMenuItem(value: role, child: Text(role.label)),
            ],
            onChanged: (next) {
              if (next == null) return;
              _replaceItem(itemIndex, item.copyWith(role: next));
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    _syncDerivedCaches();
    final plan = _buildPlan(_duplicateGroups);
    final duplicateGroups = _duplicateGroups;
    var characterCardCountBefore = 0;
    var worldEntryCount = 0;
    for (final item in _items) {
      final preview = _itemPreview(item);
      switch (item.role) {
        case ImportedDocumentRole.characterSetting:
          characterCardCountBefore += preview.characterEntries.length;
          worldEntryCount += preview.characterExtraCount;
        case ImportedDocumentRole.worldSetting:
        case ImportedDocumentRole.detailedOutline:
          worldEntryCount += preview.worldEntryCount;
        case ImportedDocumentRole.manuscript:
        case ImportedDocumentRole.outline:
        case ImportedDocumentRole.ignore:
          break;
      }
    }
    var mergedAwayCount = 0;
    for (final group in duplicateGroups) {
      if (_mergeDuplicateCharacters[group.name] ?? false) {
        mergedAwayCount += group.entryCount - 1;
      }
    }
    final characterCardCountAfter = characterCardCountBefore - mergedAwayCount;
    final hasAnyImportable = _items.any(
      (item) => item.role != ImportedDocumentRole.ignore,
    );
    final annotationCount = plan.annotationScenes.fold<int>(
      0,
      (total, scene) => total + scene.annotations.length,
    );
    final ambiguousAnnotationCount = _ambiguousAnnotationCount;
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
    final bodyMaxHeight = (MediaQuery.sizeOf(context).height * 0.72).clamp(
      280.0,
      640.0,
    );

    return DesktopModalDialog(
      title: '导入预览与分类确认',
      width: 860,
      description: '已按文件名与标题自动预判每个文件的用途，确认无误或手动调整分类后再导入。',
      scrollableBody: false,
      body: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: bodyMaxHeight),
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
              child: Scrollbar(
                controller: _bodyScrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _bodyScrollController,
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final unreadable in plan.unreadableFiles) ...[
                        Text(switch (_unreadableFileImpact(unreadable)) {
                          final impact? => '未能读取文件 $unreadable：$impact。',
                          null => '未能读取文件 $unreadable',
                        }, style: TextStyle(color: theme.colorScheme.error)),
                        const SizedBox(height: 8),
                      ],
                      for (var index = 0; index < _items.length; index++) ...[
                        _buildItemCard(
                          context,
                          theme,
                          palette,
                          index,
                          _items[index],
                        ),
                        if (index != _items.length - 1)
                          const SizedBox(height: 8),
                      ],
                      if (duplicateGroups.isNotEmpty) ...[
                        const SizedBox(height: 12),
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
                        for (
                          var groupIndex = 0;
                          groupIndex < duplicateGroups.length;
                          groupIndex++
                        ) ...[
                          if (groupIndex > 0)
                            Divider(
                              height: 1,
                              color: palette.border.withValues(alpha: 0.5),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildCheckRow(
                                  checkboxKey: ValueKey<String>(
                                    'external-import-merge-character-${duplicateGroups[groupIndex].name}',
                                  ),
                                  value:
                                      _mergeDuplicateCharacters[duplicateGroups[groupIndex]
                                          .name] ??
                                      false,
                                  onChanged: (value) {
                                    setState(() {
                                      _mergeDuplicateCharacters[duplicateGroups[groupIndex]
                                              .name] =
                                          value;
                                    });
                                  },
                                  label:
                                      '归并“${duplicateGroups[groupIndex].name}”（${duplicateGroups[groupIndex].entryCount} 份档案）',
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '归并“${duplicateGroups[groupIndex].name}”（${duplicateGroups[groupIndex].entryCount} 份档案）',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: palette.foregroundPrimary,
                                            ),
                                      ),
                                      Text(
                                        duplicateGroups[groupIndex].sourceNames
                                            .join('、'),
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
                                for (final entry
                                    in duplicateGroups[groupIndex].entries)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 40,
                                      right: 4,
                                      bottom: 2,
                                    ),
                                    child: Text(
                                      _entryLine(entry),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: palette.secondaryText,
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                      ],
                      Text(
                        '将导入：${plan.chapterCount} 章正文 · $characterCardCountAfter 张人物卡 · '
                        '$worldEntryCount 条设定 · ${plan.outlineCount} 份大纲/细纲'
                        '${annotationCount > 0 ? ' · $annotationCount 条批注' : ''}',
                        key: const ValueKey<String>(
                          'external-import-importable-summary',
                        ),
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
                            ? '最终人物卡：$characterCardCountAfter 张（归并前 $characterCardCountBefore 张，已选择归并 $mergedAwayCount 份重复档案）'
                            : duplicateGroups.isNotEmpty
                            ? '最终人物卡：$characterCardCountAfter 张（未选择归并同名档案）'
                            : '最终人物卡：$characterCardCountAfter 张',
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
                          key: const ValueKey<String>(
                            'external-import-loss-notice',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.error.withValues(
                              alpha: 0.08,
                            ),
                            borderRadius: AppDesignTokens.borderRadiusMedium,
                            border: Border.all(
                              color: theme.colorScheme.error.withValues(
                                alpha: 0.4,
                              ),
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
                                if (lossParts.isNotEmpty)
                                  const SizedBox(height: 4),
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
              ),
            ),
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
              ? () => Navigator.of(context).pop(_buildPlan(duplicateGroups))
              : null,
          child: Text(
            ambiguousAnnotationCount > 0 ? '下一步：确认批注位置' : '确认导入并打开作品',
          ),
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

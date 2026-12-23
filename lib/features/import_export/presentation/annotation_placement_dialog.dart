import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_shell.dart';
import '../data/external_document_importer.dart';

Future<Map<String, int?>?> showImportedAnnotationPlacementDialog(
  BuildContext context, {
  required List<ImportedAnnotationPlacementPrompt> prompts,
}) {
  if (prompts.isEmpty) return Future.value(const <String, int?>{});
  return showDialog<Map<String, int?>>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '关闭批注位置确认',
    builder: (dialogContext) => PopScope(
      canPop: false,
      child: FocusTraversalGroup(
        policy: WidgetOrderTraversalPolicy(),
        child: _AnnotationPlacementDialog(prompts: prompts),
      ),
    ),
  );
}

class _AnnotationPlacementDialog extends StatefulWidget {
  const _AnnotationPlacementDialog({required this.prompts});

  final List<ImportedAnnotationPlacementPrompt> prompts;

  @override
  State<_AnnotationPlacementDialog> createState() =>
      _AnnotationPlacementDialogState();
}

class _AnnotationPlacementDialogState
    extends State<_AnnotationPlacementDialog> {
  static const _skipValue = -1;
  final Map<String, int> _selections = <String, int>{};
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _confirmSelection() {
    Navigator.of(context).pop(<String, int?>{
      for (final prompt in widget.prompts)
        prompt.key: _selections[prompt.key] == _skipValue
            ? null
            : _selections[prompt.key],
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final totalCount = widget.prompts.length;
    final selectedCount = widget.prompts
        .where((prompt) => _selections.containsKey(prompt.key))
        .length;
    final remainingCount = totalCount - selectedCount;
    final allSelected = remainingCount == 0;
    return DesktopModalDialog(
      title: '确认批注位置',
      width: 760,
      scrollableBody: false,
      description:
          '正文与备份中的批注位置不一致，以下批注无法自动判断对应哪一处文字。'
          '请选择正确位置；不确定时可以选择不导入这条批注，或使用“其余全部跳过”继续导入。',
      body: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: (MediaQuery.sizeOf(context).height * 0.7).clamp(
            220.0,
            420.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildSummary(
              theme,
              palette,
              selectedCount: selectedCount,
              totalCount: totalCount,
              remainingCount: remainingCount,
              allSelected: allSelected,
            ),
            const SizedBox(height: 10),
            Flexible(
              child: Scrollbar(
                controller: _scrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsets.only(right: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (
                        var index = 0;
                        index < widget.prompts.length;
                        index++
                      ) ...[
                        if (index > 0) const SizedBox(height: 10),
                        _promptBlock(
                          theme,
                          palette,
                          index,
                          widget.prompts[index],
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
          child: const Text('取消本次导入'),
        ),
        OutlinedButton(
          key: const ValueKey<String>(
            'annotation-placement-skip-remaining-button',
          ),
          onPressed: allSelected ? null : _confirmSelection,
          child: const Text('其余全部跳过'),
        ),
        FilledButton(
          key: const ValueKey<String>('annotation-placement-confirm-button'),
          onPressed: allSelected ? _confirmSelection : null,
          child: const Text('确认导入'),
        ),
      ],
    );
  }

  Widget _buildSummary(
    ThemeData theme,
    DesktopPalette palette, {
    required int selectedCount,
    required int totalCount,
    required int remainingCount,
    required bool allSelected,
  }) {
    final accent = allSelected
        ? theme.colorScheme.primary
        : palette.foregroundPrimary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: allSelected
            ? theme.colorScheme.primary.withValues(alpha: 0.08)
            : palette.subtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: allSelected
              ? theme.colorScheme.primary.withValues(alpha: 0.45)
              : palette.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                allSelected
                    ? Icons.check_circle_outline
                    : Icons.radio_button_unchecked,
                size: 18,
                color: allSelected
                    ? theme.colorScheme.primary
                    : palette.secondaryText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  allSelected
                      ? '已全部选择'
                      : '已选择 $selectedCount / $totalCount 条，还差 $remainingCount 条',
                  key: const ValueKey<String>('annotation-placement-progress'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: AppDesignTokens.weightSemibold,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          if (!allSelected) ...[
            const SizedBox(height: 4),
            Text(
              '还有 $remainingCount 条批注未选择，可逐条选择，或点击“其余全部跳过”直接导入。',
              key: const ValueKey<String>(
                'annotation-placement-confirm-reason',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _promptBlock(
    ThemeData theme,
    DesktopPalette palette,
    int index,
    ImportedAnnotationPlacementPrompt prompt,
  ) {
    final selected = _selections[prompt.key];
    final note = prompt.note.trim();
    final status = _promptStatus(prompt, selected);
    final selectedAny = selected != null;
    final selectedSkip = selected == _skipValue;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.subtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.border.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${index + 1}. ${_promptLocation(prompt)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: AppDesignTokens.weightSemibold,
                    color: palette.foregroundPrimary,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: selectedAny && !selectedSkip
                      ? theme.colorScheme.primary.withValues(alpha: 0.12)
                      : palette.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: selectedAny && !selectedSkip
                        ? theme.colorScheme.primary.withValues(alpha: 0.45)
                        : palette.border,
                  ),
                ),
                child: Text(
                  status,
                  key: ValueKey<String>(
                    'annotation-placement-status-${prompt.key}',
                  ),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selectedAny && !selectedSkip
                        ? theme.colorScheme.primary
                        : palette.secondaryText,
                    fontWeight: AppDesignTokens.weightMedium,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border(
                left: BorderSide(
                  color: theme.colorScheme.primary.withValues(alpha: 0.55),
                  width: 3,
                ),
              ),
            ),
            child: Text(
              '引用文字：「${prompt.quotedText}」',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.foregroundPrimary,
                height: 1.4,
              ),
            ),
          ),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '备注：$note',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.foregroundPrimary,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 8),
          RadioGroup<int>(
            groupValue: selected,
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _selections[prompt.key] = value;
                });
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (
                  var candidateIndex = 0;
                  candidateIndex < prompt.candidates.length;
                  candidateIndex++
                ) ...[
                  if (candidateIndex > 0) const SizedBox(height: 4),
                  _optionTile(
                    key: ValueKey<String>(
                      'annotation-placement-${prompt.key}-'
                      '${prompt.candidates[candidateIndex].startOffset}',
                    ),
                    value: prompt.candidates[candidateIndex].startOffset,
                    selected:
                        selected ==
                        prompt.candidates[candidateIndex].startOffset,
                    title: '第 ${candidateIndex + 1} 处',
                    subtitle: _candidateSnippet(
                      prompt.candidates[candidateIndex].snippet,
                      theme,
                      palette,
                    ),
                    theme: theme,
                    palette: palette,
                  ),
                ],
                const SizedBox(height: 6),
                Divider(
                  height: 1,
                  color: palette.border.withValues(alpha: 0.5),
                ),
                const SizedBox(height: 6),
                _optionTile(
                  key: ValueKey<String>(
                    'annotation-placement-${prompt.key}-skip',
                  ),
                  value: _skipValue,
                  selected: selectedSkip,
                  title: '不导入这条批注',
                  subtitle: Text(
                    '保留正文，但跳过这条批注。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                      height: 1.35,
                    ),
                  ),
                  theme: theme,
                  palette: palette,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _optionTile({
    required Key key,
    required int value,
    required bool selected,
    required String title,
    required Widget subtitle,
    required ThemeData theme,
    required DesktopPalette palette,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.10)
            : palette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected
              ? theme.colorScheme.primary
              : palette.border.withValues(alpha: 0.45),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: RadioListTile<int>(
          key: key,
          value: value,
          selected: selected,
          dense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 2,
          ),
          visualDensity: VisualDensity.compact,
          activeColor: theme.colorScheme.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          title: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: AppDesignTokens.weightSemibold,
              color: palette.foregroundPrimary,
            ),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: subtitle,
          ),
        ),
      ),
    );
  }

  Widget _candidateSnippet(
    String snippet,
    ThemeData theme,
    DesktopPalette palette,
  ) {
    final baseStyle = theme.textTheme.bodySmall?.copyWith(
      color: palette.secondaryText,
      height: 1.35,
    );
    final matches = RegExp(r'【[^】]*】').allMatches(snippet).toList();
    if (matches.isEmpty) {
      return Text(snippet, style: baseStyle);
    }
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: snippet.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: AppDesignTokens.weightSemibold,
            backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < snippet.length) {
      spans.add(TextSpan(text: snippet.substring(cursor)));
    }
    return Text.rich(TextSpan(children: spans), style: baseStyle);
  }

  String _promptLocation(ImportedAnnotationPlacementPrompt prompt) {
    final volume = prompt.volumeTitle.trim();
    final chapter = prompt.chapterLabel.trim();
    final scene = prompt.sceneTitle.trim();
    final parts = <String>[];
    if (volume.isNotEmpty && !scene.contains(volume)) {
      parts.add(volume);
    }
    if (scene.isEmpty) {
      if (chapter.isNotEmpty) parts.add(chapter);
    } else {
      if (chapter.isNotEmpty &&
          !scene.contains(chapter) &&
          !_chapterMarker.hasMatch(scene)) {
        parts.add(chapter);
      }
      parts.add(scene);
    }
    return parts.isEmpty ? '未命名章节' : parts.join(' · ');
  }

  String _promptStatus(
    ImportedAnnotationPlacementPrompt prompt,
    int? selected,
  ) {
    if (selected == null) return '未选择';
    if (selected == _skipValue) return '已选择跳过';
    final candidate = prompt.candidates.firstWhere(
      (candidate) => candidate.startOffset == selected,
    );
    final candidateIndex = prompt.candidates.indexOf(candidate);
    return '已选第 ${candidateIndex + 1} 处';
  }
}

final _chapterMarker = RegExp(
  r'第\s*[0-9零〇一二三四五六七八九十百千万两]+\s*[章回节卷]|chapter\s+\d+',
  caseSensitive: false,
);

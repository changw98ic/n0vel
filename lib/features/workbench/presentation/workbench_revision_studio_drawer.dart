import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../../story_generation/domain/literary_quality_models.dart';
import '../domain/chapter_quality_report_models.dart';
import '../domain/local_fast_proofreader.dart';
import '../domain/publishing_platform_rubric.dart';
import '../domain/quick_mark_models.dart';
import '../domain/review_anchor.dart';
import 'workbench_quick_mark_menu.dart';

enum _RevisionTab { review, rating }

enum _LocalFindingAction { convertToMark, dismiss }

class WorkbenchRevisionStudioDrawer extends StatefulWidget {
  const WorkbenchRevisionStudioDrawer({
    super.key,
    required this.annotations,
    required this.selectedAnnotationIds,
    required this.localReport,
    required this.qualityReport,
    this.readyReport,
    this.isProseEmpty = false,
    required this.comparison,
    required this.canGenerateAi,
    required this.isGeneratingAi,
    this.completedCount = 0,
    this.totalCount = 0,
    required this.onSelectionChanged,
    required this.onBatchRevise,
    required this.onJumpToAnchor,
    required this.onRepairAnchor,
    required this.onEditNote,
    required this.onToggleResolved,
    required this.onDelete,
    required this.onRunLocalCheck,
    required this.onTriggerQualityRating,
    required this.onJumpToEvidence,
    required this.onClose,
    this.selectedLocalCategories,
    this.onLocalCategoriesChanged,
    this.dismissedLocalFindingIds = const {},
    this.onDismissLocalFinding,
    this.onCreateQuickMarkFromFinding,
    this.platformTrack = PublishingPlatformTrack.qidian,
    this.onPlatformTrackChanged,
    this.streamingCharCount = 0,
    this.showReviewRequest = 0,
  });

  final List<QuickMarkAnnotation> annotations;
  final Set<String> selectedAnnotationIds;
  final LocalProofreadReport? localReport;
  final ChapterQualityReportRecord? qualityReport;
  final ChapterQualityReportRecord? readyReport;
  final bool isProseEmpty;
  final ChapterQualityComparison? comparison;
  final bool canGenerateAi;
  final bool isGeneratingAi;
  final int completedCount;
  final int totalCount;
  final ValueChanged<Set<String>> onSelectionChanged;
  final ValueChanged<List<QuickMarkAnnotation>> onBatchRevise;
  final ValueChanged<ReviewAnchor> onJumpToAnchor;
  final ValueChanged<QuickMarkAnnotation> onRepairAnchor;
  final ValueChanged<QuickMarkAnnotation> onEditNote;
  final ValueChanged<QuickMarkAnnotation> onToggleResolved;
  final ValueChanged<QuickMarkAnnotation> onDelete;
  final VoidCallback onRunLocalCheck;
  final VoidCallback onTriggerQualityRating;
  final ValueChanged<TextEvidenceSpan> onJumpToEvidence;
  final VoidCallback onClose;
  final Set<LocalProofreadCategory>? selectedLocalCategories;
  final ValueChanged<Set<LocalProofreadCategory>>? onLocalCategoriesChanged;
  final Set<String> dismissedLocalFindingIds;
  final ValueChanged<LocalProofreadFinding>? onDismissLocalFinding;
  final ValueChanged<LocalProofreadFinding>? onCreateQuickMarkFromFinding;
  final PublishingPlatformTrack platformTrack;
  final ValueChanged<PublishingPlatformTrack>? onPlatformTrackChanged;
  final int streamingCharCount;
  final int showReviewRequest;

  @override
  State<WorkbenchRevisionStudioDrawer> createState() =>
      _WorkbenchRevisionStudioDrawerState();
}

class _WorkbenchRevisionStudioDrawerState
    extends State<WorkbenchRevisionStudioDrawer> {
  _RevisionTab _tab = _RevisionTab.review;

  static final _allLocalCategories = Set<LocalProofreadCategory>.unmodifiable(
    LocalProofreadCategory.values,
  );

  Set<LocalProofreadCategory> get _selectedLocalCategories =>
      widget.selectedLocalCategories ?? _allLocalCategories;

  static const _dimensions = {
    'prosePrecision': '用词精确',
    'paragraphFunction': '段落作用',
    'scenePressure': '场景张力',
    'characterVoice': '人物声音',
    'informationControl': '信息控制',
    'coherence': '连贯性',
    'completenessAndTurn': '完整与转折',
  };

  static const _readerMetrics = {
    'tension': '张力',
    'clarity': '清晰度',
    'curiosity': '好奇心',
    'emotionalImpact': '情绪冲击',
    'momentum': '推进感',
  };

  @override
  void didUpdateWidget(WorkbenchRevisionStudioDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showReviewRequest != oldWidget.showReviewRequest) {
      _tab = _RevisionTab.review;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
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
                      child: Text('批改', style: theme.textTheme.titleSmall),
                    ),
                    IconButton(
                      tooltip: '关闭审校与评分',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: AppDesignTokens.space8),
                SegmentedButton<_RevisionTab>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    foregroundColor: palette.foregroundPrimary,
                    selectedForegroundColor: palette.foregroundPrimary,
                    selectedBackgroundColor: palette.subtle,
                    side: BorderSide(color: palette.border),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: _RevisionTab.review,
                      label: Text('标注'),
                    ),
                    ButtonSegment(
                      value: _RevisionTab.rating,
                      label: Text('章节评分'),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (selection) =>
                      setState(() => _tab = selection.single),
                ),
                const SizedBox(height: AppDesignTokens.space12),
                if (_tab == _RevisionTab.rating) _ratingHeader(context),
                Expanded(
                  child: ListView(
                    key: ValueKey(_tab),
                    children: _tab == _RevisionTab.review
                        ? _review(context)
                        : _rating(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _review(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final open = widget.annotations
        .where((item) => item.status == QuickMarkStatus.open)
        .toList();
    final eligible = {
      for (final item in open)
        if (item.anchor.isResolved) item.id,
    };
    final selected = widget.selectedAnnotationIds.intersection(eligible);
    final allSelected =
        eligible.isNotEmpty && selected.length == eligible.length;
    final local = widget.localReport;
    return [
      Text('快速标注', style: theme.textTheme.titleSmall),
      const SizedBox(height: AppDesignTokens.space8),
      Text(
        '待处理 ${open.length} · 已解决 ${widget.annotations.length - open.length}',
        style: theme.textTheme.bodySmall,
      ),
      Wrap(
        spacing: AppDesignTokens.space8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            onPressed: eligible.isEmpty || widget.isGeneratingAi
                ? null
                : () => widget.onSelectionChanged(allSelected ? {} : eligible),
            child: Text(allSelected ? '取消全选' : '全选待处理'),
          ),
          FilledButton(
            onPressed:
                selected.isEmpty ||
                    !widget.canGenerateAi ||
                    widget.isGeneratingAi
                ? null
                : () => widget.onBatchRevise([
                    for (final item in open)
                      if (selected.contains(item.id)) item,
                  ]),
            child: Text(widget.isGeneratingAi ? '生成中…' : 'AI 批量修订'),
          ),
        ],
      ),
      if (widget.isGeneratingAi) ...[
        const SizedBox(height: AppDesignTokens.space8),
        _BatchRevisionWorkingBanner(
          completed: widget.completedCount,
          total: widget.totalCount > 0 ? widget.totalCount : selected.length,
        ),
      ],
      if (widget.annotations.isEmpty) ...[
        const SizedBox(height: AppDesignTokens.space8),
        const Text('暂无标注'),
      ],
      for (final item in widget.annotations) ...[
        Divider(color: palette.border),
        _annotationRow(context, item, selected, eligible.contains(item.id)),
      ],
      const SizedBox(height: AppDesignTokens.space16),
      Divider(color: palette.border),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: widget.onRunLocalCheck,
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('快速检查'),
        ),
      ),
      const SizedBox(height: AppDesignTokens.space8),
      Text('检查类别（可多选）', style: theme.textTheme.labelMedium),
      const SizedBox(height: AppDesignTokens.space4),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final category in LocalProofreadCategory.values)
            _localCategoryChip(context, category, local),
        ],
      ),
      if (local != null) ...[
        const SizedBox(height: AppDesignTokens.space8),
        _localFindings(context, local),
      ],
    ];
  }

  Widget _localCategoryChip(
    BuildContext context,
    LocalProofreadCategory category,
    LocalProofreadReport? local,
  ) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final selected = _selectedLocalCategories.contains(category);
    final count = local == null
        ? 0
        : local.findings
              .where(
                (finding) =>
                    finding.category == category &&
                    !widget.dismissedLocalFindingIds.contains(finding.id),
              )
              .length;
    return FilterChip(
      key: ValueKey('local-check-category-${category.name}'),
      label: Text(
        count > 0 ? '${category.label} $count' : category.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: palette.foregroundPrimary,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selectedColor: palette.subtle,
      backgroundColor: palette.surface,
      side: BorderSide(
        color: selected ? palette.accentPrimary : palette.border,
      ),
      onSelected: widget.onLocalCategoriesChanged == null
          ? null
          : (isSelected) {
              final next = {..._selectedLocalCategories};
              if (isSelected) {
                next.add(category);
              } else {
                next.remove(category);
              }
              widget.onLocalCategoriesChanged!(next);
            },
    );
  }

  Widget _localFindings(BuildContext context, LocalProofreadReport local) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final selectedCategories = _selectedLocalCategories;
    final findings = [
      for (final finding in local.findings)
        if (selectedCategories.contains(finding.category) &&
            !widget.dismissedLocalFindingIds.contains(finding.id))
          finding,
    ];
    final hasRawCategoryFindings = local.findings.any(
      (finding) => selectedCategories.contains(finding.category),
    );
    final children = <Widget>[
      Text(
        '问题数 ${findings.length} · 对话占比 ${_percent(local.dialogueRatio)}'
        ' · 套话密度 ${_percent(local.clicheDensity)}',
        style: theme.textTheme.bodySmall,
      ),
    ];
    if (selectedCategories.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: AppDesignTokens.space8),
          child: Text('未选择检查类别。', style: theme.textTheme.bodySmall),
        ),
      );
    } else if (findings.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: AppDesignTokens.space8),
          child: Text(
            hasRawCategoryFindings ? '所选类别问题均已忽略。' : '所选类别未发现问题。',
            style: theme.textTheme.bodySmall,
          ),
        ),
      );
    } else {
      for (final category in LocalProofreadCategory.values) {
        final items = findings
            .where((finding) => finding.category == category)
            .toList();
        if (items.isEmpty) continue;
        children.add(const SizedBox(height: AppDesignTokens.space8));
        children.add(
          Text(
            '${category.label}（${items.length}）',
            style: theme.textTheme.labelMedium?.copyWith(
              color: palette.secondaryText,
            ),
          ),
        );
        for (final finding in items) {
          children.add(Divider(color: palette.border));
          children.add(_localFindingRow(context, finding));
        }
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _localFindingRow(BuildContext context, LocalProofreadFinding finding) {
    final createQuickMark = widget.onCreateQuickMarkFromFinding;
    final dismiss = widget.onDismissLocalFinding;
    final canConvert =
        finding.anchor != null &&
        finding.anchor!.isResolved &&
        createQuickMark != null;
    final canDismiss = dismiss != null;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(finding.title),
      subtitle: Text(finding.message),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _badge(context, switch (finding.severity) {
            LocalProofreadSeverity.error => '错误',
            LocalProofreadSeverity.warning => '警告',
            LocalProofreadSeverity.info => '提示',
          }, warning: finding.severity == LocalProofreadSeverity.error),
          if (canConvert || canDismiss)
            PopupMenuButton<_LocalFindingAction>(
              tooltip: '快速检查结果操作',
              padding: EdgeInsets.zero,
              onSelected: (action) {
                switch (action) {
                  case _LocalFindingAction.convertToMark:
                    createQuickMark!(finding);
                  case _LocalFindingAction.dismiss:
                    dismiss!(finding);
                }
              },
              itemBuilder: (context) => [
                if (canConvert)
                  const PopupMenuItem(
                    value: _LocalFindingAction.convertToMark,
                    child: Text('转为标注'),
                  ),
                if (canDismiss)
                  const PopupMenuItem(
                    value: _LocalFindingAction.dismiss,
                    child: Text('忽略此提示'),
                  ),
              ],
            ),
        ],
      ),
      onTap: finding.anchor == null
          ? null
          : () => widget.onJumpToAnchor(finding.anchor!),
    );
  }

  Widget _annotationRow(
    BuildContext context,
    QuickMarkAnnotation item,
    Set<String> selected,
    bool eligible,
  ) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final anchor = item.anchor;
    final finalText = anchor.finalQuotedText;
    final showsFinal = finalText != null && finalText != anchor.quotedText;
    final resolvedToOriginal =
        showsFinal &&
        (anchor.matchState == AnchorMatchState.exact ||
            (anchor.matchState == AnchorMatchState.reanchored &&
                anchor.resolvedQuotedText == null));
    final historical =
        item.status == QuickMarkStatus.resolved &&
        anchor.matchState == AnchorMatchState.needsRelocation;
    Widget quoteBlock(String text) => Container(
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: palette.borderStrong, width: 2)),
      ),
      child: Text(
        text,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: palette.secondaryText,
        ),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          semanticLabel: '选中标注：${anchor.quotedText}',
          value: selected.contains(item.id),
          onChanged: !eligible || widget.isGeneratingAi
              ? null
              : (checked) => widget.onSelectionChanged(
                  checked == true
                      ? {...selected, item.id}
                      : selected.difference({item.id}),
                ),
        ),
        Expanded(
          child: InkWell(
            onTap: anchor.isResolved
                ? () => widget.onJumpToAnchor(anchor)
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDesignTokens.space8,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppDesignTokens.space8,
                    runSpacing: AppDesignTokens.space4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.circle,
                        size: AppDesignTokens.space8,
                        color: quickMarkCategoryAccent(item.category, palette),
                      ),
                      Text(
                        item.note.isNotEmpty ? item.note : item.category.label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.foregroundPrimary,
                          fontWeight: AppDesignTokens.weightMedium,
                        ),
                      ),
                      if (anchor.matchState == AnchorMatchState.reanchored &&
                          !(resolvedToOriginal &&
                              item.status == QuickMarkStatus.resolved))
                        _badge(context, '已重新定位'),
                      if (historical)
                        _badge(context, '历史记录')
                      else if (anchor.matchState ==
                          AnchorMatchState.needsRelocation)
                        _badge(context, '锚点需修复', warning: true),
                      if (resolvedToOriginal) _badge(context, '当前正文为原句'),
                      if (item.status == QuickMarkStatus.resolved)
                        _badge(context, '已解决'),
                    ],
                  ),
                  const SizedBox(height: AppDesignTokens.space4),
                  Text(
                    _coverageLabel(anchor.quotedText),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: palette.tertiaryText,
                    ),
                  ),
                  const SizedBox(height: AppDesignTokens.space4),
                  if (showsFinal) ...[
                    Text(
                      '原句',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                    const SizedBox(height: AppDesignTokens.space4),
                    quoteBlock(anchor.quotedText),
                    const SizedBox(height: AppDesignTokens.space8),
                    Text(
                      '最终文字',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                    const SizedBox(height: AppDesignTokens.space4),
                    quoteBlock(finalText),
                  ] else
                    quoteBlock(anchor.quotedText),
                  if (historical) ...[
                    const SizedBox(height: AppDesignTokens.space4),
                    Text(
                      '当前无法定位原句，保留为历史记录。',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.tertiaryText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        PopupMenuButton<VoidCallback>(
          tooltip: '标注操作',
          enabled: !widget.isGeneratingAi,
          onSelected: (action) => action(),
          itemBuilder: (context) => [
            if (!anchor.isResolved && item.status == QuickMarkStatus.open)
              PopupMenuItem(
                value: () => widget.onRepairAnchor(item),
                child: const Text('重新定位标注'),
              ),
            PopupMenuItem(
              value: () => widget.onEditNote(item),
              child: const Text('编辑说明'),
            ),
            PopupMenuItem(
              value: () => widget.onToggleResolved(item),
              child: Text(
                item.status == QuickMarkStatus.open ? '标记已解决' : '重新打开',
              ),
            ),
            PopupMenuItem(
              value: () => widget.onDelete(item),
              child: const Text('删除'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _ratingHeader(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final report = widget.qualityReport;
    final status = report?.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            switch (status) {
              null => '本章尚未评分',
              QualityReportStatus.queued => '排队中…',
              QualityReportStatus.running =>
                widget.streamingCharCount > 0
                    ? '后台评分中 · 已接收 ${widget.streamingCharCount} 字…'
                    : '后台评分中…',
              QualityReportStatus.ready => '评分完成',
              QualityReportStatus.stale => '正文已更新，报告待重评',
              QualityReportStatus.failed => '评分失败',
            },
            style: theme.textTheme.titleSmall?.copyWith(
              color: status == QualityReportStatus.failed
                  ? palette.danger
                  : null,
            ),
          ),
        ),
        if (report?.errorSummary case final error?)
          Text(error, style: theme.textTheme.bodySmall),
        const SizedBox(height: AppDesignTokens.space4),
        Text(
          '评分范围：当前场景正文',
          style: theme.textTheme.bodySmall?.copyWith(
            color: palette.secondaryText,
          ),
        ),
        const SizedBox(height: AppDesignTokens.space8),
        Text('评分赛道', style: theme.textTheme.labelMedium),
        const SizedBox(height: AppDesignTokens.space4),
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space8,
          children: [
            for (final track in PublishingPlatformTrack.values)
              ChoiceChip(
                key: ValueKey<String>('platform-track-${track.name}'),
                label: Text(track.shortLabel),
                selected: widget.platformTrack == track,
                visualDensity: VisualDensity.compact,
                onSelected: widget.onPlatformTrackChanged == null
                    ? null
                    : (_) => widget.onPlatformTrackChanged!(track),
              ),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space8),
        Text(
          '${widget.platformTrack.displayName}：${widget.platformTrack.focusSummary}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: palette.secondaryText,
          ),
        ),
        const SizedBox(height: AppDesignTokens.space8),
        FilledButton(
          onPressed:
              widget.canGenerateAi &&
                  !widget.isProseEmpty &&
                  status != QualityReportStatus.queued &&
                  status != QualityReportStatus.running
              ? widget.onTriggerQualityRating
              : null,
          child: Text(report == null ? '立即评分' : '重新评分'),
        ),
        const SizedBox(height: AppDesignTokens.space8),
      ],
    );
  }

  List<Widget> _rating(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final report = widget.readyReport ?? widget.qualityReport;
    final result = report?.layeredResult;
    final comparison = widget.comparison;
    final reportTrack = report?.platformTrack;
    final displayTrack = reportTrack ?? widget.platformTrack;
    final trackMismatch =
        reportTrack != null && reportTrack != widget.platformTrack;
    return [
      if (result != null) ...[
        Divider(color: palette.border),
        if (trackMismatch) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppDesignTokens.space8),
            decoration: BoxDecoration(
              color: palette.subtle,
              borderRadius: AppDesignTokens.borderRadiusMedium,
              border: Border.all(color: palette.border),
            ),
            child: Text(
              '当前展示的是「${reportTrack.displayName}」赛道历史评分，'
              '切换为「${widget.platformTrack.displayName}」后请点击「重新评分」获取该赛道专属评估。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: palette.secondaryText,
              ),
            ),
          ),
          const SizedBox(height: AppDesignTokens.space8),
        ],
        Wrap(
          spacing: AppDesignTokens.space8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${result.craft.craftOverall.toStringAsFixed(1)} / 100',
              style: theme.textTheme.headlineSmall,
            ),
            if (comparison != null)
              _badge(context, _delta(comparison.overallDelta)),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppDesignTokens.space12),
          decoration: BoxDecoration(
            color: palette.subtle,
            borderRadius: AppDesignTokens.borderRadiusMedium,
            border: Border.all(color: palette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${displayTrack.displayName} 适配评分',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Text(
                    '${displayTrack.computePlatformScore(result.craft).toStringAsFixed(1)} / 100',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: palette.primary,
                      fontWeight: AppDesignTokens.weightSemibold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppDesignTokens.space8),
              for (final tip in displayTrack.buildPlatformSuggestions(
                result.craft,
              ))
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: AppDesignTokens.space4,
                  ),
                  child: Text(
                    '• $tip',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText,
                      height: 1.45,
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final key in CraftScore.weights.keys) ...[
          const SizedBox(height: AppDesignTokens.space8),
          Row(
            children: [
              Expanded(child: Text(_dimensions[key]!)),
              if (comparison != null)
                Padding(
                  padding: const EdgeInsets.only(right: AppDesignTokens.space8),
                  child: Text(_delta(comparison.dimensionDeltas[key] ?? 0.0)),
                ),
              Text((result.craft.dimensions[key] ?? 0.0).toStringAsFixed(1)),
            ],
          ),
          const SizedBox(height: AppDesignTokens.space4),
          LinearProgressIndicator(
            semanticsLabel: _dimensions[key]!,
            value: ((result.craft.dimensions[key] ?? 0.0) / 100).clamp(
              0.0,
              1.0,
            ),
            color: palette.primary,
            backgroundColor: palette.subtle,
          ),
        ],
        const SizedBox(height: AppDesignTokens.space16),
        Wrap(
          spacing: AppDesignTokens.space8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('风格', style: theme.textTheme.titleSmall),
            _badge(context, switch (result.styleFit.decision) {
              StyleFitDecision.aligned => '契合',
              StyleFitDecision.plannedDeviation => '计划偏离',
              StyleFitDecision.approvedDeviation => '已批准偏离',
              StyleFitDecision.mismatch => '风格不匹配',
            }),
          ],
        ),
        const SizedBox(height: AppDesignTokens.space8),
        Wrap(
          spacing: AppDesignTokens.space12,
          runSpacing: AppDesignTokens.space4,
          children: [
            for (final entry in _readerMetrics.entries)
              Text(
                '${entry.value} ${result.readerEffect.effectEstimates[entry.key]?.value.toStringAsFixed(1) ?? '—'}',
              ),
          ],
        ),
        for (final finding in result.findings) ...[
          Divider(color: palette.border),
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(finding.claim),
            subtitle: Text(
              '${switch (finding.findingClass) {
                QualityFindingClass.hardError => '硬性错误',
                QualityFindingClass.craftWeakness => '写作弱项',
                QualityFindingClass.styleChoice => '风格选择',
                QualityFindingClass.effectiveDeviation => '有效偏离',
              }} · ${switch (finding.severity) {
                QualitySeverity.blocker => '阻断',
                QualitySeverity.major => '严重',
                QualitySeverity.minor => '轻微',
                QualitySeverity.note => '提示',
              }}',
            ),
            onTap: finding.evidence.isEmpty
                ? null
                : () => widget.onJumpToEvidence(finding.evidence.first),
          ),
        ],
      ],
      if (report?.tokenUsage case final usage?) ...[
        Divider(color: palette.border),
        Text(
          '模型：${usage.providerModel} · Token：${usage.totalTokens ?? '-'}'
          '（输入 ${usage.promptTokens ?? '-'} / 输出 ${usage.completionTokens ?? '-'}）',
          style: theme.textTheme.bodySmall,
        ),
      ],
    ];
  }

  static Widget _badge(
    BuildContext context,
    String label, {
    bool warning = false,
  }) {
    final palette = desktopPalette(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: warning ? palette.surface : palette.subtle,
        border: warning ? Border.all(color: palette.borderStrong) : null,
        borderRadius: AppDesignTokens.borderRadiusSmall,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDesignTokens.space8,
          vertical: AppDesignTokens.space4,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: warning ? palette.danger : palette.foregroundPrimary,
          ),
        ),
      ),
    );
  }

  static String _coverageLabel(String text) {
    final paragraphs = text
        .split(RegExp(r'\r?\n'))
        .where((line) => line.trim().isNotEmpty)
        .length;
    final chars = text.replaceAll(RegExp(r'\s+'), '').length;
    return '覆盖 $paragraphs 段 · $chars 字';
  }

  static String _percent(double ratio) =>
      '${(ratio * 100).toStringAsFixed(1)}%';

  static String _delta(double delta) =>
      '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}';
}

class _BatchRevisionWorkingBanner extends StatefulWidget {
  const _BatchRevisionWorkingBanner({
    required this.completed,
    required this.total,
  });

  final int completed;
  final int total;

  @override
  State<_BatchRevisionWorkingBanner> createState() =>
      _BatchRevisionWorkingBannerState();
}

class _BatchRevisionWorkingBannerState
    extends State<_BatchRevisionWorkingBanner> {
  Timer? _timer;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() => _ticks++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final theme = Theme.of(context);
    final label = widget.total > 0
        ? 'AI 正在修订标注（${widget.completed}/${widget.total}）…'
        : 'AI 正在生成修订方案…';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: palette.elevated,
        borderRadius: AppDesignTokens.borderRadiusMedium,
        border: Border.all(color: appImpastoVermilion.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          AnimatedOpacity(
            opacity: _ticks.isEven ? 1.0 : 0.35,
            duration: const Duration(milliseconds: 350),
            child: Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: appImpastoVermilion,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: palette.foregroundPrimary,
              ),
            ),
          ),
          Text(
            '${_ticks ~/ 2}s',
            style: theme.textTheme.labelSmall?.copyWith(
              color: palette.tertiaryText,
            ),
          ),
        ],
      ),
    );
  }
}

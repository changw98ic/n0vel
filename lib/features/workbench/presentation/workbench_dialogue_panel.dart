import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/dialogue_parser.dart';
import 'workbench_quick_mark_menu.dart';

enum _SpeakerEdit { custom, clear }

class _ClassifyChoice {
  const _ClassifyChoice(this.classification);

  final DialogueClassification classification;
}

class WorkbenchDialoguePanel extends StatefulWidget {
  const WorkbenchDialoguePanel({
    super.key,
    required this.segments,
    required this.diagnostics,
    required this.knownCharacterNames,
    this.activeSegmentIndex,
    required this.onSelectSegment,
    required this.onAssignSpeaker,
    required this.onClearManualSpeaker,
    this.onClassifySegment,
    required this.onSelectDiagnostic,
    required this.onClose,
    this.onSpeakerFilterChanged,
  });

  final List<DialogueSegment> segments;
  final List<DialogueDiagnostic> diagnostics;
  final List<String> knownCharacterNames;
  final int? activeSegmentIndex;
  final ValueChanged<DialogueSegment> onSelectSegment;
  final Future<void> Function(DialogueSegment segment, String speakerName)
  onAssignSpeaker;
  final Future<void> Function(DialogueSegment segment) onClearManualSpeaker;
  final Future<void> Function(
    DialogueSegment segment,
    DialogueClassification classification,
  )?
  onClassifySegment;
  final ValueChanged<DialogueDiagnostic> onSelectDiagnostic;
  final VoidCallback onClose;
  final ValueChanged<({String? speaker})?>? onSpeakerFilterChanged;

  @override
  State<WorkbenchDialoguePanel> createState() => _WorkbenchDialoguePanelState();
}

class _WorkbenchDialoguePanelState extends State<WorkbenchDialoguePanel> {
  ({String? speaker})? _filter;
  final _segmentKeys = Expando<GlobalKey>();
  bool _revealUnbuiltSegment = false;

  @override
  void didUpdateWidget(WorkbenchDialoguePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final activeChanged =
        widget.activeSegmentIndex != oldWidget.activeSegmentIndex;
    if (_filter case (speaker: final speaker)) {
      if (!widget.segments.any((segment) => segment.speaker == speaker) ||
          (activeChanged &&
              widget.segments.any(
                (segment) =>
                    segment.index == widget.activeSegmentIndex &&
                    segment.speaker != speaker,
              ))) {
        _filter = null;
        widget.onSpeakerFilterChanged?.call(null);
      }
    }
    if (!activeChanged) return;
    _revealUnbuiltSegment = false;
    final activeIndex = widget.activeSegmentIndex;
    final active = widget.segments
        .where((segment) => segment.index == activeIndex)
        .firstOrNull;
    if (active == null) return;
    _revealUnbuiltSegment = _segmentKeys[active]?.currentContext == null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.activeSegmentIndex != activeIndex) return;
      if (_segmentKeys[active]?.currentContext case final activeContext?) {
        Scrollable.ensureVisible(activeContext);
      }
      if (_revealUnbuiltSegment) {
        setState(() => _revealUnbuiltSegment = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final speakers = {for (final segment in widget.segments) segment.speaker};
    final filter = _filter;
    final segments = filter == null
        ? widget.segments
        : const DialogueParser().filterBySpeaker(
            widget.segments,
            filter.speaker,
          );
    Widget row(DialogueSegment segment) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: _buildSegment(segment),
    );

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _buildTitle(segments, isFiltering: filter != null),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭对白模式',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: AppDesignTokens.space12),
                Expanded(
                  child: widget.segments.isEmpty && widget.diagnostics.isEmpty
                      ? const Center(child: Text('本场暂无对白'))
                      : CustomScrollView(
                          slivers: [
                            SliverToBoxAdapter(child: _buildFilters(speakers)),
                            if (_revealUnbuiltSegment)
                              SliverToBoxAdapter(
                                child: Column(
                                  children: segments.map(row).toList(),
                                ),
                              )
                            else
                              SliverList.builder(
                                itemCount: segments.length,
                                itemBuilder: (_, index) => row(segments[index]),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _buildTitle(
    List<DialogueSegment> visibleSegments, {
    required bool isFiltering,
  }) {
    final dialogueTotal = widget.segments.where(_isDialogue).length;
    final dialogueVisible = visibleSegments.where(_isDialogue).length;
    final parts = <String>[
      _formatCount(
        '对白',
        visible: dialogueVisible,
        total: dialogueTotal,
        isFiltering: isFiltering,
      ),
    ];
    for (final classification in DialogueClassification.values) {
      if (classification == DialogueClassification.spoken) continue;
      final total = widget.segments
          .where((segment) => segment.classification == classification)
          .length;
      if (total == 0) continue;
      final visible = visibleSegments
          .where((segment) => segment.classification == classification)
          .length;
      parts.add(
        _formatCount(
          classification.label,
          visible: visible,
          total: total,
          isFiltering: isFiltering,
        ),
      );
    }
    return parts.join(' · ');
  }

  bool _isDialogue(DialogueSegment segment) =>
      segment.classification == null ||
      segment.classification == DialogueClassification.spoken;

  String _formatCount(
    String label, {
    required int visible,
    required int total,
    required bool isFiltering,
  }) => isFiltering ? '$label（$visible/$total）' : '$label（$total）';

  Widget _buildFilters(Set<String?> speakers) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);

    Widget filterChip(String label, ({String? speaker})? filter) => ChoiceChip(
      label: Text(label, style: TextStyle(color: palette.foregroundPrimary)),
      selected: _filter == filter,
      showCheckmark: false,
      selectedColor: palette.subtle,
      backgroundColor: palette.surface,
      side: BorderSide(
        color: _filter == filter ? palette.accentPrimary : palette.border,
      ),
      onSelected: (_) {
        setState(() => _filter = filter);
        widget.onSpeakerFilterChanged?.call(filter);
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppDesignTokens.space8,
          runSpacing: AppDesignTokens.space8,
          children: [
            filterChip('全部', null),
            for (final speaker in speakers.whereType<String>())
              filterChip(speaker, (speaker: speaker)),
            if (speakers.contains(null)) filterChip('待确认', (speaker: null)),
          ],
        ),
        if (widget.diagnostics.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(
              bottom: AppDesignTokens.space4,
            ),
            title: Text(
              '对白提示 · ${widget.diagnostics.length}',
              style: theme.textTheme.titleSmall,
            ),
            textColor: palette.foregroundPrimary,
            iconColor: palette.foregroundPrimary,
            children: [
              for (final diagnostic in widget.diagnostics)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '#${diagnostic.segmentIndex} · ${diagnostic.message}',
                  ),
                  onTap: () => widget.onSelectDiagnostic(diagnostic),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildSegment(DialogueSegment segment) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final active = widget.activeSegmentIndex == segment.index;

    return Ink(
      key: _segmentKeys[segment] ??= GlobalKey(),
      decoration: active
          ? BoxDecoration(
              color: palette.subtle,
              border: const Border(
                left: BorderSide(color: appImpastoVermilion, width: 2.5),
              ),
            )
          : null,
      child: InkWell(
        onTap: () => widget.onSelectSegment(segment),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDesignTokens.space8,
            vertical: AppDesignTokens.space8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PopupMenuButton<Object>(
                    tooltip: '指定第 ${segment.index} 条对白的说话人',
                    padding: EdgeInsets.zero,
                    color: palette.elevated,
                    surfaceTintColor: palette.elevated,
                    itemBuilder: (context) => [
                      for (final name in widget.knownCharacterNames)
                        PopupMenuItem(value: name, child: Text(name)),
                      const PopupMenuItem(
                        value: _SpeakerEdit.custom,
                        child: Text('自定义说话人…'),
                      ),
                      if (widget.onClassifySegment != null) ...[
                        const PopupMenuDivider(),
                        for (final classification
                            in DialogueClassification.values)
                          PopupMenuItem(
                            value: _ClassifyChoice(classification),
                            child: Text(classification.label),
                          ),
                      ],
                      if (segment.isSpeakerManual)
                        const PopupMenuItem(
                          value: _SpeakerEdit.clear,
                          child: Text('清除手动指定'),
                        ),
                    ],
                    onSelected: (choice) => _editSpeaker(segment, choice),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: active ? palette.elevated : palette.surface,
                        borderRadius: AppDesignTokens.borderRadiusSmall,
                        border: Border.all(color: palette.border),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              segment.isNonDialogue
                                  ? segment.classification!.label
                                  : (segment.speaker ?? '待确认'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color:
                                    segment.isNonDialogue ||
                                        segment.speaker != null
                                    ? palette.foregroundPrimary
                                    : palette.tertiaryText,
                                fontWeight: AppDesignTokens.weightMedium,
                              ),
                            ),
                            if (segment.isSpeakerManual) ...[
                              const SizedBox(width: 4),
                              Tooltip(
                                message: '已手动指定',
                                child: Icon(
                                  Icons.person_outline,
                                  size: 12,
                                  color: palette.primary,
                                ),
                              ),
                            ],
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down,
                              size: 13,
                              color: palette.tertiaryText,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                segment.innerText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: palette.foregroundPrimary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editSpeaker(DialogueSegment segment, Object choice) async {
    switch (choice) {
      case final String name:
        await widget.onAssignSpeaker(segment, name);
      case _SpeakerEdit.custom:
        final name = await showQuickMarkNoteDialog(
          context,
          title: '自定义说话人',
          requireNonEmpty: true,
        );
        if (mounted && name != null) {
          await widget.onAssignSpeaker(segment, name);
        }
      case _ClassifyChoice(:final classification):
        await widget.onClassifySegment?.call(segment, classification);
      case _SpeakerEdit.clear:
        await widget.onClearManualSpeaker(segment);
    }
  }
}

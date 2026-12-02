import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../domain/dialogue_parser.dart';
import 'workbench_quick_mark_menu.dart';

enum _SpeakerEdit { custom, clear }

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
    required this.onSelectDiagnostic,
    required this.onClose,
  });

  final List<DialogueSegment> segments;
  final List<DialogueDiagnostic> diagnostics;
  final List<String> knownCharacterNames;
  final int? activeSegmentIndex;
  final ValueChanged<DialogueSegment> onSelectSegment;
  final Future<void> Function(DialogueSegment segment, String speakerName)
  onAssignSpeaker;
  final Future<void> Function(DialogueSegment segment) onClearManualSpeaker;
  final ValueChanged<DialogueDiagnostic> onSelectDiagnostic;
  final VoidCallback onClose;

  @override
  State<WorkbenchDialoguePanel> createState() => _WorkbenchDialoguePanelState();
}

class _WorkbenchDialoguePanelState extends State<WorkbenchDialoguePanel> {
  ({String? speaker})? _filter;

  @override
  void didUpdateWidget(WorkbenchDialoguePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_filter case (speaker: final speaker)) {
      if (!widget.segments.any((segment) => segment.speaker == speaker)) {
        _filter = null;
      }
    }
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

    return SizedBox(
      width: DesktopLayoutTokens.workbenchToolWindowWidth,
      child: Material(
        color: palette.surface,
        shape: Border(left: BorderSide(color: palette.border)),
        elevation: AppDesignTokens.elevationMedium,
        child: Padding(
          padding: const EdgeInsets.all(AppDesignTokens.space16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('对白模式', style: theme.textTheme.titleMedium),
                        Text(
                          '共 ${widget.segments.length} 条对白',
                          style: theme.textTheme.labelMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭对白模式',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: AppDesignTokens.space12),
              Expanded(
                child: widget.segments.isEmpty && widget.diagnostics.isEmpty
                    ? const Center(child: Text('本场暂无对白'))
                    : ListView.separated(
                        itemCount: segments.length + 1,
                        separatorBuilder: (_, _) =>
                            Divider(color: palette.border),
                        itemBuilder: (context, index) => index == 0
                            ? _buildFilters(speakers)
                            : _buildSegment(segments[index - 1]),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
      onSelected: (_) => setState(() => _filter = filter),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppDesignTokens.space8,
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
      decoration: active
          ? BoxDecoration(
              color: palette.subtle,
              border: Border(left: BorderSide(color: palette.accentPrimary)),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => widget.onSelectSegment(segment),
              child: Padding(
                padding: const EdgeInsets.all(AppDesignTokens.space8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppDesignTokens.space8,
                      runSpacing: AppDesignTokens.space4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '#${segment.index} · 第 ${segment.paragraphIndex} 段',
                          style: theme.textTheme.labelMedium,
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: active ? palette.elevated : palette.subtle,
                            borderRadius: AppDesignTokens.borderRadiusSmall,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppDesignTokens.space8,
                              vertical: AppDesignTokens.space4,
                            ),
                            child: Text(
                              segment.speaker ?? '待确认',
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                        ),
                        if (segment.isSpeakerManual)
                          Tooltip(
                            message: '已手动指定',
                            child: Icon(
                              Icons.person_outline,
                              size: AppDesignTokens.iconSmall,
                              color: palette.primary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppDesignTokens.space4),
                    Text(
                      segment.innerText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
          PopupMenuButton<Object>(
            tooltip: '指定第 ${segment.index} 条对白的说话人',
            icon: const Icon(
              Icons.edit_outlined,
              size: AppDesignTokens.iconMedium,
            ),
            color: palette.elevated,
            surfaceTintColor: palette.elevated,
            itemBuilder: (context) => [
              for (final name in widget.knownCharacterNames)
                PopupMenuItem(value: name, child: Text(name)),
              const PopupMenuItem(
                value: _SpeakerEdit.custom,
                child: Text('自定义说话人…'),
              ),
              if (segment.isSpeakerManual)
                const PopupMenuItem(
                  value: _SpeakerEdit.clear,
                  child: Text('清除手动指定'),
                ),
            ],
            onSelected: (choice) => _editSpeaker(segment, choice),
          ),
        ],
      ),
    );
  }

  Future<void> _editSpeaker(DialogueSegment segment, Object choice) async {
    switch (choice) {
      case final String name:
        await widget.onAssignSpeaker(segment, name);
      case _SpeakerEdit.custom:
        final name = await showQuickMarkNoteDialog(context, title: '自定义说话人');
        final trimmed = name?.trim();
        if (mounted && trimmed != null && trimmed.isNotEmpty) {
          await widget.onAssignSpeaker(segment, trimmed);
        }
      case _SpeakerEdit.clear:
        await widget.onClearManualSpeaker(segment);
    }
  }
}

import 'package:flutter/material.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';

enum _Peek { previousScene, sceneGoal }

class WorkbenchContextPeekBar extends StatefulWidget {
  const WorkbenchContextPeekBar({
    super.key,
    this.previousSceneTail = '',
    this.sceneGoal = '',
    this.beatSummaries = const [],
  });

  final String previousSceneTail;
  final String sceneGoal;
  final List<String> beatSummaries;

  @override
  WorkbenchContextPeekBarState createState() => WorkbenchContextPeekBarState();
}

class WorkbenchContextPeekBarState extends State<WorkbenchContextPeekBar> {
  _Peek? _expanded;

  /// Also lets the workbench collapse the peek when the editor has focus.
  bool collapse() {
    if (_expanded == null) return false;
    setState(() => _expanded = null);
    return true;
  }

  void _toggle(_Peek peek) {
    if (_expanded == peek) {
      collapse();
      return;
    }
    setState(() => _expanded = peek);
  }

  @override
  Widget build(BuildContext context) {
    final tail = widget.previousSceneTail;
    final goal = widget.sceneGoal.trim();
    final beats = widget.beatSummaries
        .map((beat) => beat.trim())
        .where((beat) => beat.isNotEmpty)
        .toList();
    final hasGoal = goal.isNotEmpty || beats.isNotEmpty;
    if (tail.isEmpty && !hasGoal) return const SizedBox.shrink();

    final expanded = switch (_expanded) {
      _Peek.previousScene when tail.isNotEmpty => _Peek.previousScene,
      _Peek.sceneGoal when hasGoal => _Peek.sceneGoal,
      _ => null,
    };
    final colors = desktopPalette(context);
    final style = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: colors.foregroundPrimary);
    final String? content = switch (expanded) {
      _Peek.previousScene => tail,
      _Peek.sceneGoal => [
        if (goal.isNotEmpty) goal,
        for (final beat in beats) '• $beat',
      ].join('\n'),
      null => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: AppDesignTokens.space8,
          children: [
            if (tail.isNotEmpty)
              _pill('接续上文', _Peek.previousScene, expanded, colors),
            if (hasGoal) _pill('本场目标', _Peek.sceneGoal, expanded, colors),
          ],
        ),
        AnimatedSize(
          duration: AppDesignTokens.durationFast,
          curve: Curves.easeOut,
          alignment: Alignment.topLeft,
          child: content == null
              ? const SizedBox(width: double.infinity)
              : Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(
                    top: AppDesignTokens.space4,
                    bottom: AppDesignTokens.space8,
                  ),
                  padding: const EdgeInsets.all(AppDesignTokens.space12),
                  decoration: BoxDecoration(
                    color: colors.subtle,
                    border: Border.all(color: colors.border),
                    borderRadius: AppDesignTokens.borderRadiusMedium,
                  ),
                  child: SelectableText(content, style: style),
                ),
        ),
      ],
    );
  }

  Widget _pill(
    String label,
    _Peek peek,
    _Peek? expanded,
    DesktopPalette palette,
  ) {
    final selected = expanded == peek;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: () => _toggle(peek),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, AppDesignTokens.space32),
          visualDensity: VisualDensity.compact,
          foregroundColor: selected
              ? palette.foregroundPrimary
              : palette.tertiaryText,
          backgroundColor: selected ? palette.subtle : palette.elevated,
          side: BorderSide(color: palette.border),
          shape: RoundedRectangleBorder(
            borderRadius: AppDesignTokens.borderRadiusSmall,
          ),
        ),
        child: Text(label),
      ),
    );
  }
}

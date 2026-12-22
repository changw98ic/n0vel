import 'package:flutter/material.dart';

import '../../../app/state/app_workspace_store.dart';
import '../../../app/widgets/desktop_shell.dart';

class SceneListButton extends StatelessWidget {
  const SceneListButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final fill = selected ? palette.canvas : palette.surface;
    final border = selected ? palette.borderStrong : palette.border;
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onPressed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: border),
            ),
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SceneDetailField extends StatelessWidget {
  const SceneDetailField({
    super.key,
    required this.label,
    required this.value,
    this.multiline = false,
  });

  final String label;
  final String value;
  final bool multiline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: appPanelDecoration(
        context,
        color: desktopPalette(context).elevated,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.bodyMedium,
            maxLines: multiline ? null : 1,
            overflow: multiline ? TextOverflow.visible : TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class SceneActionRow extends StatelessWidget {
  const SceneActionRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: appPanelDecoration(
        context,
        color: desktopPalette(context).elevated,
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(value, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class SceneDialogField extends StatelessWidget {
  const SceneDialogField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

const sceneVolumeCustomOption = '__scene_custom_volume__';

String? sceneVolumeOptionFor(String value, Iterable<String> options) {
  final key = sceneVolumeKey(value);
  if (key.isEmpty) return null;
  for (final option in options) {
    final trimmed = option.trim();
    if (trimmed.isNotEmpty && sceneVolumeKey(trimmed) == key) {
      return trimmed;
    }
  }
  return null;
}

class SceneVolumePicker extends StatefulWidget {
  const SceneVolumePicker({
    super.key,
    required this.value,
    required this.options,
    required this.customMode,
    required this.customController,
    required this.onChanged,
    required this.onCustomModeChanged,
    this.dropdownKey,
    this.customFieldKey,
    this.customErrorText,
    this.onSubmit,
  });

  final String value;
  final List<String> options;
  final bool customMode;
  final TextEditingController customController;
  final ValueChanged<String> onChanged;
  final ValueChanged<bool> onCustomModeChanged;
  final Key? dropdownKey;
  final Key? customFieldKey;
  final String? customErrorText;
  final VoidCallback? onSubmit;

  @override
  State<SceneVolumePicker> createState() => _SceneVolumePickerState();
}

class _SceneVolumePickerState extends State<SceneVolumePicker> {
  final FocusNode _customFocusNode = FocusNode();

  @override
  void didUpdateWidget(covariant SceneVolumePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.customMode && !oldWidget.customMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.customMode) {
          _customFocusNode.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _customFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final selected = widget.value.trim();
    final normalizedOptions = <String>[];
    final optionKeys = <String>{};
    for (final option in widget.options) {
      final trimmed = option.trim();
      if (trimmed.isNotEmpty && optionKeys.add(sceneVolumeKey(trimmed))) {
        normalizedOptions.add(trimmed);
      }
    }
    String? matchedOption;
    if (!widget.customMode && selected.isNotEmpty) {
      matchedOption = sceneVolumeOptionFor(selected, normalizedOptions);
      if (matchedOption == null) {
        normalizedOptions.add(selected);
        matchedOption = selected;
      }
    }
    var customOptionValue = sceneVolumeCustomOption;
    while (normalizedOptions.contains(customOptionValue)) {
      customOptionValue = '${customOptionValue}_';
    }
    final dropdownValue = widget.customMode
        ? customOptionValue
        : (matchedOption ?? '');
    final itemStyle = theme.textTheme.bodyMedium;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InputDecorator(
          decoration: const InputDecoration(),
          isEmpty: false,
          isFocused: false,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: widget.dropdownKey,
              value: dropdownValue,
              isExpanded: true,
              isDense: true,
              style: itemStyle,
              iconEnabledColor: palette.tertiaryText,
              dropdownColor: palette.elevated,
              borderRadius: BorderRadius.circular(8),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(
                    '未分卷',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: itemStyle,
                  ),
                ),
                for (final title in normalizedOptions)
                  DropdownMenuItem(
                    value: title,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: itemStyle,
                    ),
                  ),
                DropdownMenuItem(
                  value: customOptionValue,
                  child: Text(
                    '新建分卷…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: itemStyle,
                  ),
                ),
              ],
              onChanged: (next) {
                if (next == null) return;
                if (next == customOptionValue) {
                  widget.customController.clear();
                  widget.onCustomModeChanged(true);
                  widget.onChanged('');
                } else {
                  widget.onCustomModeChanged(false);
                  widget.onChanged(next);
                }
              },
            ),
          ),
        ),
        if (widget.customMode) ...[
          const SizedBox(height: 8),
          TextField(
            key: widget.customFieldKey,
            controller: widget.customController,
            focusNode: _customFocusNode,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => widget.onSubmit?.call(),
            decoration: InputDecoration(
              hintText: '输入分卷名称，例如：第二卷 故乡',
              errorText: widget.customErrorText,
              errorMaxLines: 2,
            ),
            onChanged: (next) => widget.onChanged(next.trim()),
          ),
        ],
      ],
    );
  }
}

class SceneChapterGroup {
  const SceneChapterGroup({required this.chapterLabel, required this.scenes});

  final String chapterLabel;
  final List<SceneRecord> scenes;
}

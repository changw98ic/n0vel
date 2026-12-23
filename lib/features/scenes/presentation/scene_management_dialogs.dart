import 'package:flutter/material.dart';

import '../../../app/widgets/desktop_shell.dart';
import '../../../domain/chapter_outline_matcher.dart';
import '../../../domain/scene_location_parts.dart';
import 'scene_management_widgets.dart';

class NewSceneDialogKeys {
  static const volumeField = ValueKey<String>('new-scene-volume-field');
  static const customVolumeField = ValueKey<String>(
    'new-scene-custom-volume-field',
  );
  static const associateOutline = ValueKey<String>(
    'new-scene-associate-outline',
  );
  static const pinOutline = ValueKey<String>('new-scene-pin-outline');
  static const outlineStatus = ValueKey<String>('new-scene-outline-status');
  static const confirmButton = ValueKey<String>('new-scene-confirm-button');
  static const locationError = ValueKey<String>('new-scene-location-error');
}

class NewSceneDialogResult {
  const NewSceneDialogResult({
    required this.title,
    required this.volumeTitle,
    required this.associateOutline,
    required this.pinOutline,
    this.outlineNodeId,
  });

  final String title;
  final String volumeTitle;
  final bool associateOutline;
  final bool pinOutline;
  final String? outlineNodeId;
}

class SceneLocationDialogResult {
  const SceneLocationDialogResult({
    required this.chapterLabel,
    required this.volumeTitle,
  });

  final String chapterLabel;
  final String volumeTitle;
}

Future<NewSceneDialogResult?> showNewSceneDialog(
  BuildContext context, {
  String title = '新建章节',
  String initialValue = '',
  String initialVolume = '',
  List<String> volumeOptions = const [],
  List<ChapterOutlineMatch> Function(String title)? matchOutlineCandidates,
  String? Function(
    String title,
    String volumeTitle,
    bool associateOutline,
    String? outlineNodeId,
  )?
  validateNewScene,
  bool autofocus = false,
  Key? fieldKey,
}) {
  return showDialog<NewSceneDialogResult>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) => _NewSceneDialog(
      title: title,
      initialValue: initialValue,
      initialVolume: initialVolume,
      volumeOptions: volumeOptions,
      matchOutlineCandidates: matchOutlineCandidates,
      validateNewScene: validateNewScene,
      autofocus: autofocus,
      fieldKey: fieldKey,
    ),
  );
}

class _NewSceneDialog extends StatefulWidget {
  const _NewSceneDialog({
    required this.title,
    required this.initialValue,
    required this.initialVolume,
    required this.volumeOptions,
    required this.matchOutlineCandidates,
    required this.validateNewScene,
    required this.autofocus,
    required this.fieldKey,
  });

  final String title;
  final String initialValue;
  final String initialVolume;
  final List<String> volumeOptions;
  final List<ChapterOutlineMatch> Function(String title)?
  matchOutlineCandidates;
  final String? Function(
    String title,
    String volumeTitle,
    bool associateOutline,
    String? outlineNodeId,
  )?
  validateNewScene;
  final bool autofocus;
  final Key? fieldKey;

  @override
  State<_NewSceneDialog> createState() => _NewSceneDialogState();
}

class _NewSceneDialogState extends State<_NewSceneDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _customVolumeController;
  String _manualVolume = '';
  List<ChapterOutlineMatch> _candidates = const [];
  int? _selectedCandidateIndex;
  ChapterOutlineMatch? _outlineMatch;
  String _volumeTitle = '';
  bool _customVolumeMode = false;
  bool _volumeManuallyEdited = false;
  bool _associateOutline = true;
  bool _pinOutline = true;
  bool _pinManuallyEdited = false;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.initialValue);
    _customVolumeController = TextEditingController();
    final rawInitialVolume = widget.initialVolume.trim();
    _manualVolume =
        sceneVolumeOptionFor(rawInitialVolume, widget.volumeOptions) ??
        rawInitialVolume;
    _volumeTitle = _manualVolume;
    final initialTitle = widget.initialValue.trim();
    if (initialTitle.isNotEmpty) {
      _setCandidates(_lookupCandidates(initialTitle));
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _customVolumeController.dispose();
    super.dispose();
  }

  List<ChapterOutlineMatch> _lookupCandidates(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return const [];
    return widget.matchOutlineCandidates?.call(trimmed) ?? const [];
  }

  void _applyOutlineVolume(ChapterOutlineMatch match) {
    final matchedVolume = match.volumeTitle.trim();
    final resolvedVolume =
        sceneVolumeOptionFor(matchedVolume, widget.volumeOptions) ??
        matchedVolume;
    _volumeTitle = resolvedVolume.isEmpty ? _manualVolume : resolvedVolume;
    _customVolumeMode = false;
    _customVolumeController.clear();
  }

  void _restoreManualVolume() {
    _volumeTitle = _manualVolume;
    _customVolumeMode = false;
    _customVolumeController.clear();
  }

  void _setCandidates(List<ChapterOutlineMatch> candidates) {
    _candidates = List.unmodifiable(candidates);
    if (_candidates.length == 1) {
      _selectedCandidateIndex = 0;
      _outlineMatch = _candidates.single;
      if (_associateOutline && !_volumeManuallyEdited) {
        _applyOutlineVolume(_candidates.single);
      }
    } else {
      _selectedCandidateIndex = null;
      _outlineMatch = null;
      if (_associateOutline && !_volumeManuallyEdited) {
        _restoreManualVolume();
      }
    }
  }

  void _onTitleChanged(String raw) {
    setState(() {
      _locationError = null;
      _setCandidates(_lookupCandidates(raw));
      if (!_pinManuallyEdited) {
        _pinOutline = true;
      }
    });
  }

  void _selectCandidate(int index) {
    final match = _candidates[index];
    setState(() {
      _locationError = null;
      _selectedCandidateIndex = index;
      _outlineMatch = match;
      if (_associateOutline && !_volumeManuallyEdited) {
        _applyOutlineVolume(match);
      }
      if (!_pinManuallyEdited) {
        _pinOutline = true;
      }
    });
  }

  void _onVolumeChanged(String value) {
    setState(() {
      _locationError = null;
      _volumeManuallyEdited = true;
      _manualVolume = value.trim();
      _volumeTitle = value.trim();
    });
  }

  void _onCustomVolumeModeChanged(bool customMode) {
    setState(() {
      _locationError = null;
      _customVolumeMode = customMode;
      if (customMode) {
        _volumeManuallyEdited = true;
        _manualVolume = '';
        _volumeTitle = '';
      }
    });
  }

  void _onAssociateOutlineChanged(bool? value) {
    final associate = value ?? false;
    setState(() {
      _locationError = null;
      _associateOutline = associate;
      if (!_volumeManuallyEdited) {
        final match = _outlineMatch;
        if (associate && match != null) {
          _applyOutlineVolume(match);
        } else {
          _restoreManualVolume();
        }
      }
    });
  }

  void _submit() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return;
    final customVolume = _customVolumeController.text.trim();
    if (_customVolumeMode && customVolume.isEmpty) {
      setState(() {});
      return;
    }
    final volume = _customVolumeMode ? customVolume : _volumeTitle.trim();
    final match = _outlineMatch;
    final nodeId = match?.nodeId?.trim() ?? '';
    final associateOutline =
        _associateOutline && nodeId.isNotEmpty && match != null;
    final outlineNodeId = associateOutline ? nodeId : null;
    final error = widget.validateNewScene?.call(
      title,
      volume,
      associateOutline,
      outlineNodeId,
    );
    if (error != null) {
      setState(() {
        _locationError = error;
      });
      return;
    }
    Navigator.of(context).pop(
      NewSceneDialogResult(
        title: title,
        volumeTitle: volume,
        associateOutline: associateOutline,
        pinOutline: associateOutline && _pinOutline,
        outlineNodeId: outlineNodeId,
      ),
    );
  }

  String _outlinePreview(ChapterOutlineMatch match) =>
      match.body.trim().replaceAll(RegExp(r'\s+'), ' ');

  Widget _buildCandidateTile(int index, ChapterOutlineMatch candidate) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    final selected = index == _selectedCandidateIndex;
    final volume = candidate.volumeTitle.trim();
    final groupPath = candidate.groupPath.trim();
    final preview = _outlinePreview(candidate);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? palette.subtle : palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: selected ? palette.primary : palette.border),
        ),
        child: InkWell(
          key: ValueKey<String>('new-scene-outline-candidate-$index'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => _selectCandidate(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                  size: 18,
                  color: selected ? palette.primary : palette.tertiaryText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        candidate.title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (volume.isNotEmpty)
                        Text(
                          volume,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (groupPath.isNotEmpty && groupPath != volume)
                        Text(
                          groupPath,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (preview.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            preview,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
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

  Widget _buildOutlineSection(
    BuildContext context,
    ChapterOutlineMatch? match,
  ) {
    final theme = Theme.of(context);
    if (_candidates.length > 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '匹配到多个细纲，请选择一个要关联的细纲。',
            key: _outlineMatch == null
                ? NewSceneDialogKeys.outlineStatus
                : null,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          for (final (index, candidate) in _candidates.indexed)
            _buildCandidateTile(index, candidate),
          if (match != null) ...[
            CheckboxListTile(
              key: NewSceneDialogKeys.associateOutline,
              value: _associateOutline,
              onChanged: _onAssociateOutlineChanged,
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('关联细纲'),
              subtitle: Text(
                '已选择「${match.title}」',
                key: NewSceneDialogKeys.outlineStatus,
              ),
            ),
            _buildPinTile(),
          ],
        ],
      );
    }
    if (match != null) {
      final preview = _outlinePreview(match);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            key: NewSceneDialogKeys.associateOutline,
            value: _associateOutline,
            onChanged: _onAssociateOutlineChanged,
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('关联细纲'),
            subtitle: Text(
              '已找到「${match.title}」',
              key: NewSceneDialogKeys.outlineStatus,
            ),
          ),
          if (preview.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                preview,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          _buildPinTile(),
        ],
      );
    }
    return Text(
      '未匹配到细纲，可直接创建未分卷章节，也可以手动选择所属分卷。',
      key: NewSceneDialogKeys.outlineStatus,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildPinTile() {
    return Padding(
      padding: const EdgeInsets.only(left: 24),
      child: CheckboxListTile(
        key: NewSceneDialogKeys.pinOutline,
        value: _associateOutline && _pinOutline,
        onChanged: _associateOutline
            ? (value) {
                setState(() {
                  _pinOutline = value ?? false;
                  _pinManuallyEdited = true;
                });
              }
            : null,
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('固定显示本章细纲'),
        subtitle: _associateOutline ? null : const Text('需先勾选“关联细纲”'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final match = _outlineMatch;
    final titleEmpty = _titleController.text.trim().isEmpty;
    final customVolumeEmpty =
        _customVolumeMode && _customVolumeController.text.trim().isEmpty;
    final canSubmit = !titleEmpty && !customVolumeEmpty;
    return DesktopModalDialog(
      title: widget.title,
      width: 580,
      description: '创建后会出现在当前作品的「大纲规划」中，并可在写作台继续写作。',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SceneDialogField(
            label: '章节标题',
            child: TextField(
              key: widget.fieldKey,
              controller: _titleController,
              autofocus: widget.autofocus,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: _onTitleChanged,
              decoration: const InputDecoration(hintText: '输入章节标题'),
            ),
          ),
          const SizedBox(height: 12),
          SceneDialogField(
            label: '所属分卷',
            child: SceneVolumePicker(
              value: _volumeTitle,
              options: widget.volumeOptions,
              customMode: _customVolumeMode,
              customController: _customVolumeController,
              customErrorText: customVolumeEmpty ? '请输入分卷名称，或选择“未分卷”。' : null,
              onChanged: _onVolumeChanged,
              onCustomModeChanged: _onCustomVolumeModeChanged,
              onSubmit: _submit,
              dropdownKey: NewSceneDialogKeys.volumeField,
              customFieldKey: NewSceneDialogKeys.customVolumeField,
            ),
          ),
          const SizedBox(height: 12),
          if (_locationError case final error?) ...[
            Text(
              error,
              key: NewSceneDialogKeys.locationError,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 12),
          ],
          _buildOutlineSection(context, match),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: NewSceneDialogKeys.confirmButton,
          onPressed: canSubmit ? _submit : null,
          child: const Text('创建并写作'),
        ),
      ],
    );
  }
}

Future<void> showSceneDialog(
  BuildContext context, {
  required String title,
  required String initialValue,
  required ValueChanged<String> onConfirm,
  Key? fieldKey,
}) async {
  final result = await showDialog<String>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) => _RenameSceneDialog(
      title: title,
      initialValue: initialValue,
      fieldKey: fieldKey,
    ),
  );
  if (result == null || result.trim().isEmpty) {
    return;
  }
  onConfirm(result);
}

class _RenameSceneDialog extends StatefulWidget {
  const _RenameSceneDialog({
    required this.title,
    required this.initialValue,
    this.fieldKey,
  });

  final String title;
  final String initialValue;
  final Key? fieldKey;

  @override
  State<_RenameSceneDialog> createState() => _RenameSceneDialogState();
}

class _RenameSceneDialogState extends State<_RenameSceneDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DesktopModalDialog(
      title: widget.title,
      width: 520,
      description: '修改章节标题，不会影响已写正文内容。',
      body: SceneDialogField(
        label: '章节标题',
        child: TextField(
          key: widget.fieldKey,
          controller: _controller,
          decoration: const InputDecoration(hintText: '输入章节标题'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<void> showChapterDialog(
  BuildContext context, {
  required String initialValue,
  required ValueChanged<SceneLocationDialogResult> onConfirm,
  Key? fieldKey,
  String initialVolume = '',
  List<String> volumeOptions = const [],
  Key? volumeFieldKey,
  Key? customVolumeFieldKey,
  String? Function(String chapterLabel, String volumeTitle)? validateLocation,
}) async {
  final result = await showDialog<SceneLocationDialogResult>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) => _ChapterLocationDialog(
      initialValue: initialValue,
      initialVolume: initialVolume,
      volumeOptions: volumeOptions,
      validateLocation: validateLocation,
      fieldKey: fieldKey,
      volumeFieldKey: volumeFieldKey,
      customVolumeFieldKey: customVolumeFieldKey,
    ),
  );
  if (result == null) {
    return;
  }
  onConfirm(result);
}

class _ChapterLocationDialog extends StatefulWidget {
  const _ChapterLocationDialog({
    required this.initialValue,
    required this.initialVolume,
    required this.volumeOptions,
    required this.validateLocation,
    this.fieldKey,
    this.volumeFieldKey,
    this.customVolumeFieldKey,
  });

  final String initialValue;
  final String initialVolume;
  final List<String> volumeOptions;
  final String? Function(String chapterLabel, String volumeTitle)?
  validateLocation;
  final Key? fieldKey;
  final Key? volumeFieldKey;
  final Key? customVolumeFieldKey;

  @override
  State<_ChapterLocationDialog> createState() => _ChapterLocationDialogState();
}

class _ChapterLocationDialogState extends State<_ChapterLocationDialog> {
  late final TextEditingController _labelController;
  late final TextEditingController _customVolumeController;
  String _volumeTitle = '';
  bool _customMode = false;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.initialValue);
    _customVolumeController = TextEditingController();
    final normalizedInitialVolume = widget.initialVolume.trim();
    final initialSplit = splitSceneVolumeFromChapterLabel(
      widget.initialValue.trim(),
    );
    final rawResolvedVolume = initialSplit.volumeTitle.isNotEmpty
        ? initialSplit.volumeTitle
        : normalizedInitialVolume;
    final matchedInitialVolume = sceneVolumeOptionFor(
      rawResolvedVolume,
      widget.volumeOptions,
    );
    final initialResolvedVolume = matchedInitialVolume ?? rawResolvedVolume;
    _customMode =
        initialSplit.volumeTitle.isEmpty &&
        initialResolvedVolume.isNotEmpty &&
        matchedInitialVolume == null;
    _volumeTitle = initialResolvedVolume;
    if (_customMode) {
      _customVolumeController.text = normalizedInitialVolume;
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _customVolumeController.dispose();
    super.dispose();
  }

  void _syncVolumeFromLabelPrefix() {
    final split = splitSceneVolumeFromChapterLabel(
      _labelController.text.trim(),
    );
    if (split.volumeTitle.isEmpty) return;
    final resolvedVolume =
        sceneVolumeOptionFor(split.volumeTitle, widget.volumeOptions) ??
        split.volumeTitle;
    if (_customMode || _volumeTitle != resolvedVolume) {
      _customMode = false;
      _volumeTitle = resolvedVolume;
    }
  }

  void _stripLabelVolumePrefix() {
    final split = splitSceneVolumeFromChapterLabel(
      _labelController.text.trim(),
    );
    if (split.volumeTitle.isEmpty) return;
    final next = split.chapterLabel;
    _labelController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _save() {
    final label = _labelController.text.trim();
    if (label.isEmpty) return;
    final customVolume = _customVolumeController.text.trim();
    if (_customMode && customVolume.isEmpty) {
      setState(() {});
      return;
    }
    final labelSplit = splitSceneVolumeFromChapterLabel(label);
    final chapterLabel = labelSplit.volumeTitle.isNotEmpty
        ? labelSplit.chapterLabel
        : label;
    final selectedVolume = labelSplit.volumeTitle.isNotEmpty
        ? (sceneVolumeOptionFor(labelSplit.volumeTitle, widget.volumeOptions) ??
              labelSplit.volumeTitle)
        : (_customMode ? customVolume : _volumeTitle.trim());
    final conflict = widget.validateLocation?.call(
      chapterLabel,
      selectedVolume,
    );
    if (conflict != null) {
      setState(() {
        _locationError = conflict;
      });
      return;
    }
    Navigator.of(context).pop(
      SceneLocationDialogResult(
        chapterLabel: chapterLabel,
        volumeTitle: selectedVolume,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rawLabel = _labelController.text.trim();
    final customVolumeEmpty =
        _customMode && _customVolumeController.text.trim().isEmpty;
    final canSave = rawLabel.isNotEmpty && !customVolumeEmpty;
    return DesktopModalDialog(
      title: '编辑分卷与章节标签',
      width: 560,
      description: '所属分卷决定章节在章节列表和导出目录中的归属；章节标签用于显示章号和场景编号。',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SceneDialogField(
            label: '所属分卷',
            child: SceneVolumePicker(
              value: _volumeTitle,
              options: widget.volumeOptions,
              customMode: _customMode,
              customController: _customVolumeController,
              customErrorText: customVolumeEmpty ? '请输入分卷名称，或选择“未分卷”。' : null,
              onChanged: (next) {
                setState(() {
                  _volumeTitle = next.trim();
                  _stripLabelVolumePrefix();
                  _locationError = null;
                });
              },
              onCustomModeChanged: (custom) {
                setState(() {
                  _customMode = custom;
                  if (custom) _volumeTitle = '';
                  _stripLabelVolumePrefix();
                  _locationError = null;
                });
              },
              onSubmit: _save,
              dropdownKey: widget.volumeFieldKey,
              customFieldKey: widget.customVolumeFieldKey,
            ),
          ),
          const SizedBox(height: 12),
          SceneDialogField(
            label: '章节标签',
            child: TextField(
              key: widget.fieldKey,
              controller: _labelController,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              onChanged: (_) {
                setState(() {
                  _syncVolumeFromLabelPrefix();
                  _locationError = null;
                });
              },
              decoration: InputDecoration(
                hintText: '例如：第 4 章',
                errorText: _locationError,
                errorMaxLines: 2,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSave ? _save : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<void> showSummaryDialog(
  BuildContext context, {
  required String initialValue,
  required ValueChanged<String> onConfirm,
  Key? fieldKey,
}) async {
  final result = await showDialog<String>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) =>
        _SummaryDialog(initialValue: initialValue, fieldKey: fieldKey),
  );
  if (result == null) {
    return;
  }
  onConfirm(result);
}

class _SummaryDialog extends StatefulWidget {
  const _SummaryDialog({required this.initialValue, this.fieldKey});

  final String initialValue;
  final Key? fieldKey;

  @override
  State<_SummaryDialog> createState() => _SummaryDialogState();
}

class _SummaryDialogState extends State<_SummaryDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DesktopModalDialog(
      title: '编辑章节摘要',
      description: '摘要会在大纲规划、工作台「上下文」面板和问题跳转提示中复用，应优先概括冲突、线索与当前目标。可留空以清除摘要。',
      width: 760,
      body: SceneDialogField(
        label: '章节摘要',
        child: TextField(
          key: widget.fieldKey,
          controller: _controller,
          maxLines: 4,
          decoration: const InputDecoration(hintText: '输入章节摘要'),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}

Future<void> confirmDeleteScene(
  BuildContext context, {
  required String sceneTitle,
  required VoidCallback onConfirm,
}) async {
  final shouldDelete = await showDialog<bool>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) {
      final palette = desktopPalette(dialogContext);
      return DesktopModalDialog(
        title: '删除章节',
        description: '删除后会从当前作品的场景列表中移除，工作台会自动切换到相邻场景，并解除角色与世界观的相关关联。',
        body: SceneDialogField(
          label: '待删除场景',
          child: Text(
            sceneTitle,
            style: Theme.of(dialogContext).textTheme.bodyMedium,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: palette.danger,
              foregroundColor: palette.foregroundInverse,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      );
    },
  );
  if (shouldDelete == true) {
    onConfirm();
  }
}

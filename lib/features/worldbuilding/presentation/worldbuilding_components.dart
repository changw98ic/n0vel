import 'package:flutter/material.dart';

import '../../../app/widgets/desktop_shell.dart';

class WorldbuildingListButton extends StatelessWidget {
  const WorldbuildingListButton({
    this.buttonKey,
    required this.label,
    this.selected = false,
    required this.onPressed,
    super.key,
  });

  final Key? buttonKey;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (selected) {
      return SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: buttonKey,
          onPressed: onPressed,
          child: Text(label),
        ),
      );
    }
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        key: buttonKey,
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

class WorldbuildingInfoBlock extends StatelessWidget {
  const WorldbuildingInfoBlock({
    required this.title,
    required this.message,
    super.key,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: appPanelDecoration(
        context,
        color: desktopPalette(context).subtle,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}

/// 受控的世界观设定输入框。
///
/// 外部写入（例如“新增规则”追加文本）会同步到内部 controller；
/// 用户手动输入时 store 的裁剪回写不会被反向覆盖，也不会跳光标。
class WorldbuildingEditableTextField extends StatefulWidget {
  const WorldbuildingEditableTextField({
    required this.fieldKey,
    required this.label,
    required this.initialValue,
    required this.onChanged,
    this.maxLines = 1,
    super.key,
  });

  final Key fieldKey;
  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;
  final int maxLines;

  @override
  State<WorldbuildingEditableTextField> createState() =>
      _WorldbuildingEditableTextFieldState();
}

class _WorldbuildingEditableTextFieldState
    extends State<WorldbuildingEditableTextField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void didUpdateWidget(covariant WorldbuildingEditableTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextValue = widget.initialValue;
    if (widget.fieldKey != oldWidget.fieldKey) {
      _controller.value = TextEditingValue(
        text: nextValue,
        selection: TextSelection.collapsed(offset: nextValue.length),
      );
      return;
    }
    if (nextValue == oldWidget.initialValue ||
        nextValue == _controller.text ||
        nextValue == _controller.text.trim()) {
      return;
    }
    final previousText = _controller.text;
    final previousSelection = _controller.selection;
    final placeCursorAtEnd =
        nextValue.startsWith(previousText) ||
        nextValue.startsWith(previousText.trim()) ||
        !previousSelection.isValid;
    final nextSelection = placeCursorAtEnd
        ? TextSelection.collapsed(offset: nextValue.length)
        : TextSelection(
            baseOffset: _clampOffset(
              previousSelection.baseOffset,
              nextValue.length,
            ),
            extentOffset: _clampOffset(
              previousSelection.extentOffset,
              nextValue.length,
            ),
          );
    _controller.value = TextEditingValue(
      text: nextValue,
      selection: nextSelection,
    );
  }

  static int _clampOffset(int offset, int length) {
    if (offset < 0 || offset > length) {
      return length;
    }
    return offset;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: widget.fieldKey,
      controller: _controller,
      maxLines: widget.maxLines,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
      ),
    );
  }
}

class WorldbuildingStateCard extends StatelessWidget {
  const WorldbuildingStateCard({
    required this.title,
    required this.message,
    super.key,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: desktopPalette(context).subtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: desktopPalette(context).borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(message, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

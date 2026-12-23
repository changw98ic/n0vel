import 'package:flutter/material.dart';

import 'desktop_shell.dart';

Future<bool> showAppConfirmDialog({
  required BuildContext context,
  required String title,
  String? description,
  Widget? body,
  String cancelText = '取消',
  String confirmText = '确认',
  bool isDestructive = false,
}) {
  return showDialog<bool>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) {
      final palette = desktopPalette(dialogContext);
      return DesktopModalDialog(
        title: title,
        description: description,
        body: body,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelText),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: isDestructive
                ? FilledButton.styleFrom(
                    backgroundColor: palette.danger,
                    foregroundColor: palette.foregroundInverse,
                  )
                : null,
            child: Text(confirmText),
          ),
        ],
      );
    },
  ).then((value) => value == true);
}

Future<String?> showAppTextInputDialog({
  required BuildContext context,
  required String title,
  String? description,
  required String hintText,
  String initialValue = '',
  int maxLines = 1,
  Key? fieldKey,
  String cancelText = '取消',
  String confirmText = '保存',
  double width = 720,
}) {
  return showDialog<String>(
    context: context,
    barrierLabel: '关闭',
    builder: (dialogContext) => _AppTextInputDialog(
      title: title,
      description: description,
      hintText: hintText,
      initialValue: initialValue,
      maxLines: maxLines,
      fieldKey: fieldKey,
      cancelText: cancelText,
      confirmText: confirmText,
      width: width,
    ),
  );
}

class _AppTextInputDialog extends StatefulWidget {
  const _AppTextInputDialog({
    required this.title,
    required this.description,
    required this.hintText,
    required this.initialValue,
    required this.maxLines,
    required this.fieldKey,
    required this.cancelText,
    required this.confirmText,
    required this.width,
  });

  final String title;
  final String? description;
  final String hintText;
  final String initialValue;
  final int maxLines;
  final Key? fieldKey;
  final String cancelText;
  final String confirmText;
  final double width;

  @override
  State<_AppTextInputDialog> createState() => _AppTextInputDialogState();
}

class _AppTextInputDialogState extends State<_AppTextInputDialog> {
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
      description: widget.description,
      width: widget.width,
      body: TextField(
        key: widget.fieldKey,
        controller: _controller,
        maxLines: widget.maxLines,
        decoration: InputDecoration(hintText: widget.hintText),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelText),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}

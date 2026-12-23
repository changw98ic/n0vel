import 'package:flutter/material.dart';

import '../../../app/widgets/desktop_shell.dart';

class ImportExportFormatDropdown<T> extends StatelessWidget {
  const ImportExportFormatDropdown({
    required this.title,
    required this.value,
    required this.items,
    required this.onChanged,
    super.key,
  });

  final String title;
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = desktopPalette(context);
    return Semantics(
      label: title,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: palette.elevated,
          border: Border.all(color: palette.border),
          borderRadius: BorderRadius.circular(8),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            icon: Icon(
              Icons.expand_more,
              size: 18,
              color: palette.tertiaryText,
            ),
            dropdownColor: palette.elevated,
            borderRadius: BorderRadius.circular(8),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: palette.foregroundPrimary,
            ),
            selectedItemBuilder: (context) => [
              for (final (_, label) in items)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.foregroundPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
            items: [
              for (final (itemValue, label) in items)
                DropdownMenuItem<T>(
                  value: itemValue,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (next) {
              if (next != null && next != value) {
                onChanged(next);
              }
            },
          ),
        ),
      ),
    );
  }
}

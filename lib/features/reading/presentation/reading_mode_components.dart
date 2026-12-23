import 'package:flutter/material.dart';

import '../../../app/widgets/desktop_theme.dart';

class ReadingHotzone extends StatelessWidget {
  const ReadingHotzone({
    super.key,
    required this.zoneKey,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final Key zoneKey;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  bool get _isPrevious {
    final k = zoneKey is ValueKey<String>
        ? (zoneKey as ValueKey<String>).value
        : '';
    return k.contains('previous');
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    return SizedBox(
      width: 36,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: label,
        child: GestureDetector(
          key: zoneKey,
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.0,
            child: Tooltip(
              message: label,
              child: Icon(
                _isPrevious
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                size: 28,
                color: palette.secondaryText.withValues(alpha: 0.75),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ReadingDocumentPages {
  const ReadingDocumentPages({
    required this.sceneId,
    required this.locationLabel,
    required this.pages,
    this.pageStartOffsets = const [],
  });

  final String sceneId;
  final String locationLabel;
  final List<String> pages;

  /// 每页正文在归一化文本（去除首尾空白后）中的起始偏移。
  final List<int> pageStartOffsets;
}

import 'package:flutter/widgets.dart';

enum DecorationLayer { dialogue, annotation, finding, searchHit, entityHover }

class TextDecorationSpan {
  const TextDecorationSpan({
    required this.id,
    required this.layer,
    required this.start,
    required this.end,
    required this.style,
    this.priority = 0,
    this.metadata,
  });

  final String id;
  final DecorationLayer layer;
  final int start;
  final int end;
  final TextStyle style;
  final int priority;
  final Map<String, Object?>? metadata;
}

class EditorHoverHit {
  const EditorHoverHit({
    required this.offset,
    required this.globalPosition,
    required this.localPosition,
  });

  final int offset;
  final Offset globalPosition;
  final Offset localPosition;
}

class QuickMarkPointerTrigger {
  const QuickMarkPointerTrigger({
    required this.selection,
    required this.globalPosition,
    required this.hitOffset,
    required this.viaSecondaryClick,
  });

  final TextSelection selection;
  final Offset globalPosition;
  final int? hitOffset;
  final bool viaSecondaryClick;
}

class EditorTypographyConfig {
  EditorTypographyConfig({
    double fontSize = _defaultFontSize,
    double lineHeight = _defaultLineHeight,
    double maxWidth = _defaultMaxWidth,
  }) : fontSize = _normalize(fontSize, 14.0, 28.0, _defaultFontSize),
       lineHeight = _normalize(lineHeight, 1.4, 2.4, _defaultLineHeight),
       maxWidth = _normalize(maxWidth, 560.0, 960.0, _defaultMaxWidth);

  static const _defaultFontSize = 18.0;
  static const _defaultLineHeight = 1.75;
  static const _defaultMaxWidth = 740.0;

  final double fontSize;
  final double lineHeight;
  final double maxWidth;

  static double _normalize(
    double value,
    double min,
    double max,
    double defaultValue,
  ) => value.isFinite ? value.clamp(min, max) : defaultValue;

  EditorTypographyConfig copyWith({
    double? fontSize,
    double? lineHeight,
    double? maxWidth,
  }) => EditorTypographyConfig(
    fontSize: fontSize ?? this.fontSize,
    lineHeight: lineHeight ?? this.lineHeight,
    maxWidth: maxWidth ?? this.maxWidth,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorTypographyConfig &&
      fontSize == other.fontSize &&
      lineHeight == other.lineHeight &&
      maxWidth == other.maxWidth;

  @override
  int get hashCode => Object.hash(fontSize, lineHeight, maxWidth);
}

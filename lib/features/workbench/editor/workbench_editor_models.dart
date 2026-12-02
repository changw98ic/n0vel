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
  const EditorTypographyConfig({
    double fontSize = 18.0,
    double lineHeight = 1.75,
    double maxWidth = 740.0,
    this.paragraphSpacing = 12.0,
    this.firstLineIndentIndicator = false,
  }) : _fontSize = fontSize,
       _lineHeight = lineHeight,
       _maxWidth = maxWidth;

  final double _fontSize;
  final double _lineHeight;
  final double _maxWidth;
  final double paragraphSpacing;
  final bool firstLineIndentIndicator;

  double get fontSize => _fontSize.clamp(14.0, 28.0);
  double get lineHeight => _lineHeight.clamp(1.4, 2.4);
  double get maxWidth => _maxWidth.clamp(560.0, 960.0);

  EditorTypographyConfig copyWith({
    double? fontSize,
    double? lineHeight,
    double? maxWidth,
    double? paragraphSpacing,
    bool? firstLineIndentIndicator,
  }) => EditorTypographyConfig(
    fontSize: fontSize ?? this.fontSize,
    lineHeight: lineHeight ?? this.lineHeight,
    maxWidth: maxWidth ?? this.maxWidth,
    paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
    firstLineIndentIndicator:
        firstLineIndentIndicator ?? this.firstLineIndentIndicator,
  );

  @override
  bool operator ==(Object other) =>
      other is EditorTypographyConfig &&
      fontSize == other.fontSize &&
      lineHeight == other.lineHeight &&
      maxWidth == other.maxWidth &&
      paragraphSpacing == other.paragraphSpacing &&
      firstLineIndentIndicator == other.firstLineIndentIndicator;

  @override
  int get hashCode => Object.hash(
    fontSize,
    lineHeight,
    maxWidth,
    paragraphSpacing,
    firstLineIndentIndicator,
  );
}

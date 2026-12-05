import 'package:flutter/widgets.dart';

import 'workbench_editor_models.dart';

abstract interface class WorkbenchEditorPort {
  String get text;
  TextSelection get selection;

  void setLayerDecorations(
    DecorationLayer layer,
    List<TextDecorationSpan> spans,
  );
  void clearLayer(DecorationLayer layer);
  int? offsetAtGlobalPosition(Offset globalPosition);
  Rect? boundingBoxForRange(TextRange range);
  Future<void> scrollToOffset(int offset);
}

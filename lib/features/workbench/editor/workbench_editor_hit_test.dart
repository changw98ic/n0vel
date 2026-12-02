import 'package:flutter/rendering.dart';

class WorkbenchEditorHitTester {
  const WorkbenchEditorHitTester(this._renderEditable);

  final RenderEditable? Function() _renderEditable;

  int? offsetAtGlobalPosition(Offset globalPosition) {
    final editable = _renderEditable();
    if (editable == null || !editable.hasSize) return null;

    final localPosition = editable.globalToLocal(globalPosition);
    if (!(Offset.zero & editable.size).contains(localPosition)) return null;

    final position = editable.getPositionForPoint(globalPosition);
    final line = editable.getLineAtOffset(position);
    final boxes = editable.getBoxesForSelection(line);
    return boxes.any((box) => box.toRect().contains(localPosition))
        ? position.offset
        : null;
  }

  Rect? boundingBoxForRange(TextRange range) {
    final editable = _renderEditable();
    if (editable == null ||
        !editable.hasSize ||
        !range.isValid ||
        !range.isNormalized ||
        range.end > editable.plainText.length) {
      return null;
    }

    final selection = TextSelection(
      baseOffset: range.start,
      extentOffset: range.end,
    );
    final endpoints = editable.getEndpointsForSelection(selection);
    final boxes = editable.getBoxesForSelection(selection);
    Rect bounds;
    if (boxes.isNotEmpty) {
      bounds = boxes.first.toRect();
      for (final box in boxes.skip(1)) {
        bounds = bounds.expandToInclude(box.toRect());
      }
      if (endpoints.isNotEmpty) {
        bounds = bounds.expandToInclude(
          Rect.fromPoints(endpoints.first.point, endpoints.last.point),
        );
      }
    } else if (endpoints.isNotEmpty) {
      bounds = Rect.fromPoints(endpoints.first.point, endpoints.last.point);
    } else {
      bounds = editable.getLocalRectForCaret(selection.extent);
    }
    return MatrixUtils.transformRect(editable.getTransformTo(null), bounds);
  }

  double? verticalOffsetForPosition(int offset) {
    final editable = _renderEditable();
    if (editable == null || !editable.hasSize) return null;

    final position = TextPosition(
      offset: offset.clamp(0, editable.plainText.length),
    );
    return editable.getLocalRectForCaret(position).top;
  }
}

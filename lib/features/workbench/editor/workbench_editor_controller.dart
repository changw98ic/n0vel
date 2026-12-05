import 'dart:collection';

import 'package:flutter/widgets.dart';

import 'workbench_editor_models.dart';

typedef _SpanCacheKey = (String, int, TextRange?, TextStyle?);

class WorkbenchTextEditingController extends TextEditingController {
  WorkbenchTextEditingController({super.text});

  final _layers = <DecorationLayer, List<TextDecorationSpan>>{};
  int _decorationRevision = 0;
  ({_SpanCacheKey key, TextSpan span})? _cachedSpan;

  int get decorationRevision => _decorationRevision;

  void setLayerDecorations(
    DecorationLayer layer,
    List<TextDecorationSpan> spans,
  ) {
    if (spans.isEmpty) {
      clearLayer(layer);
      return;
    }
    final ordered = spans.indexed.toList()
      ..sort((a, b) {
        final priority = a.$2.priority.compareTo(b.$2.priority);
        return priority == 0 ? a.$1.compareTo(b.$1) : priority;
      });
    final existing = _layers[layer];
    if (existing != null &&
        existing.length == ordered.length &&
        ordered.asMap().entries.every((entry) {
          final before = existing[entry.key];
          final after = entry.value.$2;
          return before.id == after.id &&
              before.start == after.start &&
              before.end == after.end &&
              before.style == after.style &&
              before.layer == after.layer;
        })) {
      return;
    }
    _layers[layer] = [for (final entry in ordered) entry.$2];
    _decorationsChanged();
  }

  void clearLayer(DecorationLayer layer) {
    if (_layers.remove(layer) != null) {
      _decorationsChanged();
    }
  }

  void clearAllDecorations() {
    if (_layers.isNotEmpty) {
      _layers.clear();
      _decorationsChanged();
    }
  }

  void _decorationsChanged() {
    _decorationRevision++;
    _cachedSpan = null;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final composing =
        withComposing &&
            value.isComposingRangeValid &&
            !value.composing.isCollapsed
        ? value.composing
        : null;
    if (_layers.isEmpty && composing == null) {
      _cachedSpan = null;
      return TextSpan(style: style, text: text);
    }

    final key = (text, _decorationRevision, composing, style);
    final cached = _cachedSpan;
    if (cached != null && cached.key == key) {
      return cached.span;
    }

    final span = _buildLayeredSpan(style, composing);
    _cachedSpan = (key: key, span: span);
    return span;
  }

  TextSpan _buildLayeredSpan(TextStyle? baseStyle, TextRange? composing) {
    final boundaries =
        SplayTreeMap<int, List<({int order, TextStyle? style})>>();
    boundaries[0] = [];
    boundaries[text.length] = [];
    var order = 0;
    for (final layer in DecorationLayer.values) {
      final spans = _layers[layer];
      if (spans == null) continue;
      for (final span in spans) {
        final start = span.start.clamp(0, text.length);
        final end = span.end.clamp(0, text.length);
        if (start >= end) continue;
        boundaries.putIfAbsent(start, () => []).add((
          order: order,
          style: span.style,
        ));
        boundaries.putIfAbsent(end, () => []).add((order: order, style: null));
        order++;
      }
    }
    if (composing != null) {
      boundaries.putIfAbsent(composing.start, () => []);
      boundaries.putIfAbsent(composing.end, () => []);
    } else if (order == 0) {
      return TextSpan(style: baseStyle, text: text);
    }

    final active = SplayTreeMap<int, TextStyle>();
    final children = <TextSpan>[];
    var start = 0;
    for (final entry in boundaries.entries) {
      final end = entry.key;
      if (start < end) {
        var style = baseStyle;
        for (final decoration in active.values) {
          style = style == null ? decoration : style.merge(decoration);
        }
        if (composing != null &&
            start >= composing.start &&
            end <= composing.end) {
          final decorations = style?.decoration;
          final underline = decorations == null
              ? TextDecoration.underline
              : TextDecoration.combine([decorations, TextDecoration.underline]);
          style = (style ?? const TextStyle()).copyWith(decoration: underline);
        }
        children.add(TextSpan(text: text.substring(start, end), style: style));
        start = end;
      }
      for (final change in entry.value) {
        final style = change.style;
        if (style == null) {
          active.remove(change.order);
        } else {
          active[change.order] = style;
        }
      }
    }
    return TextSpan(style: baseStyle, children: children);
  }
}

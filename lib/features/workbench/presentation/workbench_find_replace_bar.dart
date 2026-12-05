import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../editor/workbench_editor_models.dart';

List<TextRange> findMatchesInText(
  String text,
  String query, {
  bool caseSensitive = false,
}) {
  if (query.isEmpty) return const [];
  final pattern = RegExp(
    RegExp.escape(query),
    caseSensitive: caseSensitive,
    unicode: true,
  );
  return [
    for (final match in pattern.allMatches(text))
      TextRange(start: match.start, end: match.end),
  ];
}

List<TextDecorationSpan> buildSearchDecorationSpans(
  List<TextRange> matches,
  int activeIndex,
  DesktopPalette palette,
) {
  final activeStyle = TextStyle(
    color: palette.foregroundPrimary,
    backgroundColor: Color.alphaBlend(
      palette.primary.withValues(alpha: 0.35),
      palette.surface,
    ),
  );
  final otherStyle = TextStyle(
    color: palette.foregroundPrimary,
    backgroundColor: Color.alphaBlend(
      palette.tertiaryText.withValues(alpha: 0.15),
      palette.surface,
    ),
  );
  return [
    for (final (index, match) in matches.indexed)
      TextDecorationSpan(
        id: 'search-${match.start}',
        layer: DecorationLayer.searchHit,
        start: match.start,
        end: match.end,
        style: index == activeIndex ? activeStyle : otherStyle,
      ),
  ];
}

/// Place this bar above the editor in a top-right Stack slot.
class WorkbenchFindReplaceBar extends StatefulWidget {
  const WorkbenchFindReplaceBar({
    super.key,
    required this.controller,
    required this.onClose,
    this.showReplace = false,
    this.focusNode,
    this.onShowReplaceChanged,
    this.onDecorationsChanged,
    this.onActiveMatchChanged,
    this.onBeforeReplaceAll,
  });

  static const double maxWidth = 400;

  final TextEditingController controller;
  final VoidCallback onClose;
  final bool showReplace;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onShowReplaceChanged;
  final ValueChanged<List<TextDecorationSpan>>? onDecorationsChanged;
  final ValueChanged<TextRange>? onActiveMatchChanged;
  final FutureOr<void> Function()? onBeforeReplaceAll;

  @override
  State<WorkbenchFindReplaceBar> createState() =>
      _WorkbenchFindReplaceBarState();
}

class _WorkbenchFindReplaceBarState extends State<WorkbenchFindReplaceBar> {
  final _query = TextEditingController();
  final _replacement = TextEditingController();
  late bool _showReplace = widget.showReplace;
  late String _indexedText;
  List<TextRange> _matches = const [];
  int _activeIndex = -1;
  bool _caseSensitive = false;
  bool _replacingAll = false;
  String? _replaceError;
  int? _nextOffset;

  @override
  void initState() {
    super.initState();
    _indexedText = widget.controller.text;
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_matches.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _publishDecorations();
      });
    }
  }

  @override
  void didUpdateWidget(WorkbenchFindReplaceBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showReplace != oldWidget.showReplace) {
      _showReplace = widget.showReplace;
    }
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
      _index(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _publishMatches();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _query.dispose();
    _replacement.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (_indexedText == widget.controller.text) return;
    final offset =
        _nextOffset ?? (_activeIndex < 0 ? 0 : _matches[_activeIndex].start);
    _nextOffset = null;
    _refresh(offset);
  }

  void _index(int offset) {
    _indexedText = widget.controller.text;
    _matches = findMatchesInText(
      _indexedText,
      _query.text,
      caseSensitive: _caseSensitive,
    );
    _activeIndex = _matches.indexWhere((match) => match.start >= offset);
    if (_activeIndex == -1 && _matches.isNotEmpty) _activeIndex = 0;
  }

  void _refresh(int offset) {
    setState(() => _index(offset));
    _publishMatches();
  }

  void _publishDecorations() {
    widget.onDecorationsChanged?.call(
      buildSearchDecorationSpans(
        _matches,
        _activeIndex,
        desktopPalette(context),
      ),
    );
  }

  void _publishMatches() {
    _publishDecorations();
    if (_activeIndex >= 0) {
      widget.onActiveMatchChanged?.call(_matches[_activeIndex]);
    }
  }

  void _move(int offset) {
    if (_matches.isEmpty) return;
    setState(() => _activeIndex = (_activeIndex + offset) % _matches.length);
    _publishMatches();
  }

  void _applyReplacement(String text, int offset) {
    if (text == _indexedText) {
      _refresh(offset);
      return;
    }
    _nextOffset = offset;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  void _replaceCurrent() {
    if (_activeIndex < 0) return;
    final match = _matches[_activeIndex];
    final replacement = _replacement.text;
    _applyReplacement(
      _indexedText.replaceRange(match.start, match.end, replacement),
      match.start + replacement.length,
    );
  }

  Future<void> _replaceAll() async {
    if (_matches.isEmpty || _replacingAll) return;
    final controller = widget.controller;
    final text = controller.text;
    final query = _query.text;
    final caseSensitive = _caseSensitive;
    final replacement = _replacement.text;
    final matches = _matches;
    final updated = StringBuffer();
    var end = 0;
    for (final match in matches) {
      updated.write(text.substring(end, match.start));
      updated.write(replacement);
      end = match.end;
    }
    updated.write(text.substring(end));
    final updatedText = updated.toString();
    if (updatedText == text) return;

    setState(() {
      _replacingAll = true;
      _replaceError = null;
    });
    try {
      await widget.onBeforeReplaceAll?.call();
      if (!mounted) return;
      if (widget.controller != controller ||
          controller.text != text ||
          _query.text != query ||
          _caseSensitive != caseSensitive) {
        setState(() => _replaceError = '正文或查找条件已变化，请重新执行全部替换。');
        return;
      }
      _applyReplacement(updatedText, matches.first.start + replacement.length);
    } catch (error) {
      if (mounted) setState(() => _replaceError = '保存恢复点失败：$error');
    } finally {
      if (mounted) setState(() => _replacingAll = false);
    }
  }

  void _close() {
    widget.onDecorationsChanged?.call(const []);
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () => _move(1),
        const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
            _move(-1),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () => _move(1),
        const SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          shift: true,
        ): () =>
            _move(-1),
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            _close,
      },
      child: Align(
        alignment: Alignment.topRight,
        heightFactor: 1,
        child: Padding(
          padding: const EdgeInsets.only(
            top: AppDesignTokens.space12,
            right: AppDesignTokens.space12,
          ),
          child: Material(
            color: palette.elevated,
            elevation: AppDesignTokens.elevationMedium,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: palette.border),
              borderRadius: AppDesignTokens.borderRadiusMedium,
            ),
            child: SizedBox(
              width: WorkbenchFindReplaceBar.maxWidth,
              child: Padding(
                padding: const EdgeInsets.all(AppDesignTokens.space8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconButton(
                          tooltip: _showReplace ? '隐藏替换' : '显示替换',
                          onPressed: () {
                            setState(() => _showReplace = !_showReplace);
                            widget.onShowReplaceChanged?.call(_showReplace);
                          },
                          icon: Icon(
                            _showReplace
                                ? Icons.expand_less
                                : Icons.chevron_right,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TextField(
                                autofocus: true,
                                focusNode: widget.focusNode,
                                controller: _query,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _move(1),
                                onChanged: (_) => _refresh(0),
                                decoration: const InputDecoration(
                                  hintText: '在本章查找',
                                  isDense: true,
                                ),
                              ),
                              if (_showReplace) ...[
                                const SizedBox(height: AppDesignTokens.space8),
                                TextField(
                                  controller: _replacement,
                                  decoration: const InputDecoration(
                                    hintText: '替换为',
                                    isDense: true,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '区分大小写',
                          isSelected: _caseSensitive,
                          style: IconButton.styleFrom(
                            backgroundColor: _caseSensitive
                                ? palette.subtle
                                : null,
                            foregroundColor: _caseSensitive
                                ? palette.foregroundPrimary
                                : palette.tertiaryText,
                          ),
                          onPressed: () {
                            _caseSensitive = !_caseSensitive;
                            _refresh(0);
                          },
                          icon: const Text('Aa'),
                        ),
                        IconButton(
                          tooltip: '关闭查找',
                          onPressed: _close,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppDesignTokens.space4,
                      children: [
                        if (_query.text.isNotEmpty)
                          Text('${_activeIndex + 1} / ${_matches.length}'),
                        IconButton(
                          tooltip: '上一个',
                          onPressed: _matches.isEmpty ? null : () => _move(-1),
                          icon: const Icon(Icons.keyboard_arrow_up),
                        ),
                        IconButton(
                          tooltip: '下一个',
                          onPressed: _matches.isEmpty ? null : () => _move(1),
                          icon: const Icon(Icons.keyboard_arrow_down),
                        ),
                        if (_showReplace) ...[
                          TextButton(
                            onPressed: _matches.isEmpty || _replacingAll
                                ? null
                                : _replaceCurrent,
                            child: const Text('替换当前'),
                          ),
                          TextButton(
                            onPressed: _matches.isEmpty || _replacingAll
                                ? null
                                : _replaceAll,
                            child: const Text('全部替换'),
                          ),
                        ],
                      ],
                    ),
                    if (_showReplace && _replaceError != null)
                      Text(
                        _replaceError!,
                        style: TextStyle(color: palette.danger),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

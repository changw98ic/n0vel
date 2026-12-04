import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/app_design_tokens.dart';
import '../../../app/widgets/desktop_theme.dart';
import '../presentation/workbench_text_helpers.dart';
import 'workbench_editor_controller.dart';
import 'workbench_editor_hit_test.dart';
import 'workbench_editor_models.dart';
import 'workbench_editor_port.dart';

class WorkbenchEditor extends StatefulWidget {
  const WorkbenchEditor({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.scrollController,
    required this.typography,
    required this.hintText,
    this.undoController,
    this.readOnly = false,
    this.textFieldKey,
    this.onHoverChanged,
    this.hoverDelay = const Duration(milliseconds: 380),
    this.onQuickMarkTrigger,
    this.contextMenuBuilder,
    this.enableCtrlLeftClickQuickMark = true,
    this.expandToFullCanvas = false,
    this.isDeepFocus = false,
    this.enableAutoParagraphIndent = true,
    this.backgroundColor,
  });

  final WorkbenchTextEditingController controller;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final UndoHistoryController? undoController;
  final EditorTypographyConfig typography;
  final String hintText;
  final bool readOnly;
  final Key? textFieldKey;
  final ValueChanged<EditorHoverHit?>? onHoverChanged;
  final Duration hoverDelay;
  final ValueChanged<QuickMarkPointerTrigger>? onQuickMarkTrigger;
  final EditableTextContextMenuBuilder? contextMenuBuilder;
  final bool enableCtrlLeftClickQuickMark;
  final bool expandToFullCanvas;
  final bool isDeepFocus;
  final bool enableAutoParagraphIndent;
  final Color? backgroundColor;

  @override
  WorkbenchEditorState createState() => WorkbenchEditorState();
}

enum _EditorPointerAction { quickMark, menu }

class WorkbenchEditorState extends State<WorkbenchEditor>
    implements WorkbenchEditorPort {
  static const _typingQuietPeriod = Duration(milliseconds: 800);

  late final _hitTester = WorkbenchEditorHitTester(
    () => _editable?.renderEditable,
  );
  late String _lastText;
  Offset? _hoverPosition;
  Timer? _hoverTimer;
  Timer? _typingTimer;
  bool _hasHoverHit = false;
  PointerDownEvent? _lastMacControlClick;

  EditableTextState? get _editable =>
      widget.focusNode.context?.findAncestorStateOfType<EditableTextState>();

  @override
  String get text => widget.controller.text;

  @override
  TextSelection get selection => widget.controller.selection;

  @override
  void initState() {
    super.initState();
    _lastText = text;
    widget.controller.addListener(_handleControllerChange);
  }

  @override
  void didUpdateWidget(WorkbenchEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChange);
      widget.controller.addListener(_handleControllerChange);
      _handleControllerChange();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChange);
    _hoverTimer?.cancel();
    _typingTimer?.cancel();
    super.dispose();
  }

  @override
  void setLayerDecorations(
    DecorationLayer layer,
    List<TextDecorationSpan> spans,
  ) {
    widget.controller.setLayerDecorations(layer, spans);
  }

  @override
  void clearLayer(DecorationLayer layer) => widget.controller.clearLayer(layer);

  @override
  int? offsetAtGlobalPosition(Offset globalPosition) =>
      _hitTester.offsetAtGlobalPosition(globalPosition);

  @override
  Rect? boundingBoxForRange(TextRange range) =>
      _hitTester.boundingBoxForRange(range);

  @override
  Future<void> scrollToOffset(int offset) async {
    final scroll = widget.scrollController;
    if (!scroll.hasClients) return;

    final y = _hitTester.verticalOffsetForPosition(offset);
    if (y == null) return;
    final position = scroll.position;
    final target = (position.pixels + y).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels) return;
    await position.animateTo(
      target,
      duration: AppDesignTokens.durationNormal,
      curve: Curves.easeOut,
    );
  }

  void _handleControllerChange() {
    if (_lastText == text) return;
    _lastText = text;
    if (widget.onHoverChanged == null) return;
    _typingTimer?.cancel();
    _typingTimer = Timer(_typingQuietPeriod, _emitHover);
    _clearHoverHit();
  }

  void _trackHover(PointerEvent event) {
    if (widget.onHoverChanged == null || event.position == _hoverPosition) {
      return;
    }
    _hoverPosition = event.position;
    _hoverTimer?.cancel();
    _hoverTimer = Timer(widget.hoverDelay, _emitHover);
    _clearHoverHit();
  }

  void _emitHover() {
    final globalPosition = _hoverPosition;
    if (globalPosition == null ||
        (_typingTimer?.isActive ?? false) ||
        (_hoverTimer?.isActive ?? false)) {
      return;
    }
    final editable = _editable?.renderEditable;
    final offset = offsetAtGlobalPosition(globalPosition);
    final hit = editable == null || offset == null
        ? null
        : EditorHoverHit(
            offset: offset,
            globalPosition: globalPosition,
            localPosition: editable.globalToLocal(globalPosition),
          );
    _hasHoverHit = hit != null;
    widget.onHoverChanged?.call(hit);
  }

  void _clearHoverHit() {
    if (!_hasHoverHit) return;
    _hasHoverHit = false;
    widget.onHoverChanged?.call(null);
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    final scroll = widget.scrollController;
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0 ||
        !scroll.hasClients) {
      return;
    }
    // The native scrollable registers first when the pointer is over the field.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      scroll.position.pointerScroll(event.scrollDelta.dy);
    });
  }

  bool get _hasSelection => selection.isValid && !selection.isCollapsed;

  bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

  bool _isControlClick(int buttons) =>
      widget.enableCtrlLeftClickQuickMark &&
      HardwareKeyboard.instance.isControlPressed &&
      (buttons == kPrimaryButton || (_isMac && buttons == kSecondaryButton));

  _EditorPointerAction? _actionForButtons(int buttons) {
    if (_isControlClick(buttons)) {
      if (widget.onQuickMarkTrigger != null) {
        return _EditorPointerAction.quickMark;
      }
      if (_isMac) return _EditorPointerAction.menu;
    }
    if (buttons == kSecondaryButton && _hasSelection) {
      return _EditorPointerAction.menu;
    }
    return null;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    final action = _actionForButtons(event.buttons);
    if (action == null) return;

    if (_isMac && action == _EditorPointerAction.quickMark) {
      final previous = _lastMacControlClick;
      _lastMacControlClick = event;
      if (previous != null &&
          previous.buttons != event.buttons &&
          previous.timeStamp == event.timeStamp &&
          previous.position == event.position &&
          previous.device == event.device) {
        return;
      }
    }

    switch (action) {
      case _EditorPointerAction.quickMark:
        _editable?.hideToolbar();
        final hitOffset = offsetAtGlobalPosition(event.position);
        final clickedInsideSelection =
            _hasSelection &&
            hitOffset != null &&
            hitOffset >= selection.start &&
            hitOffset <= selection.end;
        widget.onQuickMarkTrigger!(
          QuickMarkPointerTrigger(
            selection: clickedInsideSelection
                ? selection
                : const TextSelection.collapsed(offset: -1),
            globalPosition: event.position,
            hitOffset: clickedInsideSelection ? null : hitOffset,
            viaSecondaryClick: event.buttons == kSecondaryButton,
          ),
        );
      case _EditorPointerAction.menu:
        final editable = _editable;
        if (editable == null) return;
        editable.hideToolbar(false);
        editable.renderEditable.handleSecondaryTapDown(
          TapDownDetails(globalPosition: event.position, kind: event.kind),
        );
        // Flutter uses an unchanged editing value to focus the field and
        // initialize the toolbar when opening a menu over an unfocused field.
        editable.userUpdateTextEditingValue(
          editable.textEditingValue,
          SelectionChangedCause.tap,
        );
        editable.showToolbar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = desktopPalette(context);
    final typography = widget.typography;
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: palette.foregroundPrimary,
      fontSize: typography.fontSize,
      height: typography.lineHeight,
    );
    return MouseRegion(
      onEnter: _trackHover,
      onHover: _trackHover,
      onExit: (_) {
        _hoverPosition = null;
        _hoverTimer?.cancel();
        _clearHoverHit();
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: _handlePointerSignal,
        child: ColoredBox(
          color: widget.isDeepFocus
              ? palette.elevated
              : (widget.backgroundColor ?? palette.surface),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final expanded = widget.expandToFullCanvas;
              final isDeep = widget.isDeepFocus;
              final outerHorizontal = isDeep
                  ? 0.0
                  : expanded
                  ? 24.0
                  : 16.0;
              final innerHorizontal = isDeep
                  ? 32.0
                  : expanded
                  ? 44.0
                  : 32.0;
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  outerHorizontal,
                  isDeep ? 16 : 12,
                  outerHorizontal,
                  isDeep ? 16 : 8,
                ),
                child: Align(
                  alignment: expanded || isDeep
                      ? Alignment.topCenter
                      : Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isDeep
                          ? typography.maxWidth + 64
                          : expanded
                          ? typography.maxWidth + 88
                          : double.infinity,
                    ),
                    child: DecoratedBox(
                      decoration: isDeep
                          ? const BoxDecoration(color: Colors.transparent)
                          : BoxDecoration(
                              color: palette.elevated,
                              borderRadius: AppDesignTokens.borderRadiusMedium,
                              border: Border.all(
                                color: palette.border.withValues(alpha: 0.7),
                              ),
                            ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: typography.maxWidth,
                              ),
                              child: TextField(
                                key: widget.textFieldKey,
                                controller: widget.controller,
                                focusNode: widget.focusNode,
                                scrollController: widget.scrollController,
                                undoController: widget.undoController,
                                readOnly: widget.readOnly,
                                maxLines: null,
                                expands: true,
                                textAlignVertical: TextAlignVertical.top,
                                inputFormatters:
                                    widget.enableAutoParagraphIndent
                                    ? const [ChineseParagraphIndentFormatter()]
                                    : null,
                                style: style.copyWith(letterSpacing: 0.25),
                                cursorColor: appImpastoVermilion,
                                cursorWidth: 2,
                                decoration: InputDecoration(
                                  hintText: widget.hintText,
                                  hintStyle: style.copyWith(
                                    color: palette.tertiaryText,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding: EdgeInsets.fromLTRB(
                                    innerHorizontal,
                                    28,
                                    innerHorizontal,
                                    56,
                                  ),
                                ),
                                contextMenuBuilder: (context, editable) {
                                  if (_isMac &&
                                      widget.onQuickMarkTrigger != null &&
                                      _isControlClick(kPrimaryButton)) {
                                    return const SizedBox.shrink();
                                  }
                                  return widget.contextMenuBuilder?.call(
                                        context,
                                        editable,
                                      ) ??
                                      AdaptiveTextSelectionToolbar.editableText(
                                        editableTextState: editable,
                                      );
                                },
                              ),
                            ),
                          ),
                          // Claim these mouse gestures before the field's own tap
                          // recognizers can move the caret or replace the selection.
                          RawGestureDetector(
                            behavior: HitTestBehavior.translucent,
                            gestures: {
                              EagerGestureRecognizer:
                                  GestureRecognizerFactoryWithHandlers<
                                    EagerGestureRecognizer
                                  >(
                                    () => EagerGestureRecognizer(
                                      supportedDevices: {
                                        PointerDeviceKind.mouse,
                                      },
                                      allowedButtonsFilter: (buttons) =>
                                          _actionForButtons(buttons) != null,
                                    ),
                                    (_) {},
                                  ),
                            },
                            child: Listener(
                              behavior: HitTestBehavior.translucent,
                              onPointerDown: _handlePointerDown,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

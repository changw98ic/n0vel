import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_writer/app/theme/app_theme.dart';
import 'package:novel_writer/app/widgets/desktop_theme.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_controller.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_models.dart';
import 'package:novel_writer/features/workbench/editor/workbench_editor_view.dart';
import 'package:novel_writer/features/workbench/editor/workbench_word_counter.dart';

void main() {
  group('manuscript word counter', () {
    test(
      'counts Chinese and mixed Latin words independently of punctuation',
      () {
        const text = '你好，Alice42！\n\n她见过 José 和 Bob 2026。';
        final stats = countEffectiveManuscriptWords(text);

        expect(stats.effectiveWords, 10);
        expect(countEffectiveWords(text), 10);
        expect(stats.nonWhitespaceChars, 27);
        expect(stats.totalChars, text.length);
        expect(stats.paragraphCount, 2);
      },
    );

    test('counts Kana, Hangul and supplementary Han as individual words', () {
      const text = 'カナひらー 한글 𠀀 e\u0301clair';
      final stats = countEffectiveManuscriptWords(text);

      expect(stats.effectiveWords, 9);
      expect(stats.nonWhitespaceChars, 15);
      expect(stats.totalChars, text.length);
      expect(stats.paragraphCount, 1);
    });

    test('counts punctuation as characters and ignores blank lines', () {
      final punctuation = countEffectiveManuscriptWords('，。？！\r\n \t\n…');
      expect(punctuation.effectiveWords, 0);
      expect(punctuation.nonWhitespaceChars, 5);
      expect(punctuation.paragraphCount, 2);

      final empty = countEffectiveManuscriptWords('');
      expect(empty.effectiveWords, 0);
      expect(empty.nonWhitespaceChars, 0);
      expect(empty.totalChars, 0);
      expect(empty.paragraphCount, 0);
    });
  });

  test('typography applies the specified defaults and inclusive limits', () {
    final defaults = EditorTypographyConfig();
    expect(defaults.fontSize, 18);
    expect(defaults.lineHeight, 1.75);
    expect(defaults.maxWidth, 740);

    final small = EditorTypographyConfig(
      fontSize: 5,
      lineHeight: 0,
      maxWidth: 0,
    );
    final large = EditorTypographyConfig(
      fontSize: 99,
      lineHeight: 9,
      maxWidth: 1500,
    );
    expect((small.fontSize, small.lineHeight, small.maxWidth), (14, 1.4, 560));
    expect((large.fontSize, large.lineHeight, large.maxWidth), (28, 2.4, 960));
    expect(
      large.copyWith(
        fontSize: double.nan,
        lineHeight: double.infinity,
        maxWidth: double.negativeInfinity,
      ),
      defaults,
    );
  });

  testWidgets(
    'plain text uses one span and clamped ranges merge in layer order',
    (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final controller = WorkbenchTextEditingController(text: 'abcdef');
      addTearDown(controller.dispose);
      const baseStyle = TextStyle(fontSize: 18);
      TextSpan buildSpan() => controller.buildTextSpan(
        context: context,
        style: baseStyle,
        withComposing: true,
      );

      expect(buildSpan(), const TextSpan(text: 'abcdef', style: baseStyle));
      controller.setLayerDecorations(DecorationLayer.searchHit, const [
        TextDecorationSpan(
          id: 'high',
          layer: DecorationLayer.searchHit,
          start: 3,
          end: 20,
          priority: 2,
          style: TextStyle(color: Colors.purple),
        ),
        TextDecorationSpan(
          id: 'low',
          layer: DecorationLayer.searchHit,
          start: 2,
          end: 5,
          priority: 1,
          style: TextStyle(color: Colors.green, backgroundColor: Colors.yellow),
        ),
        TextDecorationSpan(
          id: 'reversed',
          layer: DecorationLayer.searchHit,
          start: 5,
          end: 0,
          style: TextStyle(fontSize: 42),
        ),
      ]);
      controller.setLayerDecorations(DecorationLayer.dialogue, const [
        TextDecorationSpan(
          id: 'dialogue',
          layer: DecorationLayer.dialogue,
          start: -10,
          end: 6,
          priority: 100,
          style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
        ),
      ]);

      final span = buildSpan();
      final children = span.children!.cast<TextSpan>();
      expect(span.toPlainText(), 'abcdef');
      expect(children.map((child) => child.text), ['ab', 'c', 'de', 'f']);
      expect(children.map((child) => child.style!.color), [
        Colors.red,
        Colors.green,
        Colors.purple,
        Colors.purple,
      ]);
      expect(children[2].style!.backgroundColor, Colors.yellow);
      expect(children[3].style!.backgroundColor, isNull);
      for (final child in children) {
        expect(child.style!.fontWeight, FontWeight.bold);
        expect(child.style!.fontSize, 18);
      }

      controller.selection = const TextSelection.collapsed(offset: 3);
      expect(buildSpan(), same(span));
      expect(controller.decorationRevision, 2);
      final differentBase = controller.buildTextSpan(
        context: context,
        style: const TextStyle(fontSize: 22),
        withComposing: true,
      );
      expect(
        differentBase.children!.cast<TextSpan>().first.style!.fontSize,
        22,
      );
      controller.text = 'abc';
      expect(buildSpan().toPlainText(), 'abc');

      controller.clearLayer(DecorationLayer.searchHit);
      expect(controller.decorationRevision, 3);
      expect(
        buildSpan().children!.cast<TextSpan>().single.style!.color,
        Colors.red,
      );
      controller.clearAllDecorations();
      expect(controller.decorationRevision, 4);
      expect(buildSpan(), const TextSpan(text: 'abc', style: baseStyle));
    },
  );

  testWidgets(
    'equivalent layer spans keep the cached text span and notify once',
    (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final controller = WorkbenchTextEditingController(text: '正文');
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);
      TextDecorationSpan span(int end) => TextDecorationSpan(
        id: 'annotation',
        layer: DecorationLayer.annotation,
        start: 0,
        end: end,
        style: const TextStyle(decoration: TextDecoration.underline),
      );
      TextSpan rendered() =>
          controller.buildTextSpan(context: context, withComposing: false);

      controller.setLayerDecorations(DecorationLayer.annotation, [span(1)]);
      final cached = rendered();
      controller.setLayerDecorations(DecorationLayer.annotation, [span(1)]);
      expect(notifications, 1);
      expect(rendered(), same(cached));
      controller.setLayerDecorations(DecorationLayer.annotation, [span(2)]);
      expect(notifications, 2);
      expect(rendered(), isNot(same(cached)));
    },
  );

  testWidgets(
    'Chinese composing retains its underline over layered highlights',
    (tester) async {
      await tester.pumpWidget(const SizedBox());
      final context = tester.element(find.byType(SizedBox));
      final controller = WorkbenchTextEditingController();
      addTearDown(controller.dispose);
      const value = TextEditingValue(
        text: '你好世界',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 1, end: 3),
      );
      controller.value = value;
      controller.setLayerDecorations(DecorationLayer.dialogue, const [
        TextDecorationSpan(
          id: 'dialogue',
          layer: DecorationLayer.dialogue,
          start: 0,
          end: 2,
          style: TextStyle(
            color: Colors.red,
            decoration: TextDecoration.overline,
          ),
        ),
      ]);
      controller.setLayerDecorations(DecorationLayer.searchHit, const [
        TextDecorationSpan(
          id: 'hit',
          layer: DecorationLayer.searchHit,
          start: 2,
          end: 4,
          style: TextStyle(
            backgroundColor: Colors.yellow,
            decoration: TextDecoration.lineThrough,
          ),
        ),
      ]);

      final span = controller.buildTextSpan(
        context: context,
        withComposing: true,
      );
      final children = span.children!.cast<TextSpan>();
      expect(children.map((child) => child.text), ['你', '好', '世', '界']);
      expect(children[0].style!.decoration, TextDecoration.overline);
      expect(
        children[1].style!.decoration,
        TextDecoration.combine([
          TextDecoration.underline,
          TextDecoration.overline,
        ]),
      );
      expect(
        children[2].style!.decoration,
        TextDecoration.combine([
          TextDecoration.underline,
          TextDecoration.lineThrough,
        ]),
      );
      expect(children[2].style!.backgroundColor, Colors.yellow);
      expect(children[3].style!.decoration, TextDecoration.lineThrough);
      expect(controller.value, same(value));

      final withoutComposing = controller.buildTextSpan(
        context: context,
        withComposing: false,
      );
      expect(
        withoutComposing.children!.cast<TextSpan>().map((child) => child.text),
        ['你好', '世界'],
      );
      controller.clearAllDecorations();
      final composingOnly = controller.buildTextSpan(
        context: context,
        withComposing: true,
      );
      expect(
        composingOnly.children!.cast<TextSpan>()[1].style!.decoration,
        TextDecoration.underline,
      );
    },
  );

  testWidgets(
    'undo and redo round-trip a manuscript edit in the field',
    (tester) async {
      final editor = _EditorFixture('第一句');
      await editor.pump(tester);
      final input = find.byKey(_EditorFixture.textFieldKey);
      await tester.showKeyboard(input);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(input, '第一句和第二句');
      await tester.pump(const Duration(milliseconds: 600));
      expect(editor.controller.text, '第一句和第二句');
      expect(editor.undo.value.canUndo, isTrue);

      editor.undo.undo();
      await tester.pump();
      expect(editor.controller.text, '第一句');
      expect(editor.undo.value.canRedo, isTrue);

      editor.undo.redo();
      await tester.pump();
      expect(editor.controller.text, '第一句和第二句');
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testWidgets(
    'hit testing ignores empty margins and scrolls from the outer margin',
    (tester) async {
      final manuscript = List.filled(60, '小说 chapter').join('\n');
      final editor = _EditorFixture(manuscript);
      await editor.pump(tester);
      final state = editor.state;
      final firstGlyph = state.boundingBoxForRange(
        const TextRange(start: 0, end: 1),
      )!;
      expect(state.offsetAtGlobalPosition(firstGlyph.center), anyOf(0, 1));
      expect(
        state.offsetAtGlobalPosition(firstGlyph.center.translate(300, 0)),
        isNull,
      );
      expect(
        state.offsetAtGlobalPosition(firstGlyph.center.translate(0, -30)),
        isNull,
      );
      expect(state.offsetAtGlobalPosition(const Offset(5, 300)), isNull);
      expect(
        state.boundingBoxForRange(const TextRange(start: 6, end: 2)),
        isNull,
      );

      final field = tester.getRect(find.byKey(_EditorFixture.textFieldKey));
      expect(field.width, 740);
      expect(field.left, 30);
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(5, 300),
          scrollDelta: Offset(0, 120),
        ),
      );
      await tester.pump();
      expect(editor.scroll.offset, 120);

      final animation = state.scrollToOffset(manuscript.length);
      await tester.pumpAndSettle();
      await animation;
      expect(editor.scroll.offset, editor.scroll.position.maxScrollExtent);
      final finalGlyph = state.boundingBoxForRange(
        TextRange(start: manuscript.length - 1, end: manuscript.length),
      )!;
      expect(state.offsetAtGlobalPosition(finalGlyph.center), isNotNull);
      expect(
        state.offsetAtGlobalPosition(finalGlyph.center.translate(0, 40)),
        isNull,
      );
    },
  );

  testWidgets('a collapsed range returns the caret rectangle', (tester) async {
    final editor = _EditorFixture('chapter');
    await editor.pump(tester);

    final caret = editor.state.boundingBoxForRange(
      const TextRange(start: 3, end: 3),
    );
    expect(caret, isNotNull);
    expect(caret!.height, greaterThan(0));
  });

  testWidgets(
    'hover waits for stationary pointer and the typing quiet period',
    (tester) async {
      final editor = _EditorFixture('chapter');
      final hits = <EditorHoverHit?>[];
      await editor.pump(tester, onHoverChanged: hits.add);
      final glyph = editor.state.boundingBoxForRange(
        const TextRange(start: 0, end: 1),
      )!;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1, 1));
      await mouse.moveTo(glyph.center);
      await tester.pump(const Duration(milliseconds: 200));
      await mouse.moveTo(glyph.center.translate(1, 0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(hits, isEmpty);

      editor.controller.text = 'chapter revised';
      await tester.pump(const Duration(milliseconds: 799));
      expect(hits, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hits.single!.offset, anyOf(0, 1));
      expect(hits.single!.globalPosition, glyph.center.translate(1, 0));

      await mouse.removePointer();
      await tester.pump();
      expect(hits.last, isNull);
    },
  );

  testWidgets(
    'Linux Ctrl + left click outside the selection marks the clicked clause once',
    (tester) async {
      final triggers = <QuickMarkPointerTrigger>[];
      var menus = 0;
      final editor = _EditorFixture('chapter title');
      await editor.pump(
        tester,
        onQuickMarkTrigger: triggers.add,
        contextMenuBuilder: (_, _) {
          menus++;
          return const SizedBox();
        },
      );
      await tester.showKeyboard(find.byKey(_EditorFixture.textFieldKey));
      const selection = TextSelection(baseOffset: 0, extentOffset: 7);
      editor.controller.selection = selection;
      await tester.pump();
      final point = editor.state
          .boundingBoxForRange(const TextRange(start: 9, end: 10))!
          .center;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(editor.controller.selection, selection);
      expect(
        triggers.single.selection,
        const TextSelection.collapsed(offset: -1),
      );
      expect(triggers.single.hitOffset, anyOf(9, 10));
      expect(triggers.single.viaSecondaryClick, isFalse);
      expect(menus, 0);

      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(editor.controller.selection.isCollapsed, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(point, kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(
        triggers.last.selection,
        const TextSelection.collapsed(offset: -1),
      );
      expect(triggers.last.hitOffset, anyOf(9, 10));
      expect(triggers, hasLength(2));
    },
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testWidgets(
    'macOS Ctrl + click outside the selection triggers one quick mark at the click',
    (tester) async {
      final triggers = <QuickMarkPointerTrigger>[];
      final menuSelections = <TextSelection>[];
      final editor = _EditorFixture('chapter title');
      const selection = TextSelection(baseOffset: 0, extentOffset: 7);
      editor.controller.selection = selection;
      await editor.pump(
        tester,
        onQuickMarkTrigger: triggers.add,
        contextMenuBuilder: (_, editable) {
          menuSelections.add(editable.textEditingValue.selection);
          return const Text('Quick Mark menu');
        },
      );
      expect(editor.focus.hasFocus, isFalse);
      final point = editor.state
          .boundingBoxForRange(const TextRange(start: 9, end: 10))!
          .center;

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(
        point,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Quick Mark menu'), findsNothing);
      expect(editor.controller.selection, selection);
      expect(menuSelections, isEmpty);
      expect(
        triggers.single.selection,
        const TextSelection.collapsed(offset: -1),
      );
      expect(triggers.single.hitOffset, anyOf(9, 10));
      expect(triggers.single.viaSecondaryClick, isTrue);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets(
    'macOS deduplicates primary and remapped secondary events for one click',
    (tester) async {
      final triggers = <QuickMarkPointerTrigger>[];
      final editor = _EditorFixture('chapter title');
      const selection = TextSelection(baseOffset: 0, extentOffset: 7);
      editor.controller.selection = selection;
      await editor.pump(tester, onQuickMarkTrigger: triggers.add);
      final point = editor.state
          .boundingBoxForRange(const TextRange(start: 9, end: 10))!
          .center;
      const timestamp = Duration(seconds: 1);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);

      for (final (pointer, buttons) in [
        (11, kSecondaryButton),
        (12, kPrimaryButton),
      ]) {
        await tester.sendEventToBinding(
          PointerDownEvent(
            pointer: pointer,
            device: 3,
            kind: PointerDeviceKind.mouse,
            position: point,
            timeStamp: timestamp,
            buttons: buttons,
          ),
        );
        await tester.sendEventToBinding(
          PointerUpEvent(
            pointer: pointer,
            device: 3,
            kind: PointerDeviceKind.mouse,
            position: point,
            timeStamp: timestamp,
          ),
        );
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(triggers.single.viaSecondaryClick, isTrue);
      expect(
        triggers.single.selection,
        const TextSelection.collapsed(offset: -1),
      );
      expect(triggers.single.hitOffset, anyOf(9, 10));
      expect(editor.controller.selection, selection);
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  for (final brightness in Brightness.values) {
    testWidgets('uses the desktop palette in ${brightness.name} theme', (
      tester,
    ) async {
      final editor = _EditorFixture('');
      await editor.pump(tester, brightness: brightness);
      final field = find.byKey(_EditorFixture.textFieldKey);
      final palette = desktopPalette(tester.element(field));
      final textField = tester.widget<TextField>(field);
      expect(textField.style!.color, palette.foregroundPrimary);
      expect(textField.cursorColor, appImpastoVermilion);
      expect(textField.decoration!.hintStyle!.color, palette.tertiaryText);
      expect(find.text('开始写作'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

class _EditorFixture {
  _EditorFixture(String text)
    : controller = WorkbenchTextEditingController(text: text);

  static const textFieldKey = ValueKey('test-editor');
  final WorkbenchTextEditingController controller;
  final focus = FocusNode();
  final scroll = ScrollController();
  final undo = UndoHistoryController();
  final key = GlobalKey<WorkbenchEditorState>();

  WorkbenchEditorState get state => key.currentState!;

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    ValueChanged<EditorHoverHit?>? onHoverChanged,
    ValueChanged<QuickMarkPointerTrigger>? onQuickMarkTrigger,
    EditableTextContextMenuBuilder? contextMenuBuilder,
  }) async {
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    addTearDown(scroll.dispose);
    addTearDown(undo.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: brightness == Brightness.light
            ? AppTheme.light()
            : AppTheme.dark(),
        home: Scaffold(
          body: WorkbenchEditor(
            key: key,
            controller: controller,
            focusNode: focus,
            scrollController: scroll,
            undoController: undo,
            typography: EditorTypographyConfig(),
            hintText: '开始写作',
            textFieldKey: textFieldKey,
            onHoverChanged: onHoverChanged,
            onQuickMarkTrigger: onQuickMarkTrigger,
            contextMenuBuilder: contextMenuBuilder,
          ),
        ),
      ),
    );
  }
}
